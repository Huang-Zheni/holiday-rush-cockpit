/// Power BI / external BI table: One row per store order line: revenue by basket (Task 4).
/// Filled by <class>HRC.BI.Refresh</class>; read it through ODBC/JDBC as <b>HRC_BI.RevenueLine</b>.
Class HRC.BI.RevenueLine Extends %Persistent [ Final ]
{

Property orderId As %String(MAXLEN=128);

Property store As %String(MAXLEN=200);

Property basketId As %String(MAXLEN=64);

Property basket As %String(MAXLEN=200);

Property placedDate As %Date;

Property toDate As %Integer;

Property units As %Numeric;

Property revenue As %Numeric(SCALE=2);

}
