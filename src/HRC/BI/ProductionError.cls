/// Power BI / external BI table: One row per production error, with its error type (Community Idea DPI-I-772).
/// Filled by <class>HRC.BI.Refresh</class>; read it through ODBC/JDBC as <b>HRC_BI.ProductionError</b>.
Class HRC.BI.ProductionError Extends %Persistent [ Final ]
{

Property loggedAt As %TimeStamp;

Property loggedDate As %Date;

Property component As %String(MAXLEN=200);

Property errorType As %String(MAXLEN=200);

Property errorText As %String(MAXLEN=2000);

Property sessionId As %Integer;

}
