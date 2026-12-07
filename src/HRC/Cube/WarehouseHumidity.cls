/// Task 3/4 cube: humidity at the warehouse, by zone, source and time (observed and forecast).
Class HRC.Cube.WarehouseHumidity Extends %DeepSee.CubeDefinition [ DependsOn = HRC.Data.HumidityReading ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="HRCWarehouseHumidity" displayName="Holiday Rush - Warehouse Humidity"
 description="Relative humidity at the CrunchCo warehouse: outdoor weather (observed and forecast) and zone sensors"
 sourceClass="HRC.Data.HumidityReading" countMeasureName="Readings">
  <dimension name="Zone" displayName="Zone" hasAll="true" allCaption="All Zones" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Zone" displayName="Zone" sourceProperty="zone"/>
    </hierarchy>
  </dimension>
  <dimension name="Source" displayName="Source" hasAll="true" allCaption="All Sources" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Source" displayName="Source" sourceProperty="source"/>
    </hierarchy>
  </dimension>
  <dimension name="Forecast" displayName="Observed / Forecast" hasAll="true" allCaption="All" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Forecast" displayName="Observed / Forecast" sourceExpression="$select(%source.isForecast:&quot;Forecast&quot;,1:&quot;Observed&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="Location" displayName="Location" hasAll="true" allCaption="All Locations" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Location" displayName="Location" sourceProperty="locationId"/>
    </hierarchy>
  </dimension>
  <dimension name="ReadingTime" displayName="Reading Time" type="time" sourceProperty="readingTime" hasAll="true" allCaption="All Times" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Day" timeFunction="DayMonthYear"/>
      <level name="Hour" timeFunction="HourNumber"/>
    </hierarchy>
  </dimension>
  <measure name="MaxHumidity" displayName="Max Humidity %" sourceProperty="relativeHumidity" aggregate="MAX" type="number" scale="1"/>
  <measure name="AvgHumidity" displayName="Avg Humidity %" sourceProperty="relativeHumidity" aggregate="AVG" type="number" scale="1"/>
  <measure name="MaxTemperature" displayName="Max Temperature C" sourceProperty="temperature" aggregate="MAX" type="number" scale="1"/>
  <measure name="HoursAboveAlert" displayName="Hours At/Above Alert" sourceExpression="$select(%source.relativeHumidity&gt;=##class(HRC.Util.Config).HumidityAlert():1,1:0)" aggregate="SUM" type="integer"/>
  <listing name="Readings" fieldList="readingTime AS &quot;Time&quot;,zone AS &quot;Zone&quot;,relativeHumidity AS &quot;RH %&quot;,temperature AS &quot;Temp C&quot;,source AS &quot;Source&quot;,isForecast AS &quot;Forecast&quot;"/>
</cube>
}

}
