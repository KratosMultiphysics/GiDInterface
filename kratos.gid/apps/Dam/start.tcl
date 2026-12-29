namespace eval ::Dam {
    Kratos::AddNamespace [namespace current]
    # Variable declaration
    variable dir
    variable _app

    proc GetAttribute {name} {variable _app; return [$_app getProperty $name]}
    proc GetUniqueName {name} {variable _app; return [$_app getUniqueName $name]}
    proc GetWriteProperty {name} {variable _app; return [$_app getWriteProperty $name]}
}

proc ::Dam::Init { app } {
    # Variable initialization
    variable dir
    variable _app
    
    set dir [apps::getMyDir "Dam"] 
    set _app $app

    ::Dam::xml::Init
    ::Dam::write::Init
    if {![info exists ::Dam::events_registered]} {
        set ::Dam::events_registered 1
        catch {GiD_RegisterEvent GiD_Event_AfterCreateGroup ::Dam::Event_AfterCreateGroup PROBLEMTYPE Kratos}
        catch {GiD_RegisterEvent GiD_Event_AfterDeleteGroup ::Dam::Event_AfterDeleteGroup PROBLEMTYPE Kratos}
    }
    catch {::Dam::InstallRenameHook}
}

proc ::Dam::InstallRenameHook { } {
    if {[info procs ::Dam::_OriginalRenameIntervalGroup] ne ""} {return}
    if {[info procs ::spdAux::RenameIntervalGroup] eq ""} {return}
    rename ::spdAux::RenameIntervalGroup ::Dam::_OriginalRenameIntervalGroup
    proc ::spdAux::RenameIntervalGroup { oldname newname } {
        set code [catch             {::Dam::_OriginalRenameIntervalGroup $oldname $newname}             result options]
        catch {apps::ExecuteOnCurrentApp AfterRenameGroup $oldname $newname}
        if {$code} {return -options $options $result}
        return $result
    }
}

proc ::Dam::LoadModelEvent { filespd } {
    # Existing projects saved before the dynamic uplift selector existed keep
    # their stored joint group value; refresh only the selector options.
    catch {::Dam::write::RefreshUpliftJointGroupSelectors}
}

proc ::Dam::AfterRenameGroup { oldname newname } {
    catch {::Dam::write::HandleUpliftJointGroupRename $oldname $newname}
}

proc ::Dam::AfterCreateGroup { name } {
    catch {::Dam::write::RefreshUpliftJointGroupSelectors}
    catch {spdAux::RequestRefresh}
}

proc ::Dam::AfterDeleteGroup { name } {
    catch {::Dam::write::RefreshUpliftJointGroupSelectors}
    catch {spdAux::RequestRefresh}
}

proc ::Dam::Event_AfterCreateGroup { name } {
    if {[catch {apps::getActiveAppId} active_app] ||
            [string tolower $active_app] ne "dam"} {return}
    catch {::Dam::AfterCreateGroup $name}
}

proc ::Dam::Event_AfterDeleteGroup { name } {
    if {[catch {apps::getActiveAppId} active_app] ||
            [string tolower $active_app] ne "dam"} {return}
    catch {::Dam::AfterDeleteGroup $name}
}
