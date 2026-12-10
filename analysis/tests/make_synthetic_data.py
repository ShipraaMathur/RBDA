#!/usr/bin/env python3
"""Make two years of synthetic data in the exact formats of the four cleaned
datasets, with known ("planted") weather effects, so the Hive SQL and the
analysis queries can be checked against a known answer.

Writes to analysis/tests/work/:
  data/citibike/  borough x hour TSV, like citibike-analytics clean stage 2
  data/weather/   station x UTC hour TSV with \\N for missing, like weather-data script 07
  data/nypd/      gzipped 20-column CSV per month, like the nyc-911-data cleaning job
  data/mta/       station x hour CSV with quoted names and a header per file, like mta-data
  truth.json      the planted effects, the true totals, and the weather category that
                  every borough-hour should get (computed here independently of the SQL)

The random seed is fixed, so every run produces the same data and results.
Usage: python3 analysis/tests/make_synthetic_data.py
"""
import gzip, os, random, math, json, shutil
from datetime import datetime, timedelta, timezone, date
from zoneinfo import ZoneInfo
random.seed(7)
NY = ZoneInfo("America/New_York")
WORK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "work")
OUT = os.path.join(WORK, "data")
shutil.rmtree(OUT, ignore_errors=True)
os.makedirs(OUT)

CP, LGA, JFK, EWR, OTHER = "72505394728", "72503014732", "74486094789", "72502014734", "72055399999"
STATIONS = [CP, LGA, JFK, EWR, OTHER]
BORO_STATION = {"MN": CP, "BX": LGA, "BK": JFK, "QN": LGA, "SI": EWR}
CORE = [CP, LGA, JFK]
HOT, COLD, RAIN = 30, -5, 0.25

# ---------- weather: station x UTC hour ----------
start = datetime(2022, 12, 31, 20, tzinfo=timezone.utc)   # includes some 2022 local hours
end = datetime(2025, 1, 1, 8, tzinfo=timezone.utc)
wx = {}   # (station, local_date, local_hour) -> list of (temp, precip, codes)
rows = []
t = start
event = 0  # hours remaining in a precipitation event
while t < end:
    loc = t.astimezone(NY)
    doy = loc.timetuple().tm_yday
    base = 12 - 14 * math.cos(2 * math.pi * (doy - 20) / 365) + 4 * math.sin(2 * math.pi * (loc.hour - 9) / 24)
    if random.random() < 0.02: event = random.randint(2, 8)
    raining = event > 0
    if event: event -= 1
    amt = round(random.choice([0.3, 0.5, 1.0, 2.0, 3.0, 5.0, 9.0]), 1) if raining else 0.0
    if loc.month == 7 and 13 <= loc.hour <= 17 and random.random() < 0.5: base += 12   # heat
    if loc.month == 1 and loc.hour <= 6 and random.random() < 0.5: base -= 10           # cold
    for st in STATIONS:
        temp = round(base + random.gauss(0, 1.0), 1)
        p = amt if random.random() > 0.15 else None                 # 15% missing precip
        if st == JFK and random.random() < 0.3: p = None
        tmp = None if random.random() < 0.03 else temp               # 3% missing temp
        codes = []
        if raining:
            codes.append("AW71" if base <= 1 else "AW61")
            if random.random() < 0.3: codes.append("MW71" if base <= 1 else "MW61")
        elif random.random() < 0.1:
            codes.append("AW10")                                     # mist, not rain
        cs = ",".join(sorted(codes)) if codes else None
        trace = None if p is None else ("1" if random.random() < 0.05 else "0")
        f = lambda v: "\\N" if v is None else str(v)
        rows.append("\t".join([st, t.strftime("%Y-%m-%dT%H:00:00Z"), loc.isoformat(),
                               loc.strftime("%Y-%m-%d"), str(loc.hour), str(loc.isoweekday()), str(loc.month),
                               f(tmp), f(tmp and t.strftime("%Y-%m-%dT%H:51:00Z")), f(p),
                               f(p is not None and t.strftime("%Y-%m-%dT%H:51:00Z") or None), f(trace), f(cs), "2"]))
        wx.setdefault((st, loc.strftime("%Y-%m-%d"), loc.hour), []).append((tmp, p, cs))
    t += timedelta(hours=1)
os.makedirs(f"{OUT}/weather", exist_ok=True)
random.shuffle(rows)
for i in range(4):
    open(f"{OUT}/weather/part-r-0000{i}", "w").write("\n".join(rows[i::4]) + "\n")
open(f"{OUT}/weather/_SUCCESS", "w").close()

# expected category per borough-hour, replicating the SQL rules
import re
SNOW = re.compile(r"(MW(6[89]|7[0-9]|8[3-8]|9[34])|AW(6[78]|7[0-8]|8[5-7]))")
RAINR = re.compile(r"(MW(5[0-9]|6[0-7]|8[0-2]|9[1257])|AW(4[0-8]|5[0-9]|6[0-6]|8[0-4]|9[0-6]))")
def st_hour(st, d, h):
    obs = wx.get((st, d, h))
    if not obs: return None
    temps = [o[0] for o in obs if o[0] is not None]
    precs = [o[1] for o in obs if o[1] is not None]
    return dict(temp=sum(temps)/len(temps) if temps else None,
                precip=sum(precs) if precs else None,
                snow=int(any(o[2] and SNOW.search(o[2]) for o in obs)),
                rain=int(any(o[2] and RAINR.search(o[2]) for o in obs)))
def category(b, d, h):
    s = st_hour(BORO_STATION[b], d, h)
    cs = [x for x in (st_hour(c, d, h) for c in CORE) if x]
    ct = None
    if cs:
        tt = [x["temp"] for x in cs if x["temp"] is not None]; pp = [x["precip"] for x in cs if x["precip"] is not None]
        ct = dict(temp=sum(tt)/len(tt) if tt else None, precip=sum(pp)/len(pp) if pp else None,
                  snow=max(x["snow"] for x in cs), rain=max(x["rain"] for x in cs))
    temp = (s and s["temp"]) if s and s["temp"] is not None else (ct and ct["temp"])
    precip = s["precip"] if s and s["precip"] is not None else (ct["precip"] if ct else None)
    snow = s["snow"] if s else (ct["snow"] if ct else 0)
    rain = s["rain"] if s else (ct["rain"] if ct else 0)
    p0 = precip or 0
    if snow == 1 or (p0 >= RAIN and temp is not None and temp <= 0): return "snowy"
    if rain == 1 or p0 >= RAIN: return "rainy"
    if temp is not None and temp >= HOT: return "very_hot"
    if temp is not None and temp <= COLD: return "very_cold"
    if temp is not None: return "normal"
    return "missing"

# ---------- calendar ----------
hours = []
d = date(2023, 1, 1)
while d <= date(2024, 12, 31):
    for h in range(24):
        if d.isoformat() in ("2023-03-12", "2024-03-10") and h == 2: continue
        hours.append((d.isoformat(), h, d))
    d += timedelta(days=1)
print("calendar hours", len(hours))

EFFECT = {  # true multipliers vs normal
  "citibike": {"rainy": 0.6, "snowy": 0.3, "very_hot": 0.85, "very_cold": 0.7, "normal": 1, "missing": 1},
  "subway":   {"rainy": 0.95, "snowy": 0.8, "very_hot": 1.0, "very_cold": 0.95, "normal": 1, "missing": 1},
  "calls":    {"rainy": 0.9, "snowy": 0.8, "very_hot": 1.2, "very_cold": 0.9, "normal": 1, "missing": 1},
}
BOROS = {"MN": ("Manhattan", "MANHATTAN", 60, 3000, 6), "BK": ("Brooklyn", "BROOKLYN", 25, 1500, 7),
         "QN": ("Queens", "QUEENS", 8, 1200, 5), "BX": ("Bronx", "BRONX", 4, 800, 5),
         "SI": (None, "STATEN ISLAND", 0, 30, 1.5)}
def poisson(lam):
    if lam > 50: return max(0, int(random.gauss(lam, math.sqrt(lam))))
    L = math.exp(-lam); k = 0; p = 1.0
    while True:
        p *= random.random()
        if p < L: return k
        k += 1

cats = {}
cb_rows, mta_rows, calls_by_month = [], [], {}
truth = {"citibike": 0, "subway": 0, "calls": 0}
eid = 90000000
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
CALLTYPES = [("SEE COMPLAINANT: OTHER/INSIDE", "10Y3", "NON CIP"), ("AMBULANCE CASE: EDP/INSIDE", "54E1", "NON CRITICAL"),
             ("VEHICLE ACCIDENT: SPECIAL CONDITION", "53S", "NON CIP"), ("DISPUTE: OUTSIDE", "52D2", "SERIOUS"),
             ("STATION INSPECTION BY TRANSIT BUREAU PERSONNEL", "75S", "NON CIP"), ("ASSAULT (IN PROGRESS): OTHER/FAMILY", "34F", "CRITICAL")]
for (ds, h, dobj) in hours:
    year = dobj.year; dow = dobj.weekday()
    daily = 0.3 + math.exp(-((h - 8) ** 2) / 4) + math.exp(-((h - 17) ** 2) / 6) + (0.4 if 10 <= h <= 20 else 0)
    season = 1 + 0.5 * math.sin(2 * math.pi * (dobj.timetuple().tm_yday - 100) / 365)
    growth = 1.0 if year == 2023 else 1.26
    wk = 0.7 if dow >= 5 else 1.0
    for b, (cbname, nyname, cbscale, subscale, callscale) in BOROS.items():
        c = category(b, ds, h); cats[(b, ds, h)] = c
        if cbname:
            n = poisson(cbscale * daily * season * growth * wk * EFFECT["citibike"][c])
            if n > 0 or random.random() < 0.5:
                cb_rows.append("\t".join([cbname, ds, str(h), str(year), str(dobj.month), DAYS[dow], "1" if dow >= 5 else "0",
                                          str(n), str(n // 2), str(n - n // 2), str(n // 3), str(n - n // 3), "0", str(n * 700)]))
            truth["citibike"] += n
        # subway: 3 stations, one with a split duplicate row
        sub = poisson(subscale * daily * wk * EFFECT["subway"][c])
        truth["subway"] += sub
        parts = [sub // 2, sub // 3, sub - sub // 2 - sub // 3]
        ts = f"{ds}T{h:02d}:00:00.000"
        for k, r in enumerate(parts):
            if r <= 0: continue
            sid = {"MN": 103, "BK": 200, "QN": 300, "BX": 400, "SI": 500}[b] + k
            name = f'"Bowery (J,Z) {b}{k}"'
            if k == 2 and r > 1:   # split over two coordinate pairs
                mta_rows.append(f"{ts},{sid},{name},{b},{r//2},0,40.1,-73.9")
                mta_rows.append(f"{ts},{sid},{name},{b},{r - r//2},1,40.2,-73.9")
            else:
                mta_rows.append(f"{ts},{sid},{name},{b},{r},0,40.72028,-73.99391")
        # 911 calls
        n = poisson(callscale * (0.6 + 0.4 * daily) * EFFECT["calls"][c])
        truth["calls"] += n
        for _ in range(n):
            eid += 1
            ct, rc, pr = random.choice(CALLTYPES)
            mm = ds[:7]
            ts2 = f"{ds} {h:02d}:{random.randint(0,59):02d}:{random.randint(0,59):02d}"
            row = [str(eid), ts2, f"{ds} {h:02d}:00:00", ds, str(h), DAYS[dow] + "day", mm, nyname, "5", "PATROL BORO X",
                   rc, ct, pr, "1" if rc.startswith("75") else "0", ts2, ts2, "", ts2, "40.7", "-74.0"]
            calls_by_month.setdefault(mm, []).append(",".join(row))
# Non-NYC and a spring-forward stray row for Citi Bike
cb_rows.append("Non-NYC\t2023-06-01\t8\t2023\t6\tThu\t0\t50\t25\t25\t10\t40\t0\t30000")
cb_rows.append("Manhattan\t2023-03-12\t2\t2023\t3\tSun\t1\t5\t2\t3\t1\t4\t0\t3000")
os.makedirs(f"{OUT}/citibike", exist_ok=True)
for i in range(4):
    open(f"{OUT}/citibike/part-0000{i}", "w").write("\n".join(cb_rows[i::4]) + "\n")
open(f"{OUT}/citibike/_SUCCESS", "w").close()
os.makedirs(f"{OUT}/mta", exist_ok=True)
hdr = "transit_timestamp,station_complex_id,station_complex,borough,ridership,transfers,latitude,longitude"
half = len(mta_rows) // 2
open(f"{OUT}/mta/part-m-00000", "w").write(hdr + "\n" + "\n".join(mta_rows[:half]) + "\n")
open(f"{OUT}/mta/part-m-00001", "w").write(hdr + "\n" + "\n".join(mta_rows[half:]) + "\n")
open(f"{OUT}/mta/_SUCCESS", "w").close()
os.makedirs(f"{OUT}/nypd", exist_ok=True)
for mm, rs in calls_by_month.items():
    with gzip.open(f"{OUT}/nypd/cfs_clean_{mm.replace('-', '_')}.csv.gz", "wt") as fh:
        fh.write("\n".join(rs) + "\n")
open(f"{OUT}/nypd/_SUCCESS", "w").close()
json.dump({"effects": EFFECT, "totals": truth,
           "cats": {f"{k[0]}|{k[1]}|{k[2]}": v for k, v in cats.items()}},
          open(os.path.join(WORK, "truth.json"), "w"))
from collections import Counter
print(truth, Counter(cats.values()))
