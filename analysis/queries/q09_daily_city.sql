-- One row per day for trend lines: citywide totals and the weather of the day.
-- Weather columns use the Manhattan rows (Central Park station).
-- The *_pct columns compare the day with its matched baselines, using only
-- the hours that have a baseline.
SELECT
  local_date,
  year,
  month,
  MAX(day_name) AS day_name,
  MAX(day_type) AS day_type,
  ROUND(MIN(CASE WHEN borough_code = 'MN' THEN temp_c END), 1)               AS min_temp_c,
  ROUND(MAX(CASE WHEN borough_code = 'MN' THEN temp_c END), 1)               AS max_temp_c,
  ROUND(SUM(CASE WHEN borough_code = 'MN' THEN COALESCE(precip_mm, 0) END), 1) AS precip_mm,
  SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'rainy' THEN 1 ELSE 0 END)     AS rainy_hours,
  SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'snowy' THEN 1 ELSE 0 END)     AS snowy_hours,
  SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'very_hot' THEN 1 ELSE 0 END)  AS very_hot_hours,
  SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'very_cold' THEN 1 ELSE 0 END) AS very_cold_hours,
  SUM(citibike_trips)   AS citibike_trips,
  SUM(subway_ridership) AS subway_ridership,
  SUM(calls_total)      AS calls_total,
  SUM(calls_public)     AS calls_public,
  CASE WHEN SUM(citibike_trips_expected) > 0
       THEN ROUND(100 * (SUM(CASE WHEN has_baseline = 1 THEN citibike_trips END)
                         / SUM(citibike_trips_expected) - 1), 1) END AS citibike_pct,
  CASE WHEN SUM(subway_ridership_expected) > 0
       THEN ROUND(100 * (SUM(CASE WHEN has_baseline = 1 THEN subway_ridership END)
                         / SUM(subway_ridership_expected) - 1), 1) END AS subway_pct,
  CASE WHEN SUM(calls_public_expected) > 0
       THEN ROUND(100 * (SUM(CASE WHEN has_baseline = 1 THEN calls_public END)
                         / SUM(calls_public_expected) - 1), 1) END AS calls_public_pct
FROM borough_hour_analysis
GROUP BY local_date, year, month
ORDER BY local_date;
