/// Sales-side helpers: when is a store order late, and how much did each product sell.
Class HRC.Sales.Util
{

/// Delivery status of a sales (store) order, from its shipments:
/// "Late - Delivered" (a shipment arrived after its committed day),
/// "Late - In Transit" (a shipment's ETA is after its committed day),
/// "Late - Not Shipped" (open order past its committed ship day with nothing shipped),
/// "Open" (not shipped yet, still in time), "On Time".
ClassMethod OrderLateStatus(orderId As %String, orderStatus As %String = "", committedShipDate As %String = "") As %String
{
    set asOfH = ##class(HRC.Util.Config).ToH(##class(HRC.Util.Config).AsOf())
    set late = "", shipments = 0
    set sql = "SELECT DISTINCT s.uid, s.deliveredDateTime, s.estimatedTimeOfArrival, s.committedTimeOfArrival, s.requestedTimeOfArrival "_
              "FROM SC_Data.SalesShipmentLine l JOIN SC_Data.SalesShipment s ON s.uid = l.salesShipmentId WHERE l.salesOrderId = ?"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, orderId)
    while rs.%Next() {
        set shipments = shipments + 1
        set promised = ##class(HRC.Util.Config).ToH($select(rs.%Get("committedTimeOfArrival")'="":rs.%Get("committedTimeOfArrival"), 1:rs.%Get("requestedTimeOfArrival")))
        continue:promised=""
        set del = ##class(HRC.Util.Config).ToH(rs.%Get("deliveredDateTime"))
        if del '= "" {
            if del > promised set late = "Late - Delivered"
        } else {
            set eta = ##class(HRC.Util.Config).ToH(rs.%Get("estimatedTimeOfArrival"))
            if (eta '= "") && (eta > promised) && (late = "") set late = "Late - In Transit"
        }
    }
    quit:late'="" late
    if shipments = 0 {
        set cs = ##class(HRC.Util.Config).ToH(committedShipDate)
        if (orderStatus '= "Closed") && (cs '= "") && (cs < asOfH) quit "Late - Not Shipped"
        quit "Open"
    }
    quit "On Time"
}

/// "Late" (late right now: in transit after the committed day, or not shipped past the committed
/// ship day), "Delivered Late" (history) or "Not Late" - for KPI conditions.
ClassMethod IsLate(orderId As %String, orderStatus As %String = "", committedShipDate As %String = "") As %String
{
    set s = ..OrderLateStatus(orderId, orderStatus, committedShipDate)
    quit $case(s, "Late - In Transit":"Late", "Late - Not Shipped":"Late", "Late - Delivered":"Delivered Late", :"Not Late")
}

/// Customer (store) name.
ClassMethod CustomerName(customerId As %String) As %String
{
    quit:customerId="" "Unknown"
    &sql(SELECT name INTO :name FROM SC_Data.Customer WHERE uid = :customerId)
    quit $select(SQLCODE=0:name, 1:customerId)
}

/// Field of the sales order a line belongs to.
ClassMethod OrderField(orderId As %String, field As %String) As %String
{
    quit:orderId="" ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT "_$case(field, "customerId":"customerId", "orderPlacedDate":"orderPlacedDate", "orderStatus":"orderStatus", :"uid")_" FROM SC_Data.SalesOrder WHERE uid = ?", orderId)
    quit $select(rs.%Next():rs.%GetData(1), 1:"")
}

/// The shipments of every store order, read in one query: ship(orderId, shipmentUid) = $lb(delivered, eta, promised) as $horolog days.
ClassMethod ShipmentsByOrder(Output ship) [ Internal ]
{
    kill ship
    set sql = "SELECT l.salesOrderId, s.uid, s.deliveredDateTime, s.estimatedTimeOfArrival, s.committedTimeOfArrival, s.requestedTimeOfArrival "_
              "FROM SC_Data.SalesShipmentLine l JOIN SC_Data.SalesShipment s ON s.uid = l.salesShipmentId"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    while rs.%Next() {
        set o = rs.%Get("salesOrderId"), u = rs.%Get("uid")
        continue:(o="")||(u="")
        set promised = ##class(HRC.Util.Config).ToH($select(rs.%Get("committedTimeOfArrival")'="":rs.%Get("committedTimeOfArrival"), 1:rs.%Get("requestedTimeOfArrival")))
        set ship(o, u) = $listbuild(##class(HRC.Util.Config).ToH(rs.%Get("deliveredDateTime")), ##class(HRC.Util.Config).ToH(rs.%Get("estimatedTimeOfArrival")), promised)
    }
}

/// Same rule as OrderLateStatus, on shipments already read by ShipmentsByOrder.
ClassMethod StatusFrom(ByRef ship, orderId As %String, orderStatus As %String, committedShipDate As %String, asOfH As %Integer) As %String [ Internal ]
{
    set late = "", shipments = 0, u = ""
    for { set u = $order(ship(orderId, u), 1, row) quit:u=""
        set shipments = shipments + 1
        set del = $list(row, 1), eta = $list(row, 2), promised = $list(row, 3)
        continue:promised=""
        if del '= "" {
            if del > promised set late = "Late - Delivered"
        } else {
            if (eta '= "") && (eta > promised) && (late = "") set late = "Late - In Transit"
        }
    }
    quit:late'="" late
    if shipments = 0 {
        set cs = ##class(HRC.Util.Config).ToH(committedShipDate)
        if (orderStatus '= "Closed") && (cs '= "") && (cs < asOfH) quit "Late - Not Shipped"
        quit "Open"
    }
    quit "On Time"
}

/// Late store orders (up to max), worst first, for the dashboard and the briefing.
ClassMethod LateOrders(max As %Integer = 50) As %DynamicObject
{
    set out = [], counts = {}, total = 0
    set asOfH = ##class(HRC.Util.Config).ToH(##class(HRC.Util.Config).AsOf())
    do ..ShipmentsByOrder(.ship)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, customerId, orderStatus, orderValue, committedShipDate, committedDeliveryDate FROM SC_Data.SalesOrder ORDER BY committedDeliveryDate")
    while rs.%Next() {
        set st = ..StatusFrom(.ship, rs.%Get("uid"), rs.%Get("orderStatus"), rs.%Get("committedShipDate"), asOfH)
        continue:$extract(st, 1, 4)'="Late"
        do counts.%Set(st, counts.%Get(st) + 1)
        // delivered late is history: counted, but not listed as something to act on
        continue:st="Late - Delivered"
        set total = total + 1
        set cn = ..CustomerName(rs.%Get("customerId")), byStore(cn) = $get(byStore(cn)) + 1
        if out.%Size() < max {
            do out.%Push({"order":(rs.%Get("uid")), "customer":(..CustomerName(rs.%Get("customerId"))), "status":(st),
                          "orderStatus":(rs.%Get("orderStatus")), "value":(+rs.%Get("orderValue")),
                          "committedDelivery":($piece(rs.%Get("committedDeliveryDate"), " ", 1))})
        }
    }
    set top = {}, cn = ""
    for { set cn = $order(byStore(cn), 1, n) quit:cn=""
        set:n>(+top.count) top = {"store":(cn), "count":(n)}
    }
    quit {"lateOrders":(total), "deliveredLate":(+counts.%Get("Late - Delivered")), "byStatus":(counts), "topStore":(top), "orders":(out)}
}

/// Revenue by product (finished baskets), from store order lines placed up to the as-of date.
ClassMethod RevenueByProduct() As %DynamicArray
{
    set out = [], asOf = ##class(HRC.Util.Config).AsOf()_" 23:59:59"
    set sql = "SELECT %EXACT(l.productId) AS productId, %EXACT(p.name) AS name, SUM(l.value) AS revenue, SUM(l.quantity) AS units FROM SC_Data.SalesOrderLine l "_
              "JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId LEFT JOIN SC_Data.Product p ON p.uid = l.productId "_
              "WHERE o.orderPlacedDate <= ? GROUP BY %EXACT(l.productId), %EXACT(p.name) ORDER BY revenue DESC"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, asOf)
    while rs.%Next() {
        do out.%Push({"product":(rs.%Get("productId")), "productName":(rs.%Get("name")), "revenue":(+$fnumber(rs.%Get("revenue"), "", 2)), "units":(+rs.%Get("units"))})
    }
    quit out
}

}
