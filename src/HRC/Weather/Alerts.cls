/// Humidity alert rules. Turns readings into SCO issues (Issue Management) that tell Sam
/// what is at risk and what to do, before the cookies go stale.
/// <ul>
/// <li><b>Zone alert</b>: a warehouse zone sensor reads at or above the alert level
/// (default 75% RH). One issue per zone per day.</li>
/// <li><b>Damp-weather warning</b>: the outdoor forecast stays at or above 90% RH for 6 hours
/// or more on a coming day. Damp outdoor air gets into the drafty zones (loading dock first),
/// so Sam gets a heads-up the day before. One issue per forecast day.</li>
/// </ul>
Class HRC.Weather.Alerts
{

/// Product categories that suffer from humidity (go stale or sticky).
Parameter SENSITIVECATEGORIES = "Cookies,Candy,Snacks";

/// Outdoor forecast level and duration (hours) for the damp-weather warning.
Parameter FORECASTLEVEL = 90;

Parameter FORECASTHOURS = 6;

/// Called by the pipeline for each stored reading. Returns a short text of what happened.
ClassMethod Evaluate(readingId As %String) As %String
{
    set r = ##class(HRC.Data.HumidityReading).%OpenId(readingId)
    quit:'$isobject(r) ""
    quit:r.relativeHumidity="" ""
    if r.zone '= "Outdoor" {
        quit:r.relativeHumidity<##class(HRC.Util.Config).HumidityAlert() ""
        quit ..RaiseZoneAlert(r)
    }
    if r.isForecast && (r.relativeHumidity >= ..#FORECASTLEVEL) {
        quit ..CheckForecast(r.locationId, $piece(r.readingTime, " ", 1))
    }
    quit ""
}

ClassMethod RaiseZoneAlert(r As HRC.Data.HumidityReading) As %String
{
    set day = $piece(r.readingTime, " ", 1)
    set uid = "HRC-HUM-"_$zconvert($translate(r.zone, " &/", "---"), "U")_"-"_$translate(day, "-")
    // keep the worst reading of the day on the issue
    set existing = ..IssueOpen(uid)
    if $isobject(existing) {
        set data = ..ParseData(existing.issueData)
        if r.relativeHumidity <= +data.peakHumidity quit "zone alert already open ("_uid_")"
        set data.peakHumidity = r.relativeHumidity, data.peakTime = r.readingTime
        set existing.issueData = data.%ToJSON()
        set existing.description = ..ZoneDescription(r)
        set existing.severity = ..Severity(r.relativeHumidity)
        set sc = existing.%Save()
        quit:$$$ISERR(sc) "zone alert update failed ("_uid_"): "_$system.Status.GetErrorText(sc)
        quit "zone alert updated ("_uid_")"
    }
    set data = {"rule":"zone", "zone":(r.zone), "peakHumidity":(r.relativeHumidity), "peakTime":(r.readingTime),
                "alertLevel":(##class(HRC.Util.Config).HumidityAlert())}
    quit ..CreateIssue(uid, ..ZoneDescription(r), r.locationId, r.zone, ..Severity(r.relativeHumidity), 1, data)
}

/// SCO issue descriptions hold 128 characters: say what and where; the advice is in <method>Advice</method>.
ClassMethod ZoneDescription(r As HRC.Data.HumidityReading) As %String
{
    quit $extract("Humidity "_$fnumber(r.relativeHumidity, "", 0)_"% in "_r.zone_" on "_..DayName($piece(r.readingTime, " "))_" at "_$extract(r.readingTime, 12, 16)_". Move soft goods away, close dock doors, run dehumidifier.", 1, 128)
}

/// What Sam should do about a humidity issue (shown on the dashboard).
ClassMethod Advice(rule As %String, zone As %String, locationId As %String) As %String
{
    set stock = ..AtRiskStock(locationId), parts = "", it = stock.%GetIterator()
    while it.%GetNext(, .s) { set parts = parts_$select(parts="":"", 1:", ")_s.itemName_" ("_s.quantity_")" }
    if rule = "forecast" {
        set txt = "Damp outdoor air gets into the drafty zones first. Before the weather turns: move cookies, gingerbread and candy canes off the loading dock, keep dock doors closed between loads and pre-run the dehumidifier."
    } else {
        set txt = "Move humidity-sensitive stock out of "_zone_", close the dock doors between loads and run the dehumidifier until the zone is back under "_##class(HRC.Util.Config).HumidityWatch()_"%."
    }
    quit txt_$select(parts'="":" Most exposed stock in the warehouse: "_parts_".", 1:"")
}

/// Damp-weather warning when the outdoor forecast for <var>day</var> has enough hours at or above the level.
/// "Sun Dec 6" for an ODBC date.
ClassMethod DayName(day As %String) As %String
{
    set h = $zdateh($piece(day, " "), 3, , , , , , , "")
    quit:h="" day
    quit $piece("Thu,Fri,Sat,Sun,Mon,Tue,Wed", ",", h # 7 + 1)_" "_$piece("Jan,Feb,Mar,Apr,May,Jun,Jul,Aug,Sep,Oct,Nov,Dec", ",", +$piece(day, "-", 2))_" "_+$piece($piece(day, " "), "-", 3)
}

/// Close damp-weather warnings whose day has passed: the weather came and went, nothing left to do.
/// Returns the number of issues closed.
ClassMethod RetirePastForecasts() As %Integer
{
    set today = $translate($zdate($horolog, 3), "-"), n = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Issue WHERE issueCategory = 'Humidity' AND uid %STARTSWITH 'HRC-HUMFC-' AND (status IS NULL OR status <> 'closed')")
    while rs.%Next() {
        set uid = rs.%Get("uid")
        continue:$piece(uid, "-", 3)>=today
        set:..CloseIssue(uid, "The forecast day has passed.")'="" n = n + 1
    }
    quit n
}

ClassMethod CheckForecast(locationId As %String, day As %String) As %String
{
    set from = day_" 00:00:00", to = day_" 23:59:59", level = ..#FORECASTLEVEL
    &sql(SELECT COUNT(*), MAX(relativeHumidity) INTO :hours, :peak FROM HRC_Data.HumidityReading
         WHERE locationId = :locationId AND zone = 'Outdoor' AND isForecast = 1
           AND readingTime >= :from AND readingTime <= :to AND relativeHumidity >= :level)
    quit:(SQLCODE'=0)||(hours<..#FORECASTHOURS) ""
    set uid = "HRC-HUMFC-"_$translate(day, "-")
    quit:$isobject(..IssueOpen(uid)) "damp-weather warning already open ("_uid_")"
    set desc = $extract("Damp weather on "_..DayName(day)_": outdoor humidity "_level_"%+ for "_hours_" h, peak "_$fnumber(peak, "", 0)_"%. Protect soft goods at the dock.", 1, 128)
    set data = {"rule":"forecast", "day":(day), "hoursAboveLevel":(hours), "peakHumidity":(peak), "level":(level)}
    quit ..CreateIssue(uid, desc, locationId, "Outdoor forecast", 3, 2, data)
}

/// Humidity-sensitive stock in the warehouse, largest quantities first (top 5).
ClassMethod AtRiskStock(locationId As %String) As %DynamicArray
{
    set out = []
    set sql = "SELECT TOP 5 %EXACT(p.uid) AS uid, %EXACT(p.name) AS name, %EXACT(p.productCategory) AS productCategory, SUM(i.quantity) AS qty FROM SC_Data.ProductInventory i "_
              "JOIN SC_Data.Product p ON p.uid = i.productId WHERE i.siteLocationId = ? AND i.quantity > 0 "_
              "AND p.productCategory %INLIST ? GROUP BY %EXACT(p.uid), %EXACT(p.name), %EXACT(p.productCategory) ORDER BY qty DESC"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, locationId, $listfromstring(..#SENSITIVECATEGORIES))
    while rs.%Next() {
        do out.%Push({"item":(rs.%Get("uid")), "itemName":(rs.%Get("name")), "category":(rs.%Get("productCategory")), "quantity":(+rs.%Get("qty"))})
    }
    quit out
}

/// 1 = critical (85%+), 2 = high.
ClassMethod Severity(rh As %Numeric) As %Integer
{
    quit $select(rh >= 85:1, 1:2)
}

/// Create the issue through SCO's issue API (SC.Core.API.Data.IssueApiImpl); fall back to a direct save.
ClassMethod CreateIssue(uid As %String, description As %String, locationId As %String, region As %String, severity As %Integer, urgency As %Integer, data As %DynamicObject) As %String
{
    set body = {
        "uid": (uid), "description": (description),
        "issueCategory": "Humidity", "issueRegion": (region),
        "triggerType": "KPI", "triggerObjectId": "HRC_WarehouseHumidity",
        "impactedObjectType": "Location", "impactedObjectId": (locationId),
        "status": "open", "severity": (severity), "urgency": (urgency),
        "source": "Holiday Rush Cockpit", "issueData": (data.%ToJSON())
    }
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set r = ##class(SC.Core.API.Data.IssueApiImpl).CreateIssue(body)
    } catch e {
        set err = e.DisplayString()
    }
    if $isobject(..IssueOpen(uid)) quit "issue "_uid_" created (SCO issue API)"
    // fallback
    set issue = ##class(SC.Data.Issue).%New()
    set issue.uid = uid, issue.description = description, issue.issueCategory = "Humidity", issue.issueRegion = region
    set issue.triggerType = "KPI", issue.triggerObjectId = "HRC_WarehouseHumidity"
    set issue.impactedObjectType = "Location", issue.impactedObjectId = locationId
    set issue.status = "open", issue.severity = severity, issue.urgency = urgency
    set issue.source = "Holiday Rush Cockpit", issue.issueData = data.%ToJSON()
    set sc = issue.%Save()
    quit $select($$$ISOK(sc):"issue "_uid_" created (direct)", 1:"issue "_uid_" failed: "_$system.Status.GetErrorText(sc)_" "_$get(err))
}

/// Open (not closed) issue with this uid, or "".
/// Close an SCO Issue with a comment, through SCO's Issue Management API
/// (<class>SC.Core.API.KPI.IssueApiImpl</class>, the same call as POST /api/SC/scbi/v1/closeissue/{uid}),
/// and read the issue back to be sure it is closed. Only if that is not possible (an SCO version
/// without the API) is the issue closed by saving it directly.
/// Returns "SCO issue API", "direct save", or "" when the issue could not be closed.
ClassMethod CloseIssue(uid As %String, comment As %String) As %String
{
    set how = ""
    try {
        do ..ApiClose(uid, $extract(comment, 1, 400))
        // read the status from the table, not from an object that may still be in memory
        &sql(SELECT status INTO :st FROM SC_Data.Issue WHERE uid = :uid)
        set:(SQLCODE=0)&&(st="closed") how = "SCO issue API"
    } catch e { }
    quit:how'="" how
    set issue = ..IssueOpen(uid)
    quit:'$isobject(issue) ""
    set issue.status = "closed", issue.resolutionNote = $extract(comment, 1, 400), issue.resolutionUser = $username
    try { set issue.closeTime = $zdatetime($horolog, 3) } catch e { }
    set sc = issue.%Save()
    // some SCO versions validate closeTime differently: closing matters more than the timestamp
    set:$$$ISERR(sc) issue.closeTime = "", sc = issue.%Save()
    quit $select($$$ISOK(sc):"direct save", 1:"")
}

/// SCO's close-issue call. Outside a web request it gets its own request and response objects;
/// inside one (ticking from the page) the page's HTTP status is kept as it was.
/// SCO keeps the comment as the resolution note (it must stay under 512 characters).
ClassMethod ApiClose(uid As %String, comment As %String) [ Internal ]
{
    set hadResponse = $isobject($get(%response))
    if hadResponse {
        set status0 = %response.Status
    } else {
        new %request, %response
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
    }
    do ##class(SC.Core.API.KPI.IssueApiImpl).CloseIssue(uid, {"comment":(comment)}, .code)
    set:hadResponse %response.Status = status0
}

ClassMethod IssueOpen(uid As %String) As SC.Data.Issue
{
    &sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
    quit:SQLCODE'=0 ""
    quit ##class(SC.Data.Issue).%OpenId(id)
}

ClassMethod ParseData(json As %String) As %DynamicObject
{
    try { set d = {}.%FromJSON(json) } catch { set d = {} }
    quit d
}

/// Open humidity issues, newest first (for the dashboard).
ClassMethod OpenIssues(max As %Integer = 20) As %DynamicArray
{
    set out = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP ? uid, description, issueRegion, severity, status, recordCreatedTime, issueData FROM SC_Data.Issue WHERE issueCategory = 'Humidity' AND (status IS NULL OR status <> 'closed') ORDER BY recordCreatedTime DESC, ID DESC", max)
    while rs.%Next() {
        do out.%Push({"uid":(rs.%Get("uid")), "description":(rs.%Get("description")), "zone":(rs.%Get("issueRegion")),
                      "severity":(+rs.%Get("severity")), "status":(rs.%Get("status")), "created":(rs.%Get("recordCreatedTime")),
                      "data":(..ParseData(rs.%Get("issueData"))), "zoneOrForecast":(rs.%Get("issueRegion")),
                      "advice":(..Advice(..ParseData(rs.%Get("issueData"))."rule", rs.%Get("issueRegion"), ##class(HRC.Util.Config).Warehouse()))})
    }
    quit out
}

}
