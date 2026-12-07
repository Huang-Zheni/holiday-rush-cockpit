/// REST API of the Holiday Rush Cockpit. Web application: <b>/api/holidayrush/v1</b>
/// <ul>
/// <li>GET  /lots/next?item=PART004[&amp;asOf=2026-12-11][&amp;minDays=21][&amp;location=LOC-WARE-001][&amp;qty=500] - Task 2</li>
/// <li>GET  /inventory/expiry - stock that is expired / expiring before it can ship</li>
/// <li>GET  /suppliers/performance - on-time delivery by supplier + open shipments at risk (Task 1)</li>
/// <li>GET  /humidity[?days=3] - readings by zone, outdoor forecast, open humidity issues (Task 3)</li>
/// <li>POST /humidity/poll - fetch the weather now (instead of waiting for the hourly poll)</li>
/// <li>GET  /sales/late, GET /sales/revenue - store orders that are late, revenue by basket</li>
/// <li>GET  /kpis[?expand=1] - every Holiday Rush KPI evaluated by SCO's Business KPI engine</li>
/// <li>GET  /briefing - everything Sam needs on Monday morning, with a ranked action list (Task 4)</li>
/// </ul>
Class HRC.API.REST Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 1;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/" Method="GET" Call="Info"/>
<Route Url="/lots/next" Method="GET" Call="NextLot"/>
<Route Url="/lots/next/:item" Method="GET" Call="NextLot"/>
<Route Url="/inventory/expiry" Method="GET" Call="ExpiryHealth"/>
<Route Url="/suppliers/performance" Method="GET" Call="SupplierPerformance"/>
<Route Url="/humidity" Method="GET" Call="Humidity"/>
<Route Url="/humidity/poll" Method="POST" Call="HumidityPoll"/>
<Route Url="/sales/late" Method="GET" Call="LateOrders"/>
<Route Url="/sales/revenue" Method="GET" Call="Revenue"/>
<Route Url="/kpis" Method="GET" Call="Kpis"/>
<Route Url="/ops/errors" Method="GET" Call="ProductionErrors"/>
<Route Url="/supply/readiness" Method="GET" Call="Readiness"/>
<Route Url="/supply/slack" Method="GET" Call="Slack"/>
<Route Url="/supply/impact" Method="GET" Call="Impact"/>
<Route Url="/supply/whatif" Method="GET" Call="WhatIf"/>
<Route Url="/actions/done" Method="POST" Call="ActionDone"/>
<Route Url="/selftest" Method="GET" Call="SelfTest"/>
<Route Url="/briefing" Method="GET" Call="Briefing"/>
</Routes>
}

ClassMethod Info() As %Status
{
    quit ..Send({
        "name": "Holiday Rush Cockpit", "asOf": (##class(HRC.Util.Config).AsOf()),
        "warehouse": (##class(HRC.Util.Config).Warehouse()),
        "endpoints": ["GET /lots/next?item=PART004", "GET /inventory/expiry", "GET /suppliers/performance",
                      "GET /humidity", "POST /humidity/poll", "GET /sales/late", "GET /sales/revenue", "GET /kpis", "GET /supply/readiness?days=21", "GET /supply/slack?stressDays=7", "GET /supply/impact?delayDays=7", "GET /supply/whatif?shipment=&delayDays=7&fraction=1", "GET /ops/errors?hours=168", "POST /actions/done", "GET /selftest", "GET /briefing"]
    })
}

ClassMethod NextLot(item As %String = "") As %Status
{
    set item = $select(item'="":item, 1:$get(%request.Data("item", 1)))
    if item = "" quit ..Send({"error":"Missing parameter: item (product uid such as PART004, or product name)"}, 400)
    set r = ##class(HRC.Lots.Picker).NextLot(item, $get(%request.Data("asOf", 1)), $get(%request.Data("minDays", 1)), $get(%request.Data("location", 1)), $get(%request.Data("qty", 1)))
    quit ..Send(r, $select(r.status'="":r.status, 1:200))
}

ClassMethod ExpiryHealth() As %Status
{
    quit ..Send(##class(HRC.Lots.Picker).ExpiryHealth($get(%request.Data("asOf", 1)), $get(%request.Data("minDays", 1)), $get(%request.Data("location", 1))))
}

ClassMethod SupplierPerformance() As %Status
{
    quit ..Send({
        "definition": "On time = delivered on or before the day the supplier committed to (requested day if no commitment). At risk = not delivered and ETA already after that day.",
        "suppliers": (##class(HRC.Suppliers.Performance).BySupplier()),
        "atRiskShipments": (##class(HRC.Suppliers.Performance).AtRiskShipments())
    })
}

ClassMethod Humidity() As %Status
{
    quit ..Send(##class(HRC.Weather.Report).Summary(+$get(%request.Data("days", 1), 3)))
}

/// Tick an action off today's list (or take the tick back). Body: {"area", "ref", "title", "done"}.
/// An action that came from an SCO Issue closes (or reopens) that Issue.
ClassMethod ActionDone() As %Status
{
    try { set body = {}.%FromJSON(%request.Content) } catch e { set body = "" }
    if '$isobject(body) || (body.area = "") || ((body.ref = "") && (body.title = "")) quit ..Send({"error":"Send a JSON body with area, ref or title, and done (true or false)"}, 400)
    quit ..Send(##class(HRC.Actions).Mark(body.area, body.ref, body.title, +body.done))
}

/// Run the test suite (HRC.Tests) and return the result, so "does it work on my machine" is one click.
ClassMethod SelfTest() As %Status
{
    set dir = ##class(%File).NormalizeDirectory(##class(%File).ManagerDirectory()_"holidayrush-selftest"), fails = ""
    // the checks print PASS / FAIL lines when run from a terminal; here only the JSON may be written
    new %HRCQuiet
    set %HRCQuiet = 1
    try {
        set fails = ##class(HRC.Tests).Run(dir)
    } catch e {
        set err = e.DisplayString()
    }
    if fails = "" quit ..Send({"error":("The tests did not finish: "_$get(err))}, 500)
    set stream = ##class(%Stream.FileCharacter).%New()
    do stream.LinkToFile(dir_"test-results.json")
    set stream.TranslateTable = "UTF8"
    set r = {}.%FromJSON(stream)
    set r.verdict = $select(r.fail=0:"all "_r.pass_" checks passed", 1:r.fail_" of "_(r.pass + r.fail)_" checks failed")
    quit ..Send(r)
}

ClassMethod HumidityPoll() As %Status
{
    quit ..Send(##class(HRC.Weather.Report).PollNow())
}

ClassMethod LateOrders() As %Status
{
    quit ..Send(##class(HRC.Sales.Util).LateOrders(+$get(%request.Data("max", 1), 50)))
}

ClassMethod Revenue() As %Status
{
    quit ..Send({"asOf":(##class(HRC.Util.Config).AsOf()), "products":(##class(HRC.Sales.Util).RevenueByProduct())})
}

/// How late can deliveries be before an ingredient runs out? Slack per ingredient, a stress test and single supplier failures.
ClassMethod Slack() As %Status
{
    quit ..Send(##class(HRC.Supply.Readiness).Slack(+$get(%request.Data("stressDays", 1), 7), $get(%request.Data("asOf", 1)), +$get(%request.Data("days", 1), 21)))
}

/// The open shipments the next weeks depend on, ranked by the store orders at risk if each slips delayDays more days.
ClassMethod Impact() As %Status
{
    set fraction = $get(%request.Data("fraction", 1), 1)
    quit ..Send(##class(HRC.Supply.Readiness).Impact(+$get(%request.Data("delayDays", 1), 7), +fraction, $get(%request.Data("asOf", 1)), +$get(%request.Data("days", 1), 21)))
}

/// What if one shipment slips delayDays more days, or brings only a fraction of its quantity?
ClassMethod WhatIf() As %Status
{
    set sid = $get(%request.Data("shipment", 1))
    quit:sid="" ..Send({"error":"Give a shipment id: /supply/whatif?shipment=<id>&delayDays=7&fraction=1"}, 400)
    set fraction = $get(%request.Data("fraction", 1), 1)
    set r = ##class(HRC.Supply.Readiness).WhatIf(sid, +$get(%request.Data("delayDays", 1), 7), +fraction, $get(%request.Data("asOf", 1)), +$get(%request.Data("days", 1), 21))
    quit ..Send(r, $select(r.error'="":404, 1:200))
}

/// Basket readiness: can the open store orders of the next weeks be packed? (BOM x stock x incoming shipments)
ClassMethod Readiness() As %Status
{
    quit ..Send(##class(HRC.Supply.Readiness).Build($get(%request.Data("asOf", 1)), +$get(%request.Data("days", 1), 21), $get(%request.Data("minDays", 1))))
}

/// Production error statistics (Community Idea DPI-I-772): errors grouped by component and type.
ClassMethod ProductionErrors() As %Status
{
    set hours = +$get(%request.Data("hours", 1), 168)
    if hours <= 0 quit ..Send({"error":"hours must be a positive number"}, 400)
    set r = ##class(HRC.Ops.ErrorStats).Summary(hours, +$get(%request.Data("max", 1), 15))
    if r.error = "" do r.%Set("cube", ##class(HRC.Ops.ErrorStats).RefreshCube())
    quit ..Send(r)
}

ClassMethod Kpis() As %Status
{
    quit ..Send(##class(HRC.Briefing).KpiValues(+$get(%request.Data("expand", 1))))
}

ClassMethod Briefing() As %Status
{
    quit ..Send(##class(HRC.Briefing).Build())
}

/// Write a JSON response.
ClassMethod Send(obj As %DynamicAbstractObject, status As %Integer = 200) As %Status
{
    if status '= 200 set %response.Status = status_" "_$case(status, 400:"Bad Request", 404:"Not Found", :"Error")
    if $isobject(obj) && obj.%IsA("%DynamicObject") do obj.%Remove("status")
    write obj.%ToJSON()
    quit $$$OK
}

}
