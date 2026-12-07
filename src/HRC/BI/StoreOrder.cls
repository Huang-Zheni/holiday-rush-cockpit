/// Power BI / external BI table: One row per store order with its late status (Task 4).
/// Filled by <class>HRC.BI.Refresh</class>; read it through ODBC/JDBC as <b>HRC_BI.StoreOrder</b>.
Class HRC.BI.StoreOrder Extends %Persistent [ Final ]
{

Property orderId As %String(MAXLEN=128);

Property store As %String(MAXLEN=200);

Property orderStatus As %String(MAXLEN=40);

Property placedDate As %Date;

Property committedShipDate As %Date;

Property committedDeliveryDate As %Date;

Property lateStatus As %String(MAXLEN=40);

Property lateNow As %Integer;

Property orderValue As %Numeric(SCALE=2);

}
