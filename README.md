# Holiday Rush Cockpit

[![Clean install + self-test](https://github.com/Huang-Zheni/holiday-rush-cockpit/actions/workflows/ci.yml/badge.svg)](https://github.com/Huang-Zheni/holiday-rush-cockpit/actions/workflows/ci.yml)

**A Monday-morning cockpit for Sam, the CrunchCo warehouse manager, built on InterSystems Supply Chain Orchestrator (SCO).**
One page tells Sam what to do first: which supplier to call, which lot to pack, which stock to pull, which store orders are late, and when damp weather is about to ruin the cookies.

## TL;DR

**Try it live: https://holiday-rush-cockpit.developer.iris-cloud.app/holidayrush/index.html** (InterSystems Developer Cloud, no install)

Or run it yourself:

```bash
git clone https://github.com/Huang-Zheni/holiday-rush-cockpit.git
cd holiday-rush-cockpit
docker compose up -d --build
```

Open **http://localhost:52773/holidayrush/index.html** (first build takes a few minutes; it loads the CrunchCo data, builds the cubes and creates the KPIs inside the image).

Or, after the clone, double-click **`start-windows.cmd`** (Windows) or run `sh start.sh` (macOS, Linux): it checks that Docker is running, builds and starts, waits until the cockpit answers, and opens it in your browser.

Try the API: `curl "http://localhost:52773/api/holidayrush/v1/lots/next?item=PART004"`

> Ports 52773 and 1972 must be free. If the SCO quick-start (`sco-ce-setup`) is running, stop it first: `docker compose -f sco-ce-setup/docker-compose.yml stop`. Or use other ports: `HRC_WEB_PORT=8080 HRC_SUPERSERVER_PORT=1973 docker compose up -d --build --wait`, then open http://localhost:8080/holidayrush/index.html. With `--wait`, the command returns once the cockpit answers.

![Holiday Rush Cockpit: the morning briefing and today's list](docs/cockpit.png)

**Watch the 4-minute demo: https://youtu.be/lTroLNMcGSI**

## Reviewer's three-minute tour

If you only have three minutes, look at these three things in the cockpit (http://localhost:52773/holidayrush/index.html):

1. **The top of the page answers "what do I do first?"** One sentence written from the data, six numbers, and *Today's list*, ranked. Tick the Loading Dock humidity line: the note says which SCO Issue it closed (Tasks 3 and 4).
2. **Baskets > How late can deliveries be?** Candy canes have no slack: one day late and 223 store orders are hit. Gingerbread can wait 7 days. This links Task 1 (late suppliers) and Task 2 (usable stock) to the store orders Sam has to ship.
3. **The self-test link at the bottom of the page** runs 65 checks in about 20 seconds, from data counts to every KPI through SCO's engine. GitHub Actions runs the same self-test on every push, after building the app from a clean clone with the quick-start command ([workflow](.github/workflows/ci.yml)).

Everything else is listed below: the [five-minute walkthrough](#five-minute-walkthrough-be-sam-on-monday-morning), [the four contest tasks](#the-four-contest-tasks), the [bonus points](#bonus-points) with links, and the [REST API](#rest-api-apiholidayrushv1).

## What it answers for Sam

On the contest snapshot (2026-12-11) the page opens with one sentence: **6 of 8 baskets can only be packed if shipments that are already overdue show up.** Then:

- Supplier on-time delivery is **59.6%**; the worst is North Pole Confections at 55.6%.
- **23** supply shipments are running past their promised day.
- **52.6%** of the stock expires within 21 days (54 lots), and another **4.1%** has already expired (8 lots): 56.7% in all cannot ship.
- **69** store orders are late right now.
- The loading dock went over 75% humidity on three days, and damp weather is forecast.

Each of those becomes a line on **today's list**, ranked, that Sam ticks off.

How each number is counted (the cockpit, the cubes, the SCO KPIs and Power BI use the same rules):

- **Promised day** of a shipment: its committed arrival date, or the requested one if nothing was committed.
- **On time** (supplier): delivered on or before the promised day. The on-time % counts delivered shipments only.
- **Running past the promised day** (supplier): not delivered yet, and the ETA is already after the promised day.
- **Expired / expiring** (stock): the lot expired before the snapshot day, or expires within 21 days of it, too soon to sit on a store shelf.
- **Late store order**: a shipment for it is not delivered and its ETA is after the promised day (58), or nothing has shipped, the order is not closed and its committed ship date has passed (11). Orders that were delivered late in the past (946) are counted separately and are not on the list, since nothing can be done about them now.

| | |
|---|---|
| ![Can we pack the next three weeks?](docs/cockpit-baskets.png) | ![Humidity zones, forecast and SCO issues](docs/cockpit-humidity.png) |
| ![Suppliers and shipments to chase](docs/cockpit-suppliers.png) | ![SCO KPIs and data pipeline health](docs/cockpit-system.png) |

## Five-minute walkthrough: be Sam on Monday morning

Open http://localhost:52773/holidayrush/index.html and follow Sam's morning. Each step says what to do, what you should see, and which part of the contest it shows.

1. **Read the top sentence.** It is written from the data every time the page loads: *6 of 8 baskets can only be packed if shipments that are already overdue show up.* Below it, six numbers, red when Sam should act now.
2. **Work through Today's list.** Find the humidity line for the Loading Dock and tick it. The tick closes the SCO Issue behind it (the note under the line names it, for example *SCO issue HRC-HUM-LOADING-DOCK-20261210 closed*); untick it and the Issue opens again. Check it in SCO: `curl -u _SYSTEM:SYS http://localhost:52773/api/SC/scdata/v1/issues/HRC-HUM-LOADING-DOCK-20261210`. *(Task 3, Issue Management)*
3. **Baskets: can we pack the next three weeks?** Candy canes: 70 usable, 481 needed, not enough even for today's orders, and the rest sits on two overdue shipments.
4. **How late can deliveries be?** Under the baskets, every open delivery is moved 1, 2, 3... days later and the balance is checked again. Candy canes have no slack: if deliveries slip even one day, they run out today and 223 store orders are hit. Gingerbread cookies can wait 7 days, chocolate Santas 11. Switch *If every delivery comes* to 14 days late to see three ingredients run out. The line below says that no single supplier can break the plan on its own, and *One delivery at a time* shows why: each shipment alone is covered by the others.
5. **Suppliers.** North Pole Confections is the weakest at 55.6% on time; *Shipments to chase* lists the open shipments already past their promised day. The numbers come from SCO's KPI engine: `curl -u _SYSTEM:SYS http://localhost:52773/api/SC/scbi/v1/kpi/values/HRC_SupplierLateDelivery`. *(Task 1)*
6. **Stock: which lot goes out first?** The lookup is already filled in for Gingerbread Cookies. Open *lots skipped, and why* to see the expired lots and the lots that would expire on the store shelf. Same thing from the API: `curl "http://localhost:52773/api/holidayrush/v1/lots/next?item=gingerbread&qty=150"`. *(Task 2)*
7. **Humidity: send a sensor file with bad lines.** `docker compose cp data/inbox-samples/zone-sensors-gateway-20261211.csv sco:/usr/irissys/mgr/holidayrush/inbox/`, wait a few seconds and press Refresh. The good lines appear in the zone readings; the bad ones appear in *System > Data pipeline health*, grouped by error type with a link to the Visual Trace. *(Task 3, Community Idea DPI-I-772)*
8. **System.** Every KPI value as SCO's KPI engine computes it, and *Run the self-test* at the bottom of the page. *(Task 4)*

## The four contest tasks

| Task | What we built | SCO features used |
|---|---|---|
| 1. Supplier performance KPI | Cube `HRCSupplierDelivery` (on time against the promised day, days late, PO value). SCO KPIs `HRC_SupplierLateDelivery` (the late share; on-time % = 100 − this, 59.6% overall) and `HRC_OpenShipmentsAtRisk`, per supplier. | Analytics cube, Business KPI |
| 2. Next-expiring lot API | `GET /lots/next?item=` returns the in-stock lot that expires next. It skips expired lots, lots with no expiry date, and lots expiring within 21 days of the ship date (`minDays` changes the window), says why each other lot was skipped, and builds a pick plan for a quantity. | SCO inventory data, REST |
| 3. Humidity alerts | One Data Integration pipeline (Business Service, BPL, DTL) stores hourly readings from live Open-Meteo weather and from warehouse zone sensors (CSV drop folder). It opens an SCO Issue when a zone passes 75% or the forecast shows 6 hours or more at 90%. KPI `HRC_WarehouseHumidity`. | Data Integration, Business KPI, Issue Management |
| 4. Warehouse dashboard | `/holidayrush/index.html`: the briefing, today's list, baskets, suppliers, stock with the lot lookup, humidity, store orders, and every KPI value from the SCO engine. KPIs `HRC_ExpiringInventoryPct`, `HRC_LateSalesOrders`, `HRC_RevenueByBasket`. Works on a phone, prints the list. | Business KPI |

## Beyond the tasks

| | What it does | SCO features used |
|---|---|---|
| **A list Sam can work through** | Today's list is ranked, shared and tickable. Ticks are stored in IRIS, so the office PC and the tablet on the floor show the same list. Ticking a humidity action **closes the SCO Issue** through SCO's Issue Management API (the same call as `POST /api/SC/scbi/v1/closeissue/{uid}`), with a resolution note; taking the tick back reopens it. | Issue Management |
| **Basket readiness** | Open store orders are exploded through the bill of materials into ingredient needs per day, and checked against usable stock (the shelf-life rule of Task 2) and the shipments still on the way. This is what connects a late supplier to the store orders it puts at risk. | SC_Data BOM, ProductInventory, SupplyShipment, SalesOrder |
| **How late can deliveries be?** | A stress test on the basket readiness. All open deliveries are moved 1, 2, 3... days later together; the first delay at which an ingredient runs out is its slack, with the date and the store orders hit. It also moves every delivery 3, 7 or 14 days, checks whether any single supplier failing would leave an ingredient short, and, one shipment at a time, what a delay or a missing shipment changes. So Sam knows not only whom to call, but how much time is left. `GET /supply/slack`, `GET /supply/impact`, `GET /supply/whatif`. | SupplyShipment, SalesOrder, BOM, ProductInventory |
| **Data pipeline health** | Community Idea [DPI-I-772](https://ideas.intersystems.com/ideas/DPI-I-772): production errors grouped by error type, with count, share, last seen and a Visual Trace link. Cube `HRCProductionErrors`, KPI `HRC_ProductionErrors`. | Interoperability Event Log, IRIS BI, Business KPI |
| **Power BI report** | The same numbers in an external BI tool, see below. | SQL (ODBC) |

![How late can deliveries be? Slack per ingredient, a stress test and single supplier failures](docs/cockpit-slack.png)

## Bonus points

| Bonus | Points | Where |
|---|---|---|
| Own dataset | 3 | `data/zone-sensors.csv`: simulated hourly humidity and temperature for 4 warehouse zones (Nov 20 – Dec 11; CrunchCo has no sensor feed, so `tools/make_zone_sensors.py` generates one), plus live Open-Meteo weather. Each reading is keyed by the SCO location (`SC_Data.Location.uid`, `LOC-WARE-001`), the weather is fetched for that location's coordinates, and readings over the limit raise `SC_Data.Issue` records |
| Business Intelligence Visualization | 3 | Power BI report on SCO data: [`bi/HolidayRushCockpit.pbix`](bi/HolidayRushCockpit.pbix), connected with the InterSystems IRIS connector to the `HRC_BI` tables (see *Power BI* above) |
| Embedded Python | 3 | Four `[ Language = python ]` methods: `HRC.Setup.DataLoader.LoadAllPy` loads all 17 contest CSV files into the SCO data model (idempotent, with a per-file report); `HRC.Weather.Fetch.Forecast` and `.Archive` read Open-Meteo for the warehouse location; `.Mock` makes an offline forecast when there is no network |
| Docker | 2 | `Dockerfile`, `docker-compose.yml` |
| IPM | 2 | `module.xml`, published in the community registry: `zpm "install holiday-rush-cockpit"` (see *Install with IPM* for how to check it) |
| Community Idea implemented | 4 | [DPI-I-772](https://ideas.intersystems.com/ideas/DPI-I-772) "error stats visualizer for production": `HRC.Ops.ErrorStats`, cube `HRCProductionErrors`, KPI `HRC_ProductionErrors`, dashboard panel *Data pipeline health* |
| Online demo | 2 | [Live on InterSystems Developer Cloud](https://holiday-rush-cockpit.developer.iris-cloud.app/holidayrush/index.html) |
| Article on Developer Community | 2 | [Holiday Rush Cockpit: helping Sam decide what to do first on a Monday morning](https://community.intersystems.com/post/holiday-rush-cockpit-helping-sam-decide-what-do-first-monday-morning) |
| Second article (translation) | 1 | [Chinese translation: Holiday Rush Cockpit：帮 Sam 决定星期一早上的第一件事](https://cn.community.intersystems.com/node/591475) |
| Bug reports for SCO | up to 3 | [#35](https://github.com/intersystems-community/sco-bug-reports/issues/35) KPI definitions API accepts `kpiMeasure` in MDX form, then every values call fails with HTTP 500; [#38](https://github.com/intersystems-community/sco-bug-reports/issues/38) Data API pagination: `totalCount` drops to 0 past the last page, and invalid `pageSize`/`pageIndex` answer 200 |
| YouTube video | 3 | [Holiday Rush Cockpit demo (3:54)](https://youtu.be/lTroLNMcGSI) |
| Survey | 1 | Completed on 2026-12-07 ([SCO contest questionnaire](https://forms.cloud.microsoft/r/AGuRKF5Jpn)) |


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
| GET | `/supply/slack?stressDays=7` | slack per ingredient (how many days every delivery can be late before it runs out, the date and the store orders hit), a stress test with every delivery `stressDays` late, and single supplier failures |
| GET | `/supply/impact?delayDays=7&fraction=1` | every shipment the next weeks depend on, ranked by the store orders at risk if it slips `delayDays` more days (or brings only `fraction` of its quantity) |
| GET | `/supply/whatif?shipment={id}&delayDays=7&fraction=1` | one shipment: which baskets get worse, how many more store orders are at risk, and a one-line verdict |
| GET | `/ops/errors?hours=168` | production errors grouped by error type and component (Community Idea DPI-I-772) |
| POST | `/actions/done` | tick an action off today's list; an action that came from an SCO Issue closes that Issue (and reopens it when the tick is taken back) |
| GET | `/selftest` | runs the 65 checks and returns the verdict |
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
- `src/HRC/Cube/*`: six IRIS BI cubes on SCO data, our humidity table and the production event log
- `src/HRC/KPI/Setup.cls`: KPI definitions created through SCO's KPI API
- `src/HRC/Weather/*`: interoperability pipeline, Open-Meteo client (Embedded Python), alert rules
- `src/HRC/Briefing.cls`: turns the numbers into ranked actions for Sam
- `data/zone-sensors.csv`: our own dataset: simulated hourly humidity for 4 warehouse zones, Nov 20 – Dec 11 (generated by `tools/make_zone_sensors.py`); the outdoor weather is real (Open-Meteo)
- `src/HRC/Ops/ErrorStats.cls`: production error statistics (Community Idea DPI-I-772)
- `data/inbox-samples/`: a sensor-gateway file with some bad lines, dropped into the inbox once at install so the error stats show real pipeline errors
- `data/crunchco/`: the contest dataset (MIT, InterSystems Developer Community), pinned so the build works offline

## Community Idea DPI-I-772: why it matters to Sam

[DPI-I-772](https://ideas.intersystems.com/ideas/DPI-I-772) (status *Community Opportunity*) asks for an error-stats graph, dashboard or KPI for productions. For Sam this is the difference between "the humidity chart looks calm" and "the humidity chart looks calm **because the Loading Dock sensor has been sending `n/a` since 6 am**". The *Data pipeline health* panel groups production errors by type (the error text without its values), so three hundred rejected readings show up as one row: *Loading Dock sensor sends no value - 300 times - last seen 08:30*, with a Visual Trace link for IT. A new error type also shows up in Today's actions, and the KPI `HRC_ProductionErrors` turns yellow as soon as readings are being lost.

## Power BI (external BI tool)

[`bi/HolidayRushCockpit.pbix`](bi/HolidayRushCockpit.pbix) is a Power BI Desktop report on the SCO data, built with Power BI's **InterSystems Health Insight** connector (the IRIS connector included in Power BI Desktop):

![Power BI report on the SCO data](docs/powerbi.png)

- **Monday Morning**: on-time delivery %, shipments at risk, expiring inventory %, late store orders, revenue to date and production errors; on-time % by supplier; units expired or expiring by item; humidity by zone over time; revenue by basket. A *Filter by supplier* drop-down narrows the on-time and at-risk numbers to one supplier (North Pole Confections: 55.6% on time, 3 shipments at risk).
- **Store Orders and Data Pipeline**: store orders late right now by store; production errors by error type (Community Idea DPI-I-772).

The report reads flat tables that the app fills with the same rules as the cockpit, cubes and KPIs, so the numbers match (59.6% on time, 23 shipments at risk, 56.7% expired or expiring, 69 late orders): `HRC_BI.SupplierShipment`, `HRC_BI.InventoryLot`, `HRC_BI.StoreOrder`, `HRC_BI.RevenueLine`, `HRC_BI.ProductionError` and `HRC_Data.HumidityReading`. Refresh them with `do ##class(HRC.BI.Refresh).Run()`.

The colours and fonts come from [`bi/holiday-rush-theme.json`](bi/holiday-rush-theme.json), so the report matches the cockpit.

To refresh the report against your container: install the [InterSystems IRIS ODBC driver](https://github.com/intersystems-community/iris-driver-distribution/tree/main/ODBC/windows), open the .pbix, and connect to host `localhost`, port `1972`, namespace `SC`, user `_SYSTEM`, password `SYS`. The Community Edition allows only a few connections, so in Power BI set *Options > Current file > Data load > Parallel loading of tables* to **One (disable parallel loading)**.

## Install with IPM

The package is published in the InterSystems community package registry. On a plain SCO Community Edition container, open a terminal (`iris session IRIS`) and run:

```
zn "%SYS"
do ##class(%SYS.Python).Import("urllib.request").urlretrieve("https://pm.community.intersystems.com/packages/zpm/latest/installer","/tmp/zpm.xml")
do $system.OBJ.Load("/tmp/zpm.xml","ck")
zpm "enable -community"
zn "SC"
zpm "install holiday-rush-cockpit"
```

The first three lines install the IPM client. `enable -community` must run in `%SYS`: it points every namespace, `SC` included, at the community registry. In `SC` itself the command fails, because SCO ships its own IPM modules there. We checked this sequence on a fresh `supplychainorchestrator-community:2026.1-1.7.3` container: the package installs, loads the data, builds the cubes and creates the KPIs. From a clone, use `zpm "load /path/to/holiday-rush-cockpit"` in `SC` instead of the last line.

How to check that it worked:

1. `zpm "list"` shows `holiday-rush-cockpit 1.1.3`.
2. http://localhost:52773/api/holidayrush/v1/selftest answers `all 65 checks passed` (through a web gateway on port 52773, as in the SCO quick-start).
3. http://localhost:52773/holidayrush/index.html opens the cockpit.

## Tests

Open http://localhost:52773/api/holidayrush/v1/selftest (there is a link at the bottom of the cockpit). It runs 65 checks in about 20 seconds and answers with the verdict and every check (on the online demo, 2026-12-11: `{"pass":65,"fail":0,...}`): data counts, lot rules, basket readiness, delivery slack, ticking an action closes its SCO Issue, Power BI tables, cubes, every KPI through the SCO engine, the humidity pipeline, production error stats, REST and the page.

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
