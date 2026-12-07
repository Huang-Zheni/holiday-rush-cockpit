/// Request message of the humidity Data Integration pipeline: one reading from a weather API
/// or from a warehouse zone sensor.
Class HRC.Weather.Msg.Reading Extends Ens.Request
{

Property locationId As %String(MAXLEN = 128);

Property zone As %String(MAXLEN = 64);

/// Local time, "YYYY-MM-DD HH:MM" or "YYYY-MM-DDTHH:MM" (normalized by the DTL).
Property readingTime As %String(MAXLEN = 32);

Property relativeHumidity As %Numeric(SCALE = 1);

Property temperature As %Numeric(SCALE = 1);

Property dewPoint As %Numeric(SCALE = 1);

Property source As %String(MAXLEN = 64);

Property isForecast As %Boolean;


}
