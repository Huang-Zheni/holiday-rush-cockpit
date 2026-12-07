/// Creates the Holiday Rush Business KPIs in Supply Chain Orchestrator, through SCO's own
/// KPI API (<class>SC.Core.API.KPI.KpiApiImpl</class>), so they show up in SCO like any other KPI
/// and can be read with <code>GET /api/SC/scbi/v1/kpi/values/{name}</code>.
Class HRC.KPI.Setup
{

/// All KPI definitions of the app, as SCO KPI JSON.
ClassMethod Definitions() As %DynamicArray
{
    set watch = ##class(HRC.Util.Config).HumidityWatch(), alert = ##class(HRC.Util.Config).HumidityAlert()
    quit [
        {
            "name": "HRC_SupplierLateDelivery",
            "label": "Supplier Late Delivery %",
            "description": "Share of delivered supply shipments that arrived after the day the supplier committed to (or the requested day if no commitment). Lower is better; on-time delivery = 100 - this value.",
            "type": "DeepSee", "baseObject": "SupplyShipment", "status": "Active",
            "watchingThreshold": 25, "warningThreshold": 40, "issueKpi": false,
            "deepseeKpiSpec": {
                "cube": "HRCSupplierDelivery", "valueType": "percentage",
                "kpiConditions": ["[DeliveryStatus].[H1].[DeliveryStatus].&[Late]"],
                "baseConditions": ["[Delivered].[H1].[Delivered].&[Delivered]"],
                "kpiDimensions": [
                    {"name": "supplier", "label": "Supplier", "cubeDimension": "[Supplier].[H1].[Supplier]"},
                    {"name": "category", "label": "Ingredient Category", "cubeDimension": "[Category].[H1].[Category]"}
                ]
            }
        },
        {
            "name": "HRC_OpenShipmentsAtRisk",
            "label": "Open Supply Shipments At Risk",
            "description": "Supply shipments not delivered yet whose ETA is already after the promised day. These are the calls Sam should make this morning.",
            "type": "DeepSee", "baseObject": "SupplyShipment", "status": "Active",
            "watchingThreshold": 5, "warningThreshold": 15, "issueKpi": false,
            "deepseeKpiSpec": {
                "cube": "HRCSupplierDelivery", "valueType": "raw",
                "kpiConditions": ["[DeliveryStatus].[H1].[DeliveryStatus].&[Open - At Risk]"],
                "kpiDimensions": [
                    {"name": "supplier", "label": "Supplier", "cubeDimension": "[Supplier].[H1].[Supplier]"}
                ]
            }
        },
        {
            "name": "HRC_ExpiringInventoryPct",
            "label": "% Expiring Inventory",
            "description": "Share of the warehouse stock (units) that is expired or expires before it could still ship (within the minimum shelf life, 21 days by default).",
            "type": "DeepSee", "baseObject": "ProductInventory", "status": "Active",
            "watchingThreshold": 10, "warningThreshold": 20, "issueKpi": false,
            "deepseeKpiSpec": {
                "cube": "HRCInventoryExpiry", "valueType": "percentage", "kpiMeasure": "Quantity",
                "kpiConditions": ["[AtRisk].[H1].[AtRisk].&[At Risk]"],
                "baseConditions": [],
                "kpiDimensions": [
                    {"name": "item", "label": "Item", "cubeDimension": "[Product].[H1].[Product]"},
                    {"name": "status", "label": "Expiry Status", "cubeDimension": "[ExpiryStatus].[H1].[ExpiryStatus]"}
                ]
            }
        },
        {
            "name": "HRC_LateSalesOrders",
            "label": "# Late Store Orders (open)",
            "description": "Store orders that are late right now: in transit with an ETA after the committed delivery day, or not shipped although the committed ship day has passed. Orders already delivered late are history and not counted.",
            "type": "DeepSee", "baseObject": "SalesOrder", "status": "Active",
            "watchingThreshold": 10, "warningThreshold": 30, "issueKpi": false,
            "deepseeKpiSpec": {
                "cube": "HRCSalesOrders", "valueType": "raw",
                "kpiConditions": ["[Late].[H1].[Late].&[Late]"],
                "kpiDimensions": [
                    {"name": "store", "label": "Store", "cubeDimension": "[Customer].[H1].[Customer]"},
                    {"name": "status", "label": "Delivery Status", "cubeDimension": "[LateStatus].[H1].[LateStatus]"}
                ]
            }
        },
        {
            "name": "HRC_RevenueByBasket",
            "label": "Revenue by Basket",
            "description": "Store order revenue by gift basket.",
            "type": "DeepSee", "baseObject": "SalesOrderLine", "status": "Active",
            "issueKpi": false,
            "deepseeKpiSpec": {
                "cube": "HRCSalesRevenue", "valueType": "raw", "kpiMeasure": "Revenue",
                "kpiConditions": [],
                "kpiDimensions": [
                    {"name": "basket", "label": "Basket", "cubeDimension": "[Product].[H1].[Product]"},
                    {"name": "store", "label": "Store", "cubeDimension": "[Customer].[H1].[Customer]"}
                ]
            }
        },
        {
            "name": "HRC_WarehouseHumidity",
            "label": "Warehouse Relative Humidity (max, %)",
            "description": ("Highest relative humidity measured or forecast at the warehouse. Above "_watch_"% soft goods start to go stale; above "_alert_"% Sam gets an issue."),
            "type": "DeepSee", "baseObject": "HumidityReading", "status": "Active",
            "watchingThreshold": (watch), "warningThreshold": (alert), "issueKpi": false,
            "deepseeKpiSpec": {
                "cube": "HRCWarehouseHumidity", "valueType": "raw", "kpiMeasure": "MaxHumidity",
                "kpiConditions": [],
                "kpiDimensions": [
                    {"name": "zone", "label": "Warehouse Zone", "cubeDimension": "[Zone].[H1].[Zone]"},
                    {"name": "source", "label": "Source", "cubeDimension": "[Source].[H1].[Source]"}
                ]
            }
        },
        {
            "name": "HRC_ProductionErrors",
            "label": "Production Errors",
            "description": "Errors logged by the interoperability production (data pipelines), by component and by error type: the error text without its values, so errors of the same kind are counted together. Community Idea DPI-I-772.",
            "type": "DeepSee", "baseObject": "Ens.Util.Log", "status": "Active",
            "watchingThreshold": 1, "warningThreshold": 25, "issueKpi": false,
            "deepseeKpiSpec": {
                "cube": "HRCProductionErrors", "valueType": "raw",
                "kpiConditions": ["[Severity].[H1].[Severity].&[Error]"],
                "kpiDimensions": [
                    {"name": "component", "label": "Component", "cubeDimension": "[Component].[H1].[Component]"},
                    {"name": "errorType", "label": "Error Type", "cubeDimension": "[ErrorType].[H1].[ErrorType]"}
                ]
            }
        }
    ]
}

/// Create or update every KPI. Returns a JSON array with what happened to each.
ClassMethod CreateAll() As %DynamicArray
{
    set out = [], it = ..Definitions().%GetIterator()
    while it.%GetNext(, .def) {
        do out.%Push(..Upsert(def))
    }
    quit out
}

/// Create (or replace) one KPI definition through the SCO KPI API.
ClassMethod Upsert(def As %DynamicObject) As %DynamicObject
{
    set name = def.name, res = {"kpi":(name)}
    // the SCO API implementation expects to run inside a REST request
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        if ..Exists(name) {
            set r = ##class(SC.Core.API.KPI.KpiApiImpl).UpdateKpiDefinition(name, def)
            set res.action = "updated"
        } else {
            set r = ##class(SC.Core.API.KPI.KpiApiImpl).CreateKpiDefinition(def)
            set res.action = "created"
        }
        set res.httpStatus = %response.Status
        if $isobject($get(r)) set res.response = r
        if '..Exists(name) set res.action = res.action_" (API did not save it)"
    } catch e {
        set res.action = "error", res.error = e.DisplayString()
    }
    // fallback: save the persistent definition directly if the API refused
    if '..Exists(name) {
        set sc = ..SaveDirect(def)
        set res.fallback = $select($$$ISOK(sc):"saved directly", 1:$system.Status.GetErrorText(sc))
    }
    quit res
}

ClassMethod Exists(name As %String) As %Boolean
{
    &sql(SELECT ID INTO :id FROM SC_Core_Analytics_KPI.KpiDefinition WHERE name = :name)
    quit SQLCODE=0
}

ClassMethod SaveDirect(def As %DynamicObject) As %Status
{
    set obj = ##class(SC.Core.Analytics.KPI.KpiDefinition).%New()
    set sc = obj.%JSONImport(def)
    quit:$$$ISERR(sc) sc
    quit obj.%Save()
}

/// Read a KPI value through SCO's Business KPI engine, optionally expanded by one of its dimensions.
ClassMethod Value(name As %String, expandDimension As %String = "") As %DynamicAbstractObject
{
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        if expandDimension '= "" set %request.Data("expandDimension", 1) = expandDimension
        set io = $io
        open "/dev/null" use "/dev/null"
        set r = ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiValue(name)
        use io close "/dev/null"
    } catch e {
        if $get(io) '= "" use io close "/dev/null"
        set r = {"error": (e.DisplayString())}
    }
    quit r
}

}
