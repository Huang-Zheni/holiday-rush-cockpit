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

ClassMethod Build(asOf As %String = "", horizonDays As %Integer = 21, minDays As %String = "") As %DynamicObject
{
    set asOf = $select(asOf="":##class(HRC.Util.Config).AsOf(), 1:asOf)
    set minDays = $select(minDays="":##class(HRC.Util.Config).MinShelfDays(), 1:+minDays)
    set asOfH = ##class(HRC.Util.Config).ToH(asOf), endH = asOfH + horizonDays
    kill bom, need, orders, basketQty, usable, arr, ship

    // bill of materials (main components only)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %EXACT(productId) AS basket, %EXACT(itemId) AS item, quantity FROM SC_Data.BOM WHERE isAlternate = 0 OR isAlternate IS NULL")
    while rs.%Next() { set bom(rs.%Get("basket"), rs.%Get("item")) = +rs.%Get("quantity") }

    // demand: open store orders by committed ship day (overdue orders are needed today)
    set sql = "SELECT %EXACT(o.uid) AS orderId, o.committedShipDate, %EXACT(l.productId) AS basket, l.quantity FROM SC_Data.SalesOrder o "_
              "JOIN SC_Data.SalesOrderLine l ON l.salesOrderId = o.uid WHERE o.orderStatus IN ('Open', 'PartialShip')"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    while rs.%Next() {
        set day = ##class(HRC.Util.Config).ToH(rs.%Get("committedShipDate"))
        set:(day="")||(day<asOfH) day = asOfH
        continue:day>endH
        set basket = rs.%Get("basket"), qty = +rs.%Get("quantity")
        set basketQty(basket) = $get(basketQty(basket)) + qty, orders(basket, day, rs.%Get("orderId")) = ""
        set item = ""
        for { set item = $order(bom(basket, item)) quit:item=""
            set need(item, day) = $get(need(item, day)) + (qty * bom(basket, item)), need(item) = $get(need(item)) + (qty * bom(basket, item))
            set need(item, "baskets", basket) = ""
        }
    }

    // usable stock today (same rule as the next-expiring-lot API)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %EXACT(productId) AS item, quantity, expirationDate FROM SC_Data.ProductInventory WHERE quantity > 0")
    while rs.%Next() {
        set exp = ##class(HRC.Util.Config).ToH(rs.%Get("expirationDate"))
        continue:(exp'="")&&(exp<=(asOfH + minDays))
        set usable(rs.%Get("item")) = $get(usable(rs.%Get("item"))) + rs.%Get("quantity")
    }

    // open supply shipments arriving within the horizon
    set sql = "SELECT %EXACT(s.uid) AS shipmentId, %EXACT(s.supplierId) AS supplierId, s.estimatedTimeOfArrival, s.committedTimeOfArrival, s.requestedTimeOfArrival, "_
              "%EXACT(l.productId) AS item, l.quantityShipped FROM SC_Data.SupplyShipment s JOIN SC_Data.SupplyShipmentLine l ON l.supplyShipmentId = s.uid "_
              "WHERE s.deliveredDateTime IS NULL"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    while rs.%Next() {
        set promised = ##class(HRC.Util.Config).ToH(##class(HRC.Cube.Util).PromisedDate(rs.%Get("committedTimeOfArrival"), rs.%Get("requestedTimeOfArrival")))
        set eta = ##class(HRC.Util.Config).ToH(rs.%Get("estimatedTimeOfArrival"))
        set:eta="" eta = promised
        continue:eta=""
        set overdue = (eta < asOfH), late = (promised '= "") && (eta > promised)
        set day = $select(overdue:asOfH, 1:eta)
        continue:day>endH
        set item = rs.%Get("item"), sid = rs.%Get("shipmentId")
        set arr(item, day) = $get(arr(item, day)) + rs.%Get("quantityShipped")
        set n = $increment(ship(item))
        set ship(item, n) = $listbuild(sid, rs.%Get("supplierId"), $select(eta'="":##class(HRC.Util.Config).FromH(eta), 1:""), +rs.%Get("quantityShipped"), overdue, late, day)
    }
    do ..SupplierOnTime(.onTime)

    // day-by-day balance per ingredient
    set items = [], item = ""
    kill status, firstShort
    for { set item = $order(need(item)) quit:item=""
        set have = +$get(usable(item)), total = need(item), bal = have, short = "", noIncoming = ""
        set cum = 0
        for day = asOfH:1:endH {
            set bal = bal + $get(arr(item, day)) - $get(need(item, day)), cum = cum + $get(need(item, day))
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
            "shortToday":(noIncoming=asOfH),
            "dependsOn":(covering), "usedIn":(baskets)})
    }

    // baskets: worst ingredient, orders affected from the first day of trouble
    set basketsOut = [], basket = ""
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
        set nAff = 0, o = "" for { set o = $order(aff(o)) quit:o=""  set nAff = nAff + 1 }
        do basketsOut.%Push({"basket":(basket), "basketName":(##class(HRC.Cube.Util).ProductName(basket)), "status":(worst),
            "basketsOrdered":(basketQty(basket)), "ordersAffected":(nAff),
            "from":($select(from'="":##class(HRC.Util.Config).FromH(from), 1:"")), "becauseOf":(worstItems)})
    }
    quit {"asOf":(asOf), "horizonDays":(horizonDays), "until":(##class(HRC.Util.Config).FromH(endH)), "minShelfLifeDays":(minDays),
          "rule":"Open store orders by committed ship day, exploded through the BOM, against usable stock (not expiring within the minimum shelf life) plus open supply shipments on their ETA (overdue shipments counted as arriving today).",
          "baskets":(..SortByStatus(basketsOut)), "ingredients":(..SortByStatus(items))}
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

/// One line for Sam's actions: the most urgent basket problem.
ClassMethod Headline(r As %DynamicObject) As %DynamicObject
{
    set short = 0, risk = 0, it = r.baskets.%GetIterator()
    while it.%GetNext(, .b) { set:b.status="Short" short = short + 1  set:b.status="At risk" risk = risk + 1 }
    quit {"basketsShort":(short), "basketsAtRisk":(risk)}
}

}
