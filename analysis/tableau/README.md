# Tableau dashboard

**Interactive version:** [Weather, 911 Calls and Transportation in NYC, 2023-2024](https://public.tableau.com/app/profile/naveen.selvan.deepa/viz/Weather911CallsandTransportationinNYC20232024/NYCdashboard) on Tableau Public

| File | Contents |
| --- | --- |
| `rbda_dashboard.twbx` | Packaged workbook, with the data included. Opens in Tableau Desktop or Tableau Public |
| `rbda_dashboard.png` | Screenshot of the full dashboard |

![Tableau dashboard](rbda_dashboard.png)

## What it shows

The dashboard has six views. Each one shows the percentage change from comparable normal-weather hours, that is, normal-weather hours in the same borough, year, month, day type and hour of day.

| View | Shows | Report figure |
| --- | --- | --- |
| Overview | Citi Bike, subway and public 911 calls for each weather category | Figure 1 |
| By borough | The selected measure by borough and weather category | Figure 7 |
| Time of day | The selected measure in rain, by part of day, weekday against weekend | Figure 8 |
| Rain intensity | The selected measure by rain intensity | Figure 3 |
| Temperature | The selected measure by 5 C temperature band | Figure 5 |
| Daily trend | Daily totals of the selected measure | Context for Figure 4 |

The controls on the right are:

- the **Measure** selector, which switches the last five views between Citi Bike trips, subway entries and five 911 measures
- filters for **borough**, **day type**, **season** and **weather category**

## Data

The workbook reads [`analysis/results/q99_tableau_borough_hour.tsv`](../results/q99_tableau_borough_hour.tsv) (25 MB, 87,710 rows), the output of query `q99`. It has one row per borough per New York local hour, from 1 January 2023 to 31 December 2024.

| Column | Meaning |
| --- | --- |
| `borough_code`, `borough_name` | MN Manhattan, BK Brooklyn, QN Queens, BX Bronx, SI Staten Island |
| `local_date`, `local_hour` | Date and hour 0-23 |
| `year`, `month`, `season`, `day_name`, `day_type` | Calendar fields. `day_type` is `weekday` or `weekend_holiday` |
| `day_part`, `day_part_order` | overnight 0-5, am_peak 6-9, midday 10-15, pm_peak 16-19, evening 20-23 |
| `is_rush_hour` | 1 for weekday am_peak and pm_peak |
| `temp_c`, `precip_mm` | Temperature (C) and 1-hour precipitation (mm) for the borough |
| `weather_category`, `category_order` | normal, rainy, snowy, very_hot (30 C or above), very_cold (-5 C or below), missing |
| `precip_intensity` | none (a rain code without a measurable amount), light (under 2.5 mm), moderate (2.5 to 7.6 mm), heavy (7.6 mm or more) |
| `temp_band_c` | Lower edge of the 5 C temperature band |
| `citibike_trips`, `subway_ridership`, `calls_total`, `calls_public`, `calls_urgent`, `calls_medical`, `calls_vehicle_accident`, `calls_outdoor` | Actual counts in that borough and hour |
| `*_expected` | The matched baseline for the same column: the average of normal-weather hours with the same borough, year, month, day type and hour of day |
| `has_baseline` | 1 when the row has a baseline (all but 9 rows) |

Notes:

- Citi Bike is empty for Staten Island, which it does not serve.
- The 25 rows with `weather_category = missing` (no weather reading) are not part of any result. Exclude them on any new sheet.
- Percentage changes are computed as `SUM(actual) / SUM(expected) - 1`, never as an average of row-level percentages. This is how every number in the report is calculated.

## How the workbook is built

### Measure parameter

A string parameter named **Measure** with a list of allowed values:

```
Citi Bike trips
Subway entries
911 calls (all)
911 calls (public)
Medical calls
Vehicle accident calls
Outdoor incident calls
```

### Calculated fields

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

**Change vs normal** (percentage, 1 decimal place)
```
SUM(IF [has_baseline] = 1 THEN [Actual] END) / SUM([Expected]) - 1
```

**Change: Citi Bike**, **Change: Subway** and **Change: 911 public** (fixed measures for the Overview sheet)
```
SUM(IF [has_baseline] = 1 THEN [citibike_trips] END) / SUM([citibike_trips_expected]) - 1
```
```
SUM(IF [has_baseline] = 1 THEN [subway_ridership] END) / SUM([subway_ridership_expected]) - 1
```
```
SUM(IF [has_baseline] = 1 THEN [calls_public] END) / SUM([calls_public_expected]) - 1
```

**Weather** (readable labels, sorted by `category_order`)
```
CASE [weather_category]
WHEN "normal" THEN "Normal"
WHEN "rainy" THEN "Rainy"
WHEN "snowy" THEN "Snowy"
WHEN "very_hot" THEN "Very hot (30 C+)"
WHEN "very_cold" THEN "Very cold (-5 C or below)"
END
```

**Part of day** (sorted by `day_part_order`)
```
CASE [day_part]
WHEN "overnight" THEN "Overnight 0-5"
WHEN "am_peak" THEN "Morning peak 6-9"
WHEN "midday" THEN "Midday 10-15"
WHEN "pm_peak" THEN "Evening peak 16-19"
WHEN "evening" THEN "Evening 20-23"
END
```

### Sheets

| Sheet | Columns | Rows | Marks and filters |
| --- | --- | --- | --- |
| Overview | Weather (Normal excluded) | Change: Citi Bike, Change: Subway, Change: 911 public | Bars coloured by measure, labelled |
| By borough | Weather (Normal excluded) | borough_name | Squares coloured by Change vs normal, labelled |
| Time of day | Part of day, day_type | Change vs normal | Bars coloured by day_type, filtered to rainy hours |
| Rain intensity | precip_intensity (none, light, moderate, heavy) | Change vs normal | Line with markers, filtered to rainy hours |
| Temperature | temp_band_c | Change vs normal | Line with markers, filtered to normal, very hot and very cold hours |
| Daily trend | local_date (day) | SUM(Actual) | Line |

When adding a dashboard filter on weather, apply it only to the sheets without their own fixed weather filter (that is, not to Time of day, Rain intensity or Temperature), otherwise the two filters conflict.

## Check against the query results

With all filters cleared, the dashboard shows the same numbers as `analysis/results/q01_category_summary.tsv` and `q02_by_borough.tsv`:

| Selection | Value |
| --- | --- |
| Citi Bike trips, rainy | -49.7% |
| Subway entries, rainy | -3.9% |
| Citi Bike trips, very cold | -48.4% |
| 911 calls (public), very hot | +1.6% |
| Medical calls, very hot | +8.0% |
| Vehicle accident calls, rainy | +9.6% |
| Citi Bike trips, rainy, Manhattan only | -52.1% |
| Subway entries, very cold, Bronx only | -10.7% |
