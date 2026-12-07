-- Pearson correlations between weather measures and each volume.
--   *_raw           correlation with the hourly count itself (includes the
--                   seasonal and daily cycles)
--   *_vs_baseline   correlation with actual / expected, which removes the
--                   borough, month, day type and hour-of-day pattern
-- rain and snow are 1 for rainy / snowy hours, 0 otherwise. Missing
-- precipitation counts as 0 mm, as in the weather categories.
SELECT
  measure,
  measure_order,
  COUNT(ratio)                   AS borough_hours,
  ROUND(corr(temp_c, actual), 3) AS temp_raw,
  ROUND(corr(precip, actual), 3) AS precip_raw,
  ROUND(corr(temp_c, ratio), 3)  AS temp_vs_baseline,
  ROUND(corr(precip, ratio), 3)  AS precip_vs_baseline,
  ROUND(corr(rain, ratio), 3)    AS rain_vs_baseline,
  ROUND(corr(snow, ratio), 3)    AS snow_vs_baseline
FROM (
  SELECT
    'citibike_trips' AS measure,
    1 AS measure_order,
    temp_c,
    COALESCE(precip_mm, 0) AS precip,
    CASE WHEN weather_category = 'rainy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS rain,
    CASE WHEN weather_category = 'snowy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS snow,
    CAST(citibike_trips AS DOUBLE) AS actual,
    CASE WHEN citibike_trips_expected > 0 THEN citibike_trips / citibike_trips_expected END AS ratio
  FROM borough_hour_analysis
  WHERE has_baseline = 1 AND weather_category <> 'missing' AND citibike_trips IS NOT NULL

  UNION ALL

  SELECT
    'subway_ridership' AS measure,
    2 AS measure_order,
    temp_c,
    COALESCE(precip_mm, 0) AS precip,
    CASE WHEN weather_category = 'rainy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS rain,
    CASE WHEN weather_category = 'snowy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS snow,
    CAST(subway_ridership AS DOUBLE) AS actual,
    CASE WHEN subway_ridership_expected > 0 THEN subway_ridership / subway_ridership_expected END AS ratio
  FROM borough_hour_analysis
  WHERE has_baseline = 1 AND weather_category <> 'missing' AND subway_ridership IS NOT NULL

  UNION ALL

  SELECT
    'calls_total' AS measure,
    3 AS measure_order,
    temp_c,
    COALESCE(precip_mm, 0) AS precip,
    CASE WHEN weather_category = 'rainy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS rain,
    CASE WHEN weather_category = 'snowy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS snow,
    CAST(calls_total AS DOUBLE) AS actual,
    CASE WHEN calls_total_expected > 0 THEN calls_total / calls_total_expected END AS ratio
  FROM borough_hour_analysis
  WHERE has_baseline = 1 AND weather_category <> 'missing' AND calls_total IS NOT NULL

  UNION ALL

  SELECT
    'calls_public' AS measure,
    4 AS measure_order,
    temp_c,
    COALESCE(precip_mm, 0) AS precip,
    CASE WHEN weather_category = 'rainy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS rain,
    CASE WHEN weather_category = 'snowy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS snow,
    CAST(calls_public AS DOUBLE) AS actual,
    CASE WHEN calls_public_expected > 0 THEN calls_public / calls_public_expected END AS ratio
  FROM borough_hour_analysis
  WHERE has_baseline = 1 AND weather_category <> 'missing' AND calls_public IS NOT NULL

  UNION ALL

  SELECT
    'calls_medical' AS measure,
    5 AS measure_order,
    temp_c,
    COALESCE(precip_mm, 0) AS precip,
    CASE WHEN weather_category = 'rainy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS rain,
    CASE WHEN weather_category = 'snowy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS snow,
    CAST(calls_medical AS DOUBLE) AS actual,
    CASE WHEN calls_medical_expected > 0 THEN calls_medical / calls_medical_expected END AS ratio
  FROM borough_hour_analysis
  WHERE has_baseline = 1 AND weather_category <> 'missing' AND calls_medical IS NOT NULL

  UNION ALL

  SELECT
    'calls_vehicle_accident' AS measure,
    6 AS measure_order,
    temp_c,
    COALESCE(precip_mm, 0) AS precip,
    CASE WHEN weather_category = 'rainy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS rain,
    CASE WHEN weather_category = 'snowy' THEN CAST(1 AS DOUBLE) ELSE CAST(0 AS DOUBLE) END AS snow,
    CAST(calls_vehicle_accident AS DOUBLE) AS actual,
    CASE WHEN calls_vehicle_accident_expected > 0 THEN calls_vehicle_accident / calls_vehicle_accident_expected END AS ratio
  FROM borough_hour_analysis
  WHERE has_baseline = 1 AND weather_category <> 'missing' AND calls_vehicle_accident IS NOT NULL
) t
GROUP BY measure, measure_order
ORDER BY measure_order;
