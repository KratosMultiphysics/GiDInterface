namespace eval ::Examples {
    Kratos::AddNamespace [namespace current]

    # Variable declaration
    variable dir
    variable examples_window
    # list of dicts with the keys id, name, logo, dim, app, cmd, description
    variable examples
}

proc Examples::Init { } {
    # Variable initialization
    variable dir
    variable examples_window
    variable examples

    set examples_window .gid.examples_window
    set dir [apps::getMyDir "Examples"]
    set examples [list ]

    LoadExamples
}

# Read the examples of all the applications. The list of files is in apps/Examples/xml/examples.xml
proc Examples::LoadExamples { } {
    variable dir
    variable examples

    set doc [Examples::ReadXML [file join $dir xml examples.xml]]
    foreach link [$doc getElementsByTagName link] {
        set filename [file join $::Kratos::kratos_private(Path) [$link @path]]
        # The releases do not include all the applications
        if {![file exists $filename]} {continue}
        if {[catch {set app_doc [Examples::ReadXML $filename]} msg]} {
            Kratos::Log "Examples: wrong file $filename: $msg"
            continue
        }
        foreach node [$app_doc getElementsByTagName Example] {
            set example [dict create description ""]
            foreach key {id name logo dim app cmd} {dict set example $key [$node @$key]}
            foreach description [$node getElementsByTagName Description] {dict set example description [$description text]}
            lappend examples $example
        }
        $app_doc delete
    }
    $doc delete
}

proc Examples::ReadXML { filename } {
    set xmlfd [tDOM::xmlOpenFile $filename]
    set failed [catch {dom parse -channel $xmlfd} doc]
    close $xmlfd
    if {$failed} {error $doc}
    return $doc
}

proc Examples::getExampleById {example_id} {
    variable examples
    foreach example $examples {
        if {[dict get $example id] eq $example_id} {return $example}
    }
}

proc Examples::GetExamplesOfApp { appid } {
    variable examples
    return [lmap example $examples {if {[dict get $example app] ne $appid} {continue}; set example}]
}

# start_script of the Examples app
proc ::Examples::StartWindowEmpty {args} {
    # The dimension is the one of the example
    set ::spdAux::must_open_dim_window 0
    Examples::StartWindow
}

# Window to choose an example.
#    appid: application whose examples are shown first. By default, the one of the model
proc Examples::StartWindow { {appid ""} } {
    variable examples_window
    variable examples

    if { [GidUtils::IsTkDisabled] } {
        return 0
    }

    spdAux::DestroyInitWindow
    Examples::DestroyExamplesWindow

    set w $examples_window
    if { ![Gallery::OpenWindow $w [_ "Kratos Multiphysics - Examples"] PreKratosExamplesWindowGeom 150 36] } { return 0 }
    spdAux::RegisterWindow $w

    set items [list ]
    foreach example $examples {
        if {[apps::appExists [dict get $example app]]} {lappend items [Examples::GetExampleItem $example]}
    }
    set categories [apps::getCategories]
    if {$appid eq ""} {set appid [apps::getActiveAppId]}
    set category all
    if {[llength [Examples::GetExamplesOfApp $appid]] > 0} {
        # Same id than in GetExampleItem
        set category app:$appid
        set categories [linsert $categories 0 [list $category [apps::getDisplayName $appid]]]
    }
    Gallery::Create $w.gallery -items $items -categories $categories -category $category -welcome [_ "Complete models, ready to mesh and calculate.

Select an example to read what it does. When it is loaded, GiD draws the geometry, creates the groups and fills the data tree.

- Double click or Enter also loads the example
- The example replaces the current model: save your work first"]

    # Without application, the user can go back to choose one
    if {![spdAux::ModelHasApplication]} {
        ttk::frame $w.buttons
        ttk::button $w.buttons.applications -text [_ "Back to the applications"] -command [list Examples::BackToApplications]
        grid $w.buttons.applications -padx 4 -pady 6
        grid $w.buttons -row 1 -sticky w
    }

    grid $w.gallery -row 0 -sticky nsew
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 0 -weight 1
    Gallery::Focus $w.gallery
}

# Data of an example for the gallery
proc Examples::GetExampleItem { example } {
    dict with example {
        set app_name [apps::getDisplayName $app]
        set dimension [spdAux::GetDimensionName $dim]
        set categories [list {*}[[apps::getAppById $app] getProperty categories] app:$app]
        return [dict create id "$app.$id" name $name image [apps::getImgFrom $app $logo] \
            subtitle $app_name details "$app_name, $dimension" description $description \
            keywords "$app $dim" categories $categories \
            actions [list [list [_ "Load the example"] [list Examples::LaunchExample $app $dim $cmd]]]]
    }
}

proc Examples::BackToApplications { } {
    Examples::DestroyExamplesWindow
    spdAux::OpenApplicationsWindow
}

proc Examples::LaunchExample {example_app example_dim example_cmd} {
    variable examples_window
    if {![Kratos::IsModelEmpty]} {
        set parent .gid
        if {[winfo exists $examples_window]} {set parent $examples_window}
        set txt [_ "The example replaces the current model, and the changes that are not saved are lost.\n\nDo you want to continue?"]
        set retval [tk_messageBox -default cancel -icon question -message $txt -type okcancel -parent $parent -title [_ "Load the example"]]
        if { $retval == "cancel" } { return }
    }
    Examples::DestroyExamplesWindow
    Kratos::ResetModel
    Model::DestroyEverything
    set ::problemtype_current(CustomLibAutomatic) 1
    gid_common_problemtype_init_customlib_automatic $::Kratos::kratos_private(Path)
    set ::problemtype_current(CustomLibAutomatic) 0
    spdAux::SetSpatialDimmension $example_dim
    apps::setActiveApp $example_app
    $example_cmd
    spdAux::OpenTree
}

proc Examples::DestroyExamplesWindow {} {

    variable examples_window
    if { ![GidUtils::IsTkDisabled] } {
        if {[winfo exists $examples_window]} {destroy $examples_window}
    }
}

Examples::Init
