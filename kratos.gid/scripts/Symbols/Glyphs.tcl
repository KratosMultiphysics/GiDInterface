##################################################################################
#   This file is common for all Kratos Applications.
#   Do not change anything here unless it's strictly necessary.
##################################################################################

# Shapes of the condition symbols, drawn with OpenGL around the origin.
# One unit is about 15 pixels on the screen (gid_groups_conds::projection_scale).
# Nothing here knows about conditions: Symbols.tcl reads the values and chooses the glyph.

namespace eval ::Symbols::Glyphs {
    Kratos::AddNamespace [namespace current]

    # The color tells the physics
    variable colors
    array set colors {
        force        {0.92 0.26 0.21}
        moment       {0.88 0.25 0.62}
        gravity      {0.62 0.45 0.85}
        support      {0.30 0.78 0.38}
        velocity     {0.20 0.60 1.00}
        acceleration {0.10 0.80 0.75}
        pressure     {1.00 0.62 0.12}
        wall         {0.66 0.68 0.72}
        hot          {0.98 0.40 0.12}
        warm         {1.00 0.80 0.20}
        cold         {0.35 0.65 1.00}
        water        {0.25 0.70 0.95}
        particle     {0.95 0.80 0.35}
        glass        {0.88 0.92 0.96}
        metal        {0.75 0.77 0.82}
        dark         {0.25 0.27 0.32}
    }
}

# Compile a drawing script in an OpenGL list and return its id
proc ::Symbols::Glyphs::Compile { script } {
    set id [GiD_OpenGL draw -genlists 1]
    GiD_OpenGL draw -newlist $id compile
    # the shades are part of the colors: same look in the wireframe and in the shaded render modes
    GiD_OpenGL draw -pushattrib {currentbit enablebit linebit} -disable lighting
    set failed [catch {{*}$script} msg options]
    GiD_OpenGL draw -popattrib
    GiD_OpenGL draw -endlist
    if {$failed} {
        GiD_OpenGL draw -deletelists [list $id 1]
        return -options $options $msg
    }
    return $id
}

# --- Placement ---

# OpenGL matrix that moves the origin to $origin and the axis x to $x_axis (and the axis y to $y_axis, if given)
proc ::Symbols::Glyphs::Matrix { origin x_axis {scale 1.0} {y_axis ""} } {
    set x_axis [MathUtils::VectorNormalized $x_axis]
    if {$y_axis eq ""} {
        lassign [MathUtils::CalculateLocalAxisFromXAxis $x_axis] y_axis z_axis
    } else {
        set z_axis [MathUtils::VectorVectorialProd $x_axis $y_axis]
    }
    set matrix [list ]
    foreach axis [list $x_axis $y_axis $z_axis] {
        lappend matrix {*}[MathUtils::ScalarByVectorProd $scale $axis] 0.0
    }
    return [concat $matrix $origin 1.0]
}

# Draw $script with its axis x along $x_axis
proc ::Symbols::Glyphs::Along { origin x_axis script } {
    GiD_OpenGL draw -pushmatrix -multmatrix [Matrix $origin $x_axis]
    uplevel 1 $script
    GiD_OpenGL draw -popmatrix
}

# --- Primitives ---

proc ::Symbols::Glyphs::Facet { color vertices } {
    lassign $vertices a b c
    set normal [MathUtils::VectorVectorialProd [MathUtils::VectorDiff $b $a] [MathUtils::VectorDiff $c $a]]
    set size [MathUtils::VectorModulus $normal]
    set shade 1.0
    if {$size > 0.0} {
        set shade [expr {0.75 + 0.25*[MathUtils::VectorDotProd $normal {0.40 0.60 0.69}]/$size}]
    }
    GiD_OpenGL draw -color [MathUtils::ScalarByVectorProd $shade $color] -begin polygon
    foreach vertex $vertices { GiD_OpenGL draw -vertex $vertex }
    GiD_OpenGL draw -end
}

proc ::Symbols::Glyphs::Polyline { color width vertices } {
    GiD_OpenGL draw -color $color -linewidth $width -begin linestrip
    foreach vertex $vertices { GiD_OpenGL draw -vertex $vertex }
    GiD_OpenGL draw -end
}

# Solid of revolution around the axis x. Profile: list of {x radius}
proc ::Symbols::Glyphs::Revolve { color profile {sides 12} } {
    set rings [list ]
    foreach point $profile {
        lassign $point x r
        set ring [list ]
        for {set i 0} {$i <= $sides} {incr i} {
            set angle [expr {2.0*acos(-1.0)*$i/$sides}]
            lappend ring [list $x [expr {$r*cos($angle)}] [expr {$r*sin($angle)}]]
        }
        lappend rings $ring
    }
    foreach ring0 [lrange $rings 0 end-1] ring1 [lrange $rings 1 end] p0 [lrange $profile 0 end-1] {
        for {set i 0; set j 1} {$i < $sides} {incr i; incr j} {
            set a [lindex $ring0 $i]; set b [lindex $ring0 $j]
            set c [lindex $ring1 $j]; set d [lindex $ring1 $i]
            # a null radius gives triangles, start the facet where it has area
            if {[lindex $p0 1] == 0} {
                Facet $color [list $a $c $d]
            } else {
                Facet $color [list $d $a $b $c]
            }
        }
    }
}

proc ::Symbols::Glyphs::Sphere { color center radius } {
    set profile [list ]
    foreach degrees {180 150 120 90 60 30 0} {
        set angle [MathUtils::FromDegreeToRad $degrees]
        set r [expr {$degrees % 180 ? $radius*sin($angle) : 0}]
        lappend profile [list [expr {$radius*cos($angle)}] $r]
    }
    GiD_OpenGL draw -pushmatrix -translate $center
    Revolve $color $profile
    GiD_OpenGL draw -popmatrix
}

# Arrow along the axis x, the tip at x_end
proc ::Symbols::Glyphs::Arrow { color x_start x_end {radius 0.13} } {
    set sense [expr {$x_end >= $x_start ? 1.0 : -1.0}]
    set neck [expr {$x_end - $sense*9.0*$radius}]
    Revolve $color [list [list $x_start 0] [list $x_start $radius] [list $neck $radius] \
        [list $neck [expr {3.2*$radius}]] [list $x_end 0]]
}

# Sinusoid along the axis x that ends in an arrow head: values given by a function, heat...
proc ::Symbols::Glyphs::WavyArrow { color x_start x_end {amplitude 0.35} } {
    set sense [expr {$x_end >= $x_start ? 1.0 : -1.0}]
    set neck [expr {$x_end - $sense*1.1}]
    set wave [list ]
    for {set i 0} {$i <= 24} {incr i} {
        set t [expr {$i/24.0}]
        lappend wave [list [expr {$x_start + $t*($neck-$x_start)}] [expr {$amplitude*sin(4.0*acos(-1.0)*$t)}] 0]
    }
    Polyline $color 3 $wave
    Revolve $color [list [list $neck 0] [list $neck 0.42] [list $x_end 0]]
}

# Arc around the axis x with an arrow head, counterclockwise
proc ::Symbols::Glyphs::TurnArrow { color x radius } {
    set arc [list ]
    for {set i 0} {$i <= 24} {incr i} {
        set angle [expr {1.5*acos(-1.0)*$i/24.0}]
        lappend arc [list $x [expr {$radius*cos($angle)}] [expr {$radius*sin($angle)}]]
    }
    Polyline $color 3 $arc
    # the arc ends in -z, moving to +y
    Along [list $x 0 [expr {-$radius}]] {0 1 0} { Revolve $color {{0 0} {0 0.4} {1.1 0}} }
}

# Closed ring around the axis x
proc ::Symbols::Glyphs::Ring { color radius thickness } {
    set profile [list ]
    foreach degrees {0 60 120 180 240 300 360} {
        set angle [MathUtils::FromDegreeToRad $degrees]
        lappend profile [list [expr {-$thickness*sin($angle)}] [expr {$radius + $thickness*cos($angle)}]]
    }
    Revolve $color $profile 16
}

# Square plate normal to the axis x
proc ::Symbols::Glyphs::Plate { color x half } {
    Facet $color [list [list $x -$half -$half] [list $x $half -$half] [list $x $half $half] [list $x -$half $half]]
    Polyline $color 3 [list [list $x -$half 0] [list $x $half 0]]
}

# --- Global glyphs ---

# The load comes from outside and its tip touches the entity
proc ::Symbols::Glyphs::Load { direction } {
    variable colors
    Along {0 0 0} $direction { Arrow $colors(force) -5 0 0.15 }
}

proc ::Symbols::Glyphs::Moment { direction } {
    variable colors
    Along {0 0 0} $direction {
        Arrow $colors(moment) 0 3.6 0.11
        Arrow $colors(moment) 0 4.5 0.11
        TurnArrow $colors(moment) 1.2 1.6
    }
}

# A weight hanging from the center of gravity, in the direction of the gravity
proc ::Symbols::Glyphs::Weight { direction } {
    variable colors
    Along {0 0 0} $direction {
        Along {-0.2 0 0} {0 0 1} { Ring $colors(dark) 0.55 0.13 }
        Revolve $colors(gravity) {{0.3 0} {0.3 0.7} {0.55 0.85} {2.1 1.35} {2.3 1.25} {2.3 0}}
        Arrow $colors(gravity) 2.3 4.8 0.13
    }
}

# One support per fixed component. Components: x, y, z as {free|fixed|function value}
proc ::Symbols::Glyphs::Supports { components } {
    variable colors
    foreach axis {{1 0 0} {0 1 0} {0 0 1}} component $components {
        lassign $component mode value
        if {$mode eq "free"} { continue }
        if {$mode eq "function"} {
            Along {0 0 0} $axis {
                Plate $colors(support) 0 0.8
                WavyArrow $colors(support) 0 4.5
            }
        } elseif {$value == 0.0} {
            Along {0 0 0} $axis {
                Revolve $colors(support) {{0 0} {-1.5 0.7} {-1.5 0}}
                Plate $colors(wall) -1.65 0.95
            }
        } else {
            # imposed movement: a plate that pushes
            Along {0 0 0} [MathUtils::ScalarByVectorProd [expr {$value > 0 ? 1 : -1}] $axis] {
                Plate $colors(support) 0 0.8
                Arrow $colors(support) 0 4 0.13
            }
        }
    }
}

# One collar around the axis of each fixed rotation
proc ::Symbols::Glyphs::RotationSupports { components } {
    variable colors
    foreach axis {{1 0 0} {0 1 0} {0 0 1}} component $components {
        lassign $component mode value
        if {$mode eq "free"} { continue }
        if {$mode eq "fixed" && $value == 0.0} {
            Along {0 0 0} $axis {
                Ring $colors(support) 1.3 0.16
                Polyline $colors(support) 2 {{-1.3 0 0} {1.3 0 0}}
            }
        } else {
            set sense [expr {$mode eq "fixed" && $value < 0 ? -1 : 1}]
            Along {0 0 0} [MathUtils::ScalarByVectorProd $sense $axis] {
                Polyline $colors(support) 2 {{-1 0 0} {2 0 0}}
                TurnArrow $colors(support) 0.5 1.5
            }
        }
    }
}

# Vector field given by components: arrow with speed lines (velocity) or with several heads (acceleration).
# The null components are drawn as a stop, and the ones given by a function as a wave
proc ::Symbols::Glyphs::Motion { kind components } {
    variable colors
    set color $colors($kind)
    set resultant [list ]
    foreach axis {{1 0 0} {0 1 0} {0 0 1}} component $components {
        lassign $component mode value
        lappend resultant [expr {$mode eq "fixed" ? $value : 0.0}]
        if {$mode eq "function"} {
            Along {0 0 0} $axis { WavyArrow $color 0 5 }
        } elseif {$mode eq "fixed" && $value == 0.0} {
            Along {0 0 0} $axis {
                Polyline $color 3 {{-0.6 -0.5 0} {-0.6 0.5 0}}
                Polyline $color 3 {{0.6 -0.5 0} {0.6 0.5 0}}
                Polyline $color 1 {{-0.6 0 0} {0.6 0 0}}
            }
        }
    }
    if {[MathUtils::VectorModulus $resultant] > 0.0} { MotionArrow $kind $resultant }
}

proc ::Symbols::Glyphs::MotionArrow { kind direction } {
    variable colors
    set color $colors($kind)
    Along {0 0 0} $direction {
        if {$kind eq "acceleration"} {
            Arrow $color 0 5 0.12
            foreach x {2.3 3.1} { Revolve $color [list [list $x 0] [list $x 0.38] [list [expr {$x+1.0}] 0]] }
        } else {
            Arrow $color 0 5 0.13
            foreach {y x0 x1} {0.55 0.6 2.6 -0.55 0.6 2.6 0.95 1.4 2.4 -0.95 1.4 2.4} {
                Polyline $color 2 [list [list $x0 $y 0] [list $x1 $y 0]]
            }
        }
    }
}

proc ::Symbols::Glyphs::Turn { kind direction } {
    variable colors
    set color $colors($kind)
    Along {0 0 0} $direction {
        Polyline $color 2 {{-2 0 0} {2.5 0 0}}
        TurnArrow $color 0 1.9
        if {$kind eq "acceleration"} { TurnArrow $color 0.9 1.4 }
    }
}

# The pressure is isotropic: arrows in all the directions, outwards if positive
proc ::Symbols::Glyphs::ScalarPressure { sense is_3d } {
    variable colors
    Sphere $colors(pressure) {0 0 0} 0.75
    set directions {{1 0 0} {-1 0 0} {0 1 0} {0 -1 0}}
    if {$is_3d} { lappend directions {0 0 1} {0 0 -1} }
    foreach direction $directions {
        Along {0 0 0} $direction {
            if {$sense < 0} { Arrow $colors(pressure) 2.8 0.9 0.11 } else { Arrow $colors(pressure) 0.9 2.8 0.11 }
        }
    }
}

# Thermometer standing on the entity. Level from 0 (empty) to 1 (full)
proc ::Symbols::Glyphs::Thermometer { up level } {
    variable colors
    set color [expr {$level < 0.35 ? $colors(cold) : $colors(hot)}]
    set top [expr {1.4 + 3.2*$level}]
    Along {0 0 0} $up {
        Revolve $color [list {0 0} {0.2 0.6} {0.75 0.85} {1.3 0.6} {1.5 0.42} [list $top 0.42] [list $top 0]]
        Revolve $colors(glass) [list [list $top 0.42] {4.8 0.42} {5.1 0.25} {5.2 0}]
        foreach x {2.0 2.8 3.6 4.4} { Polyline $colors(dark) 2 [list [list $x 0.43 0] [list $x 0.43 0.35]] }
        foreach x {2.0 2.8 3.6 4.4} { Polyline $colors(glass) 2 [list [list $x 0.45 0] [list $x 0.95 0]] }
    }
}

# Internal heat source
proc ::Symbols::Glyphs::Flame { up } {
    variable colors
    Along {0 0 0} $up {
        Revolve $colors(warm) {{-0.1 0} {0.1 0.6} {0.7 1.0} {1.2 1.05} {1.3 0.95}}
        Revolve $colors(hot) {{1.3 0.95} {2.0 0.75} {2.8 0.35} {3.8 0}}
    }
    foreach {side height} {{0.95 0 0} 2.4 {-0.9 0 0.2} 2.0} {
        Along $side $up { Revolve $colors(hot) [list {0.2 0} {0.7 0.45} [list $height 0]] }
    }
}

# Symbol of the water table: triangle on the free surface
proc ::Symbols::Glyphs::WaterLevel { up } {
    variable colors
    Along {0 0 0} $up {
        Revolve $colors(water) {{0 0} {1.7 1.1} {1.7 0}} 4
        foreach {x half} {0 1.9 -0.5 1.2 -1.0 0.6} {
            Polyline $colors(water) 3 [list [list $x -$half 0] [list $x $half 0]]
            Polyline $colors(water) 3 [list [list $x 0 -$half] [list $x 0 $half]]
        }
    }
}

# Links of a chain: the contact joins a master (closed in color) and a slave
proc ::Symbols::Glyphs::Chain { role } {
    variable colors
    foreach center {{-0.85 0 0} {0.85 0 0}} axis {{0 0 1} {0 1 0}} link {master slave} {
        set color [expr {$link eq $role ? $colors(pressure) : $colors(metal)}]
        Along $center $axis { Ring $color 1.1 0.24 }
    }
}

# Stream of particles
proc ::Symbols::Glyphs::Particles { direction } {
    variable colors
    Along {0 0 0} $direction {
        foreach {x y r} {0 0 0.6 1.3 0.45 0.45 1.5 -0.5 0.5 2.6 0.05 0.4} {
            Sphere $colors(particle) [list $x $y 0] $r
        }
        Arrow $colors(velocity) 3.2 5.6 0.12
    }
}

# --- Boundary glyphs: x is the outer normal and y a tangent, as vertical as possible ---

# Positions of the arrows over the boundary
proc ::Symbols::Glyphs::Bed { is_3d } {
    if {$is_3d} { return {{0 0} {2 2} {2 -2} {-2 -2} {-2 2}} }
    return {{-2 0} {0 0} {2 0}}
}

# Sense 1: against the boundary; -1: suction
proc ::Symbols::Glyphs::Pressure { sense is_3d } {
    variable colors
    set color $colors(pressure)
    foreach place [Bed $is_3d] {
        lassign $place y z
        GiD_OpenGL draw -pushmatrix -translate [list 0 $y $z]
        if {$sense < 0} { Arrow $color 0 3.6 0.12 } else { Arrow $color 3.6 0 0.12 }
        GiD_OpenGL draw -popmatrix
    }
    if {$is_3d} {
        Polyline $color 3 {{3.6 2 2} {3.6 2 -2} {3.6 -2 -2} {3.6 -2 2} {3.6 2 2}}
    } else {
        Polyline $color 3 {{3.6 -2 0} {3.6 2 0}}
    }
}

# Triangular law, larger at the bottom, with the water surface on top
proc ::Symbols::Glyphs::Hydrostatic { } {
    variable colors
    set color $colors(water)
    foreach {y size} {1.2 1.3 0 2.4 -1.2 3.5 -2.4 4.6} {
        GiD_OpenGL draw -pushmatrix -translate [list 0 $y 0]
        Arrow $color $size 0 0.1
        GiD_OpenGL draw -popmatrix
    }
    Polyline $color 3 {{0 2.5 0} {4.6 -2.4 0}}
    set wave [list ]
    for {set i 0} {$i <= 20} {incr i} {
        lappend wave [list [expr {0.23*$i}] [expr {2.5+0.2*sin($i*0.95)}] 0]
    }
    Polyline $color 3 $wave
}

# Parabolic profile that crosses the boundary. Sense 1: into the domain
proc ::Symbols::Glyphs::Inlet { sense } {
    variable colors
    set color $colors(velocity)
    set profile [list ]
    foreach {y size} {-2 0 -1.5 1.9 -0.75 3.6 0 4.2 0.75 3.6 1.5 1.9 2 0} {
        lappend profile [list [expr {-$sense*$size}] $y 0]
        if {$y in {-1.5 -0.75 0 0.75 1.5}} {
            GiD_OpenGL draw -pushmatrix -translate [list 0 $y 0]
            Arrow $color 0 [expr {-$sense*$size}] 0.09
            GiD_OpenGL draw -popmatrix
        }
    }
    Polyline $color 2 $profile
    Polyline $color 4 {{0 -2 0} {0 2 0}}
}

# The flow leaves through a dashed boundary
proc ::Symbols::Glyphs::Outlet { } {
    variable colors
    set color $colors(velocity)
    foreach y {-1.4 0 1.4} {
        GiD_OpenGL draw -pushmatrix -translate [list 0 $y 0]
        WavyArrow $color 0.3 4.6 0.2
        GiD_OpenGL draw -popmatrix
    }
    foreach {y0 y1} {-2.2 -1.4 -0.9 -0.35 0.35 0.9 1.4 2.2} {
        Polyline $color 4 [list [list 0 $y0 0] [list 0 $y1 0]]
    }
}

# Ground hatch of the blackboard
proc ::Symbols::Glyphs::Wall { } {
    variable colors
    Polyline $colors(wall) 4 {{0 -2.4 0} {0 2.4 0}}
    foreach y {-2.4 -1.6 -0.8 0 0.8 1.6} {
        Polyline $colors(wall) 2 [list [list 0 [expr {$y+0.8}] 0] [list 0.9 $y 0]]
    }
}

# The wall rolls: free tangential movement
proc ::Symbols::Glyphs::Slip { } {
    variable colors
    foreach y {-1.6 0 1.6} { Sphere $colors(velocity) [list 0.5 $y 0] 0.48 }
    Polyline $colors(wall) 4 {{1.1 -2.4 0} {1.1 2.4 0}}
}

# Wall with the logarithmic profile of the boundary layer inside the domain
proc ::Symbols::Glyphs::WallLaw { } {
    variable colors
    Wall
    set profile [list {0 0 0}]
    foreach depth {0.15 0.5 1.1 2.0 3.0} {
        set size [expr {1.1*log(1.0+8.0*$depth)}]
        lappend profile [list [expr {-$depth}] $size 0]
        if {$depth > 0.3} {
            Along [list [expr {-$depth}] 0 0] {0 1 0} { Arrow $colors(velocity) 0 $size 0.08 }
        }
    }
    Polyline $colors(velocity) 2 $profile
    Polyline $colors(velocity) 1 {{0 0 0} {-3.0 0 0}}
}

# Sense 1: heat into the domain
proc ::Symbols::Glyphs::HeatFlux { sense } {
    variable colors
    set color [expr {$sense < 0 ? $colors(cold) : $colors(hot)}]
    foreach y {-1.5 0 1.5} {
        GiD_OpenGL draw -pushmatrix -translate [list 0 $y 0]
        if {$sense < 0} { WavyArrow $color 0 4.5 } else { WavyArrow $color 4.5 0 }
        GiD_OpenGL draw -popmatrix
    }
}

# Exchange with the ambient: a sun (radiation), a breeze (convection), or an insulated wall (none)
proc ::Symbols::Glyphs::ThermalFace { radiation convection } {
    variable colors
    if {!$radiation && !$convection} {
        Wall
        return
    }
    if {$convection} {
        foreach x {0.6 1.4 2.2} {
            set wave [list ]
            for {set i 0} {$i <= 24} {incr i} {
                lappend wave [list [expr {$x+0.25*sin($i*0.55)}] [expr {-2.4+0.2*$i}] 0]
            }
            Polyline $colors(cold) 3 $wave
        }
    }
    if {$radiation} {
        Sphere $colors(warm) {4.6 0 0} 0.8
        for {set i 0} {$i < 8} {incr i} {
            set c [expr {cos($i*acos(-1.0)/4)}]; set s [expr {sin($i*acos(-1.0)/4)}]
            Polyline $colors(warm) 3 [list [list [expr {4.6+1.1*$c}] [expr {1.1*$s}] 0] [list [expr {4.6+1.7*$c}] [expr {1.7*$s}] 0]]
        }
    }
}

# Two domains that exchange data: arrows in both senses through the boundary
proc ::Symbols::Glyphs::Interface { color_name } {
    variable colors
    Polyline $colors($color_name) 4 {{0 -2.2 0} {0 2.2 0}}
    foreach {y x0 x1 color} [list 0.8 -2.2 2.2 $colors($color_name) -0.8 2.2 -2.2 $colors(metal)] {
        GiD_OpenGL draw -pushmatrix -translate [list 0 $y 0]
        Arrow $color $x0 $x1 0.12
        GiD_OpenGL draw -popmatrix
    }
}
