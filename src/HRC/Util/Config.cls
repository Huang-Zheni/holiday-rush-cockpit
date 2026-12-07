/// Settings for the Holiday Rush Cockpit, kept in ^HRC.Config so they can be changed
/// without recompiling (e.g. <code>set ^HRC.Config("asOf")="2026-12-14"</code>).
Class HRC.Util.Config
{

/// The contest data is a snapshot "as of Friday, December 11, 2026": everything up to that day
/// has happened, after it are open orders and forecast. All "today" logic uses this date
/// unless it is overridden.
Parameter DEFAULTASOF = "2026-12-11";

/// The one regional warehouse of CrunchCo.
Parameter DEFAULTWAREHOUSE = "LOC-WARE-001";

/// "Too soon to ship": lots expiring within this many days of the ship date are skipped.
Parameter DEFAULTMINSHELFDAYS = 21;

/// Relative humidity (%) at which soft goods (cookies, gingerbread) start to go stale.
Parameter DEFAULTHUMIDITYWATCH = 65;

/// Relative humidity (%) at which an issue is raised for Sam.
Parameter DEFAULTHUMIDITYALERT = 75;

ClassMethod Get(key As %String, default As %String = "") As %String
{
    quit $get(^HRC.Config(key), default)
}

ClassMethod Set(key As %String, value As %String)
{
    set ^HRC.Config(key) = value
}

/// Business "today" in ODBC date format (YYYY-MM-DD).
ClassMethod AsOf() As %String
{
    quit ..Get("asOf", ..#DEFAULTASOF)
}

ClassMethod Warehouse() As %String
{
    quit ..Get("warehouse", ..#DEFAULTWAREHOUSE)
}

ClassMethod MinShelfDays() As %Integer
{
    quit +..Get("minShelfDays", ..#DEFAULTMINSHELFDAYS)
}

ClassMethod HumidityWatch() As %Numeric
{
    quit +..Get("humidityWatch", ..#DEFAULTHUMIDITYWATCH)
}

ClassMethod HumidityAlert() As %Numeric
{
    quit +..Get("humidityAlert", ..#DEFAULTHUMIDITYALERT)
}

/// ODBC date (YYYY-MM-DD, time part ignored) to $horolog day number; "" if empty/invalid.
ClassMethod ToH(odbc As %String) As %String
{
    set d = $piece($zstrip(odbc, "<>W"), " ", 1)
    quit:d="" ""
    quit $zdateh(d, 3, , , , , , , "")
}

/// $horolog day number to ODBC date.
ClassMethod FromH(h As %Integer) As %String
{
    quit $zdate(h, 3)
}

}
