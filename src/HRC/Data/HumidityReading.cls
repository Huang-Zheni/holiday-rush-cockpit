/// One relative-humidity observation (or forecast) for a zone of a warehouse.
/// <p>Filled by the Holiday Rush Data Integration pipeline from two sources:
/// the Open-Meteo weather API (outdoor conditions at the warehouse, measured and forecast)
/// and the warehouse's own zone sensors (CSV files dropped by the sensor gateway).</p>
Class HRC.Data.HumidityReading Extends (%Persistent, %JSON.Adaptor)
{

/// SCO location uid of the warehouse (SC_Data.Location.uid)
Property locationId As %String(MAXLEN = 128) [ Required ];

/// "Outdoor" for weather data, or the warehouse zone of a sensor (e.g. "Loading Dock").
Property zone As %String(MAXLEN = 64) [ Required ];

/// Local time of the reading (warehouse time zone).
Property readingTime As %TimeStamp [ Required ];

/// Relative humidity in percent.
Property relativeHumidity As %Numeric(SCALE = 1);

/// Temperature in degrees Celsius.
Property temperature As %Numeric(SCALE = 1);

/// Dew point in degrees Celsius.
Property dewPoint As %Numeric(SCALE = 1);

/// Where the value came from, e.g. "open-meteo", "open-meteo-archive", "zone-sensor", "mock".
Property source As %String(MAXLEN = 64) [ Required ];

/// 1 if this is a forecast (not yet observed).
Property isForecast As %Boolean [ InitialExpression = 0 ];

/// When this row was last written.
Property loadedAt As %TimeStamp [ InitialExpression = {$zdatetime($ztimestamp, 3)} ];

Index ReadingKey On (locationId, zone, readingTime, source) [ Unique ];

Index TimeIdx On readingTime;

/// Opens the existing row for the same key, or returns a new object (used by the pipeline to upsert).
ClassMethod OpenOrNew(locationId As %String, zone As %String, readingTime As %String, source As %String) As HRC.Data.HumidityReading
{
    set obj = ..ReadingKeyOpen(locationId, zone, readingTime, source)
    quit $select($isobject(obj):obj, 1:..%New())
}


}
