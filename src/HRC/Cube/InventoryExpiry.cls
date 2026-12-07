/// Task 4 cube: warehouse stock by expiry status (as of the snapshot date).
Class HRC.Cube.InventoryExpiry Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.ProductInventory, HRC.Cube.Util) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="HRCInventoryExpiry" displayName="Holiday Rush - Inventory Expiry"
 description="Stock lots by expiry status as of the snapshot date (expired / expiring before it can ship / good)"
 sourceClass="SC.Data.ProductInventory" countMeasureName="Lots">
  <dimension name="ExpiryStatus" displayName="Expiry Status" hasAll="true" allCaption="All Stock" allDisplayName="All">
    <hierarchy name="H1">
      <level name="ExpiryStatus" displayName="Expiry Status" sourceExpression="##class(HRC.Cube.InventoryExpiry).ExpiryStatus(%source.expirationDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="AtRisk" displayName="At Risk" hasAll="true" allCaption="All" allDisplayName="All">
    <hierarchy name="H1">
      <level name="AtRisk" displayName="At Risk" sourceExpression="$select($extract(##class(HRC.Cube.InventoryExpiry).ExpiryStatus(%source.expirationDate),1,3)=&quot;Exp&quot;:&quot;At Risk&quot;,1:&quot;OK&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Item" hasAll="true" allCaption="All Items" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Product" displayName="Item" sourceExpression="##class(HRC.Cube.Util).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>
  <dimension name="Location" displayName="Location" hasAll="true" allCaption="All Locations" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Location" displayName="Location" sourceProperty="siteLocationId"/>
    </hierarchy>
  </dimension>
  <measure name="Quantity" displayName="Quantity" sourceProperty="quantity" aggregate="SUM" type="number"/>
  <listing name="Lots" fieldList="uid AS &quot;Lot&quot;,productId AS &quot;Item&quot;,siteLocationId AS &quot;Location&quot;,quantity AS &quot;Qty&quot;,expirationDate AS &quot;Expires&quot;"/>
</cube>
}

/// "Expired", "Expiring before ship window" (within the minimum shelf life), "Good" or "No Expiry".
ClassMethod ExpiryStatus(expirationDate As %String) As %String
{
    set exp = ##class(HRC.Util.Config).ToH(expirationDate)
    quit:exp="" "No Expiry"
    set asOf = ##class(HRC.Util.Config).ToH(##class(HRC.Util.Config).AsOf())
    quit:exp<asOf "Expired"
    quit:exp<=(asOf + ##class(HRC.Util.Config).MinShelfDays()) "Expiring before ship window"
    quit "Good"
}

}
