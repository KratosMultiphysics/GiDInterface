##################################################################################
#   Gallery: a widget to choose one item among many.
#   Search box, list of categories, cards with an image, and a panel with the
#   description of the selected card and the buttons with its actions.
#   Used by the Application market and by the Examples window.
#
#   Gallery::Create .path -items $items -categories $categories ?-category id? ?-welcome text?
#
#   items: list of dicts with the keys
#       id, name, image      image is a Tk image, or empty
#       subtitle             short text under the name
#       details              line under the title in the description panel
#       description          paragraphs separated by an empty line. Lines that start with "- " are bullets
#       keywords             more words to find it with the search box
#       categories           list of ids. The first one is the main one
#       actions              list of {label command}. The first ones are the main actions
#       links                list of {label command}. Secondary actions
#   categories: list of {id label}
##################################################################################

namespace eval ::Gallery {
    Kratos::AddNamespace [namespace current]

    # State of each gallery, with the keys "<path>,<name>"
    variable data
    array set data {}
}

proc Gallery::Create { w args } {
    variable data

    set options [dict merge [dict create -items [list] -categories [list] -category all -welcome ""] $args]
    set data($w,items) [dict get $options -items]
    set data($w,categories) [dict get $options -categories]
    set data($w,category) all
    set data($w,welcome) [dict get $options -welcome]
    set data($w,query) ""
    set data($w,selected) ""
    set data($w,hover) ""
    set data($w,cards) [list]
    set data($w,pending) ""
    set data($w,pending_query) ""

    ttk::frame $w
    bind $w <Destroy> [list Gallery::OnDestroy $w %W]

    # Search
    ttk::frame $w.search
    ttk::label $w.search.label -text [_ "Search"]
    ttk::entry $w.search.entry -textvariable ::Gallery::data($w,query)
    ttk::label $w.search.count
    grid $w.search.label $w.search.entry $w.search.count -padx 4 -pady 4 -sticky ew
    grid columnconfigure $w.search 1 -weight 1
    # Any change of the text: keyboard, paste... The trace disappears with the variable, in OnDestroy
    trace add variable ::Gallery::data($w,query) write [list Gallery::RequestQuery $w]
    bind $w.search.entry <Down> "[list Gallery::FocusCards $w]; break"
    bind $w.search.entry <Return> "[list Gallery::Activate $w]; break"
    # Escape closes the window, but first it clears the search
    bind $w.search.entry <Escape> "if { \[Gallery::ClearQuery [list $w]\] } { break }"

    # Categories
    set line [font metrics NormalFont -linespace]
    ttk::style configure Gallery.Treeview -rowheight [expr {$line + 10}] -font NormalFont
    ttk::treeview $w.categories -show tree -selectmode browse -style Gallery.Treeview
    bind $w.categories <<TreeviewSelect>> [list Gallery::OnCategory $w]

    # Cards
    ttk::frame $w.cards
    canvas $w.cards.c -background [Color -text_bg #ffffff] -highlightthickness 0 -borderwidth 0 \
        -width [expr {[font measure NormalFont 0]*64}] -height [expr {$line*24}] -takefocus 1 \
        -yscrollincrement [expr {$line*2}] -yscrollcommand [list $w.cards.v set]
    ttk::scrollbar $w.cards.v -orient vertical -command [list $w.cards.c yview]
    grid $w.cards.c $w.cards.v -sticky nsew
    grid columnconfigure $w.cards 0 -weight 1
    grid rowconfigure $w.cards 0 -weight 1
    set c $w.cards.c
    bind $c <Configure> [list Gallery::RequestDraw $w]
    bind $c <MouseWheel> [list Gallery::OnWheel $w %D]
    bind $c <Button-4> [list Gallery::OnWheel $w 120]
    bind $c <Button-5> [list Gallery::OnWheel $w -120]
    bind $c <Motion> [list Gallery::OnMotion $w %x %y]
    bind $c <Leave> [list Gallery::SetHover $w ""]
    bind $c <Button-1> [list Gallery::OnClick $w %x %y]
    bind $c <Double-Button-1> [list Gallery::OnDoubleClick $w %x %y]
    foreach key {Left Right Up Down Home End} {
        bind $c <$key> "[list Gallery::Move $w $key]; break"
    }
    bind $c <Return> [list Gallery::Activate $w]
    bind $c <space> [list Gallery::Activate $w]

    # Description of the selected card
    set width [expr {[font measure NormalFont 0]*40}]
    ttk::frame $w.info -width $width
    grid propagate $w.info 0
    text $w.info.text -wrap word -width 1 -height 1 -relief flat -borderwidth 0 -highlightthickness 0 -padx 10 -pady 6 \
        -font NormalFont -background [Color -frame_bg #f0f0f0] -foreground [Color -text_fg #000000] -cursor "" -takefocus 0 \
        -yscrollcommand [list Gallery::AutoScrollbar $w.info.v]
    ttk::scrollbar $w.info.v -orient vertical -command [list $w.info.text yview]
    ttk::frame $w.info.buttons
    grid $w.info.text -row 0 -column 0 -sticky nsew
    grid $w.info.v -row 0 -column 1 -sticky ns
    grid remove $w.info.v
    grid $w.info.buttons -row 1 -column 0 -columnspan 2 -sticky ew -padx 10 -pady 6
    grid columnconfigure $w.info 0 -weight 1
    grid rowconfigure $w.info 0 -weight 1
    grid columnconfigure $w.info.buttons 0 -weight 1
    $w.info.text tag configure title -font BigFont -spacing3 2
    $w.info.text tag configure details -foreground [MutedColor -frame_bg] -spacing3 10
    $w.info.text tag configure paragraph -spacing3 8
    $w.info.text tag configure bullet -lmargin1 4 -lmargin2 16 -spacing3 3

    grid $w.search -row 0 -column 0 -columnspan 3 -sticky ew
    grid $w.categories -row 1 -column 0 -sticky ns
    grid $w.cards -row 1 -column 1 -sticky nsew -padx 4
    grid $w.info -row 1 -column 2 -sticky ns
    grid columnconfigure $w 1 -weight 1
    grid rowconfigure $w 1 -weight 1

    FillCategories $w
    set category [dict get $options -category]
    if { ![$w.categories exists $category] } { set category all }
    set data($w,category) $category
    $w.categories selection set [list $category]
    ShowInfo $w
    RequestDraw $w
    return $w
}

# Put the keyboard in the search box
proc Gallery::Focus { w } {
    focus $w.search.entry
}

proc Gallery::OnDestroy { w widget } {
    variable data
    if { $widget ne $w } { return }
    after cancel $data($w,pending)
    after cancel $data($w,pending_query)
    array unset data [string map {* \\* ? \\? \[ \\\[ \] \\\]} $w],*
}

# ---------------------------------------------------------------- colors

# Color of the current theme of GiD
proc Gallery::Color { name default } {
    set colors ::ttk::theme::[gid_themes::GetTtkTheme]::colors
    if { [info exists ${colors}($name)] } { return [set ${colors}($name)] }
    return $default
}

# Mix of two colors: 0 is the first one, 1 the second one
proc Gallery::MixColors { color1 color2 factor } {
    set result "#"
    foreach a [winfo rgb . $color1] b [winfo rgb . $color2] {
        append result [format %02x [expr {int(($a + ($b - $a)*$factor)/256)}]]
    }
    return $result
}

proc Gallery::MutedColor { background } {
    return [MixColors [Color -text_fg #000000] [Color $background #ffffff] 0.35]
}

# ---------------------------------------------------------------- items to show

proc Gallery::GetItem { w id } {
    variable data
    foreach item $data($w,items) {
        if { [dict get $item id] eq $id } { return $item }
    }
    return ""
}

proc Gallery::GetValue { item key } {
    if { [dict exists $item $key] } { return [dict get $item $key] }
    return ""
}

proc Gallery::GetCategoryItems { w category } {
    variable data
    if { $category eq "all" } { return $data($w,items) }
    set items [list]
    foreach item $data($w,items) {
        if { $category in [GetValue $item categories] } { lappend items $item }
    }
    return $items
}

proc Gallery::FillCategories { w } {
    variable data
    set tree $w.categories
    set labels [list]
    foreach category [linsert $data($w,categories) 0 [list all [_ "All"]]] {
        lassign $category id label
        set number [llength [GetCategoryItems $w $id]]
        if { $number == 0 } { continue }
        set text "$label ($number)"
        $tree insert {} end -id $id -text $text
        lappend labels [font measure NormalFont $text]
    }
    $tree column #0 -width [expr {[tcl::mathfunc::max 80 {*}$labels] + 40}] -stretch 0
}

# All the words must be in the item. First the ones that have them in the name, then the others
proc Gallery::Filter { items query } {
    set words [regexp -all -inline {\S+} [string tolower $query]]
    if { [llength $words] == 0 } { return $items }
    set first [list]
    set others [list]
    foreach item $items {
        set name [string tolower [GetValue $item name]]
        set all [string tolower "$name [GetValue $item subtitle] [GetValue $item details] [GetValue $item keywords] [GetValue $item description]"]
        set in_name 1
        set in_all 1
        foreach word $words {
            if { [string first $word $name] == -1 } { set in_name 0 }
            if { [string first $word $all] == -1 } { set in_all 0 }
        }
        if { $in_name } {
            lappend first $item
        } elseif { $in_all } {
            lappend others $item
        }
    }
    return [concat $first $others]
}

# List of {title items}. Everything is divided by its main category, a category or a search is not
proc Gallery::GetSections { w } {
    variable data
    set items [Filter [GetCategoryItems $w $data($w,category)] $data($w,query)]
    if { $data($w,category) ne "all" || [string trim $data($w,query)] ne "" } {
        return [list [list "" $items]]
    }
    set sections [list]
    set pending $items
    foreach category $data($w,categories) {
        lassign $category id label
        set section [list]
        set rest [list]
        foreach item $pending {
            if { [lindex [GetValue $item categories] 0] eq $id } { lappend section $item } else { lappend rest $item }
        }
        set pending $rest
        if { [llength $section] } { lappend sections [list $label $section] }
    }
    if { [llength $pending] } { lappend sections [list [_ "Other"] $pending] }
    return $sections
}

# ---------------------------------------------------------------- drawing

proc Gallery::RequestDraw { w } {
    variable data
    after cancel $data($w,pending)
    set data($w,pending) [after idle [list Gallery::Draw $w]]
}

proc Gallery::Draw { w } {
    variable data
    if { ![winfo exists $w.cards.c] } { return }
    set c $w.cards.c
    set width [winfo width $c]
    if { $width < 10 } { return }

    set sections [GetSections $w]
    set line [font metrics NormalFont -linespace]
    set bold_line [font metrics BoldFont -linespace]
    set gap 10
    set pad 8

    # All the images have a white square of the same size behind: most of them have a white background
    set square 100
    foreach item $data($w,items) {
        set image [GetValue $item image]
        if { $image ne "" } { set square [expr {max($square, [image width $image], [image height $image])}] }
    }
    incr square 4
    set min_width [expr {max($square + 2*$pad, [font measure BoldFont 0]*15)}]
    set columns [expr {max(1, ($width - $gap)/($min_width + $gap))}]
    set card_width [expr {($width - $gap)/$columns - $gap}]
    set text_width [expr {$card_width - 2*$pad}]

    set text_color [Color -text_fg #000000]
    set muted_color [MutedColor -text_bg]
    set border_color [MixColors $text_color [Color -text_bg #ffffff] 0.8]

    $c delete all
    set data($w,cards) [list]
    set number 0
    set y $gap
    foreach section $sections {
        lassign $section title items
        if { $title ne "" } {
            set text [$c create text $gap $y -anchor nw -text $title -font BoldFont -fill $text_color]
            set middle [expr {$y + $bold_line/2}]
            $c create line [expr {[lindex [$c bbox $text] 2] + 8}] $middle [expr {$width - $gap}] $middle -fill $border_color
            incr y [expr {$bold_line + 6}]
        }
        for { set first 0 } { $first < [llength $items] } { incr first $columns } {
            # The cards of a row have the height of the one with the longest texts
            set row_cards [list]
            set bottom $y
            set x $gap
            foreach item [lrange $items $first [expr {$first + $columns - 1}]] {
                set index [expr {[llength $data($w,cards)] + [llength $row_cards]}]
                set center [expr {$x + $card_width/2}]
                set top [expr {$y + $pad}]
                $c create rectangle $x $y [expr {$x + $card_width}] $y -tags [list card$index]
                $c create rectangle [expr {$center - $square/2}] $top [expr {$center + $square/2}] [expr {$top + $square}] \
                    -fill white -outline $border_color
                if { [GetValue $item image] ne "" } {
                    $c create image $center [expr {$top + $square/2}] -image [dict get $item image]
                }
                incr top [expr {$square + 6}]
                set name [$c create text $center $top -anchor n -text [dict get $item name] -font BoldFont -fill $text_color \
                    -width $text_width -justify center]
                set top [expr {[lindex [$c bbox $name] 3] + 1}]
                set subtitle [$c create text $center $top -anchor n -text [GetValue $item subtitle] -font SmallFont -fill $muted_color \
                    -width $text_width -justify center]
                set bottom [expr {max($bottom, $top, [lindex [$c bbox $subtitle] 3])}]
                lappend row_cards [list [dict get $item id] $x $index]
                incr x [expr {$card_width + $gap}]
                incr number
            }
            incr bottom $pad
            foreach card $row_cards {
                lassign $card id x index
                $c coords card$index $x $y [expr {$x + $card_width}] $bottom
                lappend data($w,cards) [list $id $x $y [expr {$x + $card_width}] $bottom]
            }
            set y [expr {$bottom + $gap}]
        }
        incr y 4
    }
    if { $number == 0 } {
        $c create text [expr {$width/2}] [expr {$line*4}] -anchor n -justify center -font NormalFont -fill $muted_color \
            -width [expr {$width - 4*$gap}] -text [_ "Nothing found. Try with other words or choose All."]
    }
    $c configure -scrollregion [list 0 0 $width [expr {max($y, [winfo height $c])}]]
    $w.search.count configure -text [expr {[string trim $data($w,query)] eq "" ? "" : [_ "%s found" $number]}]
    PaintCards $w
}

# Background and border of the cards: normal, under the mouse, or selected
proc Gallery::PaintCards { w } {
    variable data
    set background [Color -text_bg #ffffff]
    set highlight [Color -highlight #5ac9da]
    set border [MixColors [Color -text_fg #000000] $background 0.8]
    set index 0
    foreach card $data($w,cards) {
        set id [lindex $card 0]
        if { $id eq $data($w,selected) } {
            set options [list -fill [MixColors $background $highlight 0.3] -outline $highlight -width 2]
        } elseif { $id eq $data($w,hover) } {
            set options [list -fill [MixColors $background $highlight 0.12] -outline $highlight -width 1]
        } else {
            set options [list -fill $background -outline $border -width 1]
        }
        $w.cards.c itemconfigure card$index {*}$options
        incr index
    }
}

proc Gallery::AutoScrollbar { scrollbar first last } {
    if { $first <= 0.0 && $last >= 1.0 } { grid remove $scrollbar } else { grid $scrollbar }
    $scrollbar set $first $last
}

# ---------------------------------------------------------------- description

# List of {paragraph|bullet text}. The line breaks inside a paragraph are only of the source file
proc Gallery::ParseDescription { description } {
    set blocks [list]
    set type ""
    set text ""
    foreach line [split [string trim $description] \n] {
        set line [string trim $line]
        if { $line eq "" } {
            if { $text ne "" } { lappend blocks [list $type $text] }
            set text ""
            set type ""
        } elseif { [regexp {^-\s*(.*)$} $line dummy bullet] } {
            if { $text ne "" } { lappend blocks [list $type $text] }
            set type bullet
            set text $bullet
        } else {
            if { $type eq "" } { set type paragraph }
            append text [expr {$text eq "" ? "" : " "}] $line
        }
    }
    if { $text ne "" } { lappend blocks [list $type $text] }
    return $blocks
}

proc Gallery::ShowInfo { w } {
    variable data
    set item [GetItem $w $data($w,selected)]
    set text $w.info.text
    set buttons $w.info.buttons
    destroy {*}[winfo children $buttons]
    $text configure -state normal
    $text delete 1.0 end
    set description $data($w,welcome)
    if { $item ne "" } {
        $text insert end "[dict get $item name]\n" title
        set details [GetValue $item details]
        if { $details ne "" } { $text insert end "$details\n" details }
        set description [GetValue $item description]
    }
    foreach block [ParseDescription $description] {
        lassign $block type content
        if { $type eq "bullet" } { set content "\u2022 $content" }
        $text insert end "$content\n" $type
    }
    $text configure -state disabled
    $text yview moveto 0

    if { $item eq "" } { return }
    set i 0
    foreach key {actions links} {
        foreach action [GetValue $item $key] {
            lassign $action label command
            ttk::button $buttons.b$i -text $label -command $command
            bind $buttons.b$i <Return> [list $buttons.b$i invoke]
            grid $buttons.b$i -sticky ew -pady [expr {$key eq "links" ? {10 0} : 2}]
            incr i
        }
    }
}

# ---------------------------------------------------------------- events

proc Gallery::Select { w id } {
    variable data
    if { $id eq $data($w,selected) } { return }
    set data($w,selected) $id
    PaintCards $w
    ShowInfo $w
}

proc Gallery::OnCategory { w } {
    variable data
    set category [lindex [$w.categories selection] 0]
    if { $category eq "" || $category eq $data($w,category) } { return }
    set data($w,category) $category
    Refresh $w
}

proc Gallery::RequestQuery { w args } {
    variable data
    after cancel $data($w,pending_query)
    set data($w,pending_query) [after idle [list Gallery::OnQuery $w]]
}

proc Gallery::OnQuery { w } {
    variable data
    # Search in everything, not only in the current category
    if { [string trim $data($w,query)] ne "" && $data($w,category) ne "all" } {
        set data($w,category) all
        $w.categories selection set [list all]
    }
    Refresh $w
}

# Returns 1 if there was something to clear
proc Gallery::ClearQuery { w } {
    variable data
    if { $data($w,query) eq "" } { return 0 }
    set data($w,query) ""
    return 1
}

# Other cards to show. With a search, the first result is selected
proc Gallery::Refresh { w } {
    variable data
    Draw $w
    $w.cards.c yview moveto 0
    set ids [lmap card $data($w,cards) {lindex $card 0}]
    if { [string trim $data($w,query)] ne "" } {
        Select $w [lindex $ids 0]
    } elseif { $data($w,selected) ni $ids } {
        Select $w ""
    }
}

proc Gallery::GetCardAt { w x y } {
    variable data
    set x [$w.cards.c canvasx $x]
    set y [$w.cards.c canvasy $y]
    foreach card $data($w,cards) {
        lassign $card id x1 y1 x2 y2
        if { $x >= $x1 && $x <= $x2 && $y >= $y1 && $y <= $y2 } { return $id }
    }
    return ""
}

proc Gallery::OnMotion { w x y } {
    SetHover $w [GetCardAt $w $x $y]
}

proc Gallery::SetHover { w id } {
    variable data
    if { ![info exists data($w,hover)] || $data($w,hover) eq $id } { return }
    set data($w,hover) $id
    $w.cards.c configure -cursor [expr {$id eq "" ? "" : "hand2"}]
    PaintCards $w
}

proc Gallery::OnClick { w x y } {
    focus $w.cards.c
    set id [GetCardAt $w $x $y]
    if { $id ne "" } { Select $w $id }
}

proc Gallery::OnDoubleClick { w x y } {
    if { [GetCardAt $w $x $y] ne "" } { Activate $w }
}

proc Gallery::OnWheel { w delta } {
    $w.cards.c yview scroll [expr {$delta > 0 ? -1 : 1}] units
}

# Do the action of the selected card. If there are several, go to its buttons to choose one
proc Gallery::Activate { w } {
    variable data
    set item [GetItem $w $data($w,selected)]
    if { $item eq "" } { return }
    set actions [GetValue $item actions]
    if { [llength $actions] == 1 } {
        # after idle: the action can destroy this window
        after idle [lindex $actions 0 1]
    } elseif { [llength $actions] > 1 } {
        focus $w.info.buttons.b0
    }
}

proc Gallery::FocusCards { w } {
    variable data
    focus $w.cards.c
    if { $data($w,selected) eq "" } { Move $w Home }
}

proc Gallery::Move { w key } {
    variable data
    set cards $data($w,cards)
    if { [llength $cards] == 0 } { return }
    set current [lsearch -exact -index 0 $cards $data($w,selected)]
    set last [expr {[llength $cards] - 1}]
    if { $current == -1 || $key eq "Home" } {
        set next 0
    } elseif { $key eq "End" } {
        set next $last
    } elseif { $key eq "Left" } {
        set next [expr {max(0, $current - 1)}]
    } elseif { $key eq "Right" } {
        set next [expr {min($last, $current + 1)}]
    } else {
        # The nearest card of the next (or previous) row
        lassign [lindex $cards $current] id x y
        set next $current
        set best ""
        set index 0
        foreach card $cards {
            lassign $card id card_x card_y
            set distance [expr {$key eq "Down" ? $card_y - $y : $y - $card_y}]
            if { $distance > 0 } {
                set value [expr {$distance*10000 + abs($card_x - $x)}]
                if { $best eq "" || $value < $best } { set best $value; set next $index }
            }
            incr index
        }
    }
    Select $w [lindex $cards $next 0]
    See $w [lindex $cards $next]
}

# Scroll to see the card
proc Gallery::See { w card } {
    set c $w.cards.c
    lassign $card id x1 y1 x2 y2
    set total [lindex [$c cget -scrollregion] 3]
    set top [$c canvasy 0]
    set height [winfo height $c]
    if { $y1 < $top } {
        $c yview moveto [expr {double($y1 - 40)/$total}]
    } elseif { $y2 > $top + $height } {
        $c yview moveto [expr {double($y2 - $height + 40)/$total}]
    }
}

# ---------------------------------------------------------------- window

# Window with the size that the user left the last time or, the first time, the given one in the center of GiD
proc Gallery::OpenWindow { w title geometry_name width height } {
    set is_new [expr {![info exists ::GidPriv($geometry_name)]}]
    InitWindow $w $title $geometry_name "" "" 0 1
    # GiD does not create windows while they are disabled (batch, or a command of an automation client)
    if { ![winfo exists $w] } { return 0 }
    set unit [font measure NormalFont 0]
    set line [font metrics NormalFont -linespace]
    set width [expr {min($width*$unit, [winfo screenwidth $w] - 80)}]
    set height [expr {min($height*$line, [winfo screenheight $w] - 120)}]
    if { $is_new } {
        set x [expr {[winfo rootx .gid] + ([winfo width .gid] - $width)/2}]
        set y [expr {[winfo rooty .gid] + ([winfo height .gid] - $height)/2}]
        wm geometry $w ${width}x${height}+[expr {max(0, $x)}]+[expr {max(0, $y)}]
    }
    wm minsize $w [expr {min($width, 105*$unit)}] [expr {min($height, 20*$line)}]
    return 1
}
