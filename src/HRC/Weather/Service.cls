/// Business Service of the humidity Data Integration pipeline: every <code>CallInterval</code>
/// seconds it asks the weather source for the outdoor humidity at the warehouse (the last
/// days and the forecast) and sends one reading per hour to the humidity process.
Class HRC.Weather.Service Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// SCO location uid of the warehouse.
Property LocationId As %String [ InitialExpression = "LOC-WARE-001" ];

/// "live" = Open-Meteo (falls back to mock data if the internet cannot be reached), "mock" = offline demo data.
Property Mode As %String(VALUELIST = ",live,mock") [ InitialExpression = "live" ];

/// Days of past observations to (re)load on each poll.
Property PastDays As %Integer [ InitialExpression = 2 ];

/// Days of forecast to load on each poll.
Property ForecastDays As %Integer [ InitialExpression = 4 ];

/// Where the readings go.
Property TargetConfigName As Ens.DataType.ConfigName [ InitialExpression = "HRC Humidity Process" ];

Parameter SETTINGS = "LocationId:Basic,Mode:Basic,PastDays:Basic,ForecastDays:Basic,TargetConfigName:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    set sc = $$$OK
    try {
        set count = ..Poll(.source)
        $$$LOGINFO("Sent "_count_" "_source_" humidity readings for "_..LocationId)
    } catch e {
        set sc = e.AsStatus()
    }
    quit sc
}

/// Fetch and send one batch. Returns the number of readings sent.
Method Poll(Output source As %String) As %Integer
{
    set json = ..Fetch(..LocationId, ..Mode, ..PastDays, ..ForecastDays, .source)
    set arr = [].%FromJSON(json), n = 0, it = arr.%GetIterator()
    while it.%GetNext(, .p) {
        set msg = ##class(HRC.Weather.Msg.Reading).%New()
        set msg.locationId = ..LocationId, msg.zone = "Outdoor", msg.readingTime = p.time
        set msg.relativeHumidity = p.rh, msg.temperature = p.t, msg.dewPoint = p.dp
        set msg.source = source, msg.isForecast = +p.forecast
        $$$THROWONERROR(sc, ..SendRequestAsync(..TargetConfigName, msg))
        set n = n + 1
    }
    quit n
}

/// Returns the weather JSON for a location; <var>source</var> tells which source was used.
ClassMethod Fetch(locationId As %String, mode As %String = "live", pastDays As %Integer = 2, forecastDays As %Integer = 4, Output source As %String) As %String
{
    if '##class(HRC.Weather.Fetch).Coordinates(locationId, .lat, .lon) {
        $$$ThrowStatus($$$ERROR($$$GeneralError, "No coordinates for location "_locationId))
    }
    if mode '= "mock" {
        try {
            set json = ##class(HRC.Weather.Fetch).Forecast(lat, lon, pastDays, forecastDays)
            set source = "open-meteo"
            return json
        } catch e {
            // offline: fall through to the mock series
        }
    }
    set source = "mock"
    quit ##class(HRC.Weather.Fetch).Mock($zdate($horolog - pastDays, 3), (pastDays + forecastDays) * 24, pastDays * 24)
}

}
