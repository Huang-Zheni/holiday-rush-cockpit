/// Ticking off the cockpit's list. An action that came from an SCO Issue (the humidity alerts)
/// closes that Issue in SCO Issue Management when it is ticked, with a resolution note, and
/// reopens it when the tick is taken back. Other actions are only logged for the day.
Class HRC.Actions
{

ClassMethod Key(area As %String, ref As %String, title As %String = "") As %String
{
    quit $extract(area_"|"_$select(ref'="":ref, 1:title), 1, 250)
}

/// Mark an action done (or not done) today.
ClassMethod Mark(area As %String, ref As %String, title As %String, done As %Boolean) As %DynamicObject
{
    set key = ..Key(area, ref, title), today = +$horolog
    set out = {"key":(key), "done":(''done)}
    set log = ##class(HRC.Data.ActionLog).DayKeyOpen(today, key)
    if done {
        if '$isobject(log) { set log = ##class(HRC.Data.ActionLog).%New(), log.day = today, log.actionKey = key }
        set log.area = area, log.title = $extract(title, 1, 500), log.ref = ref, log.doneAt = $zdatetime($horolog, 3)
        if ref?1"HRC-HUM".E { set r = ..SetIssue(ref, 1) if r = "closed" { set log.issueClosed = ref } set out.issue = ref, out.issueStatus = r }
        set sc = log.%Save()
        if $$$ISERR(sc) set out.error = $system.Status.GetErrorText(sc)
    } else {
        if $isobject(log) {
            if log.issueClosed '= "" { set out.issue = log.issueClosed, out.issueStatus = ..SetIssue(log.issueClosed, 0) }
            set id = log.%Id() kill log
            do ##class(HRC.Data.ActionLog).%DeleteId(id)
        }
    }
    quit out
}

/// Close or reopen an SCO Issue. Returns "closed", "open" or the reason it could not be changed.
ClassMethod SetIssue(uid As %String, close As %Boolean) As %String
{
    set issue = ##class(HRC.Weather.Alerts).IssueOpen(uid)
    quit:'$isobject(issue) "not found"
    if close {
        set issue.status = "closed", issue.resolutionNote = "Handled on the warehouse floor; ticked off in the Holiday Rush Cockpit."
        set issue.resolutionUser = $username
        try { set issue.closeTime = $zdatetime($horolog, 3) } catch e { }
    } else {
        set issue.status = "open", issue.resolutionNote = "", issue.resolutionUser = "", issue.closeTime = ""
    }
    set sc = issue.%Save()
    if $$$ISERR(sc) && close {
        // some SCO versions validate closeTime differently: closing matters more than the timestamp
        set issue.closeTime = "", sc = issue.%Save()
    }
    quit $select($$$ISOK(sc):$select(close:"closed", 1:"open"), 1:$system.Status.GetErrorText(sc))
}

/// Add "key" and "done" to today's actions, and append what was already handled today but is no
/// longer on the list (a closed humidity issue drops out of the open issues).
ClassMethod Apply(actions As %DynamicArray) As %DynamicArray
{
    set today = +$horolog
    kill seen
    set it = actions.%GetIterator()
    while it.%GetNext(, .a) {
        set a.key = ..Key(a.area, a.ref, a.title), seen(a.key) = ""
        set log = ##class(HRC.Data.ActionLog).DayKeyOpen(today, a.key)
        set a.done = $isobject(log), a.closesIssue = (a.ref?1"HRC-HUM".E)
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT actionKey, area, title, ref, doneAt, issueClosed FROM HRC_Data.ActionLog WHERE day = ? ORDER BY doneAt", today)
    while rs.%Next() {
        continue:$data(seen(rs.%Get("actionKey")))
        do actions.%Push({"priority":"low", "area":(rs.%Get("area")), "title":(rs.%Get("title")), "detail":"", "ref":(rs.%Get("ref")),
            "key":(rs.%Get("actionKey")), "done":true, "closesIssue":(rs.%Get("issueClosed")'=""), "handledAt":(rs.%Get("doneAt"))})
    }
    quit actions
}

}
