/// Community Idea DPI-I-772: production errors as an IRIS BI cube, grouped by component and
/// error type (the error text without its values, see <class>HRC.Ops.ErrorStats</class>).
/// Source: the interoperability Event Log, error entries only.
Class HRC.Cube.ProductionErrors Extends %DeepSee.CubeDefinition [ DependsOn = HRC.Ops.ErrorStats ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="HRCProductionErrors" displayName="Holiday Rush - Production Errors"
 description="Errors logged by the interoperability production, grouped by component and error type (Community Idea DPI-I-772)"
 sourceClass="Ens.Util.Log" buildRestriction="Type = 2" countMeasureName="Errors">
  <dimension name="Severity" displayName="Severity" hasAll="true" allCaption="All" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Severity" displayName="Severity" sourceExpression="&quot;Error&quot;"/>
    </hierarchy>
  </dimension>
  <dimension name="Component" displayName="Component" hasAll="true" allCaption="All Components" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Component" displayName="Component" sourceExpression="$select(%source.ConfigName'=&quot;&quot;:%source.ConfigName,1:&quot;(no component)&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="ErrorType" displayName="Error Type" hasAll="true" allCaption="All Error Types" allDisplayName="All">
    <hierarchy name="H1">
      <level name="ErrorType" displayName="Error Type" sourceExpression="##class(HRC.Ops.ErrorStats).Signature(%source.Text)"/>
    </hierarchy>
  </dimension>
  <dimension name="Logged" displayName="Logged" type="time" sourceProperty="TimeLogged" hasAll="true" allCaption="All Dates" allDisplayName="All">
    <hierarchy name="H1">
      <level name="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <listing name="Errors" fieldList="TimeLogged AS &quot;Logged (UTC)&quot;,ConfigName AS &quot;Component&quot;,Text AS &quot;Error&quot;,SessionId AS &quot;Session&quot;"/>
</cube>
}

}
