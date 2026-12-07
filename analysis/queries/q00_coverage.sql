-- Data coverage by weather category: how many borough-hours fall in each
-- category, where their weather values came from, and the dataset totals.
-- Use it to check the category thresholds in env.sh before reading the results.
SELECT
  weather_category,
  category_order,
  COUNT(*)                                                       AS borough_hours,
  SUM(has_baseline)                                              AS hours_with_baseline,
  SUM(CASE WHEN temp_source = 'station' THEN 1 ELSE 0 END)       AS temp_from_station,
  SUM(CASE WHEN temp_source = 'city' THEN 1 ELSE 0 END)          AS temp_from_city,
  SUM(CASE WHEN precip_source = 'station' THEN 1 ELSE 0 END)     AS precip_from_station,
  SUM(CASE WHEN precip_source = 'city' THEN 1 ELSE 0 END)        AS precip_from_city,
  SUM(CASE WHEN precip_source = 'none' THEN 1 ELSE 0 END)        AS precip_missing,
  ROUND(MIN(temp_c), 1)                                          AS min_temp_c,
  ROUND(AVG(temp_c), 1)                                          AS avg_temp_c,
  ROUND(MAX(temp_c), 1)                                          AS max_temp_c,
  ROUND(AVG(precip_mm), 2)                                       AS avg_precip_mm,
  SUM(citibike_trips)                                            AS citibike_trips,
  SUM(subway_ridership)                                          AS subway_ridership,
  SUM(calls_total)                                               AS calls_total
FROM borough_hour_analysis
GROUP BY weather_category, category_order
ORDER BY category_order;
