# Hydro-mechanical uplift coupling integration for DamApplication (DAM-002).
# Requires the Kratos PR on branch dam/fix-uplift-joint-state implementing the
# iterative uplift coupling and accepting hydro_mechanical_coupling in
# UpliftConditionsProcess; older Kratos builds reject that key.
# Supported: Mechanical/Thermo-Mechanical + Quasi-Static + Newton-Raphson.
# Automatic disables coupling with a warning for Dynamic, Arc-Length and UP;
# explicit Enabled is rejected for those analyses. Circular uplift is not
# coupled and receives no coupling block.
namespace eval ::Dam::write {
    namespace path ::Dam

    variable UpliftCouplingDefaults
    set UpliftCouplingDefaults [dict create \
        mode "Automatic" \
        max_iterations "50" \
        pressure_relative_tolerance "1e-8" \
        pressure_absolute_tolerance "1e-4" \
        joint_width_absolute_tolerance "1e-7" \
        front_relative_tolerance "1e-6" \
        relaxation_factor "1.0" \
        echo_level "0"]
}

# Returns the value of a new coupling node. Missing nodes (from projects saved
# before this interface version) fall back to the documented default; nodes
# that exist but are empty are kept empty so validation can report them.
proc ::Dam::write::GetUpliftCouplingRawSetting { uniqueName default } {
    set route ""
    catch {set route [spdAux::getRoute $uniqueName]}
    if {$route eq ""} {return $default}

    set node ""
    catch {
        set root [customlib::GetBaseRoot]
        set node [$root selectNodes $route]
    }
    if {$node eq ""} {return $default}

    set value ""
    catch {set value [write::getValueByNode $node]}
    return [string trim $value]
}

proc ::Dam::write::GetLegacyUpliftCouplingRelaxationMethod { } {
    set root ""
    catch {set root [customlib::GetBaseRoot]}
    if {$root eq ""} {return ""}
    set nodes [list]
    catch {set nodes [$root selectNodes "//value\[@un='DamUpliftCouplingRelaxationMethod'\]"]}
    if {[llength $nodes] == 0} {return ""}
    set node [lindex $nodes 0]
    set value ""
    catch {set value [string trim [write::getValueByNode $node]]}
    if {$value eq ""} {
        catch {set value [string trim [get_domnode_attribute $node v]]}
    }
    return $value
}

proc ::Dam::write::GetUpliftCouplingRawSettings { } {
    return [dict create \
        mode [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingMode" "Automatic"] \
        max_iterations [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingMaxIterations" "50"] \
        pressure_relative_tolerance [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingPressureRelTol" "1e-8"] \
        pressure_absolute_tolerance [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingPressureAbsTol" "1e-4"] \
        joint_width_absolute_tolerance [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingJointWidthAbsTol" "1e-7"] \
        front_relative_tolerance [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingFrontRelTol" "1e-6"] \
        legacy_relaxation_method [::Dam::write::GetLegacyUpliftCouplingRelaxationMethod] \
        relaxation_factor [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingRelaxationFactor" "1.0"] \
        echo_level [::Dam::write::GetUpliftCouplingRawSetting "DamUpliftCouplingEchoLevel" "0"]]
}

# Returns candidate Part groups assigned a compatible joint interface element.
# The returned dict maps canonical export suffix -> first original raw name,
# while collisions records canonical suffixes shared by multiple raw groups.
# Solid-element groups are excluded.
proc ::Dam::write::GetUpliftJointGroupInfo { } {
    set grouped [dict create]
    set partsRoute ""
    catch {set partsRoute [spdAux::getRoute [::Dam::write::GetAttribute parts_un]]}
    if {$partsRoute eq ""} {return [dict create candidates [dict create] collisions [dict create]]}

    set partsNode ""
    catch {set partsNode [[customlib::GetBaseRoot] selectNodes $partsRoute]}
    if {$partsNode eq ""} {return [dict create candidates [dict create] collisions [dict create]]}

    set jointElements [list SmallDisplacementInterfaceElement2D SmallDisplacementInterfaceElement3D]
    foreach group [$partsNode selectNodes "group"] {
        set rawName ""
        catch {set rawName [string trim [get_domnode_attribute $group n]]}
        if {$rawName eq ""} {continue}

        set elementNode ""
        catch {set elementNode [$group selectNodes "./value\[@n='Element'\]"]}
        if {$elementNode eq ""} {continue}
        catch {write::forceUpdateNode $elementNode}

        set elementName ""
        catch {set elementName [string trim [write::getValueByNode $elementNode]]}
        if {$elementName ni $jointElements} {continue}

        # Match the Part submodel-part export name (Parts_<transformed name>).
        set writeGroupName [write::GetWriteGroupName $rawName]
        set canonicalName [write::transformGroupName $writeGroupName]
        if {$canonicalName eq ""} {continue}
        dict lappend grouped $canonicalName $rawName
    }

    set candidates [dict create]
    set collisions [dict create]
    foreach canonicalName [lsort [dict keys $grouped]] {
        set rawNames [lsort -unique [dict get $grouped $canonicalName]]
        dict set candidates $canonicalName [lindex $rawNames 0]
        if {[llength $rawNames] > 1} {
            dict set collisions $canonicalName $rawNames
        }
    }
    return [dict create candidates $candidates collisions $collisions]
}

proc ::Dam::write::GetUpliftJointGroupCandidates { } {
    set info [::Dam::write::GetUpliftJointGroupInfo]
    return [dict get $info candidates]
}

proc ::Dam::write::GetUpliftJointGroupCollisions { } {
    set info [::Dam::write::GetUpliftJointGroupInfo]
    return [dict get $info collisions]
}

proc ::Dam::write::GetUpliftJointGroupValues { } {
    set info [::Dam::write::GetUpliftJointGroupInfo]
    return [join [lsort [dict keys [dict get $info candidates]]] ","]
}

proc ::Dam::write::GetUpliftJointGroupDict { } {
    set info [::Dam::write::GetUpliftJointGroupInfo]
    set candidates [dict get $info candidates]
    set collisions [dict get $info collisions]
    set pairs [list]
    foreach canonicalName [lsort [dict keys $candidates]] {
        set displayName [dict get $candidates $canonicalName]
        if {[dict exists $collisions $canonicalName]} {
            set displayName [join [dict get $collisions $canonicalName] " / "]
        }
        if {$displayName eq ""} {set displayName $canonicalName}
        lappend pairs $canonicalName [string map {, { }} $displayName]
    }
    return [join $pairs ","]
}

# Pure resolution helper: accepts the stored/selected value and the candidates
# dict. Maps a legacy raw name to its exported canonical suffix, but never
# chooses a different group when the stored value is missing or unrelated.
# Colliding raw names that normalize to the same exported Part name are
# rejected instead of silently selecting one of them.
proc ::Dam::write::ResolveUpliftJointGroupName { selected candidates {collisions {}} } {
    set selected [string trim $selected]
    set available [lsort [dict keys $candidates]]
    set valid 0
    set canonicalName ""
    set message ""

    if {[llength $available] == 0} {
        set message "no compatible Joint part groups are defined. Assign a Joint Element (SmallDisplacementInterfaceElement2D or SmallDisplacementInterfaceElement3D) to a Part group."
    } elseif {$selected eq "" || $selected eq "0"} {
        set message "no Joint part group is selected. Select one of: [join $available {, }]."
    } elseif {[dict exists $candidates $selected]} {
        set valid 1
        set canonicalName $selected
    } else {
        foreach candidate $available {
            if {[dict get $candidates $candidate] eq $selected} {
                set valid 1
                set canonicalName $candidate
                break
            }
        }
        if {!$valid} {
            set message "selected Joint group '$selected' does not resolve to a compatible Part joint group. Available groups: [join $available {, }]."
        }
    }

    if {$valid && [dict exists $collisions $canonicalName]} {
        set targetName "Parts_$canonicalName"
        set rawNames [join [dict get $collisions $canonicalName] {, }]
        set valid 0
        set message "multiple Part groups ($rawNames) normalize to the same exported sub-model-part '$targetName'. Rename the groups so their exported joint group names are unique."
        set canonicalName ""
    }

    set result [dict create valid $valid value $canonicalName message $message]
    if {$valid} {
        dict set result submodel_part_name "Parts_$canonicalName"
    }
    return $result
}

proc ::Dam::write::GetUpliftJointGroupExportName { groupName } {
    set groupName [string trim $groupName]
    if {$groupName eq ""} {return ""}
    set writeGroupName $groupName
    catch {set writeGroupName [write::GetWriteGroupName $groupName]}
    return [write::transformGroupName $writeGroupName]
}

proc ::Dam::write::RefreshUpliftJointGroupSelectors { } {
    set conditionsRoute ""
    catch {set conditionsRoute [spdAux::getRoute [::Dam::write::GetAttribute conditions_un]]}
    if {$conditionsRoute eq ""} {return}

    set loadsNode [list]
    catch {set loadsNode [[customlib::GetBaseRoot] selectNodes $conditionsRoute]}
    if {$loadsNode eq ""} {return}

    foreach conditionId [list "StraightUpliftLinePressure2D" "StraightUpliftSurfacePressure3D" "CircularUpliftSurfacePressure3D"] {
        set conditionNodes [list]
        catch {set conditionNodes [$loadsNode selectNodes "condition\[@n='$conditionId'\]"]}
        foreach conditionNode $conditionNodes {
            # Refresh both the condition template parameter and the parameter
            # of every condition group. Old projects may have lost these
            # dynamic attributes, while new groups inherit from the template.
            set candidates [list]
            catch {set candidates [$conditionNode selectNodes ".//value\[@n='joint_group_name'\]"]}
            set directNode ""
            catch {set directNode [$conditionNode find n joint_group_name]}
            if {$directNode ne ""} {lappend candidates $directNode}
            foreach group [$conditionNode selectNodes "group"] {
                set groupNode ""
                catch {set groupNode [$group find n joint_group_name]}
                if {$groupNode ne ""} {lappend candidates $groupNode}
            }
            foreach node $candidates {
                # Restore the dynamic selector on projects saved before these
                # attributes existed, preserving the stored selected value.
                catch {$node setAttribute values {[GetJointPartGroups]}}
                catch {$node setAttribute dict {[GetJointPartGroupsDict]}}
            }
        }
    }
}

# Keeps valid joint-group selections pointing to the renamed Part group.
# GiD renames interval child groups and their condition tree paths, but the
# stored joint_group_name is a plain parameter value and must follow the
# group explicitly. Only a group that is still a compatible joint Part group
# is followed; renaming or deleting an unrelated/incompatible group leaves
# the selection untouched so validation can reject it instead of guessing.
proc ::Dam::write::HandleUpliftJointGroupRename { oldName newName } {
    set oldName [string trim $oldName]
    set newName [string trim $newName]
    if {$oldName eq "" || $newName eq ""} {return}
    if {[string first "//" $oldName] >= 0 || [string first "//" $newName] >= 0} {return}

    set oldCanonical [::Dam::write::GetUpliftJointGroupExportName $oldName]
    set newCanonical [::Dam::write::GetUpliftJointGroupExportName $newName]
    if {$oldCanonical eq "" || $newCanonical eq ""} {return}

    set info [::Dam::write::GetUpliftJointGroupInfo]
    set candidates [dict get $info candidates]
    set collisions [dict get $info collisions]

    # GiD fires the event while its in-memory group tree may still expose the
    # old name (it is updated right after the callback). Accept the renamed
    # group as compatible if either the old or the new name is currently listed.
    set renamedIsCandidate 0
    foreach {name canonical} [list $oldName $oldCanonical $newName $newCanonical] {
        if {![dict exists $candidates $canonical]} {continue}
        if {[dict get $candidates $canonical] eq $name} {
            set renamedIsCandidate 1
            break
        }
        if {[dict exists $collisions $canonical] &&
                $name in [dict get $collisions $canonical]} {
            set renamedIsCandidate 1
            break
        }
    }
    if {!$renamedIsCandidate} {return}
    set conditionsRoute ""
    catch {set conditionsRoute [spdAux::getRoute [::Dam::write::GetAttribute conditions_un]]}
    if {$conditionsRoute eq ""} {return}
    set loadsNode [list]
    catch {set loadsNode [[customlib::GetBaseRoot] selectNodes $conditionsRoute]}
    if {$loadsNode eq ""} {return}

    foreach conditionId [list "StraightUpliftLinePressure2D" "StraightUpliftSurfacePressure3D" "CircularUpliftSurfacePressure3D"] {
        set conditionNodes [list]
        catch {set conditionNodes [$loadsNode selectNodes "condition\[@n='$conditionId'\]"]}
        foreach conditionNode $conditionNodes {
            set valueNodes [list]
            catch {set valueNodes [$conditionNode selectNodes "group/value\[@n='joint_group_name'\]"]}
            set directNode ""
            catch {set directNode [$conditionNode find n joint_group_name]}
            if {$directNode ne ""} {lappend valueNodes $directNode}
            foreach group [$conditionNode selectNodes "group"] {
                set groupNode ""
                catch {set groupNode [$group find n joint_group_name]}
                if {$groupNode ne ""} {lappend valueNodes $groupNode}
            }
            foreach valueNode $valueNodes {
                set current ""
                catch {set current [string trim [write::getValueByNode $valueNode]]}
                if {$current eq $oldCanonical || $current eq $oldName} {
                    catch {gid_groups_conds::modify_value_node $valueNode $newCanonical}
                    catch {$valueNode setAttribute v $newCanonical}
                }
            }
        }
    }

    ::Dam::write::RefreshUpliftJointGroupSelectors
    catch {spdAux::RequestRefresh}
}

proc ::Dam::write::GetUpliftConditionRecords { } {
    set records [list]
    set conditionsRoute ""
    catch {set conditionsRoute [spdAux::getRoute [::Dam::write::GetAttribute conditions_un]]}
    if {$conditionsRoute eq ""} {return $records}

    set root [customlib::GetBaseRoot]
    set loadsNode [list]
    catch {set loadsNode [$root selectNodes $conditionsRoute]}
    if {$loadsNode eq ""} {return $records}

    set specs [list \
        [list "StraightUpliftLinePressure2D" "UpliftConditionsProcess"] \
        [list "StraightUpliftSurfacePressure3D" "UpliftConditionsProcess"] \
        [list "CircularUpliftSurfacePressure3D" "CircularUpliftConditionsProcess"]]

    foreach spec $specs {
        lassign $spec conditionId processName
        set conditionNodes [list]
        catch {set conditionNodes [$loadsNode selectNodes "condition\[@n='$conditionId'\]"]}
        foreach conditionNode $conditionNodes {
            foreach group [$conditionNode selectNodes "group"] {
                set groupId ""
                catch {set groupId [get_domnode_attribute $group n]}
                set selected ""
                set valueNode ""
                catch {set valueNode [$group find n joint_group_name]}
                if {$valueNode ne ""} {
                    catch {set selected [write::getValueByNode $valueNode]}
                }
                lappend records [dict create \
                    condition_id $conditionId \
                    process_name $processName \
                    group_id $groupId \
                    selected [string trim $selected]]
            }
        }
    }
    return $records
}

# Effective mechanical solution_type written to ProjectParameters.json. Keeping
# this in one helper avoids reading DamMechaSoluType for Thermo-Mechanical and
# UP_Thermo-Mechanical, whose dedicated (read-only) fields own the value.
proc ::Dam::write::GetMechanicalSolutionType { } {
    set problemType [write::getValue DamTypeofProblem]
    switch -- $problemType {
        "Thermo-Mechanical" {
            return [write::getValue DamThermoMechaSoluType]
        }
        "UP_Mechanical" {
            return [write::getValue DamUPMechaSoluType]
        }
        "UP_Thermo-Mechanical" {
            return [write::getValue DamUPThermoMechaSoluType]
        }
        default {
            return [write::getValue DamMechaSoluType]
        }
    }
}

proc ::Dam::write::GetUpliftCouplingCompatibility { } {
    set problemType [write::getValue DamTypeofProblem]
    set solutionType [::Dam::write::GetMechanicalSolutionType]
    set strategyType [write::getValue DamSolStrat]

    set supported 0
    set reason "problem type '$problemType', solution_type '$solutionType' and strategy_type '$strategyType'"
    if {$problemType in [list "Mechanical" "Thermo-Mechanical"] &&
            $solutionType eq "Quasi-Static" &&
            $strategyType eq "Newton-Raphson"} {
        set supported 1
        set reason "problem type '$problemType' with Quasi-Static Newton-Raphson"
    } elseif {$problemType ni [list "Mechanical" "Thermo-Mechanical"]} {
        set reason "problem type '$problemType' (supported: Mechanical or Thermo-Mechanical)"
    } elseif {$solutionType ne "Quasi-Static"} {
        set reason "solution_type '$solutionType' (supported: Quasi-Static)"
    } elseif {$strategyType ne "Newton-Raphson"} {
        set reason "strategy_type '$strategyType' (supported: Newton-Raphson)"
    }
    return [dict create \
        problem_type $problemType \
        solution_type $solutionType \
        strategy_type $strategyType \
        supported $supported \
        reason $reason]
}

proc ::Dam::write::_ParseUpliftCouplingNonNegativeDouble { raw label messagesVar } {
    upvar 1 $messagesVar messages
    set value [string trim $raw]
    if {$value eq "" || ![string is double -strict $value] || [regexp -nocase {nan|inf} $value]} {
        lappend messages "Uplift coupling: $label must be a finite number >= 0 (got '$value')."
        return 0.0
    }
    set number 0.0
    if {[catch {set number [expr {double($value)}]}] || $number > 1.7976931348623157e308} {
        lappend messages "Uplift coupling: $label must be a finite number >= 0 (got '$value')."
        return 0.0
    }
    if {$number < 0.0} {
        lappend messages "Uplift coupling: $label must be >= 0 (got '$value')."
        return 0.0
    }
    return $number
}

# Validates and converts the global coupling configuration. Returns a dict with
# valid, messages and typed settings suitable for JSON serialization.
proc ::Dam::write::ParseUpliftCouplingSettings { raw } {
    variable UpliftCouplingDefaults
    set raw [dict merge $UpliftCouplingDefaults $raw]
    set messages [list]

    set mode [string trim [dict get $raw mode]]
    if {$mode ni [list "Automatic" "Enabled" "Disabled"]} {
        lappend messages "Uplift coupling: invalid Mode '$mode'. Select Automatic, Enabled or Disabled."
    }

    set maxIterationsRaw [string trim [dict get $raw max_iterations]]
    set maxIterations 50
    if {![string is integer -strict $maxIterationsRaw] || $maxIterationsRaw < 1} {
        lappend messages "Uplift coupling: max_iterations must be an integer >= 1 (got '$maxIterationsRaw')."
    } elseif {$maxIterationsRaw > 2147483647} {
        lappend messages "Uplift coupling: max_iterations must be an integer <= 2147483647 (got '$maxIterationsRaw')."
    } else {
        set maxIterations [expr {int($maxIterationsRaw)}]
    }

    set echoLevelRaw [string trim [dict get $raw echo_level]]
    set echoLevel 0
    if {![string is integer -strict $echoLevelRaw] || $echoLevelRaw < 0 || $echoLevelRaw > 3} {
        lappend messages "Uplift coupling: echo_level must be an integer between 0 and 3 (got '$echoLevelRaw')."
    } else {
        set echoLevel [expr {int($echoLevelRaw)}]
    }

    set pressureRelTol [::Dam::write::_ParseUpliftCouplingNonNegativeDouble \
        [dict get $raw pressure_relative_tolerance] "pressure_relative_tolerance" messages]
    set pressureAbsTol [::Dam::write::_ParseUpliftCouplingNonNegativeDouble \
        [dict get $raw pressure_absolute_tolerance] "pressure_absolute_tolerance (Pa)" messages]
    set jointWidthAbsTol [::Dam::write::_ParseUpliftCouplingNonNegativeDouble \
        [dict get $raw joint_width_absolute_tolerance] "joint_width_absolute_tolerance (m)" messages]
    set frontRelTol [::Dam::write::_ParseUpliftCouplingNonNegativeDouble \
        [dict get $raw front_relative_tolerance] "front_relative_tolerance" messages]

    set legacyRelaxationMethod ""
    if {[dict exists $raw legacy_relaxation_method]} {
        set legacyRelaxationMethod [string trim [dict get $raw legacy_relaxation_method]]
    }
    if {$legacyRelaxationMethod ne "" && $legacyRelaxationMethod ne "Constant"} {
        lappend messages "Uplift coupling: saved Relaxation method '$legacyRelaxationMethod' is not supported. Use constant relaxation with relaxation_factor."
    }

    set relaxationRaw [string trim [dict get $raw relaxation_factor]]
    set relaxationFactor 1.0
    if {$relaxationRaw eq "" || ![string is double -strict $relaxationRaw] || [regexp -nocase {nan|inf} $relaxationRaw]} {
        lappend messages "Uplift coupling: relaxation_factor must be a finite number in (0, 1] (got '$relaxationRaw')."
    } else {
        set relaxationFactor [expr {double($relaxationRaw)}]
        if {$relaxationFactor <= 0.0 || $relaxationFactor > 1.0} {
            lappend messages "Uplift coupling: relaxation_factor must be in (0, 1] (got '$relaxationRaw')."
        }
    }

    set settings [dict create \
        max_iterations $maxIterations \
        pressure_relative_tolerance $pressureRelTol \
        pressure_absolute_tolerance $pressureAbsTol \
        joint_width_absolute_tolerance $jointWidthAbsTol \
        front_relative_tolerance $frontRelTol \
        relaxation_factor $relaxationFactor \
        echo_level $echoLevel]

    return [dict create \
        valid [expr {[llength $messages] == 0}] \
        mode $mode \
        messages $messages \
        settings $settings]
}

# Pure decision helper for the tri-state Mode. Automatic disables unsupported
# analyses (with a warning) while an explicit Enabled selection is never
# silently overridden: it produces an error instead.
proc ::Dam::write::ResolveUpliftCouplingDecision { mode supported reason } {
    switch -- $mode {
        "Automatic" {
            if {$supported} {
                return [dict create valid 1 enabled 1 messages [list]]
            }
            set message "Dam uplift coupling: iterative coupling is not supported for $reason. Straight-uplift processes will be generated with enabled=false (one-way coupling)."
            return [dict create valid 1 enabled 0 messages [list $message]]
        }
        "Enabled" {
            if {$supported} {
                return [dict create valid 1 enabled 1 messages [list]]
            }
            set message "Dam uplift coupling: Mode is explicitly Enabled, but iterative coupling is not supported for $reason. Select Disabled or Automatic, or use Quasi-Static + Newton-Raphson with a Mechanical or Thermo-Mechanical analysis."
            return [dict create valid 0 enabled 0 messages [list $message]]
        }
        "Disabled" {
            return [dict create valid 1 enabled 0 messages [list]]
        }
        default {
            return [dict create valid 0 enabled 0 messages [list "Uplift coupling: invalid Mode '$mode'. Select Automatic, Enabled or Disabled."]]
        }
    }
}

proc ::Dam::write::GetUpliftCouplingJsonDict { } {
    set parsed [::Dam::write::ParseUpliftCouplingSettings [::Dam::write::GetUpliftCouplingRawSettings]]
    if {![dict get $parsed valid]} {
        error "Dam uplift coupling: [join [dict get $parsed messages] {; }]"
    }

    set compatibility [::Dam::write::GetUpliftCouplingCompatibility]
    set decision [::Dam::write::ResolveUpliftCouplingDecision \
        [dict get $parsed mode] \
        [dict get $compatibility supported] \
        [dict get $compatibility reason]]
    if {![dict get $decision valid]} {
        error [join [dict get $decision messages] {; }]
    }

    set settings [dict get $parsed settings]
    set result [dict create enabled [expr {[dict get $decision enabled] ? "true" : "false"}]]
    foreach key [list max_iterations pressure_relative_tolerance pressure_absolute_tolerance \
            joint_width_absolute_tolerance front_relative_tolerance \
            relaxation_factor echo_level] {
        dict set result $key [dict get $settings $key]
    }
    return $result
}

# Normalizes the joint_group_name of every uplift process and adds the global
# hydro_mechanical_coupling block only to straight-uplift processes. Circular
# uplift is left without coupling parameters because its Kratos process rejects
# unknown keys and remains one-way.
proc ::Dam::write::ApplyUpliftCouplingToLoadProcessList { processList } {
    set upliftProcessNames [list "UpliftConditionsProcess" "CircularUpliftConditionsProcess"]
    set hasStraightUplift 0
    foreach processDict $processList {
        if {[dict get $processDict process_name] eq "UpliftConditionsProcess"} {
            set hasStraightUplift 1
            break
        }
    }

    set couplingDict [dict create]
    if {$hasStraightUplift} {
        set couplingDict [::Dam::write::GetUpliftCouplingJsonDict]
    }
    set jointGroupInfo [::Dam::write::GetUpliftJointGroupInfo]
    set candidates [dict get $jointGroupInfo candidates]
    set collisions [dict get $jointGroupInfo collisions]

    set result [list]
    foreach processDict $processList {
        set processName [dict get $processDict process_name]
        if {$processName ni $upliftProcessNames} {
            lappend result $processDict
            continue
        }

        set parameters [dict get $processDict Parameters]
        set selected ""
        if {[dict exists $parameters joint_group_name]} {
            set selected [dict get $parameters joint_group_name]
        }
        set resolution [::Dam::write::ResolveUpliftJointGroupName $selected $candidates $collisions]
        if {![dict get $resolution valid]} {
            error "Dam uplift coupling: [dict get $resolution message]"
        }
        dict set parameters joint_group_name [dict get $resolution value]
        if {$processName eq "UpliftConditionsProcess"} {
            dict set parameters hydro_mechanical_coupling $couplingDict
        }
        dict set processDict Parameters $parameters
        lappend result $processDict
    }
    return $result
}

proc ::Dam::write::ValidateUpliftCouplingSetup { } {
    set problems 0
    set errors [list]
    set warnings [list]

    set parsed [::Dam::write::ParseUpliftCouplingSettings [::Dam::write::GetUpliftCouplingRawSettings]]
    if {![dict get $parsed valid]} {
        incr problems [llength [dict get $parsed messages]]
        lappend errors {*}[dict get $parsed messages]
    }

    set jointGroupInfo [::Dam::write::GetUpliftJointGroupInfo]
    set candidates [dict get $jointGroupInfo candidates]
    set collisions [dict get $jointGroupInfo collisions]
    set straightUpliftCount 0
    foreach record [::Dam::write::GetUpliftConditionRecords] {
        set conditionId [dict get $record condition_id]
        set processName [dict get $record process_name]
        if {$processName eq "UpliftConditionsProcess"} {
            incr straightUpliftCount
        }
        set resolution [::Dam::write::ResolveUpliftJointGroupName \
            [dict get $record selected] $candidates $collisions]
        if {![dict get $resolution valid]} {
            incr problems
            lappend errors "Uplift condition '$conditionId' (group '[dict get $record group_id]'): [dict get $resolution message]"
        }
    }

    if {$straightUpliftCount > 0 && [dict get $parsed valid]} {
        set compatibility [::Dam::write::GetUpliftCouplingCompatibility]
        set decision [::Dam::write::ResolveUpliftCouplingDecision \
            [dict get $parsed mode] \
            [dict get $compatibility supported] \
            [dict get $compatibility reason]]
        if {![dict get $decision valid]} {
            incr problems
            lappend errors {*}[dict get $decision messages]
        } elseif {![dict get $compatibility supported] && [dict get $parsed mode] eq "Automatic"} {
            lappend warnings {*}[dict get $decision messages]
        }
    }

    return [dict create problems $problems errors $errors warnings $warnings parsed $parsed]
}
