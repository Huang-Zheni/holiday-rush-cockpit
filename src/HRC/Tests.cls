/// Smoke tests for reviewers and for development: <code>do ##class(HRC.Tests).Run()</code>
/// prints PASS/FAIL per check and writes the details as JSON when <var>outDir</var> is given.
Class HRC.Tests
{

ClassMethod Run(outDir As %String = "", apiBase As %String = "") As %Integer
{
    set:apiBase="" apiBase = ..ApiBase()
    set results = [], details = {}
    // 1. data
    set counts = ##class(HRC.Setup.DataLoader).Counts(), details.counts = counts
    do ..Check(results, "data: 17 locations", counts.Location = 17, counts.Location)
    do ..Check(results, "data: 1777 supply shipments", counts.SupplyShipment = 1777, counts.SupplyShipment)
    do ..Check(results, "data: 120 inventory lots", counts.ProductInventory = 120, counts.ProductInventory)
    do ..Check(results, "data: 3620 store orders", counts.SalesOrder = 3620, counts.SalesOrder)
    // 2. Task 2: next-expiring lot
    set r = ##class(HRC.Lots.Picker).NextLot("PART004", "2026-12-11", 21), details.nextLotPART004 = r
    do ..Check(results, "lots: PART004 has a next lot", $isobject(r.nextLot), $select($isobject(r.nextLot):r.nextLot.lotId_" expires "_r.nextLot.expirationDate, 1:r.message))
    if $isobject(r.nextLot) {
        // the 21-day boundary, on a real lot: shipping exactly 21 days before it expires skips it, 22 days before keeps it
        set lotId = r.nextLot.lotId, expH = ##class(HRC.Util.Config).ToH(r.nextLot.expirationDate)
        set r21 = ##class(HRC.Lots.Picker).NextLot("PART004", ##class(HRC.Util.Config).FromH(expH - 21), 21)
        set r22 = ##class(HRC.Lots.Picker).NextLot("PART004", ##class(HRC.Util.Config).FromH(expH - 22), 21)
        set at21 = ..HasLot(r21.skippedLots, lotId), at22 = ..HasLot(r22.eligibleLots, lotId)
        do ..Check(results, "lots: next lot is beyond 21 days; a lot expiring exactly 21 days after shipping is skipped, 22 days is kept", (r.nextLot.daysToExpiry > 21) && at21 && at22, lotId_" "_r.nextLot.daysToExpiry_" days; skipped at 21: "_at21_", kept at 22: "_at22)
    }
    set ok = 1, it = r.skippedLots.%GetIterator()
    while it.%GetNext(, .l) { if (l.reason [ "expire") && (l.daysToExpiry > 21) set ok = 0 }
    do ..Check(results, "lots: skipped lots are expired or within 21 days", ok, r.skippedLots.%Size()_" skipped")
    set r2 = ##class(HRC.Lots.Picker).NextLot("Gingerbread Cookies (10 ct)"), details.nextLotByName = r2
    do ..Check(results, "lots: lookup by item name", r2.item = "PART004", r2.item)
    set r3 = ##class(HRC.Lots.Picker).NextLot("NOPE"), details.nextLotUnknown = r3
    do ..Check(results, "lots: unknown item gives 404", r3.status = 404, r3.error)
    set r4 = ##class(HRC.Lots.Picker).NextLot("PART003", , , , 5000), details.pickPlan = r4
    do ..Check(results, "lots: pick plan for 5000 units", $isobject(r4.pickPlan), r4.pickPlan.%Size()_" lots, shortfall "_r4.shortfall)
    set h = ##class(HRC.Lots.Picker).ExpiryHealth(), details.expiry = h
    do ..Check(results, "inventory: expiring %", (h.totalQuantity > 0) && ($zabs(h.expiredPct + h.expiringSoonPct - h.expiringPct) <= 0.1), h.expiringSoonPct_"% expiring within 21 days + "_h.expiredPct_"% expired = "_h.expiringPct_"% ("_h.expiredLots_" expired lots, "_h.expiringSoonLots_" expiring)")
    // 3. Task 1: suppliers
    set s = ##class(HRC.Suppliers.Performance).BySupplier(), details.suppliers = s
    do ..Check(results, "suppliers: 6 suppliers rated", s.%Size() = 6, s.%Size())
    set a = ##class(HRC.Suppliers.Performance).AtRiskShipments(), details.atRisk = a
    set atRisk = 0, it = s.%GetIterator()
    while it.%GetNext(, .x) { set atRisk = atRisk + x.openAtRisk }
    do ..Check(results, "suppliers: at-risk shipments listed, as many as the suppliers' at-risk counts", (a.%Size() > 0) && (a.%Size() = $select(atRisk > 25:25, 1:atRisk)), a.%Size()_" listed, "_atRisk_" at risk")
    // 4. cubes and KPIs through the SCO engine
    for cube = "HRCSupplierDelivery", "HRCInventoryExpiry", "HRCSalesOrders", "HRCSalesRevenue", "HRCWarehouseHumidity" {
        set n = ..CubeCount(cube)
        do ..Check(results, "cube: "_cube_" has facts", n > 0, n)
    }
    set kpis = ##class(HRC.Briefing).KpiValues(1), details.kpis = kpis
    set it = kpis.%GetIterator()
    while it.%GetNext(, .k) {
        set v = k.value, txt = $select($isobject(v):$extract(v.%ToJSON(), 1, 200), 1:v)
        set ok = $isobject(v)
        if ok && v.%IsA("%DynamicObject") { set ok = (v.error = "") && (v.Status '= "Error") && (v.summary = "") }
        do ..Check(results, "kpi: "_k.name_" evaluates", ok, txt)
    }
    // 5. Task 3: humidity
    set hs = ##class(HRC.Weather.Report).Summary(3), details.humidity = hs
    do ..Check(results, "humidity: zones with readings", hs.zones.%Size() > 0, hs.zones.%Size())
    do ..Check(results, "humidity: outdoor forecast loaded", hs.outdoorForecast.%Size() > 0, hs.outdoorForecast.%Size())
    // and a new issue goes through SCO's issue API (a temporary one, removed again)
    set tuid = "HRC-SELFTEST-"_$job
    &sql(DELETE FROM SC_Data.Issue WHERE uid = :tuid)
    set made = ##class(HRC.Weather.Alerts).CreateIssue(tuid, "Self-test issue", "LOC-WARE-001", "Warehouse", 1, 1, {"rule":"selftest"})
    &sql(DELETE FROM SC_Data.Issue WHERE uid = :tuid)
    do ..Check(results, "humidity: issues raised, created through SCO's issue API", (hs.openIssues.%Size() > 0) && (made [ "(SCO issue API)"), hs.openIssues.%Size()_" open; "_made)
    set sc = ##class(Ens.Director).GetProductionStatus(.pn, .ps)
    do ..Check(results, "production: running", ps = 1, pn_" state "_ps)
    for item = "HRC Humidity Process", "HRC Weather Service", "HRC Sensor File Service" {
        set en = ##class(Ens.Director).IsItemEnabled(item, .sc2)
        do ..Check(results, "production: "_item_" enabled", en, $select($$$ISOK($get(sc2, 1)):"", 1:$system.Status.GetErrorText(sc2)))
    }
    // 5a. basket readiness (BOM x stock x incoming shipments)
    set rd = ##class(HRC.Supply.Readiness).Build(), details.readiness = rd
    do ..Check(results, "readiness: 8 baskets checked", rd.baskets.%Size() = 8, rd.baskets.%Size())
    set nonCovered = 0, it = rd.ingredients.%GetIterator()
    while it.%GetNext(, .g) { set:g.status'="Covered" nonCovered = nonCovered + 1 }
    do ..Check(results, "readiness: ingredients that depend on deliveries found", nonCovered > 0, nonCovered_" of "_rd.ingredients.%Size())
    // 5a2. what if a shipment slips: ranking and one scenario
    set im = ##class(HRC.Supply.Readiness).Impact(7), details.impact = im
    set top = $select(im.shipments.%Size():im.shipments.%Get(0), 1:"")
    set sorted = 1, prev = "", it = im.shipments.%GetIterator()
    while it.%GetNext(, .x) { set:(prev'="")&&(x.extraOrdersAtRisk>prev) sorted = 0  set prev = x.extraOrdersAtRisk }
    do ..Check(results, "what-if: shipments ranked by store orders at risk", (im.shipments.%Size() > 0) && sorted, im.shipments.%Size()_" shipments, top +"_$select($isobject(top):top.extraOrdersAtRisk_" ("_top.shipment.supplier_")", 1:"-"))
    set same = ##class(HRC.Supply.Readiness).Build()
    do ..Check(results, "what-if: no scenario gives the same readiness", (same.ordersAffected = rd.ordersAffected) && (im.ordersAffectedNow = rd.ordersAffected), rd.ordersAffected_" orders affected")
    if $isobject(top) {
        set w = ##class(HRC.Supply.Readiness).WhatIf(top.shipment.shipmentId, 0, 0), details.whatIfMissing = w
        do ..Check(results, "what-if: a shipment that never comes puts at least as many orders at risk as a week's delay", w.extraOrdersAtRisk >= top.extraOrdersAtRisk, w.verdict)
        set w0 = ##class(HRC.Supply.Readiness).WhatIf(top.shipment.shipmentId, 0, 1)
        do ..Check(results, "what-if: no change, nothing at stake", (w0.extraOrdersAtRisk = 0) && (w0.changes.%Size() = 0), w0.verdict)
    }
    // 5a3. how late can deliveries be?
    set sl = ##class(HRC.Supply.Readiness).Slack(7), details.slack = sl
    set sorted = 1, prev = "", cc = "", it = sl.ingredients.%GetIterator()
    while it.%GetNext(, .x) {
        set v = $select(x.slackDays="":999, 1:x.slackDays)
        set:(prev'="")&&(v<prev) sorted = 0
        set prev = v
        set:x.item="PART001" cc = x
    }
    do ..Check(results, "slack: ingredients listed tightest first", (sl.ingredients.%Size() > 0) && sorted, sl.headline)
    do ..Check(results, "slack: Candy Canes run out if deliveries slip 1 day", $isobject(cc) && (cc.slackDays = 0) && (cc.ordersHit > 0), $select($isobject(cc):cc.verdict, 1:"not listed"))
    set s0 = ##class(HRC.Supply.Readiness).Slack(0)
    do ..Check(results, "slack: no delay, no new shortage", s0.stress.ordersShort = s0.stress.ordersShortNow, s0.stress.verdict)
    set s14 = ##class(HRC.Supply.Readiness).Slack(14)
    do ..Check(results, "slack: a longer delay never helps", s14.stress.ordersShort >= sl.stress.ordersShort, sl.stress.ordersShort_" orders at 7 days, "_s14.stress.ordersShort_" at 14")
    do ..Check(results, "slack: every supplier checked for a single failure", sl.singleSupplier.suppliers.%Size() > 0, sl.singleSupplier.verdict)
    set wx = ##class(HRC.Supply.Readiness).WhatIf("NO-SUCH-SHIPMENT")
    do ..Check(results, "what-if: unknown shipment is refused", wx.error '= "", wx.error)
    // 5b. production error stats (Community Idea DPI-I-772)
    set s1 = ##class(HRC.Ops.ErrorStats).Signature("Rejected sensor line 12 of a.csv: relativeHumidity is not a number: 'n/a' (sensor 'Loading Dock')")
    set s2 = ##class(HRC.Ops.ErrorStats).Signature("Rejected sensor line 31 of a.csv: relativeHumidity is not a number: '--' (sensor 'Packing Area')")
    do ..Check(results, "errors: same kind of error, same error type", (s1 = s2) && (s1 '[ "n/a"), s1)
    set es = ##class(HRC.Ops.ErrorStats).Summary(24 * 365), details.pipelineErrors = es
    do ..Check(results, "errors: production errors grouped by type", (es.totalErrors >= 8) && (es.errorTypes.%Size() >= 3), es.totalErrors_" errors, "_es.errorTypes.%Size()_" types")
    set n = ..CubeCount("HRCProductionErrors")
    do ..Check(results, "cube: HRCProductionErrors has facts", n > 0, n)
    // 5c. tables for external BI tools (Power BI)
    for tbl = "SupplierShipment:1777", "InventoryLot:120", "StoreOrder:3620", "RevenueLine:7161" {
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM HRC_BI."_$piece(tbl, ":", 1)), n = $select(rs.%Next():rs.%Get("n"), 1:0)
        do ..Check(results, "bi: HRC_BI."_$piece(tbl, ":", 1)_" has "_$piece(tbl, ":", 2)_" rows", n = $piece(tbl, ":", 2), n)
    }
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT SUM(onTime) AS ot, SUM(delivered) AS d FROM HRC_BI.SupplierShipment"), x = rs.%Next()
    set pct = $select(rs.%Get("d"):$fnumber(rs.%Get("ot") / rs.%Get("d") * 100, "", 1), 1:"")
    do ..Check(results, "bi: on-time % matches the cockpit (59.6)", pct = "59.6", pct)
    // 5d. ticking an action closes its SCO Issue, taking the tick back reopens it
    set oi = ##class(HRC.Weather.Alerts).OpenIssues(1)
    if oi.%Size() {
        set uid = oi.%Get(0).uid
        set m = ##class(HRC.Actions).Mark("Humidity", uid, "test", 1)
        set st = ##class(HRC.Weather.Alerts).IssueOpen(uid).status
        do ..Check(results, "actions: ticking a humidity action closes the SCO issue through SCO's issue API", (st = "closed") && (m.closedBy = "SCO issue API"), uid_" "_st_" "_m.%ToJSON())
        set m = ##class(HRC.Actions).Mark("Humidity", uid, "test", 0)
        set st = ##class(HRC.Weather.Alerts).IssueOpen(uid).status
        do ..Check(results, "actions: taking the tick back reopens it", st = "open", uid_" "_st)
    } else { do ..Check(results, "actions: an open humidity issue to test with", 0, "none") }
    // 6. Task 4: briefing + REST
    set b = ##class(HRC.Briefing).Build(), details.briefing = b
    do ..Check(results, "briefing: actions for Sam", b.actions.%Size() > 0, b.actions.%Size()_" actions")
    for path = "/", "/lots/next?item=PART004", "/briefing", "/kpis", "/ops/errors", "/supply/readiness", "/supply/slack?stressDays=7", "/supply/impact?delayDays=7" {
        set code = ..HttpGet(apiBase_path, .body)
        do ..Check(results, "rest: GET "_path, code = 200, code_" "_$extract(body, 1, 120))
    }
    set code = ..HttpGet(apiBase_"/supply/whatif?shipment=NO-SUCH-SHIPMENT", .body)
    do ..Check(results, "rest: GET /supply/whatif with an unknown shipment answers 404", code = 404, code_" "_$extract(body, 1, 120))
    set code = ..HttpGet($piece(apiBase, "/api/", 1)_"/holidayrush/index.html", .body)
    do ..Check(results, "web: dashboard page served", code = 200, code_" "_$length(body)_" bytes")

    // report
    set pass = 0, fail = 0, it = results.%GetIterator()
    while it.%GetNext(, .r) { if r.ok { set pass = pass + 1 } else { set fail = fail + 1 } }
    write:'$get(%HRCQuiet) !, "==== ", pass, " passed, ", fail, " failed ====", !
    if outDir '= "" {
        do ##class(%File).CreateDirectoryChain(outDir)
        do ..WriteFile(outDir_"/test-results.json", {"pass":(pass), "fail":(fail), "results":(results)}.%ToJSON())
        do ..WriteFile(outDir_"/test-details.json", details.%ToJSON())
    }
    quit fail
}

ClassMethod Check(results As %DynamicArray, name As %String, ok As %Boolean, info As %String = "")
{
    set ok = ''ok
    write:'$get(%HRCQuiet) $select(ok:"PASS ", 1:"FAIL "), name, $select(info'="":"  ["_$extract(info, 1, 200)_"]", 1:""), !
    do results.%Push({"check":(name), "ok":(ok), "info":($extract(info, 1, 1000))})
}

ClassMethod CubeCount(cube As %String) As %Integer
{
    try {
        set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM ["_cube_"]")
        set n = +rs.%GetOrdinalValue()
    } catch e { set n = -1 }
    quit n
}

/// Is a lot with this id in the list?
ClassMethod HasLot(lots As %DynamicArray, lotId As %String) As %Boolean [ Internal ]
{
    set it = lots.%GetIterator()
    while it.%GetNext(, .l) { return:l.lotId=lotId 1 }
    quit 0
}

/// Where the REST API answers from inside the container: the built-in web server on port 52773
/// (one-container deployments such as Developer Cloud, or an IPM install), else the Web Gateway container of docker-compose.yml.
ClassMethod ApiBase() As %String
{
    set base = "http://webgateway/api/holidayrush/v1"
    try {
        set req = ##class(%Net.HttpRequest).%New(), req.Server = "localhost", req.Port = 52773, req.Timeout = 5
        set sc = req.Get("/api/holidayrush/v1/")
        set:($$$ISOK(sc)&&(req.HttpResponse.StatusCode=200)) base = "http://localhost:52773/api/holidayrush/v1"
    } catch e { }
    quit base
}

ClassMethod HttpGet(url As %String, Output body As %String) As %Integer
{
    set body = ""
    try {
        set req = ##class(%Net.HttpRequest).%New()
        set rest = $piece(url, "://", 2), hostport = $piece(rest, "/", 1)
        set req.Server = $piece(hostport, ":", 1), req.Port = $select($piece(hostport, ":", 2)'="":$piece(hostport, ":", 2), 1:80)
        set req.Timeout = 120
        set sc = req.Get("/"_$piece(rest, "/", 2, *))
        if $$$ISERR(sc) set body = $system.Status.GetErrorText(sc) quit
        set body = req.HttpResponse.Data.Read(2000)
        set code = req.HttpResponse.StatusCode
    } catch e { set body = e.DisplayString() }
    quit +$get(code)
}

ClassMethod WriteFile(file As %String, text As %String)
{
    set f = ##class(%Stream.FileCharacter).%New()
    set f.Filename = file, f.TranslateTable = "UTF8"
    do f.Write(text)
    do f.%Save()
}

}
