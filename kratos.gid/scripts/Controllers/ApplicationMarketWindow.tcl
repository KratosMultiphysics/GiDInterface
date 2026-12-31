namespace eval ::spdAux {
    variable application_window_id
    set application_window_id .gid.win_app_selection
}

# Called when a new model starts, some time after loading the problemtype
proc spdAux::CreateInitialApplicationsWindow {} {
    variable must_open_init_window

    # Sometimes we dont need the window (load event)
    if {$must_open_init_window == 0} {return ""}

    # If we have an active app, dont open this window
    if {[apps::getActiveApp] ne ""} {return ""}

    spdAux::OpenApplicationsWindow
}

# Window to choose the application and the dimension of the model. If the model already has
# an application it can not be changed, so the window is not opened.
#    only_apps: show only these applications (the ones of a launcher)
proc spdAux::OpenApplicationsWindow { {only_apps ""} {title ""} } {
    variable initwind
    variable application_window_id

    # No graphics, no window
    if { [GidUtils::IsTkDisabled] } {return ""}
    if { [spdAux::ModelHasApplication] } {return ""}

    # Close everything else
    gid_groups_conds::close_all_windows
    spdAux::DestroyWindows

    set w $application_window_id
    set initwind $w
    if {$title eq ""} {set title [_ "Kratos Multiphysics - Choose an application"]}
    if { ![Gallery::OpenWindow $w $title PreKratosApplicationsWindowGeom 150 36] } {return ""}
    spdAux::RegisterWindow $w

    set items [list ]
    foreach appid [apps::getSelectableApplications $only_apps] {
        lappend items [spdAux::GetApplicationItem $appid]
    }
    Gallery::Create $w.gallery -items $items -categories [apps::getCategories] -welcome [_ "Choose the kind of problem that you want to solve.

Select an application to read what it does, and then the dimension of the model. The data tree is prepared with the options of that application.

- Double click or Enter also starts the application
- The examples are complete models, ready to mesh and calculate

A model has only one application. To use another one, create a new model."]

    # Bottom buttons
    ttk::frame $w.buttons
    ttk::button $w.buttons.examples -text [_ "Examples"] -command [list Examples::StartWindow]
    ttk::button $w.buttons.preferences -text [_ "Preferences"] -command [list PreferencesWindow kratos_preferences]
    grid $w.buttons.examples $w.buttons.preferences -padx 4 -pady 6
    if {[Kratos::IsDeveloperMode]} {
        ttk::button $w.buttons.github -text "GitHub" -command [list VisitWeb "https://github.com/KratosMultiphysics/GiDInterface"]
        grid $w.buttons.github -row 0 -column 2 -padx 4 -pady 6
    }

    grid $w.gallery -sticky nsew
    grid $w.buttons -sticky w
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 0 -weight 1
    Gallery::Focus $w.gallery
}

# The launchers and the examples window are also "apps", but they do not have model data
proc spdAux::ModelHasApplication { } {
    set app [apps::getActiveApp]
    return [expr {$app ne "" && [$app getProperty dimensions] ne ""}]
}

# Data of an application for the gallery
proc spdAux::GetApplicationItem { appid } {
    set app [apps::getAppById $appid]
    set dimensions [$app getProperty dimensions]

    set short_names [list ]
    set names [list ]
    set actions [list ]
    foreach dimension $dimensions {
        lappend short_names [string map {2Da "2D axi"} $dimension]
        lappend names [spdAux::GetDimensionName $dimension]
        lappend actions [list [_ "Start in %s" [spdAux::GetDimensionName $dimension]] [list spdAux::StartApplication $appid $dimension]]
    }

    set details [join $names ", "]
    if {![$app isProductionReady]} {append details "\n" [_ "In development, not included in the releases"]}

    set links [list ]
    set num_examples [llength [Examples::GetExamplesOfApp $appid]]
    if {$num_examples > 0} {
        lappend links [list [_ "See its examples (%s)" $num_examples] [list Examples::StartWindow $appid]]
    }

    return [dict create id $appid name [apps::getDisplayName $appid] image [apps::getImgFrom $appid] \
        subtitle [join $short_names " \u00b7 "] details $details description [$app getProperty description] \
        keywords "$appid [$app getPublicName] [$app getProperty keywords]" categories [$app getProperty categories] \
        actions $actions links $links]
}

proc spdAux::GetDimensionName { dimension } {
    return [string map [list 2Da [_ "2D axisymmetric"]] $dimension]
}

# Start a new model with this application and dimension
proc spdAux::StartApplication { appid dimension } {
    Kratos::CancelInitialApplicationsWindow
    spdAux::DestroyWindows
    spdAux::SetSpatialDimmension $dimension
    apps::setActiveApp $appid
}

# Window of the launchers (FluidLauncher...): the same one, only with their applications
proc spdAux::CreateLauncherWindow { current_launcher available_apps {window_text ""} {action_text ""} } {
    set root [customlib::GetBaseRoot]
    set nd [$root selectNodes "value\[@n='nDim'\]"]
    if { [$nd getAttribute v] eq "undefined" } {
        # Do not ask for the dimension of the launcher
        $nd setAttribute v wait
        spdAux::OpenApplicationsWindow $available_apps $window_text
    }
}

proc spdAux::DestroyInitWindow { } {
    variable initwind
    if {[winfo exist $initwind]} {destroy $initwind}
}

proc spdAux::CreateDimensionWindow { } {
    variable must_open_dim_window

    if {$must_open_dim_window == 0} {return ""}
    
    spdAux::DestroyWindows
    set root [customlib::GetBaseRoot]
    
    set nd [ [$root selectNodes "value\[@n='nDim'\]"] getAttribute v]
    if { $nd ne "undefined" } {
        spdAux::SwitchDimAndCreateWindow $nd
        spdAux::RequestRefresh
    } {
        if {[llength $::Model::ValidSpatialDimensions] == 1} {
            spdAux::SwitchDimAndCreateWindow [lindex $::Model::ValidSpatialDimensions 0]
            spdAux::RequestRefresh
            return ""
        }
        set dir $::Kratos::kratos_private(Path)
        
        set initwind .gid.win_dimension
        set w $initwind 
        InitWindow $w [_ "Kratos Multiphysics"] Kratos "" "" 1
        if { ![winfo exists $w] } { return "" }
        set initwind $w
        spdAux::RegisterWindow $initwind
        ttk::frame $w.top
        ttk::label $w.top.title_text -text [_ " Dimension selection"]
        
        ttk::frame $w.information  -relief ridge
        set i 0
        foreach dim $::Model::ValidSpatialDimensions {
            set imagepath [getImagePathDim $dim]
            if {![file exists $imagepath]} {set imagepath [file nativename [file join $dir images "$dim.png"]]}
            set img [gid_themes::GetImage $imagepath "Kratos"]
            set but [ttk::button $w.information.img$dim -image $img -command [list spdAux::SwitchDimAndCreateWindow $dim] ]
            
            grid $w.information.img$dim -column $i -row 0
            incr i
        }
        grid $w.top
        grid $w.top.title_text
        
        grid $w.information
    }
}

proc spdAux::SetSpatialDimmension {ndim} {
    
    set root [customlib::GetBaseRoot]
    set ::Model::SpatialDimension $ndim
    
    set nd [$root selectNodes "value\[@n='nDim'\]"]
    
    $nd setAttribute v $::Model::SpatialDimension
}

proc spdAux::SwitchDimAndCreateWindow { ndim } {
    variable TreeVisibility
    
    SetSpatialDimmension $ndim
    spdAux::DestroyWindows
    
    processIncludes
    parseRoutes
    
    apps::ExecuteOnCurrentXML MultiAppEvent init
    
    if { $::Kratos::kratos_private(ProjectIsNew) eq 1} {
        spdAux::CustomTreeCommon
        apps::ExecuteOnCurrentXML CustomTree ""
    }
    
    if {$TreeVisibility} {
        customlib::UpdateDocument
        spdAux::PreChargeTree
        spdAux::TryRefreshTree
        spdAux::OpenTree
    }
    ::Kratos::CreatePreprocessModelTBar
    ::Kratos::UpdateMenus
}

proc spdAux::reactiveApp { } {
    #W "Reactive"
    variable initwind    
    if { ![GidUtils::IsTkDisabled] } {
        if { [winfo exists $initwind] } {
            destroy $initwind
        }
    }
    set root [customlib::GetBaseRoot]
    set ::Model::SpatialDimension [[$root selectNodes "value\[@n='nDim'\]"] getAttribute v ]
    set appname [[$root selectNodes "hiddenfield\[@n='activeapp'\]"] @v ]
    
    apps::setActiveApp $appname
}

proc spdAux::deactiveApp { appid } {
    
    set root [customlib::GetBaseRoot]
    [$root selectNodes "hiddenfield\[@n='activeapp'\]"] setAttribute v ""
    foreach elem [$root getElementsByTagName "appLink"] {
        if {$appid eq [$elem getAttribute "appid"] && [$elem getAttribute "active"] eq "1"} {
            $elem setAttribute "active" 0
            break
        } 
    }
}

proc spdAux::activeApp { appid } {
    #W "Active $appid"
    catch {
        set root [customlib::GetBaseRoot]
        [$root selectNodes "hiddenfield\[@n='activeapp'\]"] setAttribute v $appid
        foreach elem [$root getElementsByTagName "appLink"] {
            if {$appid eq [$elem getAttribute "appid"] && [$elem getAttribute "active"] eq "0"} {
                $elem setAttribute "active" 1
                set must_open_init_window 0
            } else {
                $elem setAttribute "active" 0
            }
        }
    }
    
    set nd [$root selectNodes "value\[@n='nDim'\]"]
    if {[$nd getAttribute v] ne "wait"} {
        if {[$nd getAttribute v] ne "undefined"} {
            set ::Model::SpatialDimension [$nd getAttribute v]
            spdAux::SwitchDimAndCreateWindow $::Model::SpatialDimension
            spdAux::TryRefreshTree
        } {
            ::spdAux::CreateDimensionWindow
        }
    }
}

proc spdAux::SetActiveAppFromDOM { } {
    set activeapp_dom ""
    set root [customlib::GetBaseRoot]
    set activeapp_node [$root selectNodes "//hiddenfield\[@n='activeapp'\]"]
    if {$activeapp_node ne ""} {
        set activeapp_dom [get_domnode_attribute $activeapp_node v]
        if { $activeapp_dom != "" } {
            apps::setActiveApp $activeapp_dom
        }
    }
    return $activeapp_dom
}
