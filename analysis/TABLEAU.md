Click [here](https://public.tableau.com/app/profile/naveen.selvan.deepa/viz/Weather911CallsandTransportationinNYC20232024/NYCdashboard) for the Tableau dashboard

# Tableau dashboard: handoff notes

The proposal promises a "Tableau dashboard with interactive weather, borough, and transportation filters". Everything it needs is already computed. This note lists the file to use, the calculated fields to paste in, the sheets to build, and the numbers to check against, so the dashboard matches the report.

## Software

Tableau Desktop Public Edition is free for students and can save workbooks locally:
https://www.tableau.com/academic/students

All four datasets are public open data, so publishing the dashboard to Tableau Public is fine.

## Data

**File:** [`analysis/results/q99_tableau_borough_hour.tsv`](results/q99_tableau_borough_hour.tsv) (25 MB, 87,710 rows)

One row per borough per New York local hour, 1 January 2023 to 31 December 2024. In Tableau: **Connect > Text file**, choose the file, and check that the field separator is **Tab**. Empty cells are read as null.

| Column | Meaning |
| --- | --- |
| `borough_code`, `borough_name` | MN Manhattan, BK Brooklyn, QN Queens, BX Bronx, SI Staten Island |
| `local_date`, `local_hour` | Date (set the type to Date if Tableau reads it as text) and hour 0-23 |
| `year`, `month`, `season`, `day_name`, `day_type` | Calendar fields. `day_type` is `weekday` or `weekend_holiday` |
| `day_part`, `day_part_order` | overnight 0-5, am_peak 6-9, midday 10-15, pm_peak 16-19, evening 20-23 |
| `is_rush_hour` | 1 for weekday am_peak and pm_peak |
| `temp_c`, `precip_mm` | Temperature (C) and 1-hour precipitation (mm) for the borough |
| `weather_category`, `category_order` | normal, rainy, snowy, very_hot (30 C or above), very_cold (-5 C or below), missing |
| `precip_intensity` | none, light (< 2.5 mm), moderate (2.5-7.6 mm), heavy (7.6 mm or more) |
| `temp_band_c` | Lower edge of the 5 C temperature band |
| `citibike_trips`, `subway_ridership`, `calls_total`, `calls_public`, `calls_urgent`, `calls_medical`, `calls_vehicle_accident`, `calls_outdoor` | Actual counts in that borough and hour |
| `*_expected` | The matched baseline for the same column: the average of normal-weather hours with the same borough, year, month, day type and hour of day |
| `has_baseline` | 1 when the row has a baseline (all but 9 rows) |

Things to know:

- Citi Bike is empty for Staten Island, which it does not serve.
- 25 rows have `weather_category = missing` (no weather reading). Exclude them.
- **Percentage change must be computed as `SUM(actual) / SUM(expected) - 1`**, never as an average of row-level percentages. This is how every number in the report is calculated.

## Parameter and calculated fields

### Parameter: Measure

Create a parameter named **Measure**: data type String, allowable values List, with these values (spelling must match the calculated fields below):

```
Citi Bike trips
Subway entries
911 calls (all)
911 calls (public)
Medical calls
Vehicle accident calls
Outdoor incident calls
```

Right-click the parameter and choose **Show Parameter**. This is the transportation (and 911) selector on the dashboard.

### Calculated fields

Create each with **Analysis > Create Calculated Field**, using the name in bold and pasting the formula.

**Actual**
```
CASE [Measure]
WHEN "Citi Bike trips" THEN [citibike_trips]
WHEN "Subway entries" THEN [subway_ridership]
WHEN "911 calls (all)" THEN [calls_total]
WHEN "911 calls (public)" THEN [calls_public]
WHEN "Medical calls" THEN [calls_medical]
WHEN "Vehicle accident calls" THEN [calls_vehicle_accident]
WHEN "Outdoor incident calls" THEN [calls_outdoor]
END
```

**Expected**
```
CASE [Measure]
WHEN "Citi Bike trips" THEN [citibike_trips_expected]
WHEN "Subway entries" THEN [subway_ridership_expected]
WHEN "911 calls (all)" THEN [calls_total_expected]
WHEN "911 calls (public)" THEN [calls_public_expected]
WHEN "Medical calls" THEN [calls_medical_expected]
WHEN "Vehicle accident calls" THEN [calls_vehicle_accident_expected]
WHEN "Outdoor incident calls" THEN [calls_outdoor_expected]
END
```

**Change vs normal** (format: Percentage, 1 decimal place)
```
SUM(IF [has_baseline] = 1 THEN [Actual] END) / SUM([Expected]) - 1
```

**Change: Citi Bike**, **Change: Subway** and **Change: 911 public** (fixed versions for the overview sheet, same format)
```
SUM(IF [has_baseline] = 1 THEN [citibike_trips] END) / SUM([citibike_trips_expected]) - 1
```
```
SUM(IF [has_baseline] = 1 THEN [subway_ridership] END) / SUM([subway_ridership_expected]) - 1
```
```
SUM(IF [has_baseline] = 1 THEN [calls_public] END) / SUM([calls_public_expected]) - 1
```

**Weather** (readable labels, sort by `category_order`)
```
CASE [weather_category]
WHEN "normal" THEN "Normal"
WHEN "rainy" THEN "Rainy"
WHEN "snowy" THEN "Snowy"
WHEN "very_hot" THEN "Very hot (30 C+)"
WHEN "very_cold" THEN "Very cold (-5 C or below)"
END
```

**Part of day** (sort by `day_part_order`)
```
CASE [day_part]
WHEN "overnight" THEN "Overnight 0-5"
WHEN "am_peak" THEN "Morning peak 6-9"
WHEN "midday" THEN "Midday 10-15"
WHEN "pm_peak" THEN "Evening peak 16-19"
WHEN "evening" THEN "Evening 20-23"
END
```

**County** (optional, for a borough map: set its geographic role to County, and add a field **State** = `"New York"` with role State/Province)
```
CASE [borough_code]
WHEN "MN" THEN "New York"
WHEN "BK" THEN "Kings"
WHEN "QN" THEN "Queens"
WHEN "BX" THEN "Bronx"
WHEN "SI" THEN "Richmond"
END
```

## Sheets

On every sheet, add a data source filter or sheet filter that excludes `weather_category = missing`.

| Sheet | Columns | Rows | Marks and filters | Matches report figure |
| --- | --- | --- | --- | --- |
| 1. Overview | Weather (exclude Normal) | Measure Values: Change: Citi Bike, Change: Subway, Change: 911 public | Bar. Color: Measure Names. Label on | Figure 1 |
| 2. By borough | Weather (exclude Normal) | borough_name | Square marks. Color: Change vs normal, diverging red-blue centred on 0. Label on. Optional: a filled map using County instead | Figure 7 |
| 3. Time of day | Part of day | Change vs normal | Bar. Color: day_type. Filter: Weather = Rainy (single value, shown as a control) | Figure 8 |
| 4. Rain intensity | precip_intensity (order: none, light, moderate, heavy) | Change vs normal | Line with markers. Filter: weather_category = rainy | Figure 3 |
| 5. Temperature | temp_band_c (discrete) | Change vs normal | Line with markers. Filter: weather_category in normal, very_hot, very_cold | Figure 5 |
| 6. Daily trend | local_date (continuous, Day) | SUM(Actual) | Line. Tooltip: AVG(temp_c). Use the borough filter to compare boroughs | Context for Figure 4 |

Sheets 2 to 6 follow the **Measure** parameter, so switching it from Citi Bike to Subway or a 911 measure updates them together.

## Dashboard

1. New dashboard, size Automatic or 1400 x 900.
2. Place sheet 1 across the top, sheets 2 and 3 in the middle row, and sheets 4, 5 and 6 along the bottom.
3. Add the controls in one row along the top:
   - the **Measure** parameter (transportation and 911 selector)
   - a **Weather** filter (multiple values)
   - a **borough_name** filter (multiple values)
   - **day_type** and **season** filters
4. For each filter, choose **Apply to Worksheets > Selected Worksheets** and leave out any sheet that has its own fixed weather filter (sheets 3, 4 and 5 for the Weather filter), otherwise the two filters conflict.
5. Title: "Weather, 911 Calls and Transportation in NYC, 2023-2024". Add a short text box: "Change from comparable normal-weather hours (same borough, year, month, day type and hour of day)."

## Check against the report

With all filters cleared, the dashboard should show these numbers from `analysis/results/q01_category_summary.tsv` and `q02_by_borough.tsv`. If it does not, the percentage formula is the usual cause.

| Selection | Expected value |
| --- | --- |
| Citi Bike trips, Rainy | -49.7% |
| Subway entries, Rainy | -3.9% |
| Citi Bike trips, Very cold | -48.4% |
| 911 calls (public), Very hot | +1.6% |
| Medical calls, Very hot | +8.0% |
| Vehicle accident calls, Rainy | +9.6% |
| Citi Bike trips, Rainy, Manhattan only | -52.1% |
| Subway entries, Very cold, Bronx only | -10.7% |

## Deliverable

- Save the packaged workbook as `analysis/tableau/rbda_dashboard.twbx` (File > Save As, Tableau Packaged Workbook) and commit it.
- If it is published to Tableau Public, add the link to the Results section of the project README.
- Take one screenshot of the full dashboard for the report.
