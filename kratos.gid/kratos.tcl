##################################################################################
#   This file is common for all Kratos Applications.
#   Do not change anything here unless it's strictly necessary.
##################################################################################

namespace eval ::Kratos {
    variable kratos_private

    variable must_write_calc_data
    variable must_exist_calc_data

    variable namespaces

    variable mesh_criteria_forced

    variable pending_postprocess_simulation
}

proc GiD_Event_InitProblemtype { dir } {
    Kratos::Event_InitProblemtype $dir
}

proc Kratos::Events { } {
    variable kratos_private

    # Recommended GiD Version is the latest developer always
    if {[GidUtils::VersionCmp "15.0.0"] <0 } {
        set dir [file dirname [info script]]
        uplevel #0 [list source [file join $kratos_private(Path) scripts DeprecatedEvents.tcl]]
        Kratos::ModifyPreferencesWindowOld
    } {
        Kratos::RegisterGiDEvents
    }
}

proc Kratos::RegisterGiDEvents { } {
    # Unregister previous events
    GiD_UnRegisterEvents PROBLEMTYPE Kratos

    # Init / Load
    # After new gid project
    #GiD_RegisterEvent GiD_Event_InitProblemtype Kratos::Event_InitProblemtype PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_LoadModelSPD Kratos::Event_LoadModelSPD PROBLEMTYPE Kratos

    # Groups / Layers
    GiD_RegisterEvent GiD_Event_AfterRenameGroup Kratos::Event_AfterRenameGroup PROBLEMTYPE Kratos

    # Mesh
    GiD_RegisterEvent GiD_Event_BeforeMeshGeneration Kratos::Event_BeforeMeshGeneration PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_MeshProgress Kratos::Event_MeshProgress PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_AfterMeshGeneration Kratos::Event_AfterMeshGeneration PROBLEMTYPE Kratos

    # Write - Calculation
    GiD_RegisterEvent GiD_Event_AfterWriteCalculationFile Kratos::Event_AfterWriteCalculationFile PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_BeforeRunCalculation Kratos::Event_BeforeRunCalculation PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_SelectGIDBatFile Kratos::Event_SelectGIDBatFile PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_AfterRunCalculation Kratos::Event_AfterRunCalculation PROBLEMTYPE Kratos

    # Postprocess
    GiD_RegisterEvent GiD_Event_BeforeInitGIDPostProcess Kratos::BeforeInitGIDPostProcess PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_InitGIDPostProcess Kratos::Event_InitGIDPostProcess PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_EndGIDPostProcess Kratos::Event_EndGIDPostProcess PROBLEMTYPE Kratos

    # Save
    GiD_RegisterEvent GiD_Event_BeforeSaveGIDProject Kratos::Event_BeforeSaveGIDProject PROBLEMTYPE Kratos
    GiD_RegisterEvent GiD_Event_SaveModelSPD Kratos::Event_SaveModelSPD PROBLEMTYPE Kratos

    # Extra
    #GiD_RegisterEvent GiD_Event_ChangedLanguage Kratos::Event_ChangedLanguage PROBLEMTYPE Kratos

    # End
    GiD_RegisterEvent GiD_Event_EndProblemtype Kratos::Event_EndProblemtype PROBLEMTYPE Kratos

    # Preferences window
    GiD_RegisterPluginPreferencesProc Kratos::Event_ModifyPreferencesWindow
    CreateWidgetsFromXml::ClearCachePreferences

    # Register the menu proc
    GiD_RegisterPluginAddedMenuProc Kratos::UpdateMenus
}

proc Kratos::Event_InitProblemtype { dir } {
    variable kratos_private

    # Init Kratos problemtype global vars with default values
    Kratos::InitGlobalVariables $dir

    # Load all common tcl files (not the app ones)
    Kratos::LoadCommonScripts

    # GiD Versions earlier than recommended get a message
    Kratos::WarnAboutMinimumRecommendedGiDVersion

    # Register the rest of events
    Kratos::Events

    # Start the log and register the initial information
    Kratos::LogInitialData

    # Problemtype libraries as CustomLib
    Kratos::LoadProblemtypeLibraries

    # Load launch modes
    Kratos::LoadLaunchModes 1

    # Load the Kratos problemtype global and user environment (stored preferences)
    Kratos::LoadEnvironment

    Kratos::SetDefaultLaunchMode

    # Customize GiD menus to add the Kratos entry
    Kratos::UpdateMenus

    # Start the spd as new project. Mandatory even if we are opening an old case, because this loads the default spd for the future transform
    spdAux::StartAsNewProject

    # Actions for automation clients (choose the application and the dimension), after the
    # applications are read by StartAsNewProject
    Kratos::RegisterProblemtypeActions

    # Open the App selection window. It's delayed to wait if GiD calls the Event_LoadModelSPD (open a case instead of new)
    set activeapp_dom [spdAux::SetActiveAppFromDOM]
    if { $activeapp_dom == "" } {
        #open a window to allow the user select the app
        #(cancelled by Kratos::CancelInitialApplicationsWindow if the problemtype is unloaded or the app is chosen before)
        set kratos_private(InitialApplicationsWindowAfter) [after 500 [list spdAux::CreateInitialApplicationsWindow]]
    }

}

# Actions for automation clients (e.g. gid-mcp): the choice of the application and of the
# dimension, as the Application market and the dimension windows do, builds the data tree.
proc Kratos::RegisterProblemtypeActions { } {
    # GiD versions without the registry of problemtype actions
    if { [info procs ::GiD_RegisterProblemtypeAction] eq "" } {
        return
    }
    # the applications, not the launchers (they open a window to choose among their display_apps)
    set apps [list]
    foreach app [apps::getAppsList 0] {
        set appid [$app getName]
        if { [dict exists [$app getProperty requirements] display_apps] || ![apps::isProductionAvailable $appid] } {
            continue
        }
        lappend apps $appid
    }
    GiD_RegisterProblemtypeAction SelectApplication Kratos::SelectApplication \
        "Choose the Kratos application and the dimension of the model, as the Application market window does; it builds the data tree of the application. Only for a model without application (a new one)." \
        [list [dict create name application description "the application" values $apps] \
              [dict create name dimension description "the dimension of the model (the application may allow only some of them)" values {2D 2Da 3D}]]
}

proc Kratos::SelectApplication { application dimension } {
    if { [apps::getActiveApp] ne "" } {
        error "the model already has the application [apps::getActiveAppId], it can not be changed"
    }
    set app [apps::getAppById $application]
    if { $app eq "" } {
        error "unknown application '$application'"
    }
    set dimensions [$app getProperty dimensions]
    if { $dimensions eq "" } {
        set dimensions [list 2D 3D]
    }
    if { $dimension ni $dimensions } {
        error "the application $application allows the dimensions: [join $dimensions {, }]"
    }
    Kratos::CancelInitialApplicationsWindow
    catch { spdAux::DestroyInitWindow }
    spdAux::SetSpatialDimmension $dimension
    apps::setActiveApp $application
    return [apps::getActiveAppId]
}

# Cancel the delayed opening of the App selection window, if it is still pending: when the
# problemtype is unloaded before it fires its procs no longer exist ("invalid command name
# spdAux::CreateInitialApplicationsWindow"), and an automation client that chooses the app
# with the SelectApplication action does not need the window.
proc Kratos::CancelInitialApplicationsWindow { } {
    variable kratos_private
    if { [info exists kratos_private(InitialApplicationsWindowAfter)] } {
        after cancel $kratos_private(InitialApplicationsWindowAfter)
        unset kratos_private(InitialApplicationsWindowAfter)
    }
}

proc Kratos::InitGlobalVariables {dir} {
    variable kratos_private

    # clean and start private variables array
    unset -nocomplain kratos_private
    set kratos_private(Path) $dir

    # This variables allows us to Write only and to run only
    variable must_write_calc_data
    set must_write_calc_data 1
    variable must_exist_calc_data
    set must_exist_calc_data 1

    # User environment (stored for future sessions)
    # DevMode in preferences window
    set kratos_private(DevMode) "release" ; #can be dev or release
    # Echo level for messaging
    set kratos_private(echo_level) 0
    # indent in mdpa files  | 0 ASCII unindented | 1 ASCII indented pretty
    set kratos_private(mdpa_format) 1
    # kratos debug env for VSCode debug
    set kratos_private(debug_folder) ""
    # Version of the kratos executable
    set kratos_private(exec_version) "dev"
    # Allow logs -> 0 No | 1 Only local | 2 Share with dev team
    set ::Kratos::kratos_private(allow_logs) 1
    # git hash of the problemtype
    set ::Kratos::kratos_private(problemtype_git_hash) 0
    # Place were the logs will be placed
    set ::Kratos::kratos_private(model_log_folder) ""
    # Check exec/launch.json
    set ::Kratos::kratos_private(configurations) [list ]
    set ::Kratos::kratos_private(launch_configuration) ""

    # Variable to store the Kratos menu items
    set kratos_private(MenuItems) [dict create]
    # List of variables to store/load in user preferences
    set kratos_private(RestoreVars) [list ]
    # Filepath of the log
    set kratos_private(LogFilename) ""
    # Log message list itself
    set kratos_private(Log) [list ]
    # Are we using wizard
    set kratos_private(UseWizard) 0
    # Project New 1/0
    set kratos_private(ProjectIsNew) 1
    # Is using files modules
    set kratos_private(UseFiles) 0
    # Variables from the problemtype definition (kratos.xml)
    array set kratos_private [ReadProblemtypeXml [file join $kratos_private(Path) kratos.xml] Infoproblemtype {Name Version MinimumGiDVersion MaximumGiDVersion Production}]

    variable namespaces
    set namespaces [list ]

    variable pip_packages_required
    set pip_packages_required {KratosMultiphysics[all]==10.4.3}

    variable mesh_criteria_forced
    set mesh_criteria_forced [dict create]

    variable pending_postprocess_simulation
    set pending_postprocess_simulation ""
    GiD_Set AvoidElementsInBoundary 1
}

proc Kratos::LoadCommonScripts { } {
    variable kratos_private

    # append to auto_path only folders that must include tcl packages (loaded on demand with package require mechanism)
    if { [lsearch -exact $::auto_path [file join $kratos_private(Path) scripts]] == -1 } {
        lappend ::auto_path [file join $kratos_private(Path) scripts]
    }
    if { [lsearch -exact $::auto_path [file join $kratos_private(Path) libs]] == -1 } {
        lappend ::auto_path [file join $kratos_private(Path) libs]
    }

    # Writing common scripts
    foreach filename {Writing WriteHeadings WriteMaterials WriteNodes
        WriteElements WriteConditions WriteGeometries WriteConditionsByGiDId WriteConditionsByUniqueId
        WriteProjectParameters WriteSubModelPart WriteProcess WriteStages} {
        uplevel #0 [list source [file join $kratos_private(Path) scripts Writing $filename.tcl]]
    }
    # Common scripts
    foreach filename {Utils Launch Applications spdAuxiliar Mesh Menus Deprecated Logs} {
        uplevel #0 [list source [file join $kratos_private(Path) scripts $filename.tcl]]
    }
    # Common controllers
    foreach filename {ApplicationMarketWindow ExamplesWindow CommonProcs PreferencesWindow TreeInjections MdpaImportMesh Drawer ImportFiles RunSimulations RunWindow} {
        uplevel #0 [list source [file join $kratos_private(Path) scripts Controllers $filename.tcl]]
    }
    # Model class
    foreach filename {Model Entity Parameter Topology Solver ConstitutiveLaw Condition Element Material SolutionStrategy Process} {
        uplevel #0 [list source [file join $kratos_private(Path) scripts Model $filename.tcl]]
    }
    # Libs
    foreach filename {SimpleXMLViewer} {
        uplevel #0 [list source [file join $kratos_private(Path) libs $filename.tcl]]
    }
}

proc Kratos::Event_LoadModelSPD { filespd } {
    after 1 [list Kratos::LoadModelSPD $filespd]
}

proc Kratos::LoadModelSPD { filespd } {
    variable kratos_private

    # Event called if a model exists, so close all the windows while tree isn't loaded
    gid_groups_conds::close_all_windows
    update

    # Dont open the init window. Saved models have already app and dimension
    set ::spdAux::must_open_init_window 0

    # Need this check for old gid compatibility. Sometimes this event was called by mistake.
    Kratos::CheckProjectIsNew $filespd

    # If the spd file does not exist, sorry
    if { ![file exists $filespd] } { WarnWin "Could not find the spd file\n$filespd" ;return }

    #### TRANSFORM SECTION ####
    # Need transform? Define concepts: Model spd = old version || Problemtype spd = new version || Result of transform == Valid spd
    # Get PT version
    set versionPT [gid_groups_conds::give_data_version]
    set kratos_private(problemtype_version) $versionPT
    # Open manually the spd file to get the version and the basic information
    set old_doc [gid_groups_conds::open_XML_file_gzip $filespd]
    set old_root [$old_doc documentElement]
    set old_versionData [$old_root @version]
    set version_data [dict create model_version $old_versionData ]
    Kratos::Log "Load model -> [write::tcl2json $version_data]"

    # Compare the version number
    if { [package vcompare $versionPT $old_versionData] != 0 } {
        # If the spd versions are different, transform (no matter which is greater)

        # Do the transform
        after idle [list Kratos::TransformProblemtype $old_root ${filespd}]

    } else {
        # If the spd versions are equal, partyhard
        Kratos::_LoadGo $filespd

    }

}

proc Kratos::_LoadGo {filespd} {
    # If the spd versions are equal, partyhard

    # Load the old spd
    gid_groups_conds::open_spd_file $filespd

    # Refresh the cache
    customlib::UpdateDocument

    # Load default intervals (if any)
    spdAux::LoadIntervalGroups

    # Reactive the previous app
    spdAux::reactiveApp

    apps::ExecuteOnCurrentApp LoadModelEvent $filespd

    # Load default files (if any) (file selection values store the filepaths in the spd)
    spdAux::LoadModelFiles

    # Open the tree
    spdAux::OpenTree

    after 500 Kratos::SetModelLogFolder
}

proc Kratos::SetModelLogFolder { } {
    set ::Kratos::kratos_private(model_log_folder) [file join [GiD_Info Project ModelName].gid Logs]
}

proc Kratos::Event_EndProblemtype { } {
    Kratos::CancelInitialApplicationsWindow
    # The pending timers: their procs do not exist after unloading the problemtype
    after cancel Kratos::AutoFlush
    after cancel Kratos::SetModelLogFolder
    Kratos::Log "End session"
    # New event system need an unregister
    if {[GidUtils::VersionCmp "14.1.4d"] >= 0 } {
        GiD_UnRegisterEvents PROBLEMTYPE Kratos
        GiD_UnRegisterPluginPreferencesProc Kratos::Event_ModifyPreferencesWindow
    }
    if {[array exists ::Kratos::kratos_private]} {
        # Close the log and moves them to the folder
        Kratos::FlushLog

        # Restore GiD variables that were modified by kratos and must be restored (maybe mesher)
        Kratos::RestoreVariables

        # Close all kratos windows
        Kratos::DestroyWindows

        # Stop the tree refresh loop
        spdAux::EndRefreshTree

        # Save user preferences
        Kratos::RegisterEnvironment

        # Delete all instances of model objects
        Model::DestroyEverything

        # Close customlib things
        gid_groups_conds::end_problemtype [Kratos::GiveKratosDefaultsFile]

        # Clear private global variable
        unset -nocomplain ::Kratos::kratos_private

    }
    Drawer::UnregisterAll

    # Clear namespaces
    Kratos::DestroyNamespaces
}


proc Kratos::RestoreVariables { } {
    variable kratos_private

    # Restore GiD variables that kratos modified (maybe the mesher...)
    if {[info exists kratos_private(RestoreVars)]} {
        foreach {k v} $kratos_private(RestoreVars) {
            # W "$k $v"
            set $k $v
        }
    }
    set kratos_private(RestoreVars) [list ]
}

proc Kratos::AddRestoreVar {varName} {
    variable kratos_private

    # Add a variable (and value) to the list of variables that will be restored before exiting
    if {[info exists $varName]} {
        set val [set $varName]
        lappend kratos_private(RestoreVars) $varName $val
    }
}

proc Kratos::LoadWizardFiles { } {
    variable kratos_private
    # Load the wizard package
    set kratos_private(UseWizard) 1
    package require gid_smart_wizard
    Kratos::UpdateMenus
}
proc Kratos::LoadImportFiles { } {
    variable kratos_private
    # Load the wizard package
    set kratos_private(UseFiles) 1
    package require gid_pt_file_manager
    Kratos::UpdateMenus
}

proc Kratos::TransformProblemtype {old_dom old_filespd} {
    # Check if current problemtype allows transforms
    if {[GiDVersionCmp 14.1.1d] < 0} { W "The minimum GiD version for a transform is '14.1.1d'\n Click Ok to try it anyway (You may lose data)" }

    set ask_to_tranform 1
    if { [GiD_Set AutomaticAnswers] && ([llength [info commands ::GiD_Question]] || [auto_load GiD_Question]) } {
        # GiD driven by a program (e.g. an AI through gid-mcp): the question waits for its answer without stopping
        # GiD (GiD_Question, GiD 18.3); without anybody to answer (batch mode) it takes the default, transform
        GiD_Question ask -title [_ "Transform"] \
            -text [_ "The model needs to be upgraded. Do you want to upgrade to new version? You can lose data"] \
            -details [_ "The model was saved with the version %s of the Kratos data, and this Kratos has the version %s." \
                [$old_dom @version ""] [gid_groups_conds::give_data_version]] \
            -options {transform keep} -labels [list [_ "Upgrade"] [_ "Load without upgrading"]] -default transform \
            -callback [list Kratos::TransformProblemtypeAnswer $old_dom $old_filespd]
        return
    } elseif { [GiD_Set AutomaticAnswers] } {
        set ask_to_tranform 0
    } elseif { [info exists ::Kratos_AskToTransform] && !$::Kratos_AskToTransform } {
        # old way set ::Kratos_AskToTransform to 0 to not not ask if transform and old model, 
        # and automatically act like ok was pressed (e.g. to automatize in batch)
        set ask_to_tranform 0
    }
    if { $ask_to_tranform } {
        # Ask the user if it's ready to tranform
        set w [dialogwin_snit .gid._ask -title [_ "Transform"] -entrytext [_ "The model needs to be upgraded. Do you want to upgrade to new version? You can lose data"]]
        set action [$w createwindow]
        destroy $w
        if { $action < 1 } { Kratos::_LoadGo $old_filespd; return }
    }
    Kratos::_TransformGo $old_dom $old_filespd
}

# the answer of the GiD_Question of TransformProblemtype
proc Kratos::TransformProblemtypeAnswer {old_dom old_filespd option} {
    if { $option eq "keep" } {
        Kratos::_LoadGo $old_filespd
        return "loaded without upgrading"
    }
    Kratos::_TransformGo $old_dom $old_filespd
    return "upgraded"
}

proc Kratos::_TransformGo {old_dom old_filespd} {
    # Get the old app
    set old_activeapp_node [$old_dom selectNodes "//hiddenfield\[@n='activeapp'\]"]
    set old_activeapp ""
    if {$old_activeapp_node ne ""} {
        set old_activeapp [get_domnode_attribute $old_activeapp_node v]
    }
    if {$old_activeapp eq ""} {
        WarnWin "Unable to get the active application in your model"
        return ""
    }
    # Get the old dimmension
    set old_nd [ [$old_dom selectNodes "value\[@n='nDim'\]"] getAttribute v]

    # Load the previous intervals
    spdAux::LoadIntervalGroups $old_dom

    # Load the previous files (file selection values store the filepaths in the spd)
    spdAux::LoadModelFiles $old_dom

    # Refresh the cache
    customlib::UpdateDocument

    # Prepare the new spd spatial dimmension
    spdAux::SetSpatialDimmension $old_nd

    # Prepare the new spd (and model) active application
    apps::setActiveApp $old_activeapp
    apps::ExecuteOnCurrentXML CustomTree ""

    # Call to customlib transform and pray
    gid_groups_conds::transform_problemtype $old_filespd

    # Load default files (if any) (file selection values store the filepaths in the spd)
    spdAux::LoadModelFiles

    # Load default intervals (if any)
    spdAux::LoadIntervalGroups
}

proc Kratos::Event_BeforeMeshGeneration {elementsize} {
    # Prepare things before meshing
    variable tmp_init_mesh_time
    set inittime [clock seconds]
    set tmp_init_mesh_time $inittime
    Kratos::Log "Mesh BeforeMeshGeneration start"

    Mesh::PrepareMeshGeneration $elementsize

    # Change the mesh settings depending on the element requirements
    if {[Mesh::CheckMeshCriteria $elementsize]<0} {
        return "-cancel-"
    }

    # Maybe the current application needs to do some extra job
    set ret [apps::ExecuteOnCurrentApp BeforeMeshGeneration $elementsize]
    set endtime [clock seconds]
    set ttime [expr {$endtime-$inittime}]
    Kratos::Log "Mesh BeforeMeshGeneration end in [Duration $ttime]"
    return $ret
}

proc Kratos::Event_MeshProgress { total_percent partial_percents_0 partial_percents_1 partial_percents_2 partial_percents_3 n_nodes n_elems } {
    # Maybe the current application needs to do some extra job
    apps::ExecuteOnCurrentApp MeshProgress $total_percent $partial_percents_0 $partial_percents_1 $partial_percents_2 $partial_percents_3 $n_nodes n_elems
}

proc Kratos::CheckFailMeshAndVolumesNotAssignedToParts {} {
    set volume_ids [GiD_Geometry list volume]
    if {  [objarray length $volume_ids] } {
        set all_volumes_set_no_mesh 1
        objarray foreach volume_id [GiD_Geometry list volume] {
            if { [GidUtils::GetMeshData volumes $volume_id Meshing] != "No" }  {
                set all_volumes_set_no_mesh 0
                break
            }
        }
        if { $all_volumes_set_no_mesh } {
            set document [$::gid_groups_conds::doc documentElement]
            set num_groups_assigned [llength [$document selectNodes  {/Kratos_data//condition[@n='Parts']/group}]]
            if { $num_groups_assigned ==0 } {
                W [= "The volumes to be meshed must be assigned to Kratos 'Parts'"]
            }
        }
    }
}

proc Kratos::Event_AfterMeshGeneration {fail} {
    variable tmp_init_mesh_time

    if {$fail} {
        Kratos::Log "Mesh generation failed"
        Kratos::CheckFailMeshAndVolumesNotAssignedToParts
        return
    }

    # Change the mesh settings depending on the element requirements. Reset previous settings
    # catch {Kratos::ResetMeshCriteria $fail}

    Mesh::AddPointElementsIfNeeded


    # Maybe the current application needs to do some extra job
    apps::ExecuteOnCurrentApp AfterMeshGeneration $fail
    set endtime [clock seconds]
    set ttime [expr {$endtime-$tmp_init_mesh_time}]
    Kratos::Log "Mesh end process in [Duration $ttime]"
    # W "Meshing finished  [Duration $ttime]"
    set mesh_data [Kratos::GetMeshBasicData]
    Kratos::Log "Mesh data -> [write::tcl2json $mesh_data]"
}

proc Kratos::Event_AfterRenameGroup { oldname newname } {
    spdAux::RenameIntervalGroup $oldname $newname
}

proc Kratos::Event_InitGIDPostProcess {} {
    # Close the tree
    gid_groups_conds::close_all_windows
    # We don't have (yet) any postprocess window
    gid_groups_conds::open_post check_default
}

proc Kratos::BeforeInitGIDPostProcess {} {
    # In docker run, rename lst file
    if {[info exists ::Kratos::kratos_private(launch_configuration)]} {
        set launch_mode $::Kratos::kratos_private(launch_configuration)
        if {$launch_mode eq "Docker"} {
            set list_file [file join [GidUtils::GetDirectoryModel] model.post.lst]
            if {[file exists $list_file]} {
                file copy -force $list_file [GidUtils::GetFilenameInsideProject [file rootname [GidUtils::GetDirectoryModel]] .post.lst]
            }
        }
    }

    # Check if there is a pending postprocess request
    variable pending_postprocess_simulation
    if {$pending_postprocess_simulation ne ""} {
        # Open the postprocess of the requested simulation

        # TODO: Ask kike if there is a better way to change to post and return the path of a post.lst file
        # Instead of writing the post.lst manually
        
        set pending_postprocess_simulation ""
    }
}

proc Kratos::Event_EndGIDPostProcess {} {
    # Close all postprocess windows
    gid_groups_conds::close_all_windows
    # If the tree must be visible
    if {$::spdAux::TreeVisibility} {
        # Open the tree
        gid_groups_conds::open_conditions check_default
        gid_groups_conds::open_conditions menu
    }
    # Show the kratos toolbar
    ::Kratos::CreatePreprocessModelTBar
}

proc Kratos::Event_AfterRunCalculation { basename dir problemtypedir where error errorfilename } {
    # Refresh tree
    spdAux::RequestRefresh

    set currrent_simulation [runsimulations::GetCurrentSimulationRunName]
    set sim_path [file join [GidUtils::GetDirectoryModel] $::runsimulations::folder_name $currrent_simulation]
    # W "Writing postprocess request for simulation: $sim_path"
    runsimulations::WritePostprocessRequest $sim_path
}

proc Kratos::Event_BeforeRunCalculation { batfilename basename dir problemtypedir gidexe args } {
    # Let's launch the Kratos rocket!
    set run 1

    catch {
        # If the user selected MPI, stop it!
        set paralleltype [write::getValue ParallelType]
        # MPI must be launched manually
        if {$paralleltype eq "MPI"} {set run 0}
    }
    if {!$run} {
        return [list "-cancel-" [= "You have selected MPI parallelism system.\nInput files have been written.\nRun the MPILauncher.sh script" ]]
    }
    set app_run_brake [apps::ExecuteOnCurrentApp BreakRunCalculation]
    if {[write::isBooleanTrue $app_run_brake]} {return "-cancel-"}
    if {[Kratos::CheckDependencies] ne 0} {return [list "-cancel-" "Unable to run. Missing dependencies"]}

    # after 3 seconds
    after 3000 {
        Kratos::CreateLinksRunData
    }
}

proc Kratos::Event_SelectGIDBatFile { dir basename } {
    set result ""
    if {[info exists ::Kratos::kratos_private(launch_configuration)]} {
        set launch_mode $::Kratos::kratos_private(launch_configuration)
        ::GidUtils::SetWarnLine "Launch mode: $launch_mode"
        catch {set result [Kratos::ExecuteLaunchByMode $launch_mode]} error_msg
    }
    return $result
}

proc Kratos::Event_AfterWriteCalculationFile { filename errorflag } {
    # Only write if required
    if {$::Kratos::must_write_calc_data} {
        set errcode [Kratos::WriteCalculationFilesEvent $filename]
        if {$errcode} {return "-cancel-"}
    }
}

proc Kratos::WriteCalculationFilesEvent { {filename ""} } {
    # W "Kratos::WriteCalculationFilesEvent"
    set ini_time [clock seconds]
    # Write the calculation files (mdpa, json...)
    if {$filename eq ""} {
        # Model must be saved
        if {[GiD_Info Project Modelname] eq "UNNAMED"} {
            error "Save your model first"
        } {
            # Prepare the filename
            set filename [file join [GiD_Info Project Modelname].gid [Kratos::GetModelName]]
        }
    }

    set next_run [runsimulations::GetCurrentSimulationRunName]
    # replace next_run whitespaces by underscores. Do not use regsub
    set next_run [string map {" " "_"} $next_run]
    
    set filename [file join [runsimulations::GetSimulationRunPath $next_run] [file tail $filename]]
    # create the folder if it does not exist
    file mkdir [file dirname $filename]

    # The calculation process may need the files of the file selector entries inside the model folder
    if {$::Kratos::kratos_private(UseFiles) eq 1} {FileSelector::CopyFilesIntoModel [file dirname $filename]}

    # Start the write configuration clean
    write::Init

    # Start the writing process
    set errcode [::write::writeEvent $filename]

    # Kindly inform the user
    if {$errcode} {
        ::GidUtils::SetWarnLine "Error writing mdpa or json"
    } else {
        ::GidUtils::SetWarnLine "MDPA and JSON written OK"
    }
    if {[::write::GetConfigurationAttribute time_monitor]} { set endtime [clock seconds]; set ttime [expr {$endtime-$inittime}];
        W "Nodal coordinates time: [Kratos::Duration $ttime]"
        Kratos::Log "Write calculation files in [Duration $ttime]"
    }
    return $errcode
}

proc Kratos::Event_BeforeSaveGIDProject { modelname} {
    # There are some restrictions in the filenames
    set fail [::Kratos::CheckValidProjectName $modelname]

    if {$fail} {
        W [= "Wrong project name. Avoid boolean and numeric names."]
        return "-cancel-"
    }
}

proc Kratos::Event_SaveModelSPD { filespd } {
    # Save the spd
    gid_groups_conds::save_spd_file -compress 0 -save_post 0 $filespd

    # Save user preferences
    Kratos::RegisterEnvironment

    # User files (in file selectors) copied into the model (if required)
    if {$::Kratos::kratos_private(UseFiles) eq 1} {FileSelector::CopyFilesIntoModel [file dirname $filespd]}

    # Let the current app implement it's Save event
    apps::ExecuteOnCurrentApp AfterSaveModel $filespd

    # Log it
    set ::Kratos::kratos_private(model_log_folder) [file join [GiD_Info Project ModelName].gid Logs]
    Kratos::Log "Save model [file tail $filespd ]"

}


# proc Kratos::Event_ChangedLanguage  { newlan } {
#     # Kratos::UpdateMenus
# }

proc Kratos::Event_ModifyPreferencesWindow { root } {
    Kratos::ModifyPreferencesWindow $root
}

proc Kratos::Quicktest {example_app example_dim example_cmd} {
    # Method used in jginternational tester (check http://github.com/jginternational/kratos-gid-tester)

    # We can only test examples from the Examples app
    apps::setActiveApp Examples

    # So launch the example
    ::Examples::LaunchExample $example_app $example_dim $example_cmd

    # And close the windows
    Kratos::DestroyWindows
}

proc Kratos::AddNamespace { namespace_name } {
    variable namespaces
    lappend namespaces $namespace_name

}

proc Kratos::DestroyNamespaces { } {
    variable namespaces

    foreach name $namespaces {
        catch {namespace delete $name}
    }
    uplevel #0 [list namespace delete ::Kratos]
}