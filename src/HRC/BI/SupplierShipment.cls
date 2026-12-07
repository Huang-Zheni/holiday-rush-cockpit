/// Power BI / external BI table: One row per supply shipment, with the on-time rules of the cockpit applied (Task 1).
/// Filled by <class>HRC.BI.Refresh</class>; read it through ODBC/JDBC as <b>HRC_BI.SupplierShipment</b>.
Class HRC.BI.SupplierShipment Extends %Persistent [ Final ]
{

Property shipmentId As %String(MAXLEN=128);

Property supplier As %String(MAXLEN=200);

Property category As %String(MAXLEN=100);

Property promisedDate As %Date;

Property deliveredDate As %Date;

Property etaDate As %Date;

Property deliveryStatus As %String(MAXLEN=40);

Property delivered As %Integer;

Property onTime As %Integer;

Property late As %Integer;

Property atRisk As %Integer;

Property daysLate As %Integer;

Property poValue As %Numeric(SCALE=2);

}
