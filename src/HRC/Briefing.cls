/// Sam's Monday-morning briefing: one call that gathers what matters in the warehouse
/// and turns it into a short, ranked list of things to do today.
Class HRC.Briefing
{

ClassMethod Build() As %DynamicObject
{
    set asOf = ##class(HRC.Util.Config).AsOf(), loc = ##class(HRC.Util.Config).Warehouse()
    set suppliers = ##class(HRC.Suppliers.Performance).BySupplier()
    set atRisk = ##class(HRC.Suppliers.Performance).AtRiskShipments(50)
    set expiry = ##class(HRC.Lots.Picker).ExpiryHealth(asOf, , loc)
    set late = ##class(HRC.Sales.Util).LateOrders(10)
    set revenue = ##class(HRC.Sales.Util).RevenueByProduct()
    do ##class(HRC.Weather.Alerts).RetirePastForecasts()
    set humidity = ##class(HRC.Weather.Report).Summary(3)
    set pipeline = ##class(HRC.Ops.ErrorStats).Summary(168, 5)
    set readiness = ##class(HRC.Supply.Readiness).Build(asOf)
    set rh = ##class(HRC.Supply.Readiness).Headline(readiness)

    // headline numbers
    set delivered = 0, ontime = 0, it = suppliers.%GetIterator()
    while it.%GetNext(, .s) { set delivered = delivered + s.delivered, ontime = ontime + s.onTime }
    set totalRevenue = 0, it = revenue.%GetIterator()
    while it.%GetNext(, .r) { set totalRevenue = totalRevenue + r.revenue }
    set worstZone = "", worstRH = -1, it = humidity.zones.%GetIterator()
    while it.%GetNext(, .z) { if (z.zone '= "Outdoor") && (z.relativeHumidity > worstRH) { set worstRH = z.relativeHumidity, worstZone = z.zone } }

    set headline = {
        "onTimeDeliveryPct": ($select(delivered:+$fnumber(ontime / delivered * 100, "", 1), 1:"")),
        "supplyShipmentsAtRisk": (atRisk.%Size()),
        "expiringInventoryPct": (expiry.expiringPct),
        "expiredLots": (expiry.expiredLots), "expiringSoonLots": (expiry.expiringSoonLots),
        "expiredPct": (expiry.expiredPct), "expiringSoonPct": (expiry.expiringSoonPct),
        "lateStoreOrders": (late.lateOrders),
        "revenueToDate": (+$fnumber(totalRevenue, "", 2)),
        "openHumidityIssues": (humidity.openIssues.%Size()),
        "basketsShort": (rh.basketsShort), "basketsAtRisk": (rh.basketsAtRisk),
        "worstZone": (worstZone), "worstZoneHumidity": ($select(worstRH<0:"", 1:worstRH))
    }
    quit {
        "asOf": (asOf), "warehouse": (loc), "generatedAt": ($zdatetime($horolog, 3)),
        "today": ($zdate($horolog, 3)), "todayName": (##class(HRC.Weather.Alerts).DayName($zdate($horolog, 3))),
        "headline": (headline), "actions": (##class(HRC.Actions).Apply(..Actions(suppliers, atRisk, expiry, late, humidity, pipeline, readiness))),
        "suppliers": (suppliers), "atRiskShipments": (atRisk), "inventory": (expiry),
        "packFirst": (..PackFirst(asOf, loc)),
        "lateOrders": (late), "revenueByBasket": (revenue), "humidity": (humidity),
        "pipeline": (pipeline), "readiness": (readiness)
    }
}

/// Ranked to-do list for today.
/// "today", "tomorrow" or "on Sun Dec 6", relative to the real calendar day (the weather is live).
ClassMethod When(day As %String) As %String
{
    set h = $zdateh(day, 3, , , , , , , "")
    quit:h="" "is coming"
    quit $case(h - $horolog, 0:"today", 1:"tomorrow", :"on "_##class(HRC.Weather.Alerts).DayName(day))
}

/// What to do about the late store orders, in plain words: unshipped ones first, then tell the stores.
ClassMethod LateDetail(late As %DynamicObject) As %String
{
    set ns = +late.byStatus.%Get("Late - Not Shipped"), it = +late.byStatus.%Get("Late - In Transit"), d = ""
    set:ns d = ns_$select(ns=1:" has", 1:" have")_" not shipped and the ship date has passed: pack "_$select(ns=1:"it", 1:"them")_" first today. "
    set:it d = d_it_$select(it=1:" is", 1:" are")_" on the way but past the promised day: tell the stores. "
    set:(+late.topStore.count)>1 d = d_"Most late: "_late.topStore.store_" ("_late.topStore.count_" orders)."
    quit $zstrip(d, ">W")
}

ClassMethod Actions(suppliers As %DynamicArray, atRisk As %DynamicArray, expiry As %DynamicObject, late As %DynamicObject, humidity As %DynamicObject, pipeline As %DynamicObject = "", readiness As %DynamicObject = "") As %DynamicArray
{
    set out = [], zoneChecks = []
    // order of the list: a damp-weather FORECAST (days ahead, stock can still be protected) comes first; then baskets that
    // depend on late shipments; then the supplier calls ranked by store orders held up; zone readings from earlier days
    // are checks for today and come after all supplier calls (zoneChecks below); stock, store orders, data last
    set it = humidity.openIssues.%GetIterator()
    while it.%GetNext(, .i) {
        if i.data.rule = "forecast" {
            do out.%Push({"priority":"high", "area":"Humidity", "title":("Damp weather "_..When(i.data.day)_", protect soft goods"), "detail":(i.description), "ref":(i.uid)})
        } else {
            // a zone reading from an earlier day: say when it happened, and make it a check for today, not an alarm
            set peakDay = $piece(i.data.peakTime, " ", 1)
            do zoneChecks.%Push({"priority":"medium", "area":"Humidity", "title":("Check soft goods in "_i.zone_": humidity reached "_$fnumber(+i.data.peakHumidity, "", 0)_"%"_$select(peakDay'="":" on "_##class(HRC.Weather.Alerts).DayName(peakDay), 1:"")), "detail":(i.description), "ref":(i.uid)})
        }
        quit:(out.%Size()+zoneChecks.%Size())>=2
    }
    // 1b. baskets that cannot be packed (or only if late shipments arrive)
    if $isobject(readiness) {
        kill ingr
        set it = readiness.ingredients.%GetIterator()
        while it.%GetNext(, .g) { set ingr(g.item) = g }
        set it = readiness.baskets.%GetIterator(), n = 0
        while it.%GetNext(, .b) {
            continue:(b.status'="Short")&&(b.status'="At risk")
            set n = n + 1 quit:n>3
            set why = "", it2 = b.becauseOf.%GetIterator()
            while it2.%GetNext(, .w) {
                set g = ingr(w.item), deps = "", it3 = g.dependsOn.%GetIterator()
                while it3.%GetNext(, .d) { set:d.risk'="" deps = deps_$select(deps="":"", 1:", ")_d.supplier_" "_d.quantity_$select(d.risk["overdue":" overdue since "_d.eta, 1:" due "_d.eta_", late") }
                set why = why_$select(why="":"", 1:" ")_w.itemName_": "_g.usableStock_" usable, "_g.neededNextDays_" needed by "_readiness.until_
                          $select(g.shortToday:", not enough for today's orders", g.stockLastsUntil'="":", stock lasts until "_g.stockLastsUntil, 1:"")_$select(deps'="":". Waiting for: "_deps, 1:"")_"."
            }
            do out.%Push({"priority":"high", "area":"Baskets", "title":($select(b.status="Short":"Cannot pack "_b.basketName_" from "_b.from, 1:b.basketName_" depends on late shipments")_" ("_b.ordersAffected_" store orders)"),
                          "detail":($extract(why, 1, 400)), "ref":(b.basket)})
        }
    }
    // 2. suppliers to call: one call per supplier. First the suppliers whose late shipments hold up the most
    //    store orders (baskets at risk that wait for them), then by the number of late shipments.
    kill bySup, rank, holds
    if $isobject(readiness) {
        kill ingr2
        set it = readiness.ingredients.%GetIterator()
        while it.%GetNext(, .g) { set ingr2(g.item) = g }
        set it = readiness.baskets.%GetIterator()
        while it.%GetNext(, .b) {
            continue:(b.status'="Short")&&(b.status'="At risk")
            kill seen
            set it2 = b.becauseOf.%GetIterator()
            while it2.%GetNext(, .w) {
                continue:'$data(ingr2(w.item))
                set it3 = ingr2(w.item).dependsOn.%GetIterator()
                while it3.%GetNext(, .d) {
                    continue:(d.risk="")||$data(seen(d.supplier))
                    set seen(d.supplier) = "", holds(d.supplier) = $get(holds(d.supplier)) + b.ordersAffected
                    set holds(d.supplier, "baskets", b.basketName) = b.ordersAffected
                }
            }
        }
    }
    set it = atRisk.%GetIterator()
    while it.%GetNext(, .s) {
        set bySup(s.supplierName) = $get(bySup(s.supplierName)) + 1
        set it2 = s.items.%GetIterator()
        while it2.%GetNext(, .li) { set bySup(s.supplierName, "items", li.itemName) = $get(bySup(s.supplierName, "items", li.itemName)) + li.quantity }
    }
    set name = ""
    for { set name = $order(bySup(name)) quit:name=""  set rank(-$get(holds(name)), -bySup(name), name) = "" }
    set c = "", nCalls = 0
    for { set c = $order(rank(c)) quit:c=""
        set c2 = ""
        for { set c2 = $order(rank(c, c2)) quit:c2=""
        set name = ""
        for { set name = $order(rank(c, c2, name)) quit:name=""
            set held = "", bn = ""
            for { set bn = $order(holds(name, "baskets", bn), 1, no) quit:bn=""  set held = held_$select(held="":"", 1:", ")_bn_" ("_no_" store orders)" }
            set items = "", item = ""
            for { set item = $order(bySup(name, "items", item)) quit:item=""  set items = items_$select(items="":"", 1:", ")_item_" "_$fnumber(bySup(name, "items", item), ",") }
            set nCalls = nCalls + 1
            do out.%Push({"priority":($select(nCalls<=3:"high", 1:"medium")), "area":"Suppliers", "title":("Call "_name_": "_bySup(name)_$select(bySup(name)=1:" shipment is", 1:" shipments are")_" running past the promised day"),
                          "detail":($select(held'="":"Holds up "_held_". ", 1:"")_"Still owed: "_$extract(items, 1, 320)_"."), "ref":(name)})
        }
        }
    }
    set it = zoneChecks.%GetIterator()
    while it.%GetNext(, .z) { do out.%Push(z) }
    // worst on-time supplier
    if suppliers.%Size() > 0 {
        set w = suppliers.%Get(0)
        do out.%Push({"priority":"medium", "area":"Suppliers", "title":(w.supplierName_" has the lowest on-time rate: "_w.onTimePct_"%"),
                      "detail":(w.late_" of "_w.delivered_" deliveries were late, by "_w.avgDaysLateWhenLate_" days on average. Order earlier or add a backup supplier for the last two weeks before the holidays."), "ref":(w.supplier)})
    }
    // 3. stock
    if expiry.expiredLots > 0 {
        do out.%Push({"priority":"medium", "area":"Inventory", "title":("Pull "_expiry.expiredLots_$select(expiry.expiredLots=1:" expired lot", 1:" expired lots")_" ("_$fnumber(expiry.expiredQuantity, ",")_" units) off the shelves"),
                      "detail":"They can no longer be sold; write them off so they are not packed by mistake.", "ref":"expired"})
    }
    if expiry.expiringSoonLots > 0 {
        do out.%Push({"priority":"medium", "area":"Inventory", "title":(expiry.expiringSoonLots_$select(expiry.expiringSoonLots=1:" lot expires", 1:" lots expire")_" before they could ship ("_$fnumber(expiry.expiringSoonQuantity, ",")_" units)"),
                      "detail":"Too short-dated for store orders: mark down for the staff shop or donate this week.", "ref":"expiring"})
    }
    // 4. late store orders
    if late.lateOrders > 0 {
        do out.%Push({"priority":"medium", "area":"Store orders", "title":(late.lateOrders_$select(late.lateOrders=1:" store order is late", 1:" store orders are late")),
                      "detail":(..LateDetail(late)), "ref":"late-orders"})
    }
    // 5. data pipeline: readings that never reached the cockpit (bad sensor lines, failed records)
    if $isobject(pipeline) && (pipeline.totalErrors > 0) && (pipeline.errorTypes.%Size() > 0) {
        set top = pipeline.errorTypes.%Get(0)
        do out.%Push({"priority":"low", "area":"Data pipeline", "title":(pipeline.totalErrors_$select(pipeline.totalErrors=1:" sensor or weather reading was", 1:" sensor or weather readings were")_" rejected this week"),
                      "detail":("Most common ("_top.count_"x, "_top.component_"): "_$extract(top.errorType, 1, 160)_". Ask IT to check that sensor or gateway."), "ref":"pipeline"})
    }
    quit out
}

/// For every item in stock, the lot to pack first today (FEFO).
ClassMethod PackFirst(asOf As %String, loc As %String) As %DynamicArray
{
    set out = [], rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT productId FROM SC_Data.ProductInventory WHERE siteLocationId = ? AND quantity > 0 ORDER BY productId", loc)
    while rs.%Next() {
        set r = ##class(HRC.Lots.Picker).NextLot(rs.%GetData(1), asOf, , loc)
        do out.%Push({"item":(r.item), "itemName":(r.itemName), "nextLot":(r.nextLot), "eligibleQuantity":(r.eligibleQuantity), "skippedLots":(r.skippedLots.%Size()), "message":(r.message)})
    }
    quit out
}

/// Every Holiday Rush KPI evaluated by SCO's Business KPI engine (optionally by its first dimension).
ClassMethod KpiValues(expand As %Boolean = 0) As %DynamicArray
{
    set out = [], it = ##class(HRC.KPI.Setup).Definitions().%GetIterator()
    while it.%GetNext(, .def) {
        set dim = ""
        if expand && $isobject(def.deepseeKpiSpec.kpiDimensions) && (def.deepseeKpiSpec.kpiDimensions.%Size() > 0) {
            set dim = def.deepseeKpiSpec.kpiDimensions.%Get(0).name
        }
        do out.%Push({"name":(def.name), "label":(def.label), "watchingThreshold":(def.watchingThreshold), "warningThreshold":(def.warningThreshold),
                      "expandDimension":(dim), "value":(##class(HRC.KPI.Setup).Value(def.name, dim))})
    }
    quit out
}

}
