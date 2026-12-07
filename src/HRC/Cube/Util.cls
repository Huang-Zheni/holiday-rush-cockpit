/// Helper functions used by the Holiday Rush cubes (called from cube source expressions).
Class HRC.Cube.Util
{

/// Supplier display name for a supplier uid.
ClassMethod SupplierName(supplierId As %String) As %String
{
    quit:supplierId="" "Unknown"
    &sql(SELECT name INTO :name FROM SC_Data.Supplier WHERE uid = :supplierId)
    quit $select(SQLCODE=0:name, 1:supplierId)
}

/// Product display name for a product uid.
ClassMethod ProductName(productId As %String) As %String
{
    quit:productId="" "Unknown"
    &sql(SELECT name INTO :name FROM SC_Data.Product WHERE uid = :productId)
    quit $select(SQLCODE=0:name, 1:productId)
}

/// The date the supplier promised: the committed arrival date, else the requested one.
ClassMethod PromisedDate(committed As %String, requested As %String) As %String
{
    quit $select(committed'="":committed, 1:requested)
}

/// Delivery status of a supply shipment, compared by calendar day:
/// "On Time", "Late" (delivered after the promised day),
/// "Open - On Track" / "Open - At Risk" (not delivered; ETA after the promised day),
/// "No Promise Date" when neither a committed nor a requested date exists.
ClassMethod DeliveryStatus(delivered As %String, committed As %String, requested As %String, eta As %String = "") As %String
{
    set promised = ##class(HRC.Util.Config).ToH(..PromisedDate(committed, requested))
    if promised = "" quit "No Promise Date"
    set del = ##class(HRC.Util.Config).ToH(delivered)
    if del '= "" quit $select(del > promised:"Late", 1:"On Time")
    set etaH = ##class(HRC.Util.Config).ToH(eta)
    if (etaH '= "") && (etaH > promised) quit "Open - At Risk"
    quit "Open - On Track"
}

/// "Delivered" or "Open".
ClassMethod Delivered(delivered As %String) As %String
{
    quit $select(delivered'="":"Delivered", 1:"Open")
}

/// 1 if delivered on or before the promised day, 0 if late, "" if not delivered yet.
ClassMethod OnTime(delivered As %String, committed As %String, requested As %String) As %String
{
    set s = ..DeliveryStatus(delivered, committed, requested)
    quit $case(s, "On Time":1, "Late":0, :"")
}

/// Whole days delivered after the promised day (0 if on time, "" if not delivered).
ClassMethod DaysLate(delivered As %String, committed As %String, requested As %String) As %String
{
    set del = ##class(HRC.Util.Config).ToH(delivered)
    set promised = ##class(HRC.Util.Config).ToH(..PromisedDate(committed, requested))
    quit:(del="")||(promised="") ""
    quit $select(del > promised:del - promised, 1:0)
}

/// The purchase order a supply shipment fulfils (from its shipment lines).
ClassMethod PurchaseOrderId(shipmentId As %String) As %String
{
    quit:shipmentId="" ""
    &sql(SELECT TOP 1 purchaseOrderId INTO :po FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = :shipmentId)
    quit $select(SQLCODE=0:po, 1:"")
}

/// Value of the purchase order behind a supply shipment.
ClassMethod PurchaseOrderValue(shipmentId As %String) As %String
{
    set po = ..PurchaseOrderId(shipmentId)
    quit:po="" ""
    &sql(SELECT orderValue INTO :v FROM SC_Data.PurchaseOrder WHERE uid = :po)
    quit $select(SQLCODE=0:v, 1:"")
}

/// Days delivered after the delivery date requested on the purchase order (0 if on time, "" if unknown).
ClassMethod DaysLateVsPO(shipmentId As %String, delivered As %String) As %String
{
    set po = ..PurchaseOrderId(shipmentId)
    quit:(po="")||(delivered="") ""
    &sql(SELECT requestedDeliveryDate INTO :req FROM SC_Data.PurchaseOrder WHERE uid = :po)
    quit:SQLCODE'=0 ""
    set reqH = ##class(HRC.Util.Config).ToH(req), del = ##class(HRC.Util.Config).ToH(delivered)
    quit:(reqH="")||(del="") ""
    quit $select(del > reqH:del - reqH, 1:0)
}

/// Ingredient category of a supply shipment (from its first line's product category, e.g. Cookies, Candy).
ClassMethod ShipmentCategory(shipmentId As %String) As %String
{
    quit:shipmentId="" "Unknown"
    &sql(SELECT TOP 1 p.productCategory INTO :fam FROM SC_Data.SupplyShipmentLine l
         JOIN SC_Data.Product p ON p.uid = l.productId WHERE l.supplyShipmentId = :shipmentId)
    quit $select((SQLCODE=0)&&(fam'=""):fam, 1:"Unknown")
}

}
