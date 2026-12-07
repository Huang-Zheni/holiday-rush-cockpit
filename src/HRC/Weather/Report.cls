/// Humidity view for the dashboard and the API, and an on-demand poll.
Class HRC.Weather.Report
{

/// Latest reading per zone, the max per zone over the last <var>days</var>, the outdoor
/// forecast (next 72h) and the open humidity issues.
ClassMethod Summary(days As %Integer = 3) As %DynamicObject
{
    set loc = ##class(HRC.Util.Config).Warehouse()
    set zones = [], rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT %EXACT(zone) FROM HRC_Data.HumidityReading WHERE locationId = ? AND isForecast = 0", loc)
    while rs.%Next() {
        set z = rs.%GetData(1)
        set last = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 readingTime, relativeHumidity, temperature, source FROM HRC_Data.HumidityReading WHERE locationId = ? AND zone = ? AND isForecast = 0 ORDER BY readingTime DESC", loc, z)
        continue:'last.%Next()
        set lastTime = last.%Get("readingTime")
        set fromT = $zdatetime(($zdatetimeh(lastTime, 3) - days)_","_$piece($zdatetimeh(lastTime, 3), ",", 2), 3)
        set mx = ##class(%SQL.Statement).%ExecDirect(, "SELECT MAX(relativeHumidity), SUM(CASE WHEN relativeHumidity >= ? THEN 1 ELSE 0 END) FROM HRC_Data.HumidityReading WHERE locationId = ? AND zone = ? AND isForecast = 0 AND readingTime >= ?", ##class(HRC.Util.Config).HumidityAlert(), loc, z, fromT)
        do mx.%Next()
        do zones.%Push({"zone":(z), "lastReading":(lastTime), "relativeHumidity":(+last.%Get("relativeHumidity")),
                        "temperature":(last.%Get("temperature")), "source":(last.%Get("source")),
                        "maxLastDays":(+mx.%GetData(1)), "hoursAboveAlertLastDays":(+mx.%GetData(2)),
                        "level":(..Level(last.%Get("relativeHumidity"))), "series":(..Series(loc, z, fromT))})
    }
    set forecast = [], rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT readingTime, relativeHumidity, temperature, source FROM HRC_Data.HumidityReading WHERE locationId = ? AND zone = 'Outdoor' AND isForecast = 1 ORDER BY readingTime", loc)
    while rs.%Next() && (forecast.%Size() < 96) {
        do forecast.%Push({"time":(rs.%Get("readingTime")), "rh":(+rs.%Get("relativeHumidity")), "t":(rs.%Get("temperature")), "source":(rs.%Get("source"))})
    }
    quit {
        "location": (loc), "watchLevel": (##class(HRC.Util.Config).HumidityWatch()), "alertLevel": (##class(HRC.Util.Config).HumidityAlert()),
        "zones": (zones), "outdoorForecast": (forecast), "openIssues": (##class(HRC.Weather.Alerts).OpenIssues())
    }
}

/// Hourly series for one zone since <var>fromT</var> (for sparklines).
ClassMethod Series(loc As %String, zone As %String, fromT As %String) As %DynamicArray
{
    set out = [], rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT readingTime, relativeHumidity FROM HRC_Data.HumidityReading WHERE locationId = ? AND zone = ? AND isForecast = 0 AND readingTime >= ? ORDER BY readingTime", loc, zone, fromT)
    while rs.%Next() { do out.%Push([(rs.%GetData(1)), (+rs.%GetData(2))]) }
    quit out
}

/// "ok", "watch" or "alert".
ClassMethod Level(rh As %Numeric) As %String
{
    quit:rh="" "unknown"
    quit:rh>=##class(HRC.Util.Config).HumidityAlert() "alert"
    quit:rh>=##class(HRC.Util.Config).HumidityWatch() "watch"
    quit "ok"
}

/// Ask the running production's weather service to poll now; if the production is not
/// running, run the same pipeline steps in this process.
ClassMethod PollNow() As %DynamicObject
{
    set res = {}
    try {
        set sc = ##class(Ens.Director).CreateBusinessService("HRC Weather Service", .svc)
        if $$$ISOK(sc) && $isobject(svc) {
            set res.sent = svc.Poll(.source), res.source = source, res.via = "production"
            quit
        }
        set res.productionError = $system.Status.GetErrorText(sc)
    } catch e {
        set res.productionError = e.DisplayString()
    }
    if res.via = "" {
        set r = ..IngestDirect(##class(HRC.Util.Config).Warehouse())
        set res.sent = r.readings, res.source = r.source, res.via = "direct", res.alerts = r.alerts
    }
    quit res
}

/// Fetch the weather and run DTL + store + alert rules in-process (used by the installer
/// and when the production is not running).
ClassMethod IngestDirect(locationId As %String, mode As %String = "live") As %DynamicObject
{
    set json = ##class(HRC.Weather.Service).Fetch(locationId, mode, 2, 4, .source)
    set arr = [].%FromJSON(json), it = arr.%GetIterator(), n = 0, alerts = []
    while it.%GetNext(, .p) {
        set msg = ##class(HRC.Weather.Msg.Reading).%New()
        set msg.locationId = locationId, msg.zone = "Outdoor", msg.readingTime = p.time
        set msg.relativeHumidity = p.rh, msg.temperature = p.t, msg.dewPoint = p.dp, msg.source = source, msg.isForecast = +p.forecast
        set a = ..Store(msg)
        if a '= "" do alerts.%Push(a)
        set n = n + 1
    }
    quit {"readings":(n), "source":(source), "alerts":(alerts)}
}

/// The body of the pipeline's business process: transform, upsert, evaluate.
ClassMethod Store(msg As HRC.Weather.Msg.Reading) As %String
{
    set t = ##class(HRC.Weather.DTL.ReadingToRecord).NormalizeTime(msg.readingTime)
    set target = ##class(HRC.Data.HumidityReading).OpenOrNew(msg.locationId, msg.zone, t, msg.source)
    $$$ThrowOnError(##class(HRC.Weather.DTL.ReadingToRecord).Transform(msg, .target))
    $$$ThrowOnError(target.%Save())
    quit ##class(HRC.Weather.Alerts).Evaluate(target.%Id())
}

/// Load a sensor CSV file directly (installer / offline use). Returns the number of readings.
ClassMethod LoadSensorFile(file As %String) As %DynamicObject
{
    set stream = ##class(%Stream.FileCharacter).%New()
    $$$ThrowOnError(stream.LinkToFile(file))
    set header = stream.ReadLine(), n = 0, bad = 0, alerts = []
    while 'stream.AtEnd {
        set line = $zstrip(stream.ReadLine(), "<>WC")
        continue:line=""
        set msg = ##class(HRC.Weather.SensorFileService).ParseLine(line)
        if '$isobject(msg) { set bad = bad + 1  continue }
        set a = ..Store(msg)
        if a '= "" do alerts.%Push(a)
        set n = n + 1
    }
    quit {"file":(file), "readings":(n), "skipped":(bad), "alerts":(alerts)}
}

}
