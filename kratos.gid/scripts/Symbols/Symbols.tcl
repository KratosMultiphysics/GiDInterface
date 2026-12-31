##################################################################################
#   This file is common for all Kratos Applications.
#   Do not change anything here unless it's strictly necessary.
##################################################################################

# Symbols of the loads and boundary conditions ("Draw symbols" in the menu of the tree).
#
# Declared in the catalogues of each app, inside a ConditionItem or a NodalConditionItem:
#     <symbol proc="Symbols::Load" orientation="global"/>
#
# customLib calls the proc with the values of the group, as a list of {name value units}, and it must
# return the id of an OpenGL list, or "" to draw nothing (e.g. a load of value 0).
#
# There are two kinds of symbols:
#  - The ones with global axes return their OpenGL list and GiD draws it on each entity.
#  - The ones that depend on the normal (pressure, inlet, wall...) call DrawOnBoundary. The orientation
#    "local" of GiD follows the normal of the geometry, that can point into the domain, and is not
#    applied to a mesh. Kratos uses the outer normal, so here it is calculated.

namespace eval ::Symbols {
    Kratos::AddNamespace [namespace current]

    # OpenGL lists of the current drawing: the glyphs, and the ones that repeat them on the boundary
    variable glyph_lists
    variable boundary_lists
    # Groups of the tree (xpath) already added to the current drawing
    variable boundary_groups
}

proc ::Symbols::Init { } {
    variable glyph_lists
    variable boundary_lists
    variable boundary_groups
    set glyph_lists [list ]
    set boundary_lists [list ]
    set boundary_groups [list ]
    # Registered once, and unregistered with the rest of drawers when the problemtype ends: the handles of
    # GiD_OpenGL are renumbered when other drawing is unregistered, so it can not be done in each drawing
    Drawer::Register KratosSymbols ::Symbols::PaintBoundary ""
}

# --- Values of the condition ---

proc ::Symbols::GetValues { valuesList } {
    set values [dict create ]
    foreach item $valuesList { dict set values [lindex $item 0] [lindex $item 1] }
    return $values
}

# First of the names that has a number, or the default
proc ::Symbols::GetNumber { values names default } {
    foreach name $names {
        if {[dict exists $values $name] && [string is double -strict [dict get $values $name]]} {
            return [dict get $values $name]
        }
    }
    return $default
}

# 1, -1 or 0. A value given by a function or by a table is considered positive
proc ::Symbols::GetSense { values names } {
    if {[dict exists $values ByFunction] && [write::isBooleanTrue [dict get $values ByFunction]]} { return 1 }
    set number [GetNumber $values $names 1]
    return [expr {($number > 0) - ($number < 0)}]
}

# Vector written by GetParameterValueString: value_<name>_X, value_<name>_Y... or <name> as x,y,z
proc ::Symbols::GetVector { values name } {
    if {[dict exists $values $name]} {
        set vector [split [dict get $values $name] ","]
    } else {
        set vector [list ]
        foreach axis {X Y Z} { lappend vector [GetNumber $values value_${name}_$axis 0.0] }
    }
    set vector [lrange [concat $vector {0.0 0.0 0.0}] 0 2]
    foreach component $vector {
        if {![string is double -strict $component]} { return {0.0 0.0 0.0} }
    }
    return $vector
}

# State of the components x y z: {free 0}, {fixed value} or {function 0}
proc ::Symbols::GetComponents { values } {
    set name [expr {[dict exists $values value_component_X] || [dict exists $values selector_component_X] ? "component" : "value"}]
    set components [list ]
    foreach axis {X Y Z} {
        set value [GetNumber $values value_${name}_$axis ""]
        set selector ""
        if {[dict exists $values selector_${name}_$axis]} { set selector [dict get $values selector_${name}_$axis] }
        if {$selector eq "ByFunction"} {
            lappend components {function 0.0}
        } elseif {$selector eq "Not" || $value eq ""} {
            lappend components {free 0.0}
        } elseif {[dict exists $values constrained$axis] && [write::isBooleanFalse [dict get $values constrained$axis]]} {
            lappend components {free 0.0}
        } else {
            lappend components [list fixed $value]
        }
    }
    return $components
}

proc ::Symbols::AllFree { components } {
    foreach component $components {
        if {[lindex $component 0] ne "free"} { return 0 }
    }
    return 1
}

proc ::Symbols::Is3D { } {
    return [expr {$::Model::SpatialDimension eq "3D"}]
}

proc ::Symbols::UpAxis { } {
    return [expr {[Is3D] ? {0.0 0.0 1.0} : {0.0 1.0 0.0}}]
}

# --- Symbols with global axes ---

# Modulus and direction; "" if there is nothing applied
proc ::Symbols::DirectionOfLoad { valuesList } {
    set values [GetValues $valuesList]
    set direction [MathUtils::ScalarByVectorProd [GetSense $values modulus] [GetVector $values direction]]
    if {[MathUtils::VectorModulus $direction] == 0.0} { return "" }
    return $direction
}

proc ::Symbols::Load { valuesList } {
    set direction [DirectionOfLoad $valuesList]
    if {$direction eq ""} { return "" }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Load $direction]]
}

proc ::Symbols::Moment { valuesList } {
    set direction [DirectionOfLoad $valuesList]
    if {$direction eq ""} { return "" }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Moment $direction]]
}

proc ::Symbols::SelfWeight { valuesList } {
    set direction [DirectionOfLoad $valuesList]
    if {$direction eq ""} { return "" }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Weight $direction]]
}

proc ::Symbols::BodyAcceleration { valuesList } {
    set direction [DirectionOfLoad $valuesList]
    if {$direction eq ""} { return "" }
    return [Glyphs::Compile [list ::Symbols::Glyphs::MotionArrow acceleration $direction]]
}

proc ::Symbols::ByComponents { valuesList script } {
    set components [GetComponents [GetValues $valuesList]]
    if {[AllFree $components]} { return "" }
    return [Glyphs::Compile [concat $script [list $components]]]
}

proc ::Symbols::Displacement { valuesList } {
    return [ByComponents $valuesList ::Symbols::Glyphs::Supports]
}

proc ::Symbols::Rotation { valuesList } {
    return [ByComponents $valuesList ::Symbols::Glyphs::RotationSupports]
}

proc ::Symbols::Velocity { valuesList } {
    return [ByComponents $valuesList [list ::Symbols::Glyphs::Motion velocity]]
}

proc ::Symbols::Acceleration { valuesList } {
    return [ByComponents $valuesList [list ::Symbols::Glyphs::Motion acceleration]]
}

# The null rotation is a support. The components given by a function are drawn as positive
proc ::Symbols::Turn { kind valuesList } {
    set components [GetComponents [GetValues $valuesList]]
    if {[AllFree $components]} { return "" }
    set axis [list ]
    foreach component $components {
        lassign $component mode value
        lappend axis [expr {$mode eq "function" ? 1.0 : $value}]
    }
    if {[MathUtils::VectorModulus $axis] == 0.0} {
        return [Glyphs::Compile [list ::Symbols::Glyphs::RotationSupports $components]]
    }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Turn $kind $axis]]
}

proc ::Symbols::AngularVelocity { valuesList } {
    return [Turn velocity $valuesList]
}

proc ::Symbols::AngularAcceleration { valuesList } {
    return [Turn acceleration $valuesList]
}

# Angular velocity around the axis defined by two points
proc ::Symbols::RotationAroundAxis { valuesList } {
    set values [GetValues $valuesList]
    set axis [MathUtils::VectorDiff [GetVector $values rotation_axis_initial_point] [GetVector $values rotation_axis_final_point]]
    set axis [MathUtils::ScalarByVectorProd [GetSense $values angular_velocity] $axis]
    if {[MathUtils::VectorModulus $axis] == 0.0} { return "" }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Turn velocity $axis]]
}

# The free stream comes along the axis x, turned the angle of attack
proc ::Symbols::FarField { valuesList } {
    # Kratos reads the angle in radians: the tree does not write angle_of_attack_units
    set angle [GetNumber [GetValues $valuesList] angle_of_attack 0.0]
    set direction [list [expr {cos($angle)}] 0.0 0.0]
    lset direction [expr {[Is3D] ? 2 : 1}] [expr {sin($angle)}]
    return [Glyphs::Compile [list ::Symbols::Glyphs::MotionArrow velocity $direction]]
}

# A null pressure is also a condition (the reference pressure): it is drawn as positive
proc ::Symbols::ScalarPressure { valuesList } {
    set sense [expr {[GetSense [GetValues $valuesList] value] < 0 ? -1 : 1}]
    return [Glyphs::Compile [list ::Symbols::Glyphs::ScalarPressure $sense [Is3D]]]
}

# The thermometer goes from -20 to 100 degrees Celsius
proc ::Symbols::Temperature { valuesList } {
    set level 0.6
    foreach item $valuesList {
        lassign $item name value units
        if {$name in {value Water_temp Surface_Temp Ambient_temp initial_value} && [string is double -strict $value]} {
            if {$units ne ""} {
                catch { set value [gid_groups_conds::convert_unit_value Temp $value $units K] }
                set value [expr {$value - 273.15}]
            }
            set level [expr {max(0.08, min(1.0, ($value+20.0)/120.0))}]
            break
        }
    }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Thermometer [UpAxis] $level]]
}

proc ::Symbols::HeatSource { valuesList } {
    if {[GetSense [GetValues $valuesList] value] == 0} { return "" }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Flame [UpAxis]]]
}

proc ::Symbols::WaterLevel { valuesList } {
    return [Glyphs::Compile [list ::Symbols::Glyphs::WaterLevel [UpAxis]]]
}

# Role: master or slave
proc ::Symbols::Contact { role valuesList } {
    return [Glyphs::Compile [list ::Symbols::Glyphs::Chain $role]]
}

proc ::Symbols::ParticleInlet { valuesList } {
    set values [GetValues $valuesList]
    set direction [MathUtils::ScalarByVectorProd [GetSense $values InVelocityModulus] [GetVector $values InDirectionVector]]
    if {[MathUtils::VectorModulus $direction] == 0.0} { return "" }
    return [Glyphs::Compile [list ::Symbols::Glyphs::Particles $direction]]
}

# --- Symbols on the boundary, with the outer normal ---

proc ::Symbols::Pressure { valuesList } {
    set sense [GetSense [GetValues $valuesList] value]
    if {$sense == 0} { return "" }
    return [DrawOnBoundary Symbols::Pressure $valuesList [list ::Symbols::Glyphs::Pressure $sense [Is3D]]]
}

proc ::Symbols::Hydrostatic { valuesList } {
    set values [GetValues $valuesList]
    set up [UpAxis]
    if {[Is3D] && [dict exists $values Gravity_Direction]} {
        set up [dict get {X {1.0 0.0 0.0} Y {0.0 1.0 0.0} Z {0.0 0.0 1.0}} [dict get $values Gravity_Direction]]
    }
    return [DrawOnBoundary Symbols::Hydrostatic $valuesList ::Symbols::Glyphs::Hydrostatic $up]
}

proc ::Symbols::Inlet { valuesList } {
    set values [GetValues $valuesList]
    set sense [GetSense $values modulus]
    if {$sense == 0} { return "" }
    if {[dict exists $values direction] && [dict get $values direction] eq "automatic_outwards_normal"} {
        set sense [expr {-$sense}]
    }
    return [DrawOnBoundary Symbols::Inlet $valuesList [list ::Symbols::Glyphs::Inlet $sense]]
}

proc ::Symbols::Outlet { valuesList } {
    return [DrawOnBoundary Symbols::Outlet $valuesList ::Symbols::Glyphs::Outlet]
}

proc ::Symbols::Wall { valuesList } {
    return [DrawOnBoundary Symbols::Wall $valuesList ::Symbols::Glyphs::Wall]
}

proc ::Symbols::Slip { valuesList } {
    return [DrawOnBoundary Symbols::Slip $valuesList ::Symbols::Glyphs::Slip]
}

proc ::Symbols::WallLaw { valuesList } {
    return [DrawOnBoundary Symbols::WallLaw $valuesList ::Symbols::Glyphs::WallLaw]
}

proc ::Symbols::HeatFlux { valuesList } {
    set sense [GetSense [GetValues $valuesList] value]
    if {$sense == 0} { return "" }
    return [DrawOnBoundary Symbols::HeatFlux $valuesList [list ::Symbols::Glyphs::HeatFlux $sense]]
}

proc ::Symbols::ThermalFace { valuesList } {
    set values [GetValues $valuesList]
    set terms [list ]
    foreach name {add_ambient_radiation add_ambient_convection} {
        lappend terms [expr {[dict exists $values $name] && [write::isBooleanTrue [dict get $values $name]]}]
    }
    return [DrawOnBoundary Symbols::ThermalFace $valuesList [concat ::Symbols::Glyphs::ThermalFace $terms]]
}

# Exchange with the ambient without options to activate the terms (Dam)
proc ::Symbols::Convection { valuesList } {
    return [DrawOnBoundary Symbols::Convection $valuesList {::Symbols::Glyphs::ThermalFace 0 1}]
}

proc ::Symbols::SolarFlux { valuesList } {
    return [DrawOnBoundary Symbols::SolarFlux $valuesList {::Symbols::Glyphs::ThermalFace 1 1}]
}

proc ::Symbols::FluidInterface { valuesList } {
    return [DrawOnBoundary Symbols::FluidInterface $valuesList {::Symbols::Glyphs::Interface velocity}]
}

proc ::Symbols::StructureInterface { valuesList } {
    return [DrawOnBoundary Symbols::StructureInterface $valuesList {::Symbols::Glyphs::Interface support}]
}

proc ::Symbols::ThermalInterface { valuesList } {
    return [DrawOnBoundary Symbols::ThermalInterface $valuesList {::Symbols::Glyphs::Interface hot}]
}

# --- Drawing on the boundary ---

# Prepare the glyph on all the places of the groups that are being drawn. PaintBoundary draws it, so there is
# nothing to return to customLib.
proc ::Symbols::DrawOnBoundary { symbol valuesList glyph {up ""} } {
    variable glyph_lists
    variable boundary_lists
    variable boundary_groups

    # only the preprocess has geometry and mesh with groups
    if {$::gid_groups_conds::is_draw_post || ![info exists ::gid_groups_conds::opengl_id]} { return "" }
    if {$up eq ""} { set up [UpAxis] }
    set scale [gid_groups_conds::projection_scale 15]
    set matrices [list ]
    foreach group_node [GetGroupsBeingDrawn $symbol $valuesList] {
        set key [$group_node toXPath]
        if {$key in $boundary_groups} { continue }
        lappend boundary_groups $key
        set ov [$group_node @ov ""]
        if {$ov eq ""} { set ov [get_domnode_attribute [$group_node selectNodes ancestor::condition] ov] }
        # As when writing, the entities of a group of an interval are the ones of its parent
        set group [write::GetWriteGroupName [$group_node @n]]
        foreach place [GetPlaces $group $ov $scale] {
            lassign $place center normal
            lappend matrices [Glyphs::Matrix $center $normal $scale [GetVerticalTangent $normal $up]]
        }
    }
    if {![llength $matrices]} { return "" }

    if {![llength $boundary_lists]} {
        # customLib unsets this variable when it stops drawing
        trace add variable ::gid_groups_conds::opengl_id unset ::Symbols::EndBoundary
    }
    set glyph_list [Glyphs::Compile $glyph]
    lappend glyph_lists $glyph_list
    lappend boundary_lists [Glyphs::Compile [list ::Symbols::CallOnPlaces $glyph_list $matrices]]

    # this proc runs inside a redraw, after the turn of PaintBoundary
    after idle [list GiD_Process 'Redraw]
    return ""
}

proc ::Symbols::CallOnPlaces { glyph_list matrices } {
    foreach matrix $matrices {
        GiD_OpenGL draw -pushmatrix -multmatrix $matrix -call $glyph_list -popmatrix
    }
}

# Called by GiD in each redraw
proc ::Symbols::PaintBoundary { } {
    variable boundary_lists
    foreach boundary_list $boundary_lists { GiD_OpenGL draw -call $boundary_list }
}

proc ::Symbols::EndBoundary { args } {
    variable glyph_lists
    variable boundary_lists
    variable boundary_groups
    foreach opengl_list [concat $boundary_lists $glyph_lists] { GiD_OpenGL draw -deletelists [list $opengl_list 1] }
    set glyph_lists [list ]
    set boundary_lists [list ]
    set boundary_groups [list ]
}

# customLib does not say to the symbol which group is drawing: they are the ones with this symbol and these values,
# among the groups that customLib has started to draw
proc ::Symbols::GetGroupsBeingDrawn { symbol valuesList } {
    set nodes [list ]
    foreach node [[customlib::GetBaseRoot] selectNodes "//condition\[symbol\[@proc='$symbol'\]\]//group"] {
        if {![info exists ::gid_groups_conds::opengl_groupList([$node @n])]} { continue }
        if {[gid_groups_conds::_valuesList $node] eq $valuesList} { lappend nodes $node }
    }
    return $nodes
}

# Unit tangent to the boundary, as close to the vertical as possible
proc ::Symbols::GetVerticalTangent { normal up } {
    foreach axis [list $up {1.0 0.0 0.0} {0.0 1.0 0.0}] {
        set projection [MathUtils::VectorDotProd $axis $normal]
        if {abs($projection) < 0.99} { break }
    }
    return [MathUtils::VectorNormalized [MathUtils::AXPY [expr {-$projection}] $normal $axis]]
}

# List of {center outer_normal} where the symbol must be repeated
proc ::Symbols::GetPlaces { group ov scale } {
    if {[GiD_Info Project ViewMode] eq "MESHUSE"} {
        return [GetMeshPlaces $group $ov]
    }
    set places [list ]
    foreach {level upper} {line surface surface volume} {
        if {$level ni [split $ov ","]} { continue }
        set ids [GiD_EntitiesGroups get $group ${level}s -visible]
        if {![llength $ids]} { continue }
        set senses [GetOuterSenses $ids $upper]
        foreach id $ids {
            set sense [expr {[dict exists $senses $id] ? [dict get $senses $id] : 1}]
            foreach place [Get[string totitle $level]Places $id $scale] {
                lassign $place center normal
                lappend places [list $center [MathUtils::ScalarByVectorProd $sense $normal]]
            }
        }
    }
    return $places
}

# Dictionary with 1 or -1 for the entities that are the boundary of only one entity of the upper level:
# if their normal points outwards or inwards. The rest (shells, internal boundaries) keep their normal
proc ::Symbols::GetOuterSenses { ids upper } {
    set found [dict create ]
    foreach id $ids { dict set found $id [list ] }
    foreach upper_id [GiD_Geometry list $upper] {
        if {$upper eq "volume"} {
            foreach item [lrange [GiD_Geometry get volume $upper_id] 2 end] {
                lassign $item id orientation
                if {[dict exists $found $id]} { dict lappend found $id [expr {$orientation ? 1 : -1}] }
            }
        } else {
            set info [GiD_Info list_entities Surfaces $upper_id]
            set side 1
            if {[regexp {Normal:\s+\S+\s+\S+\s+(\S+)} $info -> nz] && $nz < 0} { set side -1 }
            foreach {- id orientation} [regexp -all -inline {Line:\s+(\d+)\s+Orientation:\s+(\S+)} $info] {
                if {[dict exists $found $id]} {
                    dict lappend found $id [expr {$orientation eq "SAME1ST" ? $side : -$side}]
                }
            }
        }
    }
    return [dict map {id senses} $found { expr {[llength $senses] == 1 ? [lindex $senses 0] : 1} }]
}

# The normal of a line is at its right, seen from +z
proc ::Symbols::GetLinePlaces { id scale } {
    set length [GiD_Info parametric line $id length_to_t 1.0]
    set number [expr {max(1, min(12, int($length/(8.0*$scale))))}]
    set places [list ]
    for {set i 0} {$i < $number} {incr i} {
        set t [GiD_Info parametric line $id t_fromrelativelength [expr {($i+0.5)/$number}]]
        set normal [MathUtils::VectorVectorialProd [GiD_Info parametric line $id deriv_t $t] {0.0 0.0 1.0}]
        if {[MathUtils::VectorModulus $normal] == 0.0} { set normal {1.0 0.0 0.0} }
        lappend places [list [GiD_Info parametric line $id coord $t] [MathUtils::VectorNormalized $normal]]
    }
    return $places
}

proc ::Symbols::GetSurfacePlaces { id scale } {
    set info [GiD_Info list_entities Surfaces $id]
    # the parameters of a trimmed surface can be out of its boundary, and a mesh surface has no parameters
    if {[regexp {IsTrimmed:\s+0} $info]} {
        set numbers [list ]
        foreach derivative {deriv_u deriv_v} {
            set length [MathUtils::VectorModulus [GiD_Info parametric surface $id $derivative 0.5 0.5]]
            lappend numbers [expr {max(1, min(4, int($length/(12.0*$scale))))}]
        }
        lassign $numbers nu nv
        set places [list ]
        for {set i 0} {$i < $nu} {incr i} {
            for {set j 0} {$j < $nv} {incr j} {
                set uv [list [expr {($i+0.5)/$nu}] [expr {($j+0.5)/$nv}]]
                lappend places [list [GiD_Info parametric surface $id coord {*}$uv] [GiD_Info parametric surface $id normal {*}$uv]]
            }
        }
        return $places
    }
    set center [GiD_Geometry get surface $id label_position]
    if {[catch { GiD_Info parametric surface $id normal {*}[GiD_Info parametric surface $id uv_fromcoord {*}$center] } normal]} {
        if {![regexp {Normal:\s+(\S+)\s+(\S+)\s+(\S+)} $info -> x y z]} { return [list ] }
        set normal [list $x $y $z]
    }
    return [list [list $center $normal]]
}

# The faces of the elements, and the elements that are the boundary themselves. Not all of them if they are many
proc ::Symbols::GetMeshPlaces { group ov } {
    set items [list ]
    lassign [GiD_EntitiesGroups get $group faces -visible] elements faces
    foreach element $elements face $faces { lappend items [list $element $face] }
    foreach element [GiD_EntitiesGroups get $group elements -visible] { lappend items [list $element 0] }

    set levels [split $ov ","]
    set step [expr {max(1, [llength $items]/150)}]
    set places [list ]
    for {set i 0} {$i < [llength $items]} {incr i $step} {
        lassign [lindex $items $i] element face
        if {$face} {
            set nodes [GiD_Mesh get element $element face_linear $face]
        } else {
            lassign [GiD_Mesh get element $element] - type nnode
            if {$type ni {Linear Triangle Quadrilateral}} { continue }
            set nodes [lrange [GiD_Mesh get element $element connectivities] 0 [expr {$type eq "Linear" ? 1 : $type eq "Triangle" ? 2 : 3}]]
        }
        if {[expr {[llength $nodes] == 2 ? "line" : "surface"}] ni $levels} { continue }

        set points [list ]
        set center {0.0 0.0 0.0}
        foreach node $nodes {
            lappend points [lrange [GiD_Mesh get node $node] 1 3]
            set center [MathUtils::VectorSum $center [lindex $points end]]
        }
        set center [MathUtils::ScalarByVectorProd [expr {1.0/[llength $nodes]}] $center]
        lassign $points a b c
        if {[llength $nodes] == 2} { set side {0.0 0.0 1.0} } else { set side [MathUtils::VectorDiff $a $c] }
        set normal [MathUtils::VectorNormalized [MathUtils::VectorVectorialProd [MathUtils::VectorDiff $a $b] $side]]
        if {$face} {
            set outwards [MathUtils::VectorDiff [GiD_Mesh get element $element center] $center]
            if {[MathUtils::VectorDotProd $normal $outwards] < 0} { set normal [MathUtils::ScalarByVectorProd -1.0 $normal] }
        }
        lappend places [list $center $normal]
    }
    return $places
}

::Symbols::Init
