/// Fills the HRC_BI tables that external BI tools (Power BI, Tableau, ...) read through ODBC.
/// The tables are flat and use the same business rules as the cockpit, the cubes and the KPIs
/// (promised day, late / on time, expiry window, late store orders, error types), so a report
/// built in Power BI shows the same numbers as the cockpit.
/// <example>do ##class(HRC.BI.Refresh).Run()</example>
Class HRC.BI.Refresh
{

ClassMethod Run() As %DynamicObject
{
    set out = {}
    do out.%Set("supplierShipments", ..Shipments())
    do out.%Set("inventoryLots", ..Lots())
    do out.%Set("storeOrders", ..Orders())
    do out.%Set("revenueLines", ..Revenue())
    do out.%Set("productionErrors", ..Errors())
    set ^HRC.Ops("biRefreshed") = $zdatetime($horolog, 3)
    quit out
}

ClassMethod Shipments() As %Integer
{
    do ##class(HRC.BI.SupplierShipment).%KillExtent()
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, deliveredDateTime, committedTimeOfArrival, requestedTimeOfArrival, estimatedTimeOfArrival FROM SC_Data.SupplyShipment")
    set n = 0
    while rs.%Next() {
        set uid = rs.%Get("uid"), del = rs.%Get("deliveredDateTime"), com = rs.%Get("committedTimeOfArrival")
        set req = rs.%Get("requestedTimeOfArrival"), eta = rs.%Get("estimatedTimeOfArrival")
        set r = ##class(HRC.BI.SupplierShipment).%New()
        set r.shipmentId = uid, r.supplier = ##class(HRC.Cube.Util).SupplierName(rs.%Get("supplierId"))
        set r.category = ##class(HRC.Cube.Util).ShipmentCategory(uid)
        set r.promisedDate = ##class(HRC.Util.Config).ToH(##class(HRC.Cube.Util).PromisedDate(com, req))
        set r.deliveredDate = ##class(HRC.Util.Config).ToH(del), r.etaDate = ##class(HRC.Util.Config).ToH(eta)
        set r.deliveryStatus = ##class(HRC.Cube.Util).DeliveryStatus(del, com, req, eta)
        set r.delivered = (del '= ""), r.onTime = (r.deliveryStatus = "On Time"), r.late = (r.deliveryStatus = "Late")
        set r.atRisk = (r.deliveryStatus = "Open - At Risk")
        set r.daysLate = ##class(HRC.Cube.Util).DaysLate(del, com, req)
        set r.poValue = ##class(HRC.Cube.Util).PurchaseOrderValue(uid)
        $$$ThrowOnError(r.%Save())
        set n = n + 1
    }
    quit n
}

ClassMethod Lots() As %Integer
{
    do ##class(HRC.BI.InventoryLot).%KillExtent()
    set asOfH = ##class(HRC.Util.Config).ToH(##class(HRC.Util.Config).AsOf())
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT i.uid, i.productId, p.name, p.productCategory, i.siteLocationId, i.quantity, i.expirationDate FROM SC_Data.ProductInventory i LEFT JOIN SC_Data.Product p ON p.uid = i.productId")
    set n = 0
    while rs.%Next() {
        set r = ##class(HRC.BI.InventoryLot).%New()
        set r.lotId = rs.%Get("uid"), r.itemId = rs.%Get("productId"), r.item = rs.%Get("name"), r.category = rs.%Get("productCategory")
        set r.location = rs.%Get("siteLocationId"), r.quantity = +rs.%Get("quantity")
        set r.expirationDate = ##class(HRC.Util.Config).ToH(rs.%Get("expirationDate"))
        if r.expirationDate '= "" set r.daysToExpiry = r.expirationDate - asOfH
        set r.expiryStatus = ##class(HRC.Cube.InventoryExpiry).ExpiryStatus(rs.%Get("expirationDate"))
        set r.atRisk = (r.expiryStatus = "Expired") || (r.expiryStatus = "Expiring before ship window")
        set r.atRiskQuantity = $select(r.atRisk:r.quantity, 1:0)
        $$$ThrowOnError(r.%Save())
        set n = n + 1
    }
    quit n
}

ClassMethod Orders() As %Integer
{
    do ##class(HRC.BI.StoreOrder).%KillExtent()
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, customerId, orderStatus, orderPlacedDate, committedShipDate, committedDeliveryDate, orderValue FROM SC_Data.SalesOrder")
    set n = 0
    while rs.%Next() {
        set r = ##class(HRC.BI.StoreOrder).%New()
        set r.orderId = rs.%Get("uid"), r.store = ##class(HRC.Sales.Util).CustomerName(rs.%Get("customerId"))
        set r.orderStatus = rs.%Get("orderStatus"), r.orderValue = +rs.%Get("orderValue")
        set r.placedDate = ##class(HRC.Util.Config).ToH(rs.%Get("orderPlacedDate"))
        set r.committedShipDate = ##class(HRC.Util.Config).ToH(rs.%Get("committedShipDate"))
        set r.committedDeliveryDate = ##class(HRC.Util.Config).ToH(rs.%Get("committedDeliveryDate"))
        set r.lateStatus = ##class(HRC.Sales.Util).OrderLateStatus(r.orderId, r.orderStatus, rs.%Get("committedShipDate"))
        set r.lateNow = (r.lateStatus = "Late - In Transit") || (r.lateStatus = "Late - Not Shipped")
        $$$ThrowOnError(r.%Save())
        set n = n + 1
    }
    quit n
}

ClassMethod Revenue() As %Integer
{
    do ##class(HRC.BI.RevenueLine).%KillExtent()
    set asOfH = ##class(HRC.Util.Config).ToH(##class(HRC.Util.Config).AsOf())
    set sql = "SELECT l.salesOrderId, o.customerId, l.productId, p.name, o.orderPlacedDate, l.quantity, l.value FROM SC_Data.SalesOrderLine l "_
              "JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId LEFT JOIN SC_Data.Product p ON p.uid = l.productId"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
    set n = 0
    while rs.%Next() {
        set r = ##class(HRC.BI.RevenueLine).%New()
        set r.orderId = rs.%Get("salesOrderId"), r.store = ##class(HRC.Sales.Util).CustomerName(rs.%Get("customerId"))
        set r.basketId = rs.%Get("productId"), r.basket = rs.%Get("name")
        set r.placedDate = ##class(HRC.Util.Config).ToH(rs.%Get("orderPlacedDate"))
        set r.toDate = (r.placedDate '= "") && (r.placedDate <= asOfH)
        set r.units = +rs.%Get("quantity"), r.revenue = +rs.%Get("value")
        $$$ThrowOnError(r.%Save())
        set n = n + 1
    }
    quit n
}

ClassMethod Errors() As %Integer
{
    do ##class(HRC.BI.ProductionError).%KillExtent()
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TimeLogged, ConfigName, Text, SessionId FROM Ens_Util.Log WHERE Type = ?", ##class(HRC.Ops.ErrorStats).#ERRORTYPE)
    set n = 0
    while rs.%Next() {
        set r = ##class(HRC.BI.ProductionError).%New()
        set r.loggedAt = $piece(rs.%Get("TimeLogged"), "."), r.loggedDate = ##class(HRC.Util.Config).ToH(rs.%Get("TimeLogged"))
        set r.component = $select(rs.%Get("ConfigName")'="":rs.%Get("ConfigName"), 1:"(no component)")
        set r.errorType = ##class(HRC.Ops.ErrorStats).Signature(rs.%Get("Text")), r.errorText = $extract(rs.%Get("Text"), 1, 2000)
        set r.sessionId = rs.%Get("SessionId")
        $$$ThrowOnError(r.%Save())
        set n = n + 1
    }
    quit n
}

}
