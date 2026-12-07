/// Supplier on-time delivery figures (Task 1) in a form the dashboard and the briefing can use.
/// The same definitions as the <class>HRC.Cube.SupplierDelivery</class> cube / HRC_SupplierLateDelivery KPI.
Class HRC.Suppliers.Performance
{

/// One row per supplier: delivered, on time, late, on-time %, average days late,
/// open shipments on track / at risk.
ClassMethod BySupplier() As %DynamicArray
{
    kill agg
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT supplierId, deliveredDateTime, committedTimeOfArrival, requestedTimeOfArrival, estimatedTimeOfArrival FROM SC_Data.SupplyShipment")
    while rs.%Next() {
        set sup = rs.%Get("supplierId")
        set st = ##class(HRC.Cube.Util).DeliveryStatus(rs.%Get("deliveredDateTime"), rs.%Get("committedTimeOfArrival"), rs.%Get("requestedTimeOfArrival"), rs.%Get("estimatedTimeOfArrival"))
        set agg(sup, st) = $get(agg(sup, st)) + 1
        if st = "Late" {
            set agg(sup, "daysLate") = $get(agg(sup, "daysLate")) + ##class(HRC.Cube.Util).DaysLate(rs.%Get("deliveredDateTime"), rs.%Get("committedTimeOfArrival"), rs.%Get("requestedTimeOfArrival"))
        }
    }
    set out = [], sup = ""
    for {
        set sup = $order(agg(sup))
        quit:sup=""
        set ontime = $get(agg(sup, "On Time")), late = $get(agg(sup, "Late")), delivered = ontime + late
        do out.%Push({
            "supplier": (sup), "supplierName": (##class(HRC.Cube.Util).SupplierName(sup)),
            "delivered": (delivered), "onTime": (ontime), "late": (late),
            "onTimePct": ($select(delivered:+$fnumber(ontime / delivered * 100, "", 1), 1:"")),
            "avgDaysLateWhenLate": ($select(late:+$fnumber($get(agg(sup, "daysLate")) / late, "", 1), 1:0)),
            "openOnTrack": (+$get(agg(sup, "Open - On Track"))), "openAtRisk": (+$get(agg(sup, "Open - At Risk")))
        })
    }
    // worst first
    quit ..SortBy(out, "onTimePct")
}

/// Open supply shipments whose ETA is after the promised day: who to call this morning.
ClassMethod AtRiskShipments(max As %Integer = 25) As %DynamicArray
{
    set out = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, supplierId, actualShipDate, estimatedTimeOfArrival, committedTimeOfArrival, requestedTimeOfArrival FROM SC_Data.SupplyShipment WHERE deliveredDateTime IS NULL ORDER BY committedTimeOfArrival")
    while rs.%Next() && (out.%Size() < max) {
        set st = ##class(HRC.Cube.Util).DeliveryStatus("", rs.%Get("committedTimeOfArrival"), rs.%Get("requestedTimeOfArrival"), rs.%Get("estimatedTimeOfArrival"))
        continue:st'="Open - At Risk"
        set promised = ##class(HRC.Cube.Util).PromisedDate(rs.%Get("committedTimeOfArrival"), rs.%Get("requestedTimeOfArrival"))
        set eta = rs.%Get("estimatedTimeOfArrival")
        do out.%Push({
            "shipment": (rs.%Get("uid")), "supplier": (rs.%Get("supplierId")),
            "supplierName": (##class(HRC.Cube.Util).SupplierName(rs.%Get("supplierId"))),
            "purchaseOrder": (##class(HRC.Cube.Util).PurchaseOrderId(rs.%Get("uid"))),
            "promised": ($piece(promised, " ", 1)), "eta": ($piece(eta, " ", 1)),
            "daysLateExpected": (##class(HRC.Util.Config).ToH(eta) - ##class(HRC.Util.Config).ToH(promised)),
            "items": (..ShipmentItems(rs.%Get("uid")))
        })
    }
    quit out
}

/// Items and quantities on a supply shipment.
ClassMethod ShipmentItems(shipmentId As %String) As %DynamicArray
{
    set out = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT l.productId, p.name, l.quantityShipped FROM SC_Data.SupplyShipmentLine l LEFT JOIN SC_Data.Product p ON p.uid = l.productId WHERE l.supplyShipmentId = ?", shipmentId)
    while rs.%Next() { do out.%Push({"item":(rs.%GetData(1)), "itemName":(rs.%GetData(2)), "quantity":(+rs.%GetData(3))}) }
    quit out
}

/// Sort a dynamic array of objects ascending by a numeric property ("" last).
ClassMethod SortBy(arr As %DynamicArray, prop As %String) As %DynamicArray
{
    kill idx
    set it = arr.%GetIterator()
    while it.%GetNext(.k, .o) {
        set v = o.%Get(prop)
        set idx($select(v="":1, 1:0), $select(v="":0, 1:+v), k) = o
    }
    set out = [], a = ""
    for { set a = $order(idx(a)) quit:a=""  set b = "" for { set b = $order(idx(a, b)) quit:b=""  set c = "" for { set c = $order(idx(a, b, c), 1, o) quit:c=""  do out.%Push(o) } } }
    quit out
}

}
