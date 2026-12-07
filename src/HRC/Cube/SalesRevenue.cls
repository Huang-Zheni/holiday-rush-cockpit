/// Task 4 cube: revenue and units by basket (store order lines).
Class HRC.Cube.SalesRevenue Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SalesOrderLine, HRC.Cube.Util, HRC.Sales.Util) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="HRCSalesRevenue" displayName="Holiday Rush - Revenue by Basket"
 description="Revenue and units of CrunchCo gift baskets from store order lines" sourceClass="SC.Data.SalesOrderLine" countMeasureName="Lines">
  <dimension name="Product" displayName="Basket" hasAll="true" allCaption="All Baskets" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Product" displayName="Basket" sourceExpression="##class(HRC.Cube.Util).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>
  <dimension name="Customer" displayName="Store" hasAll="true" allCaption="All Stores" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Customer" displayName="Store" sourceExpression="##class(HRC.Sales.Util).CustomerName(##class(HRC.Sales.Util).OrderField(%source.salesOrderId,&quot;customerId&quot;))"/>
    </hierarchy>
  </dimension>
  <dimension name="OrderPlaced" displayName="Order Placed" type="time" sourceExpression="##class(HRC.Util.Config).ToH(##class(HRC.Sales.Util).OrderField(%source.salesOrderId,&quot;orderPlacedDate&quot;))" hasAll="true" allCaption="All Dates" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Week" timeFunction="WeekYear"/>
      <level name="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="Revenue" displayName="Revenue" sourceProperty="value" aggregate="SUM" type="number" scale="2"/>
  <measure name="Units" displayName="Units" sourceProperty="quantity" aggregate="SUM" type="number"/>
</cube>
}

}
