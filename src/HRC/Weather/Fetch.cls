/// Weather source for the humidity pipeline (Embedded Python).
/// <p>Uses the free Open-Meteo API (no API key): the forecast endpoint for the last days and
/// the coming days, and the archive endpoint for history. If the network is not available
/// (offline review machine), <method>Mock</method> produces a deterministic damp-winter
/// series so the rest of the pipeline can still be tried.</p>
Class HRC.Weather.Fetch
{

/// Hourly outdoor humidity for a location as a JSON array of
/// {"time":"YYYY-MM-DDTHH:MM","rh":..,"t":..,"dp":..,"forecast":0|1}.
/// Raises a Python exception if the API cannot be reached.
ClassMethod Forecast(lat As %String, lon As %String, pastDays As %Integer = 2, forecastDays As %Integer = 4, tz As %String = "America/New_York") As %String [ Language = python ]
{
import json, urllib.request, urllib.parse, datetime
q = urllib.parse.urlencode({"latitude": lat, "longitude": lon, "timezone": tz,
    "hourly": "relative_humidity_2m,temperature_2m,dew_point_2m",
    "past_days": int(pastDays), "forecast_days": int(forecastDays)})
with urllib.request.urlopen("https://api.open-meteo.com/v1/forecast?" + q, timeout=30) as r:
    data = json.loads(r.read().decode("utf-8"))
h = data["hourly"]
# Open-Meteo answers in local time; anything after the current local hour is a forecast
offset = datetime.timedelta(seconds=data.get("utc_offset_seconds", 0))
now_local = (datetime.datetime.utcnow() + offset).strftime("%Y-%m-%dT%H:%M")
out = []
for i, t in enumerate(h["time"]):
    rh = h["relative_humidity_2m"][i]
    if rh is None:
        continue
    out.append({"time": t, "rh": rh, "t": h["temperature_2m"][i], "dp": h["dew_point_2m"][i],
                "forecast": 1 if t > now_local else 0})
return json.dumps(out)
}

/// Hourly observed history (Open-Meteo archive, ERA5) between two dates (YYYY-MM-DD).
ClassMethod Archive(lat As %String, lon As %String, startDate As %String, endDate As %String, tz As %String = "America/New_York") As %String [ Language = python ]
{
import json, urllib.request, urllib.parse
q = urllib.parse.urlencode({"latitude": lat, "longitude": lon, "timezone": tz,
    "hourly": "relative_humidity_2m,temperature_2m,dew_point_2m",
    "start_date": startDate, "end_date": endDate})
with urllib.request.urlopen("https://archive-api.open-meteo.com/v1/archive?" + q, timeout=60) as r:
    data = json.loads(r.read().decode("utf-8"))
h = data["hourly"]
out = []
for i, t in enumerate(h["time"]):
    rh = h["relative_humidity_2m"][i]
    if rh is None:
        continue
    out.append({"time": t, "rh": rh, "t": h["temperature_2m"][i], "dp": h["dew_point_2m"][i], "forecast": 0})
return json.dumps(out)
}

/// Offline stand-in: a deterministic series around <var>start</var> (YYYY-MM-DD) with a winter
/// storm on the third day, so alerts can be demonstrated without internet access.
ClassMethod Mock(start As %String, hours As %Integer = 144, firstForecastHour As %Integer = 48) As %String [ Language = python ]
{
import json, math, datetime
t0 = datetime.datetime.strptime(start[:10], "%Y-%m-%d")
out = []
for k in range(int(hours)):
    t = t0 + datetime.timedelta(hours=k)
    daily = 8 * math.cos((t.hour - 5) / 24 * 2 * math.pi)          # damp at dawn, drier afternoon
    storm = 30 * math.exp(-((k - 66) / 10.0) ** 2)                  # storm peaks ~ day 3, 18:00
    rh = max(35.0, min(99.0, 64 + daily + storm))
    temp = 1.5 - 4 * math.cos((t.hour - 15) / 24 * 2 * math.pi) + (2 if 55 < k < 80 else 0)
    dp = temp - (100 - rh) / 5.0
    out.append({"time": t.strftime("%Y-%m-%dT%H:%M"), "rh": round(rh, 1), "t": round(temp, 1),
                "dp": round(dp, 1), "forecast": 1 if k >= int(firstForecastHour) else 0})
return json.dumps(out)
}

/// Latitude and longitude of an SCO location, from SC_Data.Location ("" if unknown).
ClassMethod Coordinates(locationId As %String, Output lat As %String, Output lon As %String) As %Boolean
{
    set (lat, lon) = ""
    &sql(SELECT latitude, longitude, coordinates INTO :lat, :lon, :coords FROM SC_Data.Location WHERE uid = :locationId)
    quit:SQLCODE'=0 0
    if (lat = "") || (lon = "") {
        set lat = $zstrip($piece(coords, ",", 1), "<>W"), lon = $zstrip($piece(coords, ",", 2), "<>W")
    }
    quit (lat '= "") && (lon '= "")
}

}
