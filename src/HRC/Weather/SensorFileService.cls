/// Business Service of the humidity Data Integration pipeline for the warehouse's own zone
/// sensors: the sensor gateway drops CSV files into a folder, one line per reading:
/// <pre>locationId,zone,readingTime,relativeHumidity,temperature,source</pre>
/// Each line becomes a reading message for the humidity process.
Class HRC.Weather.SensorFileService Extends Ens.BusinessService
{

Parameter ADAPTER = "EnsLib.File.InboundAdapter";

Property TargetConfigName As Ens.DataType.ConfigName [ InitialExpression = "HRC Humidity Process" ];

Parameter SETTINGS = "TargetConfigName:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

Method OnProcessInput(pInput As %Stream.Object, Output pOutput As %RegisteredObject) As %Status
{
    set sc = $$$OK, n = 0, bad = 0
    try {
        do pInput.Rewind()
        set header = pInput.ReadLine(), lineNo = 1
        while 'pInput.AtEnd {
            set line = $zstrip(pInput.ReadLine(), "<>WC"), lineNo = lineNo + 1
            continue:line=""
            set msg = ..ParseLine(line, .reason)
            if '$isobject(msg) {
                // one Event Log error per rejected line: the production error stats group them by type
                set bad = bad + 1
                $$$LOGERROR("Rejected sensor line "_lineNo_" of "_##class(%File).GetFilename(pInput.Attributes("Filename"))_": "_reason)
                continue
            }
            $$$THROWONERROR(sc, ..SendRequestAsync(..TargetConfigName, msg))
            set n = n + 1
        }
        $$$LOGINFO("Sensor file "_pInput.Attributes("Filename")_": "_n_" readings sent, "_bad_" lines skipped")
    } catch e {
        set sc = e.AsStatus()
    }
    quit sc
}

/// One CSV line to a reading message ("" if the line is not valid; <var>reason</var> says why).
ClassMethod ParseLine(line As %String, Output reason As %String) As HRC.Weather.Msg.Reading
{
    set reason = ""
    set loc = $piece(line, ",", 1), zone = $piece(line, ",", 2), time = $piece(line, ",", 3)
    set rh = $piece(line, ",", 4), temp = $piece(line, ",", 5), src = $piece(line, ",", 6)
    if $length(line, ",") < 4 { set reason = "expected 6 comma-separated fields, got "_$length(line, ",") quit "" }
    if loc = "" { set reason = "locationId is missing" quit "" }
    if zone = "" { set reason = "zone is missing" quit "" }
    if time = "" { set reason = "readingTime is missing" quit "" }
    if rh = "" { set reason = "relativeHumidity is missing (sensor '"_zone_"' sent no value)" quit "" }
    if '$isvalidnum(rh) { set reason = "relativeHumidity is not a number: '"_rh_"' (sensor '"_zone_"')" quit "" }
    if (rh < 0) || (rh > 100) { set reason = "relativeHumidity out of range 0-100: "_rh_" (sensor '"_zone_"')" quit "" }
    set msg = ##class(HRC.Weather.Msg.Reading).%New()
    set msg.locationId = loc, msg.zone = zone, msg.readingTime = time
    set msg.relativeHumidity = +rh, msg.source = $select(src'="":src, 1:"zone-sensor"), msg.isForecast = 0
    if $isvalidnum(temp) set msg.temperature = +temp
    quit msg
}

}
