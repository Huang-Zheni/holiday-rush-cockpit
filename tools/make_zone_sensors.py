"""Generate data/zone-sensors.csv: our own dataset of hourly humidity readings from four
zone sensors in the CrunchCo warehouse (Harrisburg, PA), Nov 20 - Dec 11, 2026.

The series is synthetic but follows how a heated winter warehouse behaves: indoor air is
dry, except where outside air gets in. Each zone has a "draft" factor (how much of the
outdoor humidity reaches it); the loading dock gets more outside air while the dock doors
open for receiving (7:00-17:00 on weekdays). Two damp spells are in the data: a rainy
Dec 1-2 and a nor'easter on Dec 9-10, which pushes the loading dock above the 75% alert.
Deterministic (fixed seed) so everyone gets the same file.
"""
import csv, math, random, datetime, pathlib

random.seed(20261211)
START = datetime.datetime(2026, 11, 20, 0, 0)
END = datetime.datetime(2026, 12, 11, 23, 0)
ZONES = {                     # zone: (base indoor RH, draft factor, base temp C)
    "Loading Dock":    (40, 0.55, 9.0),
    "Packing Area":    (38, 0.30, 17.0),
    "Dry Goods Aisle": (36, 0.18, 16.0),
    "Chocolate Room":  (42, 0.05, 14.0),   # climate controlled
}
STORMS = [  # (centre, width hours, extra outdoor RH)
    (datetime.datetime(2026, 12, 1, 22), 14, 24),
    (datetime.datetime(2026, 12, 9, 20), 18, 30),
]

def outdoor_rh(t):
    hours = (t - START).total_seconds() / 3600
    diurnal = 9 * math.cos((t.hour - 5) / 24 * 2 * math.pi)        # damp before dawn
    synoptic = 6 * math.sin(hours / (24 * 4.5) * 2 * math.pi)      # 4-5 day weather cycle
    storm = sum(a * math.exp(-(((t - c).total_seconds() / 3600) / w) ** 2) for c, w, a in STORMS)
    return max(35, min(100, 66 + diurnal + synoptic + storm + random.gauss(0, 2)))

rows = []
t = START
while t <= END:
    out = outdoor_rh(t)
    dock_open = t.weekday() < 5 and 7 <= t.hour < 17
    for zone, (base, draft, temp) in ZONES.items():
        d = draft + (0.25 if zone == "Loading Dock" and dock_open else 0)
        rh = base + d * (out - base) + random.gauss(0, 1.2)
        tc = temp + (-3 if zone == "Loading Dock" and dock_open else 0) + random.gauss(0, 0.4)
        rows.append(["LOC-WARE-001", zone, t.strftime("%Y-%m-%d %H:%M"), f"{rh:.1f}", f"{tc:.1f}", "zone-sensor"])
    t += datetime.timedelta(hours=1)

path = pathlib.Path(__file__).resolve().parent.parent / "data" / "zone-sensors.csv"
with open(path, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["locationId", "zone", "readingTime", "relativeHumidity", "temperature", "source"])
    w.writerows(rows)
print(path, len(rows), "rows")
