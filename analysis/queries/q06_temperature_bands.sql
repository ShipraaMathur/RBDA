-- Temperature dose-response for dry hours (no rain or snow), in 5 C bands.
--   *_avg  raw mean per borough-hour (includes the seasonal pattern)
--   *_pct  change from the matched normal-weather baseline, which compares
--          each hour with normal hours of the same month, so it shows the
--          effect of an unusually hot or cold hour for that time of year
SELECT
  temp_band_c,
  COUNT(*) AS borough_hours,
  ROUND(AVG(citibike_trips), 1)   AS citibike_avg,
  CASE WHEN SUM(citibike_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_trips) / SUM(citibike_trips_expected) - 1), 1) END AS citibike_pct,
  ROUND(AVG(subway_ridership), 1) AS subway_avg,
  CASE WHEN SUM(subway_ridership_expected) > 0
       THEN ROUND(100 * (SUM(subway_ridership) / SUM(subway_ridership_expected) - 1), 1) END AS subway_pct,
  ROUND(AVG(calls_total), 2)      AS calls_total_avg,
  CASE WHEN SUM(calls_total_expected) > 0
       THEN ROUND(100 * (SUM(calls_total) / SUM(calls_total_expected) - 1), 1) END AS calls_total_pct,
  ROUND(AVG(calls_medical), 3)    AS calls_medical_avg,
  CASE WHEN SUM(calls_medical_expected) > 0
       THEN ROUND(100 * (SUM(calls_medical) / SUM(calls_medical_expected) - 1), 1) END AS calls_medical_pct,
  ROUND(AVG(calls_outdoor), 3)    AS calls_outdoor_avg,
  CASE WHEN SUM(calls_outdoor_expected) > 0
       THEN ROUND(100 * (SUM(calls_outdoor) / SUM(calls_outdoor_expected) - 1), 1) END AS calls_outdoor_pct
FROM borough_hour_analysis
WHERE has_baseline = 1
  AND weather_category IN ('normal', 'very_hot', 'very_cold')
  AND temp_band_c IS NOT NULL
GROUP BY temp_band_c
ORDER BY temp_band_c;
