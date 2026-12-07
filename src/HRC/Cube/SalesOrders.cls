/// Task 4 cube: store (sales) orders and whether they are late.
Class HRC.Cube.SalesOrders Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SalesOrder, HRC.Sales.Util) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="HRCSalesOrders" displayName="Holiday Rush - Store Orders"
 description="CrunchCo store orders with on-time / late status" sourceClass="SC.Data.SalesOrder" countMeasureName="Orders">
  <dimension name="LateStatus" displayName="Delivery Status" hasAll="true" allCaption="All Orders" allDisplayName="All">
    <hierarchy name="H1">
      <level name="LateStatus" displayName="Delivery Status" sourceExpression="##class(HRC.Sales.Util).OrderLateStatus(%source.uid,%source.orderStatus,%source.committedShipDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="Late" displayName="Late" hasAll="true" allCaption="All" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Late" displayName="Late" sourceExpression="##class(HRC.Sales.Util).IsLate(%source.uid,%source.orderStatus,%source.committedShipDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="Customer" displayName="Store" hasAll="true" allCaption="All Stores" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Customer" displayName="Store" sourceExpression="##class(HRC.Sales.Util).CustomerName(%source.customerId)"/>
    </hierarchy>
  </dimension>
  <dimension name="OrderStatus" displayName="Order Status" hasAll="true" allCaption="All" allDisplayName="All">
    <hierarchy name="H1">
      <level name="OrderStatus" displayName="Order Status" sourceProperty="orderStatus"/>
    </hierarchy>
  </dimension>
  <dimension name="CommittedDelivery" displayName="Committed Delivery" type="time" sourceProperty="committedDeliveryDate" hasAll="true" allCaption="All Dates" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Week" timeFunction="WeekYear"/>
      <level name="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="OrderValue" displayName="Order Value" sourceProperty="orderValue" aggregate="SUM" type="number" scale="2"/>
  <listing name="Orders" fieldList="uid AS &quot;Order&quot;,customerId AS &quot;Store&quot;,orderStatus AS &quot;Status&quot;,committedShipDate AS &quot;Committed Ship&quot;,committedDeliveryDate AS &quot;Committed Delivery&quot;,orderValue AS &quot;Value&quot;"/>
</cube>
}

}
