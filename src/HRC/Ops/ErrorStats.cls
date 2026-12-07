/// Error statistics for the interoperability production (implements Community Idea DPI-I-772,
/// "Add an error stats visualizer (graph, dashboard or KPI) to production interface":
/// https://ideas.intersystems.com/ideas/DPI-I-772).
/// <p>Instead of opening errors one by one in the Event Log, errors are grouped by <b>error type</b>:
/// the error text with the values taken out (numbers, quoted values, ids), so 300 errors of the same
/// kind become one row with a count, the share of all errors, first and last time seen, the
/// component, one example and a link to its Visual Trace. Error rate per component is errors /
/// messages handled in the same time window.</p>
/// <p>The same grouping feeds the IRIS BI cube <class>HRC.Cube.ProductionErrors</class> and the SCO
/// KPI <b>HRC_ProductionErrors</b>.</p>
Class HRC.Ops.ErrorStats
{

/// Event Log type of errors (Ens.DataType.LogType).
Parameter ERRORTYPE = 2;

/// Error text without the values, so errors of the same kind group together.
/// <example>write ##class(HRC.Ops.ErrorStats).Signature("Rejected sensor line 12: relativeHumidity 130 out of range (0-100)")</example>
ClassMethod Signature(text As %String) As %String
{
    set t = $zstrip($piece($get(text), $char(10)), "<>WC")
    // drop the stack part some status texts carry ("ERROR <Ens>ErrException: ... -- logged as ...")
    set t = $piece(t, " -- logged as", 1)
    // unwrap a status thrown as an exception: "ERROR #5002: ObjectScript error: <THROW>x+1^Cls.1 *%Exception.StatusException ERROR #7208: ..."
    set t = ##class(%Regex.Matcher).%New("ERROR #5002: ObjectScript error: <THROW>\S+ \*%Exception\.StatusException ", t).ReplaceAll("")
    // quoted values and values in parentheses
    set t = ..ReplaceDelimited(t, "'", "'", "'…'")
    set t = ..ReplaceDelimited(t, """", """", """…""")
    set t = ..ReplaceDelimited(t, "(", ")", "(…)")
    // long hex / uuid-like ids and numbers
    set out = "", i = 1, len = $length(t)
    while i <= len {
        set c = $extract(t, i)
        if c?1N {
            set j = i
            // a number, with decimals, ranges, dates and times ("." only when a digit follows)
            while (j <= len) && (($extract(t, j)?1N) || (($extract(t, j)?1(1"-",1":",1".")) && ($extract(t, j + 1)?1N))) { set j = j + 1 }
            set out = out_"#", i = j
            continue
        }
        set out = out_c, i = i + 1
    }
    set out = $zstrip(out, "<>=W")
    quit $extract(out, 1, 150)
}

ClassMethod ReplaceDelimited(t As %String, open As %String, close As %String, with As %String) As %String [ Internal ]
{
    set out = "", rest = t
    while rest [ open {
        set before = $piece(rest, open, 1), after = $extract(rest, $length(before) + $length(open) + 1, *)
        if after '[ close { quit }
        set out = out_before_with
        set rest = $extract(after, $find(after, close), *)
    }
    quit out_rest
}

/// UTC timestamp <var>hours</var> ago, in ODBC format (Event Log and message headers store UTC).
ClassMethod Since(hours As %Numeric) As %String
{
    set now = $ztimestamp, secs = (+now * 86400) + $piece(now, ",", 2) - (hours * 3600)
    quit $zdatetime((secs \ 86400)_","_(secs # 86400 \ 1), 3)
}

/// Error statistics of the last <var>hours</var> hours.
ClassMethod Summary(hours As %Numeric = 168, maxTypes As %Integer = 15) As %DynamicObject
{
    set since = ..Since(hours), nsLower = $zconvert($namespace, "L")
    set out = {"windowHours":(+hours), "since":(since), "timeZone":"UTC", "totalErrors":0, "totalMessages":0,
               "components":[], "errorTypes":[], "timeline":[],
               "idea":"https://ideas.intersystems.com/ideas/DPI-I-772"}

    // errors in the Event Log
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, %EXACT(ConfigName) AS ConfigName, Text, TimeLogged, SessionId FROM Ens_Util.Log WHERE Type = ? AND TimeLogged >= ? ORDER BY ID", ..#ERRORTYPE, since)
    if rs.%SQLCODE < 0 quit {"error":(rs.%Message)}
    kill byType, byComp, byHour
    while rs.%Next() {
        set comp = rs.%Get("ConfigName") set:comp="" comp = "(no component)"
        set sig = ..Signature(rs.%Get("Text")), key = comp_$char(1)_sig, time = rs.%Get("TimeLogged")
        set out.totalErrors = out.totalErrors + 1
        set byComp(comp) = $get(byComp(comp)) + 1, byComp(comp, "types", sig) = ""
        set byHour($extract(time, 1, 13)) = $get(byHour($extract(time, 1, 13))) + 1
        if '$data(byType(key)) {
            set byType(key) = 0, byType(key, "first") = time
            set byType(key, "example") = $extract(rs.%Get("Text"), 1, 400), byType(key, "session") = rs.%Get("SessionId"), byType(key, "logId") = rs.%Get("ID")
        }
        set byType(key) = byType(key) + 1, byType(key, "last") = time
    }

    // messages handled per component in the same window (received, or sent by services)
    kill msgs
    set sql = "SELECT %EXACT(TargetConfigName) AS Target, %EXACT(SourceConfigName) AS Source, COUNT(*) AS N FROM Ens.MessageHeader WHERE TimeCreated >= ? GROUP BY %EXACT(TargetConfigName), %EXACT(SourceConfigName)"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, since)
    while rs.%Next() {
        set n = rs.%Get("N"), out.totalMessages = out.totalMessages + n
        set:rs.%Get("Target")'="" msgs("in", rs.%Get("Target")) = $get(msgs("in", rs.%Get("Target"))) + n
        set:rs.%Get("Source")'="" msgs("out", rs.%Get("Source")) = $get(msgs("out", rs.%Get("Source"))) + n
    }

    // components, worst first
    kill rank
    set comp = ""
    for { set comp = $order(byComp(comp)) quit:comp=""  set rank(-byComp(comp), comp) = "" }
    set c = ""
    for { set c = $order(rank(c)) quit:c=""
        set comp = ""
        for { set comp = $order(rank(c, comp)) quit:comp=""
            set handled = +$get(msgs("in", comp))
            set:handled=0 handled = +$get(msgs("out", comp))
            set types = 0, s = "" for { set s = $order(byComp(comp, "types", s)) quit:s=""  set types = types + 1 }
            do out.components.%Push({"component":(comp), "errors":(byComp(comp)), "errorTypes":(types), "messages":(+handled),
                "errorRatePct":($select(handled>0:$fnumber(byComp(comp) / handled * 100, "", 1), 1:""))})
        }
    }

    // error types, most frequent first
    kill rank
    set key = "", allTypes = 0
    for { set key = $order(byType(key)) quit:key=""  set rank(-byType(key), key) = "", allTypes = allTypes + 1 }
    set c = "", n = 0
    for { set c = $order(rank(c)) quit:c=""
        set key = ""
        for { set key = $order(rank(c, key)) quit:key=""
            quit:n>=maxTypes
            set n = n + 1
            set session = byType(key, "session")
            do out.errorTypes.%Push({"errorType":($piece(key, $char(1), 2)), "component":($piece(key, $char(1), 1)), "count":(byType(key)),
                "pctOfErrors":($fnumber(byType(key) / out.totalErrors * 100, "", 1)),
                "firstSeen":(byType(key, "first")), "lastSeen":(byType(key, "last")), "example":(byType(key, "example")),
                "sessionId":(session),
                "visualTrace":($select(session'="":"/csp/"_nsLower_"/EnsPortal.VisualTrace.zen?SESSIONID="_session, 1:"")),
                "eventLog":("/csp/"_nsLower_"/EnsPortal.EventLog.zen")})
        }
    }
    set out.moreErrorTypes = allTypes - n

    set h = ""
    for { set h = $order(byHour(h)) quit:h=""  do out.timeline.%Push({"hour":(h_":00"), "errors":(byHour(h))}) }
    set out.errorRatePct = $select(out.totalMessages>0:$fnumber(out.totalErrors / out.totalMessages * 100, "", 2), 1:"")
    quit out
}

/// Rebuild the errors cube when it is older than <var>maxAgeSeconds</var> (the Event Log has no
/// DSTIME, so the cube is refreshed by rebuilding; it only holds error entries and builds in a moment).
ClassMethod RefreshCube(maxAgeSeconds As %Integer = 600) As %String
{
    set last = $get(^HRC.Ops("errorsCubeBuilt"))
    if (last '= "") && ($system.SQL.Functions.DATEDIFF("s", last, $zdatetime($horolog, 3)) < maxAgeSeconds) quit "fresh"
    set ^HRC.Ops("errorsCubeBuilt") = $zdatetime($horolog, 3)
    set sc = ##class(%DeepSee.Utils).%BuildCube("HRCProductionErrors", 0, 0)
    quit $select($$$ISOK(sc):"built", 1:$system.Status.GetErrorText(sc))
}

/// For the morning briefing: one line about the data pipeline.
ClassMethod Headline(hours As %Numeric = 24) As %DynamicObject
{
    set s = ..Summary(hours, 3)
    quit {"windowHours":(+hours), "errors":(s.totalErrors), "messages":(s.totalMessages), "errorRatePct":(s.errorRatePct),
          "topErrorType":($select(s.errorTypes.%Size():s.errorTypes.%Get(0), 1:""))}
}

}
