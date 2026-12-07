/// Task 1 cube: on-time delivery of suppliers, from supply shipments and their purchase orders.
/// <p>One fact per supply shipment. A shipment is "On Time" when it was delivered on or before
/// the day the supplier committed to (falling back to the requested day). Open shipments whose
/// ETA is already past the promise are flagged "Open - At Risk" so Sam can call the supplier
/// before the candy canes are late, not after.</p>
Class HRC.Cube.SupplierDelivery Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SupplyShipment, HRC.Cube.Util) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="HRCSupplierDelivery" displayName="Holiday Rush - Supplier Delivery"
 description="On-time delivery of CrunchCo suppliers (supply shipments vs. committed and PO dates)"
 sourceClass="SC.Data.SupplyShipment" countMeasureName="Shipments" defaultListing="Shipments">
  <dimension name="Supplier" displayName="Supplier" hasAll="true" allCaption="All Suppliers" allDisplayName="All Suppliers">
    <hierarchy name="H1">
      <level name="Supplier" displayName="Supplier" sourceExpression="##class(HRC.Cube.Util).SupplierName(%source.supplierId)"/>
    </hierarchy>
  </dimension>
  <dimension name="DeliveryStatus" displayName="Delivery Status" hasAll="true" allCaption="All Shipments" allDisplayName="All">
    <hierarchy name="H1">
      <level name="DeliveryStatus" displayName="Delivery Status" sourceExpression="##class(HRC.Cube.Util).DeliveryStatus(%source.deliveredDateTime,%source.committedTimeOfArrival,%source.requestedTimeOfArrival,%source.estimatedTimeOfArrival)"/>
    </hierarchy>
  </dimension>
  <dimension name="Delivered" displayName="Delivered" hasAll="true" allCaption="All" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Delivered" displayName="Delivered" sourceExpression="##class(HRC.Cube.Util).Delivered(%source.deliveredDateTime)"/>
    </hierarchy>
  </dimension>
  <dimension name="Category" displayName="Ingredient Category" hasAll="true" allCaption="All Categories" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Category" displayName="Ingredient Category" sourceExpression="##class(HRC.Cube.Util).ShipmentCategory(%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="PromisedDate" displayName="Promised Date" type="time" sourceExpression="##class(HRC.Util.Config).ToH(##class(HRC.Cube.Util).PromisedDate(%source.committedTimeOfArrival,%source.requestedTimeOfArrival))" hasAll="true" allCaption="All Dates" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Month" timeFunction="MonthYear"/>
      <level name="Week" timeFunction="WeekYear"/>
      <level name="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="OnTime" displayName="On-Time Deliveries" sourceExpression="##class(HRC.Cube.Util).OnTime(%source.deliveredDateTime,%source.committedTimeOfArrival,%source.requestedTimeOfArrival)" aggregate="SUM" type="integer"/>
  <measure name="DaysLate" displayName="Avg Days Late" sourceExpression="##class(HRC.Cube.Util).DaysLate(%source.deliveredDateTime,%source.committedTimeOfArrival,%source.requestedTimeOfArrival)" aggregate="AVG" type="number" scale="1"/>
  <measure name="DaysLateVsPO" displayName="Avg Days Late vs PO Request" sourceExpression="##class(HRC.Cube.Util).DaysLateVsPO(%source.uid,%source.deliveredDateTime)" aggregate="AVG" type="number" scale="1"/>
  <measure name="POValue" displayName="PO Value" sourceExpression="##class(HRC.Cube.Util).PurchaseOrderValue(%source.uid)" aggregate="SUM" type="number" scale="2"/>
  <listing name="Shipments" fieldList="uid AS &quot;Shipment&quot;,supplierId AS &quot;Supplier&quot;,actualShipDate AS &quot;Shipped&quot;,committedTimeOfArrival AS &quot;Promised&quot;,estimatedTimeOfArrival AS &quot;ETA&quot;,deliveredDateTime AS &quot;Delivered&quot;,status AS &quot;Status&quot;"/>
</cube>
}

}
