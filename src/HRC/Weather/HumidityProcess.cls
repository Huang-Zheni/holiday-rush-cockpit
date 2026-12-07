/// Business Process of the humidity Data Integration pipeline:
/// transform the reading (DTL), upsert it into <class>HRC.Data.HumidityReading</class>,
/// then let the alert rules decide whether Sam needs an SCO issue.
Class HRC.Weather.HumidityProcess Extends Ens.BusinessProcessBPL [ ClassType = persistent, DependsOn = (HRC.Weather.Msg.Reading, HRC.Weather.DTL.ReadingToRecord) ]
{

XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='HRC.Weather.Msg.Reading' height='2000' width='2000' >
<context>
<property name='RecordId' type='%String' instantiate='0' />
<property name='Alert' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='500' />
</parameters>
</property>
</context>
<sequence xend='200' yend='450' >
<scope name='Transform and save reading' xpos='200' ypos='250' >
<code name='Transform and save' xpos='200' ypos='350' >
<![CDATA[
 Set tTime = ##class(HRC.Weather.DTL.ReadingToRecord).NormalizeTime(request.readingTime)
 Set tTarget = ##class(HRC.Data.HumidityReading).OpenOrNew(request.locationId, request.zone, tTime, request.source)
 Set status = ##class(HRC.Weather.DTL.ReadingToRecord).Transform(request, .tTarget)
 If $$$ISOK(status) { Set status = tTarget.%Save() }
 If $$$ISERR(status) { Throw ##class(%Exception.StatusException).CreateFromStatus(status) }
 Set context.RecordId = tTarget.%Id()
 Set context.Alert = ##class(HRC.Weather.Alerts).Evaluate(context.RecordId)
]]>
</code>
<faulthandlers>
<catchall xpos='200' ypos='450' >
<code name='Log skipped reading' xpos='200' ypos='550' >
<![CDATA[ $$$LOGERROR("Humidity reading not stored ('"_request.zone_"' at '"_request.readingTime_"'): "_$system.Status.GetErrorText(context.%LastError)) ]]>
</code>
</catchall>
</faulthandlers>
</scope>
</sequence>
</process>
}


}
