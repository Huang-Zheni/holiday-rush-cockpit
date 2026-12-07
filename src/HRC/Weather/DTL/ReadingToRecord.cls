/// Maps a pipeline reading message onto the stored humidity record.
Class HRC.Weather.DTL.ReadingToRecord Extends Ens.DataTransformDTL [ DependsOn = (HRC.Weather.Msg.Reading, HRC.Data.HumidityReading) ]
{

Parameter IGNOREMISSINGSOURCE = 1;

Parameter REPORTERRORS = 1;

XData DTL [ XMLNamespace = "http://www.intersystems.com/dtl" ]
{
<transform sourceClass='HRC.Weather.Msg.Reading' targetClass='HRC.Data.HumidityReading' create='existing' language='objectscript' >
<assign value='source.locationId' property='target.locationId' action='set' />
<assign value='source.zone' property='target.zone' action='set' />
<assign value='##class(HRC.Weather.DTL.ReadingToRecord).NormalizeTime(source.readingTime)' property='target.readingTime' action='set' />
<assign value='source.relativeHumidity' property='target.relativeHumidity' action='set' />
<assign value='source.temperature' property='target.temperature' action='set' />
<assign value='source.dewPoint' property='target.dewPoint' action='set' />
<assign value='source.source' property='target.source' action='set' />
<assign value='+source.isForecast' property='target.isForecast' action='set' />
<assign value='$zdatetime($horolog,3)' property='target.loadedAt' action='set' />
</transform>
}

/// "2026-12-11T06:00" / "2026-12-11 06:00" / "2026-12-11 06:00:00" to "2026-12-11 06:00:00".
ClassMethod NormalizeTime(t As %String) As %String
{
    set t = $translate($zstrip(t, "<>W"), "T", " ")
    if $length(t) = 16 set t = t_":00"
    if $length(t) = 10 set t = t_" 00:00:00"
    quit t
}

}
