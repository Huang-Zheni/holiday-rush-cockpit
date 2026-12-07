/// Power BI / external BI table: One row per inventory lot with its expiry status on the snapshot date (Tasks 2 and 4).
/// Filled by <class>HRC.BI.Refresh</class>; read it through ODBC/JDBC as <b>HRC_BI.InventoryLot</b>.
Class HRC.BI.InventoryLot Extends %Persistent [ Final ]
{

Property lotId As %String(MAXLEN=128);

Property itemId As %String(MAXLEN=64);

Property item As %String(MAXLEN=200);

Property category As %String(MAXLEN=100);

Property location As %String(MAXLEN=128);

Property quantity As %Numeric;

Property expirationDate As %Date;

Property daysToExpiry As %Integer;

Property expiryStatus As %String(MAXLEN=40);

Property atRisk As %Integer;

Property atRiskQuantity As %Numeric;

}
