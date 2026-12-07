/// Basket readiness: can CrunchCo pack the store orders of the next weeks?
/// <p>Connects the three problems of the contest. Open store orders (by committed ship day) are
/// exploded through the bill of materials (SC_Data.BOM) into ingredient needs per day. Usable
/// stock is what the lot picker would allow (not expired, not expiring within the minimum shelf
/// life). Supply shipments that are not delivered yet arrive on their ETA, or today when the ETA has
/// already passed. A day-by-day balance per ingredient then shows:</p>
/// <ul>
/// <li><b>Short</b>: the ingredient runs out even if every open shipment arrives on its ETA.</li>
/// <li><b>At risk</b>: stock alone does not cover the orders, and the shipments that would cover them are
/// overdue or arrive after the promised day.</li>
/// <li><b>Depends on deliveries</b>: stock alone does not cover the orders; the covering shipments are on track.</li>
/// <li><b>Covered</b>: usable stock covers the orders.</li>
/// </ul>
/// <p>Each basket gets the worst status of its ingredients, with the orders it affects.</p>
Class HRC.Supply.Readiness
{

/// Status ranking, worst first.
Parameter RANK = "Short,At risk,Depends on deliveries,Covered";

ClassMethod Build(asOf As %String = "", horizonDays As %Integer = 21, minDays As %String = "", scenario As %DynamicObject = "") As %DynamicObject
{
    do ..Load(asOf, horizonDays, minDays, .D)
    quit ..Compute(.D, scenario)
}

/// Read everything the balance needs once, so that what-if scenarios can be computed without new queries.
ClassMethod Load(asOf As %String, horizonDays As %Integer, minDays As %String, Output D) [ Internal ]
{
    kill D
    set asOf = $select(asOf="":##class(HRC.Util.Config).AsOf(), 1:asOf)
    set minDays = $select(minDays="":##class(HRC.Util.Config).MinShelfDays(), 1:+minDays)
    set asOfH = ##class(HRC.Util.Config).ToH(asOf), endH = asOfH + horizonDays
    set D("asOf") = asOf, D("asOfH") = asOfH, D("endH") = endH, D("minDays") = minDays, D("horizonDays") = horizonDays

    // bill of materials (main components only)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %EXACT(productId) AS basket, %EXACT(itemId) AS item, quantity FROM SC_Data.BOM WHERE isAlternate = 0 OR isAlternate IS NULL")
    while rs.%Next() { set D("bom", rs.%Get("basket"), rs.%Get("item")) = +rs.%Get("quantity") }

    // demand: open store orders by committed ship day (overdue orders are needed today)
    set sql = "SELECT %EXACT(o.uid) AS orderId, o.committedShipDate, %EXACT(l.productId) AS basket, l.quantity FROM SC_Data.SalesOrder o "_
              "JOIN SC_Data.SalesOrderLine l ON l.salesOrderId = o.uid WHERE o.orderStatus IN ('Open', 'PartialShip')"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    while rs.%Next() {
        set day = ##class(HRC.Util.Config).ToH(rs.%Get("committedShipDate"))
        set:(day="")||(day<asOfH) day = asOfH
        continue:day>endH
        set basket = rs.%Get("basket"), qty = +rs.%Get("quantity")
        set D("basketQty", basket) = $get(D("basketQty", basket)) + qty, D("orders", basket, day, rs.%Get("orderId")) = ""
        set item = ""
        for { set item = $order(D("bom", basket, item)) quit:item=""
            set q = qty * D("bom", basket, item)
            set D("need", item, day) = $get(D("need", item, day)) + q, D("need", item) = $get(D("need", item)) + q
            set D("need", item, "baskets", basket) = ""
        }
    }

    // usable stock today (same rule as the next-expiring-lot API)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %EXACT(productId) AS item, quantity, expirationDate FROM SC_Data.ProductInventory WHERE quantity > 0")
    while rs.%Next() {
        set exp = ##class(HRC.Util.Config).ToH(rs.%Get("expirationDate"))
        continue:(exp'="")&&(exp<=(asOfH + minDays))
        set D("usable", rs.%Get("item")) = $get(D("usable", rs.%Get("item"))) + rs.%Get("quantity")
    }

    // open supply shipment lines (not delivered yet)
    set sql = "SELECT %EXACT(s.uid) AS shipmentId, %EXACT(s.supplierId) AS supplierId, s.estimatedTimeOfArrival, s.committedTimeOfArrival, s.requestedTimeOfArrival, "_
              "%EXACT(l.productId) AS item, l.quantityShipped FROM SC_Data.SupplyShipment s JOIN SC_Data.SupplyShipmentLine l ON l.supplyShipmentId = s.uid "_
              "WHERE s.deliveredDateTime IS NULL"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    while rs.%Next() {
        set promised = ##class(HRC.Util.Config).ToH(##class(HRC.Cube.Util).PromisedDate(rs.%Get("committedTimeOfArrival"), rs.%Get("requestedTimeOfArrival")))
        set eta = ##class(HRC.Util.Config).ToH(rs.%Get("estimatedTimeOfArrival"))
        set:eta="" eta = promised
        continue:eta=""
        set D("rows", $increment(D("rows"))) = $listbuild(rs.%Get("shipmentId"), rs.%Get("supplierId"), eta, promised, rs.%Get("item"), +rs.%Get("quantityShipped"))
    }
    do ..SupplierOnTime(.onTime)
    merge D("onTime") = onTime
}

/// The balance for the data in D. <var>scenario</var> ({"shipmentId", "delayDays", "fraction"}) changes one
/// shipment: it arrives <var>delayDays</var> later than planned (an overdue shipment: later than today), with
/// <var>fraction</var> of its quantity (1 = all of it, 0.5 = half, 0 = it does not come).
/// With "supplierId" the change applies to every open shipment of that supplier, with "all":1 to every open shipment.
ClassMethod Compute(ByRef D, scenario As %DynamicObject = "") As %DynamicObject [ Internal ]
{
    set asOf = D("asOf"), asOfH = D("asOfH"), endH = D("endH"), minDays = D("minDays"), horizonDays = D("horizonDays")
    kill bom, need, orders, basketQty, usable, onTime, arr, ship
    merge bom = D("bom"), need = D("need"), orders = D("orders"), basketQty = D("basketQty"), usable = D("usable"), onTime = D("onTime")
    set sid0 = "", sup0 = "", all = 0, delay = 0, frac = 1
    if $isobject(scenario) {
        set sid0 = scenario.shipmentId, sup0 = scenario.supplierId, all = +scenario.all, delay = +scenario.delayDays
        set:scenario.fraction'="" frac = +scenario.fraction
    }

    // open supply shipments arriving within the horizon
    set n = ""
    for { set n = $order(D("rows", n), 1, row) quit:n=""
        set sid = $list(row, 1), supplierId = $list(row, 2), eta = $list(row, 3), promised = $list(row, 4), item = $list(row, 5), qty = $list(row, 6)
        set overdue = (eta < asOfH)
        set day = $select(overdue:asOfH, 1:eta)
        if all || ((sid0 '= "") && (sid = sid0)) || ((sup0 '= "") && (supplierId = sup0)) { set day = day + delay, qty = (qty * frac) \ 1  set:delay eta = day }
        set late = (promised '= "") && (eta > promised)
        continue:day>endH
        set arr(item, day) = $get(arr(item, day)) + qty
        set k = $increment(ship(item))
        set ship(item, k) = $listbuild(sid, supplierId, ##class(HRC.Util.Config).FromH(eta), qty, overdue, late, day)
    }

    // day-by-day balance per ingredient
    set items = [], item = ""
    kill status, firstShort
    for { set item = $order(need(item)) quit:item=""
        set have = +$get(usable(item)), total = need(item), bal = have, short = "", noIncoming = "", lowest = ""
        set cum = 0
        for day = asOfH:1:endH {
            set bal = bal + $get(arr(item, day)) - $get(need(item, day)), cum = cum + $get(need(item, day))
            set:((lowest="")||(bal<lowest)) lowest = bal
            if (bal < 0) && (short = "") set short = day
            if (cum > have) && (noIncoming = "") set noIncoming = day
        }
        // shipments that cover the gap, earliest first
        set covering = [], gap = total - have, risky = 0
        if gap > 0 {
            kill byDay
            for n = 1:1:$get(ship(item)) { set byDay($list(ship(item, n), 7), n) = "" }
            set d = "", covered = 0
            for { set d = $order(byDay(d)) quit:(d="")||(covered>=gap)
                set n = ""
                for { set n = $order(byDay(d, n)) quit:(n="")||(covered>=gap)
                    set s = ship(item, n), covered = covered + $list(s, 4)
                    set supplier = ##class(HRC.Cube.Util).SupplierName($list(s, 2)), pct = $get(onTime($list(s, 2)))
                    set issue = $select($list(s, 5):"overdue (ETA passed, not delivered)", $list(s, 6):"ETA after the promised day", 1:"")
                    if issue '= "" set risky = 1
                    do covering.%Push({"shipmentId":($list(s, 1)), "supplier":(supplier), "eta":($list(s, 3)), "quantity":($list(s, 4)),
                                       "supplierOnTimePct":(pct), "risk":(issue)})
                }
            }
        }
        set st = $select(short'="":"Short", gap<=0:"Covered", risky:"At risk", 1:"Depends on deliveries")
        set status(item) = st, firstShort(item) = $select(short'="":short, st="At risk":noIncoming, 1:"")
        set baskets = [], b = ""
        for { set b = $order(need(item, "baskets", b)) quit:b=""  do baskets.%Push(b) }
        set name = ##class(HRC.Cube.Util).ProductName(item)
        do items.%Push({"item":(item), "itemName":(name), "status":(st), "usableStock":(have), "neededNextDays":(total),
            "incomingNextDays":(..SumArr(item, asOfH, endH, .arr)), "gap":($select(gap>0:gap, 1:0)),
            "runsOutOn":($select(short'="":##class(HRC.Util.Config).FromH(short), 1:"")),
            "stockLastsUntil":($select((noIncoming'="")&&(noIncoming>asOfH):##class(HRC.Util.Config).FromH(noIncoming - 1), 1:"")),
            "shortToday":(noIncoming=asOfH), "lowestBalance":(lowest),
            "dependsOn":(covering), "usedIn":(baskets)})
    }

    // baskets: worst ingredient, orders affected from the first day of trouble
    set basketsOut = [], basket = ""
    kill allAff, allShort
    for { set basket = $order(basketQty(basket)) quit:basket=""
        set worst = "Covered", worstItems = [], from = ""
        set item = ""
        for { set item = $order(bom(basket, item)) quit:item=""
            set st = $get(status(item), "Covered")
            if ..Rank(st) < ..Rank(worst) { set worst = st, worstItems = [], from = "" }
            if (st = worst) && (st '= "Covered") {
                do worstItems.%Push({"item":(item), "itemName":(##class(HRC.Cube.Util).ProductName(item))})
                set f = $get(firstShort(item)) if (f '= "") && ((from = "") || (f < from)) set from = f
            }
        }
        kill aff
        set day = $select(from'="":from-1, 1:"")
        if worst '= "Covered" {
            set day = $select(from'="":from-1, 1:asOfH-1)
            for { set day = $order(orders(basket, day)) quit:day=""
                set o = "" for { set o = $order(orders(basket, day, o)) quit:o=""  set aff(o) = "" }
            }
        }
        set nAff = 0, o = "" for { set o = $order(aff(o)) quit:o=""  set nAff = nAff + 1, allAff(o) = "" }
        // orders that cannot be packed in time: from the first day an ingredient of the basket runs out
        set shortFrom = "", item = ""
        for { set item = $order(bom(basket, item)) quit:item=""
            continue:$get(status(item))'="Short"
            set f = $get(firstShort(item)) set:((f'="")&&((shortFrom="")||(f<shortFrom))) shortFrom = f
        }
        set nShort = 0
        if shortFrom '= "" {
            set day = shortFrom - 1
            for { set day = $order(orders(basket, day)) quit:day=""
                set o = "" for { set o = $order(orders(basket, day, o)) quit:o=""  set nShort = nShort + 1, allShort(o) = "" }
            }
        }
        do basketsOut.%Push({"basket":(basket), "basketName":(##class(HRC.Cube.Util).ProductName(basket)), "status":(worst),
            "basketsOrdered":(basketQty(basket)), "ordersAffected":(nAff), "ordersShort":(nShort),
            "from":($select(from'="":##class(HRC.Util.Config).FromH(from), 1:"")), "becauseOf":(worstItems)})
    }
    quit {"asOf":(asOf), "horizonDays":(horizonDays), "until":(##class(HRC.Util.Config).FromH(endH)), "minShelfLifeDays":(minDays),
          "rule":"Open store orders by committed ship day, exploded through the BOM, against usable stock (not expiring within the minimum shelf life) plus open supply shipments on their ETA (overdue shipments counted as arriving today).",
          "ordersAffected":(..Count(.allAff)), "ordersShort":(..Count(.allShort)),
          "baskets":(..SortByStatus(basketsOut)), "ingredients":(..SortByStatus(items))}
}

ClassMethod Count(ByRef a) As %Integer [ Internal ]
{
    set n = 0, k = "" for { set k = $order(a(k)) quit:k=""  set n = n + 1 }
    quit n
}

ClassMethod Rank(status As %String) As %Integer [ Internal ]
{
    quit $listfind($listfromstring(..#RANK), status)
}

ClassMethod SumArr(item As %String, from As %Integer, to As %Integer, ByRef arr) As %Numeric [ Internal ]
{
    set t = 0, d = from - 1
    for { set d = $order(arr(item, d)) quit:(d="")||(d>to)  set t = t + arr(item, d) }
    quit t
}

/// Worst status first, then the order they came in.
ClassMethod SortByStatus(list As %DynamicArray) As %DynamicArray [ Internal ]
{
    kill k
    set it = list.%GetIterator()
    while it.%GetNext(.i, .v) { set k(..Rank(v.status), i) = v }
    set out = [], r = ""
    for { set r = $order(k(r)) quit:r=""  set i = "" for { set i = $order(k(r, i)) quit:i=""  do out.%Push(k(r, i)) } }
    quit out
}

/// supplierId -> on-time % (delivered shipments).
ClassMethod SupplierOnTime(Output onTime) [ Internal ]
{
    kill onTime
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId, deliveredDateTime, committedTimeOfArrival, requestedTimeOfArrival FROM SC_Data.SupplyShipment WHERE deliveredDateTime IS NOT NULL")
    kill n, ok
    while rs.%Next() {
        set s = rs.%Get("supplierId"), n(s) = $get(n(s)) + 1
        set ok(s) = $get(ok(s)) + ##class(HRC.Cube.Util).OnTime(rs.%Get("deliveredDateTime"), rs.%Get("committedTimeOfArrival"), rs.%Get("requestedTimeOfArrival"))
    }
    set s = "" for { set s = $order(n(s)) quit:s=""  set onTime(s) = $fnumber(ok(s) / n(s) * 100, "", 1) }
}

/// What if one open shipment slips further, or only part of it comes?
/// Compares the readiness with and without the change, basket by basket, and says in one sentence what is at stake.
ClassMethod WhatIf(shipmentId As %String, delayDays As %Integer = 7, fraction As %Numeric = 1, asOf As %String = "", horizonDays As %Integer = 21) As %DynamicObject
{
    do ..Load(asOf, horizonDays, "", .D)
    set before = ..Compute(.D)
    quit ..Compare(.D, before, shipmentId, delayDays, fraction)
}

ClassMethod Compare(ByRef D, before As %DynamicObject, shipmentId As %String, delayDays As %Integer, fraction As %Numeric) As %DynamicObject [ Internal ]
{
    set info = ..ShipmentInfo(.D, shipmentId)
    if info = "" quit {"error":("No open supply shipment "_shipmentId_" arrives within the next "_D("horizonDays")_" days.")}
    set after = ..Compute(.D, {"shipmentId":(shipmentId), "delayDays":(delayDays), "fraction":(fraction)})
    kill b
    set it = before.baskets.%GetIterator()
    while it.%GetNext(, .x) { set b(x.basket) = $listbuild(x.status, x.ordersAffected) }
    set changes = [], worse = 0
    set it = after.baskets.%GetIterator()
    while it.%GetNext(, .x) {
        set old = $get(b(x.basket))
        continue:old=""
        continue:(($list(old,1)=x.status)&&($list(old,2)=x.ordersAffected))
        set:((..Rank(x.status)<..Rank($list(old,1)))||(x.ordersAffected>$list(old,2))) worse = worse + 1
        do changes.%Push({"basket":(x.basket), "basketName":(x.basketName),
            "before":{"status":($list(old, 1)), "ordersAffected":($list(old, 2))},
            "after":{"status":(x.status), "ordersAffected":(x.ordersAffected)}})
    }
    set extra = after.ordersAffected - before.ordersAffected
    set what = $select(+fraction=0:"does not come at all", +fraction<1:"brings only "_(fraction*100\1)_"% of the quantity"_$select(delayDays>0:", "_delayDays_" days later", 1:""), 1:"arrives "_delayDays_" days later")
    set who = info.supplier_"'s shipment of "_info.items
    if extra > 0 {
        set verdict = "If "_who_" "_what_", "_extra_" more store order"_$select(extra=1:" is", 1:"s are")_" at risk, across "_worse_" basket"_$select(worse=1:"", 1:"s")_". This call matters."
    } elseif worse > 0 {
        set verdict = "If "_who_" "_what_", "_worse_" basket"_$select(worse=1:" gets", 1:"s get")_" worse, but no more store orders are at risk."
    } else {
        set verdict = "If "_who_" "_what_", nothing changes for the store orders: stock and other shipments cover it. This call can wait."
    }
    quit {"shipment":(info), "delayDays":(+delayDays), "fraction":(+fraction),
          "ordersAffectedBefore":(before.ordersAffected), "ordersAffectedAfter":(after.ordersAffected), "extraOrdersAtRisk":(extra),
          "basketsWorse":(worse), "verdict":(verdict), "changes":(changes)}
}

/// Every open shipment the next weeks depend on, ranked by what is at stake if it slips <var>delayDays</var> more days
/// (or brings only <var>fraction</var> of its quantity): the phone calls in the order they matter.
ClassMethod Impact(delayDays As %Integer = 7, fraction As %Numeric = 1, asOf As %String = "", horizonDays As %Integer = 21) As %DynamicObject
{
    do ..Load(asOf, horizonDays, "", .D)
    set before = ..Compute(.D)
    kill seen, rank
    set it = before.ingredients.%GetIterator()
    while it.%GetNext(, .g) {
        set it2 = g.dependsOn.%GetIterator()
        while it2.%GetNext(, .d) { set seen(d.shipmentId) = "" }
    }
    set sid = "", n = 0
    for { set sid = $order(seen(sid)) quit:sid=""
        set r = ..Compare(.D, before, sid, delayDays, fraction)
        continue:r.error'=""
        set rank(-r.extraOrdersAtRisk, -r.basketsWorse, $increment(n)) = r
    }
    set out = [], a = ""
    for { set a = $order(rank(a)) quit:a=""  set c = "" for { set c = $order(rank(a, c)) quit:c=""  set k = "" for { set k = $order(rank(a, c, k)) quit:k=""  do out.%Push(rank(a, c, k)) } } }
    quit {"asOf":(D("asOf")), "delayDays":(+delayDays), "fraction":(+fraction), "ordersAffectedNow":(before.ordersAffected),
          "rule":"Each shipment the next weeks depend on is moved, one at a time, and the basket readiness is computed again. Ranked by the store orders that would become at risk.",
          "shipments":(out)}
}

/// How late can deliveries be? Every open shipment is moved 1, 2, 3... days later (all together), and the first
/// delay at which an ingredient runs out is its limit: Sam's slack per ingredient. Also: what a stress of
/// <var>stressDays</var> on every delivery does, and whether any single supplier failing (nothing more comes from it)
/// would leave an ingredient short.
ClassMethod Slack(stressDays As %Integer = 7, asOf As %String = "", horizonDays As %Integer = 21) As %DynamicObject
{
    do ..Load(asOf, horizonDays, "", .D)
    set base = ..Compute(.D)
    kill baseSt, brk
    set it = base.ingredients.%GetIterator()
    while it.%GetNext(, .g) { set baseSt(g.item) = g }
    for n = 1:1:D("horizonDays") {
        set r = ..Compute(.D, {"all":1, "delayDays":(n)})
        set it = r.ingredients.%GetIterator()
        while it.%GetNext(, .g) {
            continue:$data(brk(g.item))
            continue:g.status'="Short"
            continue:baseSt(g.item).status="Short"
            set brk(g.item) = $listbuild(n, g.runsOutOn)
        }
    }
    // one row per ingredient that is not simply covered by stock, tightest first
    kill rows
    set item = ""
    for { set item = $order(baseSt(item)) quit:item=""
        set g = baseSt(item)
        continue:(g.status="Covered")&&'$data(brk(item))
        set names = "", b = ""
        for { set b = $order(D("need", item, "baskets", b)) quit:b=""  set names = names_$select(names="":"", 1:", ")_##class(HRC.Cube.Util).ProductName(b) }
        if g.status = "Short" {
            set slack = -1, breaks = 0, runsOut = g.runsOutOn
            set verdict = g.itemName_" runs out on "_runsOut_" even if every delivery arrives on time."
        } elseif $data(brk(item)) {
            set breaks = $list(brk(item), 1), slack = breaks - 1, runsOut = $list(brk(item), 2)
            if slack = 0 {
                set verdict = "No slack: if deliveries slip even 1 day, "_g.itemName_" runs out on "_runsOut_"."
            } else {
                set verdict = "Deliveries can be up to "_slack_" day"_$select(slack=1:"", 1:"s")_" late. At "_breaks_" days, "_g.itemName_" runs out on "_runsOut_"."
            }
        } else {
            set slack = "", breaks = "", runsOut = ""
            set verdict = "Holds even if every delivery is "_D("horizonDays")_" days late."
        }
        set hit = $select(runsOut'="":..OrdersFrom(.D, item, ##class(HRC.Util.Config).ToH(runsOut)), 1:0)
        set row = {"item":(item), "itemName":(g.itemName), "statusNow":(g.status), "usableStock":(g.usableStock), "neededNextDays":(g.neededNextDays),
                   "slackDays":(slack), "breaksAtDelay":(breaks), "runsOutOn":(runsOut), "ordersHit":(hit), "usedIn":(names), "verdict":(verdict)}
        set rows($select(slack="":999, 1:slack), item) = row
    }
    set out = [], a = ""
    for { set a = $order(rows(a)) quit:a=""  set k = "" for { set k = $order(rows(a, k)) quit:k=""  do out.%Push(rows(a, k)) } }

    // stress: every delivery stressDays late
    set st = ..Compute(.D, {"all":1, "delayDays":(stressDays)}), shortNames = []
    set it = st.ingredients.%GetIterator()
    while it.%GetNext(, .g) { do:g.status="Short" shortNames.%Push(g.itemName) }
    if shortNames.%Size() = 0 {
        set sv = "If every open delivery is "_stressDays_" days late, all store orders of the next "_D("horizonDays")_" days can still be packed."
    } else {
        set list = "", it = shortNames.%GetIterator()
        while it.%GetNext(.i, .v) { set list = list_$select(i=0:"", i=(shortNames.%Size()-1):" and ", 1:", ")_v }
        set sv = "If every open delivery is "_stressDays_" days late, "_list_" run"_$select(shortNames.%Size()=1:"s", 1:"")_" out: "_st.ordersShort_" store order"_$select(st.ordersShort=1:"", 1:"s")_" cannot be packed in time."
    }

    // single supplier failure: nothing more comes from one supplier
    kill sups
    set n = "" for { set n = $order(D("rows", n), 1, row) quit:n=""  set:$list(row, 3)<=D("endH") sups($list(row, 2)) = "" }
    set single = [], worstSup = 0, sid = ""
    for { set sid = $order(sups(sid)) quit:sid=""
        set r = ..Compute(.D, {"supplierId":(sid), "fraction":0}), hitItems = []
        set it = r.ingredients.%GetIterator()
        while it.%GetNext(, .g) { do:(g.status="Short")&&(baseSt(g.item).status'="Short") hitItems.%Push(g.itemName) }
        set:hitItems.%Size()>0 worstSup = worstSup + 1
        do single.%Push({"supplier":(##class(HRC.Cube.Util).SupplierName(sid)), "onTimePct":($get(D("onTime", sid))),
                         "ingredientsShort":(hitItems), "ordersShort":(r.ordersShort - base.ordersShort)})
    }
    set singleVerdict = $select(worstSup=0:"No single supplier can break the plan on its own: if nothing more comes from any one of them, the others still cover every ingredient.",
                                1:worstSup_" supplier"_$select(worstSup=1:" is", 1:"s are")_" critical on its own: if nothing more comes from "_$select(worstSup=1:"it", 1:"one of them")_", an ingredient runs out.")
    set tight = $select(out.%Size()>0:out.%Get(0), 1:"")
    quit {"asOf":(D("asOf")), "horizonDays":(D("horizonDays")), "until":(##class(HRC.Util.Config).FromH(D("endH"))),
          "rule":"Every open supply shipment is moved 1, 2, 3... days later, all together, and the day-by-day balance is computed again. The slack of an ingredient is the longest delay at which it does not run out.",
          "headline":($select($isobject(tight):tight.verdict, 1:"Every ingredient is covered by stock.")),
          "ingredients":(out),
          "stress":{"delayDays":(+stressDays), "ordersShortNow":(base.ordersShort), "ordersShort":(st.ordersShort), "ingredientsShort":(shortNames), "verdict":(sv)},
          "singleSupplier":{"verdict":(singleVerdict), "suppliers":(single)}}
}

/// Store orders (any basket that uses <var>item</var>) committed to ship on or after day <var>fromH</var>.
ClassMethod OrdersFrom(ByRef D, item As %String, fromH As %Integer) As %Integer [ Internal ]
{
    kill o
    set b = ""
    for { set b = $order(D("need", item, "baskets", b)) quit:b=""
        set d = fromH - 1
        for { set d = $order(D("orders", b, d)) quit:d=""  set x = "" for { set x = $order(D("orders", b, d, x)) quit:x=""  set o(x) = "" } }
    }
    quit ..Count(.o)
}

/// Supplier, items and timing of one open shipment, from the loaded data.
ClassMethod ShipmentInfo(ByRef D, shipmentId As %String) As %DynamicObject [ Internal ]
{
    set n = "", found = 0, items = "", qty = 0, supplierId = "", eta = "", promised = ""
    for { set n = $order(D("rows", n), 1, row) quit:n=""
        continue:$list(row, 1)'=shipmentId
        set found = 1, supplierId = $list(row, 2), eta = $list(row, 3), promised = $list(row, 4), qty = qty + $list(row, 6)
        set name = ##class(HRC.Cube.Util).ProductName($list(row, 5))
        set:(","_items_",")'[(","_name_",") items = items_$select(items="":"", 1:", ")_name
    }
    quit:'found ""
    set asOfH = D("asOfH")
    quit {"shipmentId":(shipmentId), "supplier":(##class(HRC.Cube.Util).SupplierName(supplierId)), "items":(items), "quantity":(qty),
          "eta":(##class(HRC.Util.Config).FromH(eta)), "promised":($select(promised'="":##class(HRC.Util.Config).FromH(promised), 1:"")),
          "overdue":(eta < asOfH), "supplierOnTimePct":($get(D("onTime", supplierId)))}
}

/// One line for Sam's actions: the most urgent basket problem.
ClassMethod Headline(r As %DynamicObject) As %DynamicObject
{
    set short = 0, risk = 0, it = r.baskets.%GetIterator()
    while it.%GetNext(, .b) { set:b.status="Short" short = short + 1  set:b.status="At risk" risk = risk + 1 }
    quit {"basketsShort":(short), "basketsAtRisk":(risk)}
}

}
