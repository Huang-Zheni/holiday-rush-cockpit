/// One-step installation of the Holiday Rush Cockpit into the SCO "SC" namespace:
/// loads the CrunchCo data, builds the cubes, creates the KPIs, publishes the REST API and the
/// dashboard, and adds the humidity Data Integration pipeline to the SCO production.
/// <p>Run it from the SC namespace: <code>do ##class(HRC.Setup.Installer).Install("/home/irisowner/hrc")</code>.
/// Every step is idempotent, so it can be run again at any time.</p>
Class HRC.Setup.Installer
{

Parameter PRODUCTION = "SC.Core.BP.SCDefaultProduction";

/// <var>root</var>: folder that holds the project (web/ and data/ subfolders).
/// <var>dataSource</var>: URL or folder of the contest CSVs ("" = official repository, pinned commit).
/// <var>weatherMode</var>: "live" (Open-Meteo, falls back to mock offline) or "mock".
ClassMethod Install(root As %String = "/home/irisowner/hrc", dataSource As %String = "", weatherMode As %String = "live") As %DynamicObject
{
    set log = {"root":(root)}
    set root = ##class(%File).NormalizeDirectory(root)
    // the contest CSVs ship with the project (data/crunchco); otherwise read them from the pinned GitHub commit
    if (dataSource = "") && ##class(%File).Exists(root_"data/crunchco/locations.csv") set dataSource = root_"data/crunchco/"
    do ..Step(log, "data", "##class(HRC.Setup.DataLoader).LoadAll("""_dataSource_""")")
    do log.%Set("counts", ##class(HRC.Setup.DataLoader).Counts())
    do ..Step(log, "cubes", "##class(HRC.Setup.Installer).BuildCubes()")
    do ..Step(log, "kpis", "##class(HRC.KPI.Setup).CreateAll()")
    do ..Step(log, "webapps", "##class(HRC.Setup.Installer).WebApps("""_root_""")")
    do ..Step(log, "production", "##class(HRC.Setup.Installer).Production("""_root_""","""_weatherMode_""")")
    do ..Step(log, "sensorData", "##class(HRC.Setup.Installer).LoadSensorData("""_root_""")")
    do ..Step(log, "weather", "##class(HRC.Weather.Report).IngestDirect("""_##class(HRC.Util.Config).Warehouse()_""","""_weatherMode_""")")
    do ..Step(log, "gatewaySample", "##class(HRC.Setup.Installer).DropGatewaySample("""_root_""")")
    do ..Step(log, "humidityCube", "##class(HRC.Setup.Installer).BuildCubes(""HRCWarehouseHumidity,HRCProductionErrors"")")
    do ..Step(log, "biTables", "##class(HRC.BI.Refresh).Run()")
    do ..Step(log, "dashboard", "##class(HRC.Setup.Dashboard).Install()")
    quit log
}

/// Drop the sample sensor-gateway file (with some bad lines) into the inbox once, and wait until
/// the production's File service has picked it up, so the production error stats have data.
ClassMethod DropGatewaySample(root As %String) As %DynamicObject
{
    if $get(^HRC.Ops("gatewaySample")) '= "" quit {"sample":"already dropped", "at":(^HRC.Ops("gatewaySample"))}
    set name = "zone-sensors-gateway-20261211.csv"
    set src = root_"data/inbox-samples/"_name, inbox = ##class(%File).NormalizeDirectory(root_"inbox")
    if '##class(%File).Exists(src) quit {"sample":"not found", "file":(src)}
    if '##class(%File).CopyFile(src, inbox_name) quit {"sample":"copy failed", "to":(inbox_name)}
    set ^HRC.Ops("gatewaySample") = $zdatetime($horolog, 3)
    // the File service polls every few seconds; the BPL then works asynchronously
    for i = 1:1:60 { quit:'##class(%File).Exists(inbox_name)  hang 1 }
    hang 5
    quit {"sample":(name), "picked":('##class(%File).Exists(inbox_name)), "waitedSeconds":(i + 5)}
}

/// Called by IPM (module.xml, Activate phase). Copies web/ and data/ to a stable folder under the
/// instance's manager directory, so the web app keeps working after IPM removes its staging folder,
/// then runs <method>Install</method>. The install log is written to that folder (install-log.json).
ClassMethod InstallFromIPM(root As %String) As %Status
{
    set sc = $$$OK
    // IPM runs this inside its own transaction; some SCO / Ensemble calls end open transactions,
    // so remember the level and give IPM back what it had (otherwise its TCOMMIT fails).
    set tlevel = $tlevel
    try {
        set root = ##class(%File).NormalizeDirectory(root)
        set target = ##class(%File).NormalizeDirectory(##class(%File).ManagerDirectory()_"holidayrush")
        if target '= root {
            for dir = "web", "data" {
                do ##class(%File).CopyDir(root_dir, target_dir, 1, , 1)
            }
        }
        set log = ..Install(target)
        do ##class(HRC.Tests).WriteFile(target_"install-log.json", log.%ToJSON())
        write !,"Holiday Rush Cockpit installed. Dashboard: http://localhost:52773/holidayrush/index.html",!
    } catch e {
        set sc = e.AsStatus()
    }
    while $tlevel < tlevel { tstart }
    quit sc
}

/// Run one step, record its result or error in the log.
ClassMethod Step(log As %DynamicObject, name As %String, expr As %String)
{
    set start = $zh
    try {
        set result = $xecute("() quit "_expr)
        if $isobject(result) {
            do log.%Set(name, result)
        } elseif ($extract(result) = "{") || ($extract(result) = "[") {
            do log.%Set(name, ##class(%DynamicAbstractObject).%FromJSON(result))
        } else {
            do log.%Set(name, result)
        }
    } catch e {
        do log.%Set(name, {"error":(e.DisplayString())})
    }
    do log.%Set(name_"Seconds", $fnumber($zh - start, "", 1))
}

/// Build (or rebuild) the app's cubes and SCO's own cubes that read the same data.
ClassMethod BuildCubes(only As %String = "") As %DynamicObject
{
    set out = {}
    set list = $select(only'="":$listfromstring(only), 1:$listbuild("HRCSupplierDelivery", "HRCInventoryExpiry", "HRCSalesOrders", "HRCSalesRevenue", "HRCWarehouseHumidity", "HRCProductionErrors",
        "SupplyShipmentCube", "ProductInventoryCube", "SalesOrderCube", "SalesOrderLineCube", "SalesShipmentCube", "ConsolidatedInventoryCube"))
    set p = 0
    while $listnext(list, p, cube) {
        for try = 1:1:3 {
            set sc = ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0)
            quit:$$$ISOK(sc)
            quit:$system.Status.GetErrorText(sc)'["lock"
            hang 10
        }
        do out.%Set(cube, $select($$$ISOK(sc):"built", 1:$system.Status.GetErrorText(sc)))
    }
    quit out
}

/// Create the REST API (/api/holidayrush/v1) and the dashboard page (/holidayrush) web applications.
ClassMethod WebApps(root As %String) As %DynamicObject
{
    set out = {}, ns = $namespace
    new $namespace
    set $namespace = "%SYS"
    // demo setup: no login, the apps run with %All so a reviewer can open the dashboard at once
    set props("NameSpace") = ns, props("Enabled") = 1, props("AutheEnabled") = 64, props("MatchRoles") = ":%All"
    set props("DispatchClass") = "HRC.API.REST", props("Description") = "Holiday Rush Cockpit REST API"
    set props("CookiePath") = "/api/holidayrush/v1/"
    do out.%Set("/api/holidayrush/v1", ..SaveApp("/api/holidayrush/v1", .props))
    kill props
    set props("NameSpace") = ns, props("Enabled") = 1, props("AutheEnabled") = 64, props("MatchRoles") = ":%All"
    set props("Path") = ##class(%File).NormalizeDirectory(root_"web"), props("ServeFiles") = 1, props("Recurse") = 1
    set props("Description") = "Holiday Rush Cockpit - Sam's warehouse dashboard", props("CookiePath") = "/holidayrush/"
    do out.%Set("/holidayrush", ..SaveApp("/holidayrush", .props))
    quit out
}

ClassMethod SaveApp(name As %String, ByRef props) As %String [ Internal ]
{
    if ##class(Security.Applications).Exists(name) {
        set sc = ##class(Security.Applications).Modify(name, .props), action = "updated"
    } else {
        set sc = ##class(Security.Applications).Create(name, .props), action = "created"
    }
    quit $select($$$ISOK(sc):action, 1:$system.Status.GetErrorText(sc))
}

/// Add the humidity Data Integration pipeline to SCO's production (without recompiling the
/// production class) and apply it to the running production.
ClassMethod Production(root As %String, weatherMode As %String = "live") As %DynamicObject
{
    set out = {}
    set inbox = ##class(%File).NormalizeDirectory(root_"inbox"), archive = ##class(%File).NormalizeDirectory(root_"inbox/processed")
    do ##class(%File).CreateDirectoryChain(inbox), ##class(%File).CreateDirectoryChain(archive)
    set prod = ##class(Ens.Config.Production).%OpenId(..#PRODUCTION)
    if '$isobject(prod) quit {"error":("Production not found: "_..#PRODUCTION)}
    do ..UpsertItem(prod, "HRC Humidity Process", "HRC.Weather.HumidityProcess", 1, "")
    do ..UpsertItem(prod, "HRC Weather Service", "HRC.Weather.Service", 1,
        $listbuild($listbuild("Host", "Mode", weatherMode), $listbuild("Host", "TargetConfigName", "HRC Humidity Process"), $listbuild("Adapter", "CallInterval", "3600")))
    do ..UpsertItem(prod, "HRC Sensor File Service", "HRC.Weather.SensorFileService", 1,
        $listbuild($listbuild("Host", "TargetConfigName", "HRC Humidity Process"), $listbuild("Adapter", "FilePath", inbox),
                   $listbuild("Adapter", "FileSpec", "*.csv"), $listbuild("Adapter", "ArchivePath", archive), $listbuild("Adapter", "CallInterval", "30")))
    set sc = prod.%Save()
    do out.%Set("saved", $select($$$ISOK(sc):1, 1:$system.Status.GetErrorText(sc)))
    set sc = ##class(Ens.Director).GetProductionStatus(.name, .state)
    if state = 1 {
        set sc = ##class(Ens.Director).UpdateProduction(120)
        do out.%Set("update", $select($$$ISOK(sc):"applied to running production", 1:$system.Status.GetErrorText(sc)))
    } else {
        set sc = ##class(Ens.Director).StartProduction(..#PRODUCTION)
        do out.%Set("start", $select($$$ISOK(sc):"production started", 1:$system.Status.GetErrorText(sc)))
    }
    quit out
}

/// Add or update one config item. <var>settings</var>: $lb($lb(target, name, value), ...).
ClassMethod UpsertItem(prod As Ens.Config.Production, name As %String, class As %String, enabled As %Boolean, settings As %List) As Ens.Config.Item [ Internal ]
{
    set item = ""
    for i = 1:1:prod.Items.Count() {
        if prod.Items.GetAt(i).Name = name { set item = prod.Items.GetAt(i)  quit }
    }
    if '$isobject(item) {
        set item = ##class(Ens.Config.Item).%New()
        set item.Name = name
        do prod.Items.Insert(item)
    }
    set item.ClassName = class, item.Enabled = enabled, item.PoolSize = 1, item.Category = "Holiday Rush"
    set p = 0
    while $listnext(settings, p, s) {
        set target = $list(s, 1), sname = $list(s, 2), value = $list(s, 3), found = 0
        for j = 1:1:item.Settings.Count() {
            set st = item.Settings.GetAt(j)
            if (st.Name = sname) && (st.Target = target) { set st.Value = value, found = 1  quit }
        }
        if 'found {
            set st = ##class(Ens.Config.Setting).%New()
            set st.Name = sname, st.Target = target, st.Value = value
            do item.Settings.Insert(st)
        }
    }
    quit item
}

/// Load the warehouse zone-sensor dataset (our own dataset, data/zone-sensors.csv) through the
/// same transform + alert rules the pipeline uses. New sensor files dropped into inbox/ are
/// picked up by the "HRC Sensor File Service" of the production.
ClassMethod LoadSensorData(root As %String) As %DynamicObject
{
    set file = ##class(%File).NormalizeFilename(root_"data/zone-sensors.csv")
    if '##class(%File).Exists(file) quit {"skipped":("not found: "_file)}
    quit ##class(HRC.Weather.Report).LoadSensorFile(file)
}

}
