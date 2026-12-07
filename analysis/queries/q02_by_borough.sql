-- Does the weather effect vary by borough? Percentage change from the
-- matched normal-weather baseline, by borough and weather category.
SELECT
  borough_code,
  borough_name,
  weather_category,
  category_order,
  COUNT(*) AS borough_hours,
  CASE WHEN SUM(citibike_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_trips) / SUM(citibike_trips_expected) - 1), 1) END AS citibike_pct,
  CASE WHEN SUM(subway_ridership_expected) > 0
       THEN ROUND(100 * (SUM(subway_ridership) / SUM(subway_ridership_expected) - 1), 1) END AS subway_pct,
  CASE WHEN SUM(calls_total_expected) > 0
       THEN ROUND(100 * (SUM(calls_total) / SUM(calls_total_expected) - 1), 1) END AS calls_total_pct,
  CASE WHEN SUM(calls_public_expected) > 0
       THEN ROUND(100 * (SUM(calls_public) / SUM(calls_public_expected) - 1), 1) END AS calls_public_pct,
  CASE WHEN SUM(calls_medical_expected) > 0
       THEN ROUND(100 * (SUM(calls_medical) / SUM(calls_medical_expected) - 1), 1) END AS calls_medical_pct,
  CASE WHEN SUM(calls_vehicle_accident_expected) > 0
       THEN ROUND(100 * (SUM(calls_vehicle_accident) / SUM(calls_vehicle_accident_expected) - 1), 1) END AS calls_vehicle_accident_pct
FROM borough_hour_analysis
WHERE has_baseline = 1
  AND weather_category <> 'missing'
GROUP BY borough_code, borough_name, weather_category, category_order
ORDER BY borough_code, category_order;
