-- The 25 days with the largest drop in Citi Bike trips against the matched
-- baselines, with the weather of the day and the subway and 911 changes. Useful
-- for naming specific storms in the report.
SELECT * FROM (
  SELECT
    local_date,
    MAX(day_name) AS day_name,
    ROUND(MAX(CASE WHEN borough_code = 'MN' THEN temp_c END), 1)                 AS max_temp_c,
    ROUND(SUM(CASE WHEN borough_code = 'MN' THEN COALESCE(precip_mm, 0) END), 1) AS precip_mm,
    SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'rainy' THEN 1 ELSE 0 END) AS rainy_hours,
    SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'snowy' THEN 1 ELSE 0 END) AS snowy_hours,
    SUM(citibike_trips) AS citibike_trips,
    ROUND(SUM(citibike_trips_expected), 0) AS citibike_expected,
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
  GROUP BY local_date
) d
WHERE citibike_pct IS NOT NULL
ORDER BY citibike_pct
LIMIT 25;
