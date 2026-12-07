# Holiday Rush Cockpit

**A Monday-morning cockpit for Sam, the CrunchCo warehouse manager, built on InterSystems Supply Chain Orchestrator (SCO).**
One page tells Sam what to do first: which supplier to call, which lot to pack, which stock to pull, which store orders are late, and when damp weather is about to ruin the cookies.

## TL;DR

```bash
git clone https://github.com/Huang-Zheni/holiday-rush-cockpit.git
cd holiday-rush-cockpit
docker compose up -d --build
```

Open **http://localhost:52773/holidayrush/index.html** (first build takes a few minutes; it loads the CrunchCo data, builds the cubes and creates the KPIs inside the image).

Try the API: `curl "http://localhost:52773/api/holidayrush/v1/lots/next?item=PART004"`

> Ports 52773 and 1972 must be free. If the SCO quick-start (`sco-ce-setup`) is running, stop it first: `docker compose -f sco-ce-setup/docker-compose.yml stop`.

![Holiday Rush Cockpit: the morning briefing and today's list](docs/cockpit.png)

## What it answers for Sam

On the contest snapshot (2026-12-11) the page opens with one sentence: **6 of 8 baskets can only be packed if shipments that are already overdue show up.** Then:

- Supplier on-time delivery is **59.6%**; the worst is North Pole Confections at 55.6%.
- **23** supply shipments are running past their promised day.
- **56.7%** of the stock is expired or expires within 21 days (8 expired lots, 54 expiring).
- **69** store orders are late right now.
- The loading dock went over 75% humidity on three days, and damp weather is forecast.

Each of those becomes a line on **today's list**, ranked, that Sam ticks off.

| | |
|---|---|
| ![Can we pack the next three weeks?](docs/cockpit-baskets.png) | ![Humidity zones, forecast and SCO issues](docs/cockpit-humidity.png) |
| ![Suppliers and shipments to chase](docs/cockpit-suppliers.png) | ![SCO KPIs and data pipeline health](docs/cockpit-system.png) |

## The four contest tasks

| Task | What we built | SCO features used |
|---|---|---|
| 1. Supplier performance KPI | Cube `HRCSupplierDelivery` (on time against the promised day, days late, PO value). SCO KPIs `HRC_SupplierLateDelivery` and `HRC_OpenShipmentsAtRisk`, per supplier. | Analytics cube, Business KPI |
| 2. Next-expiring lot API | `GET /lots/next?item=` returns the in-stock lot that expires next. It skips expired lots and lots expiring within 21 days of the ship date (`minDays` changes the window), says why each other lot was skipped, and builds a pick plan for a quantity. | SCO inventory data, REST |
| 3. Humidity alerts | One Data Integration pipeline (Business Service, BPL, DTL) stores hourly readings from live Open-Meteo weather and from warehouse zone sensors (CSV drop folder). It opens an SCO Issue when a zone passes 75% or the forecast shows 6 hours or more at 90%. KPI `HRC_WarehouseHumidity`. | Data Integration, Business KPI, Issue Management |
| 4. Warehouse dashboard | `/holidayrush/index.html`: the briefing, today's list, baskets, suppliers, stock with the lot lookup, humidity, store orders, and every KPI value from the SCO engine. KPIs `HRC_ExpiringInventoryPct`, `HRC_LateSalesOrders`, `HRC_RevenueByBasket`. Works on a phone, prints the list. | Business KPI |

## Beyond the tasks

| | What it does | SCO features used |
|---|---|---|
| **A list Sam can work through** | Today's list is ranked, shared and tickable. Ticks are stored in IRIS, so the office PC and the tablet on the floor show the same list. Ticking a humidity action **closes the SCO Issue** with a resolution note, and taking the tick back reopens it. | Issue Management |
| **Basket readiness** | Open store orders are exploded through the bill of materials into ingredient needs per day, and checked against usable stock (the shelf-life rule of Task 2) and the shipments still on the way. This is what connects a late supplier to the store orders it puts at risk. | SC_Data BOM, ProductInventory, SupplyShipment, SalesOrder |
| **Data pipeline health** | Community Idea [DPI-I-772](https://ideas.intersystems.com/ideas/DPI-I-772): production errors grouped by error type, with count, share, last seen and a Visual Trace link. Cube `HRCProductionErrors`, KPI `HRC_ProductionErrors`. | Interoperability Event Log, IRIS BI, Business KPI |
| **Power BI report** | The same numbers in an external BI tool, see below. | SQL (ODBC) |

## Bonus points

| Bonus | Points | Where |
|---|---|---|
| Own dataset | 3 | `data/zone-sensors.csv` (warehouse zone humidity) + live Open-Meteo weather |
| Business Intelligence Visualization | 3 | Power BI report on SCO data: [`bi/HolidayRushCockpit.pbix`](bi/HolidayRushCockpit.pbix), connected with the InterSystems IRIS connector to the `HRC_BI` tables (see *Power BI* above) |
| Embedded Python | 3 | `HRC.Setup.DataLoader`, `HRC.Weather.Fetch` |
| Docker | 2 | `Dockerfile`, `docker-compose.yml` |
| IPM | 2 | `module.xml` |
| Community Idea implemented | 4 | [DPI-I-772](https://ideas.intersystems.com/ideas/DPI-I-772) "error stats visualizer for production": `HRC.Ops.ErrorStats`, cube `HRCProductionErrors`, KPI `HRC_ProductionErrors`, dashboard panel *Data pipeline health* |
| Online demo | 2 | _link_ |
| Article on Developer Community | 2 | _link_ |
| Second article (translation) | 1 | _link_ |
| Bug reports for SCO | up to 3 | _links_ |
| YouTube video | 3 | _link_ |
| Survey | 1 | _to do_ |


## See it inside SCO

Everything is created through SCO's own APIs, so it is also there without the cockpit (sign in with `_SYSTEM` / `SYS`):

- KPI values from SCO's KPI API: http://localhost:52773/api/SC/scbi/v1/kpi/values/HRC_SupplierLateDelivery?expandDimension=supplier
- The humidity pipeline in the production: http://localhost:52773/csp/sc/EnsPortal.ProductionConfig.zen (items *HRC Weather Service*, *HRC Sensor File Service*, *HRC Humidity Process*)
- The cubes in the Analyzer: http://localhost:52773/csp/sc/_DeepSee.UI.Analyzer.zen?CUBE=HRCSupplierDelivery.cube
- The issues: `SELECT uid, status, severity, description, resolutionNote FROM SC_Data.Issue WHERE issueCategory = 'Humidity'`

To try the sensor pipeline yourself, copy a CSV like `data/inbox-samples/zone-sensors-gateway-20261211.csv` into the container's inbox folder (`/usr/irissys/mgr/holidayrush/inbox`) and watch the humidity section and the pipeline health panel.

## REST API (`/api/holidayrush/v1`)

| Method | Path | Returns |
|---|---|---|
| GET | `/lots/next?item=PART004&asOf=2026-12-11&minDays=21&qty=500` | next lot to pack, skipped lots with reasons, pick plan (item by id or name) |
| GET | `/lots/next/{item}` | same, item in the path |
| GET | `/inventory/expiry` | % of stock expired / expiring, per item |
| GET | `/suppliers/performance` | on-time %, days late, open shipments at risk per supplier |
| GET | `/humidity` | zone readings, outdoor forecast, open humidity issues |
| POST | `/humidity/poll` | fetch the weather now (runs the Business Service) |
| GET | `/sales/late` | store orders late right now |
| GET | `/sales/revenue` | revenue by basket |
| GET | `/kpis` | values of all HRC KPIs from the SCO KPI engine |
| GET | `/supply/readiness?days=21` | baskets that cannot be packed, or only if overdue shipments arrive (BOM x stock x shipments) |
| GET | `/ops/errors?hours=168` | production errors grouped by error type and component (Community Idea DPI-I-772) |
| POST | `/actions/done` | tick an action off today's list; an action that came from an SCO Issue closes that Issue (and reopens it when the tick is taken back) |
| GET | `/selftest` | runs the 52 checks and returns the verdict |
| GET | `/briefing` | everything above in one call, with ranked actions |

## How it works

```
Open-Meteo (live)  ─┐                                   ┌─> HRC.Data.HumidityReading ─> cube HRCWarehouseHumidity ─> KPI
zone-sensor CSVs   ─┴─> Business Service ─> BPL ─> DTL ─┤
                                                        └─> rules ─> SCO Issue (Issue Management)
SC_Data (CrunchCo) ─> cubes ─> SCO KPIs ─┐
                  ─> lot picker / rules ─┴─> REST API ─> dashboard
```

- `src/HRC/Lots/Picker.cls`: FEFO lot selection (first-expired, first-out) with a shelf-life cut-off
- `src/HRC/Cube/*`: five IRIS BI cubes on SCO data and our humidity table
- `src/HRC/KPI/Setup.cls`: KPI definitions created through SCO's KPI API
- `src/HRC/Weather/*`: interoperability pipeline, Open-Meteo client (Embedded Python), alert rules
- `src/HRC/Briefing.cls`: turns the numbers into ranked actions for Sam
- `data/zone-sensors.csv`: our own dataset: hourly humidity for 4 warehouse zones, Nov 20 – Dec 11 (generator in `tools/`)
- `src/HRC/Ops/ErrorStats.cls`: production error statistics (Community Idea DPI-I-772)
- `data/inbox-samples/`: a sensor-gateway file with some bad lines, dropped into the inbox once at install so the error stats show real pipeline errors
- `data/crunchco/`: the contest dataset (MIT, InterSystems Developer Community), pinned so the build works offline

## Community Idea DPI-I-772: why it matters to Sam

[DPI-I-772](https://ideas.intersystems.com/ideas/DPI-I-772) (status *Community Opportunity*) asks for an error-stats graph, dashboard or KPI for productions. For Sam this is the difference between "the humidity chart looks calm" and "the humidity chart looks calm **because the Loading Dock sensor has been sending `n/a` since 6 am**". The *Data pipeline health* panel groups production errors by type (the error text without its values), so three hundred rejected readings show up as one row: *Loading Dock sensor sends no value - 300 times - last seen 08:30*, with a Visual Trace link for IT. A new error type also shows up in Today's actions, and the KPI `HRC_ProductionErrors` turns yellow as soon as readings are being lost.

## Power BI (external BI tool)

[`bi/HolidayRushCockpit.pbix`](bi/HolidayRushCockpit.pbix) is a Power BI Desktop report on the SCO data, built with Power BI's **InterSystems Health Insight** connector (the IRIS connector included in Power BI Desktop):

![Power BI report on the SCO data](docs/powerbi.png)

- **Monday Morning**: on-time delivery %, shipments at risk, expiring inventory %, late store orders, revenue to date and production errors; on-time % by supplier; units expired or expiring by item; humidity by zone over time; revenue by basket.
- **Store Orders and Data Pipeline**: store orders late right now by store; production errors by error type (Community Idea DPI-I-772).

The report reads flat tables that the app fills with the same rules as the cockpit, cubes and KPIs, so the numbers match (59.6% on time, 23 shipments at risk, 56.7% expiring, 69 late orders): `HRC_BI.SupplierShipment`, `HRC_BI.InventoryLot`, `HRC_BI.StoreOrder`, `HRC_BI.RevenueLine`, `HRC_BI.ProductionError` and `HRC_Data.HumidityReading`. Refresh them with `do ##class(HRC.BI.Refresh).Run()`.

The colours and fonts come from [`bi/holiday-rush-theme.json`](bi/holiday-rush-theme.json), so the report matches the cockpit.

To refresh the report against your container: install the [InterSystems IRIS ODBC driver](https://github.com/intersystems-community/iris-driver-distribution/tree/main/ODBC/windows), open the .pbix, and connect to host `localhost`, port `1972`, namespace `SC`, user `_SYSTEM`, password `SYS`. The Community Edition allows only a few connections, so in Power BI set *Options > Current file > Data load > Parallel loading of tables* to **One (disable parallel loading)**.

## Install with IPM

The package is published in the InterSystems community package registry. In an SCO terminal:

```
zn "SC"
zpm "enable -community"
zpm "install holiday-rush-cockpit"
```

`enable -community` is needed once, because a fresh SCO namespace does not use the community registry yet. From a clone, use `zpm "load /path/to/holiday-rush-cockpit"` instead. Needs SCO (namespace `SC`).

How to check that it worked:

1. `zpm "list"` shows `holiday-rush-cockpit 1.0.0`.
2. http://localhost:52773/api/holidayrush/v1/selftest answers `all 52 checks passed`.
3. http://localhost:52773/holidayrush/index.html opens the cockpit.

## Tests

Open http://localhost:52773/api/holidayrush/v1/selftest (there is a link at the bottom of the cockpit). It runs 52 checks in about 20 seconds and answers with the verdict and every check: data counts, lot rules, basket readiness, ticking an action closes its SCO Issue, Power BI tables, cubes, every KPI through the SCO engine, the humidity pipeline, production error stats, REST and the page.

From a terminal:

```bash
echo 'do ##class(HRC.Tests).Run("/tmp") halt' | docker compose exec -T sco iris session IRIS -U SC
```

## About the dates

The contest data is a snapshot of **2026-12-11**, so orders, stock and the zone sensors are as of that day. The outdoor weather is **live** for the warehouse location, because a forecast from the past would not warn anyone. The cockpit says so in its header, speaks of the weather as "today" and "tomorrow", and closes damp-weather warnings by itself once their day has passed.

## A note on security

This is a contest demo: the cockpit page and its REST API are served without a login so that it opens with one click. For real use, switch the two web applications (`/holidayrush` and `/api/holidayrush/v1`) to password authentication and give them a role with only the rights they need.

## License

MIT. The CrunchCo dataset in `data/crunchco/` is © InterSystems Developer Community, MIT.
