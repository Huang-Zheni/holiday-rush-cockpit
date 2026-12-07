/// Loads the CrunchCo "Holiday Rush" contest dataset into the SCO data model (SC_Data.*).
/// <p>Written in Embedded Python. The CSVs are fetched from the official contest repository
/// at a pinned commit (so reviewers get exactly the same snapshot), or read from a local folder.
/// The loader is idempotent: a row whose <code>uid</code> is already in the table is skipped,
/// so running it twice never duplicates data.</p>
Class HRC.Setup.DataLoader
{

/// Official contest dataset, pinned to a commit so the snapshot never moves under us.
Parameter DATASETURL = "https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/90f15b90705043aab2cd79092db925acc3604a62/dataset/";

/// Load every CSV of the contest dataset. <var>source</var> is either an http(s) base URL
/// ending in "/" or a local directory. Empty = <parameter>DATASETURL</parameter>.
/// Returns a JSON report (one entry per file: rows read, inserted, skipped, failed).
ClassMethod LoadAll(source As %String = "") As %String
{
    if source = "" { set source = ..#DATASETURL }
    quit ..LoadAllPy(source)
}

ClassMethod LoadAllPy(source As %String) As %String [ Language = python ]
{
import iris, csv, io, json, os, urllib.request

# file -> (table, {csv header: SC_Data column}). Headers not listed are matched to a
# column of the same name (case-insensitive). Load order respects the foreign keys.
SPEC = [
    ("locations.csv", "Location", {"ID": "uid", "State": "stateProvince", "Zip": "postalCode"}),
    ("carriers.csv", "Carrier", {"ID": "uid"}),
    ("products.csv", "Product", {"ID": "uid", "Brand": "productBrand", "Category": "productCategory",
                                 "Family": "productFamily", "ImageUrl": None}),
    ("suppliers.csv", "Supplier", {"ID": "uid", "PrimaryLocation": "primaryLocationId"}),
    ("customers.csv", "Customer", {"ID": "uid", "PrimaryLocation": "primaryLocationId"}),
    ("purchaseOrders.csv", "PurchaseOrder", {"ID": "uid", "Status": "orderStatus", "PlacedDate": "orderPlacedDate",
        "ShipTo": "shipToLocationId", "ValueCurrency": "orderCurrency", "RequestShipDate": "requestedShipDate"}),
    ("purchaseOrderLines.csv", "PurchaseOrderLine", {"ID": "uid", "OrderId": "purchaseOrderId",
        "UoM": "unitOfMeasure", "Currency": "valueCurrency"}),
    ("supplyShipments.csv", "SupplyShipment", {"ID": "uid", "OriginId": "originLocationId",
        "DestinationId": "destinationLocationId", "ShipDate": "actualShipDate", "ETA": "estimatedTimeOfArrival",
        "DeliveryDate": "deliveredDateTime", "RequestedDeliveryDate": "requestedTimeOfArrival",
        "CommittedDeliveryDate": "committedTimeOfArrival"}),
    ("supplyShipmentLines.csv", "SupplyShipmentLine", {"ID": "uid", "ShipmentId": "supplyShipmentId",
        "OrderLineId": "purchaseOrderLineId", "OrderId": "purchaseOrderId",
        "OrderLineNumber": "purchaseOrderLineNumber", "Quantity": "quantityShipped", "UoM": "unitOfMeasure"}),
    ("salesOrders.csv", "SalesOrder", {"ID": "uid", "Status": "orderStatus", "PlacedDate": "orderPlacedDate",
        "ShipTo": "shipToLocationId", "ValueCurrency": "orderCurrency", "RequestShipDate": "requestedShipDate",
        "Type": None}),
    ("salesOrderLines.csv", "SalesOrderLine", {"ID": "uid", "OrderId": "salesOrderId",
        "UoM": "unitOfMeasure", "Currency": "valueCurrency"}),
    ("salesShipments.csv", "SalesShipment", {"ID": "uid", "OriginId": "originLocationId",
        "DestinationId": "destinationLocationId", "ShipDate": "actualShipDate", "ETA": "estimatedTimeOfArrival",
        "DeliveryDate": "deliveredDateTime", "RequestedDeliveryDate": "requestedTimeOfArrival",
        "CommittedDeliveryDate": "committedTimeOfArrival"}),
    ("salesShipmentLines.csv", "SalesShipmentLine", {"ID": "uid", "ShipmentId": "salesShipmentId",
        "OrderLineId": "salesOrderLineId", "OrderId": "salesOrderId",
        "OrderLineNumber": "salesOrderLineNumber", "Quantity": "quantityShipped", "UoM": "unitOfMeasure"}),
    ("productInventory.csv", "ProductInventory", {"id": "uid", "LocationId": "siteLocationId",
        "UoM": "quantityUom"}),
    ("inventoryThresholds.csv", "InventoryThreshold", {"id": "uid", "LocationId": "siteLocationId",
        "UpperThreshold": "quantityUpperThreshold", "LowerThreshold": "quantityLowerThreshold"}),
    ("demandPlan.csv", "DemandPlan", {"ID": "uid", "Product": "productId", "Location": "locationId",
        "PeriodLength": "timeFrameDays", "QuantityUOM": "quantityUom"}),
    ("BOM.csv", "BOM", {"bomid": "uid", "Parent Item Id": "parentItemId", "Unit of Measure": "unitOfMeasure",
        "Is Alternate": "isAlternate"}),
]

def read_text(name):
    if source.lower().startswith("http"):
        with urllib.request.urlopen(source + name, timeout=60) as r:
            return r.read().decode("utf-8-sig")
    with open(os.path.join(source, name), encoding="utf-8-sig") as f:
        return f.read()

def table_columns(table):
    rs = iris.sql.exec("SELECT COLUMN_NAME, DATA_TYPE, IS_GENERATED, IS_IDENTITY FROM INFORMATION_SCHEMA.COLUMNS "
                       "WHERE TABLE_SCHEMA = 'SC_Data' AND TABLE_NAME = ?", table)
    cols = {}
    for name, dtype, gen, ident in rs:
        if name in ("ID", "recordCreatedTime", "lastUpdatedTime") or gen == "YES" or ident == "YES":
            continue
        cols[name.lower()] = (name, (dtype or "").lower())
    return cols

def convert(value, dtype):
    v = (value or "").strip()
    if v == "":
        return None
    if dtype == "bit":
        return 1 if v.upper() in ("YES", "Y", "TRUE", "1") else 0
    if dtype == "timestamp" and len(v) == 10:
        return v + " 00:00:00"
    return v

report = {"source": source, "files": []}
for fname, table, hmap in SPEC:
    entry = {"file": fname, "table": table, "read": 0, "inserted": 0, "skipped": 0, "failed": 0, "errors": [], "ignored": []}
    report["files"].append(entry)
    try:
        rows = list(csv.reader(io.StringIO(read_text(fname))))
    except Exception as e:
        entry["errors"].append("cannot read: " + str(e))
        continue
    if not rows:
        continue
    header, data = rows[0], [r for r in rows[1:] if any(c.strip() for c in r)]
    entry["read"] = len(data)
    cols = table_columns(table)
    plan = []   # (csv index, column name, data type)
    for i, h in enumerate(header):
        target = hmap.get(h, h)
        if target is None or target.lower() not in cols:
            entry["ignored"].append(h)
            continue
        name, dtype = cols[target.lower()]
        plan.append((i, name, dtype))
    # Location coordinates "lat, lon" also feed the latitude / longitude columns
    coord_idx = header.index("Coordinates") if (table == "Location" and "Coordinates" in header) else None
    extra = []
    if coord_idx is not None and "latitude" in cols and "longitude" in cols:
        extra = [cols["latitude"][0], cols["longitude"][0]]
    names = [p[1] for p in plan] + extra
    existing = set(r[0] for r in iris.sql.exec("SELECT uid FROM SC_Data.%s" % table))
    uid_pos = [k for k, p in enumerate(plan) if p[1].lower() == "uid"]
    stmts = {}   # one prepared INSERT per set of non-empty columns (empty values are left out, i.e. NULL)
    for r in data:
        r = r + [""] * (len(header) - len(r))
        values = [convert(r[i], dtype) for i, _, dtype in plan]
        if extra:
            parts = [x.strip() for x in r[coord_idx].split(",")]
            values += (parts + [None, None])[:2]
        uid = values[uid_pos[0]] if uid_pos else None
        if uid is None or uid in existing:
            entry["skipped"] += 1
            continue
        cols = tuple(k for k, v in enumerate(values) if v is not None)
        if cols not in stmts:
            stmts[cols] = iris.sql.prepare("INSERT INTO SC_Data.%s (%s) VALUES (%s)" % (
                table, ", ".join(names[k] for k in cols), ", ".join("?" * len(cols))))
        try:
            stmts[cols].execute(*[values[k] for k in cols])
            existing.add(uid)
            entry["inserted"] += 1
        except Exception as e:
            entry["failed"] += 1
            if len(entry["errors"]) < 3:
                entry["errors"].append("%s: %s" % (uid, str(e)[:300]))
return json.dumps(report)
}

/// Number of rows in each SC_Data table the dataset fills, as a JSON object.
ClassMethod Counts() As %DynamicObject
{
    set out = {}
    for t = "Location","Carrier","Product","Supplier","Customer","PurchaseOrder","PurchaseOrderLine","SupplyShipment","SupplyShipmentLine","SalesOrder","SalesOrderLine","SalesShipment","SalesShipmentLine","ProductInventory","InventoryThreshold","DemandPlan","BOM" {
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM SC_Data."_t)
        do rs.%Next()
        do out.%Set(t, +rs.%GetData(1))
    }
    quit out
}

}
