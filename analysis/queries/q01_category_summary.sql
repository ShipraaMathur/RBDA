-- Main result: average hourly volume in each weather category, and the
-- percentage change from the matched normal-weather baseline (same borough,
-- year, month, day type and hour of day).
--   *_avg       mean per borough-hour in that category
--   *_pct       100 * (actual / expected - 1). Negative means fewer than usual.
-- Citi Bike excludes Staten Island. Normal is 0% by construction.
SELECT
  weather_category,
  category_order,
  COUNT(*)                         AS borough_hours,
  ROUND(AVG(temp_c), 1)            AS avg_temp_c,
  ROUND(AVG(precip_mm), 2)         AS avg_precip_mm,
  ROUND(AVG(citibike_trips), 1)    AS citibike_avg,
  CASE WHEN SUM(citibike_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_trips) / SUM(citibike_trips_expected) - 1), 1) END AS citibike_pct,
  CASE WHEN SUM(citibike_member_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_member_trips) / SUM(citibike_member_trips_expected) - 1), 1) END AS citibike_member_pct,
  CASE WHEN SUM(citibike_casual_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_casual_trips) / SUM(citibike_casual_trips_expected) - 1), 1) END AS citibike_casual_pct,
  ROUND(AVG(subway_ridership), 1)  AS subway_avg,
  CASE WHEN SUM(subway_ridership_expected) > 0
       THEN ROUND(100 * (SUM(subway_ridership) / SUM(subway_ridership_expected) - 1), 1) END AS subway_pct,
  ROUND(AVG(calls_total), 2)       AS calls_total_avg,
  CASE WHEN SUM(calls_total_expected) > 0
       THEN ROUND(100 * (SUM(calls_total) / SUM(calls_total_expected) - 1), 1) END AS calls_total_pct,
  CASE WHEN SUM(calls_public_expected) > 0
       THEN ROUND(100 * (SUM(calls_public) / SUM(calls_public_expected) - 1), 1) END AS calls_public_pct,
  CASE WHEN SUM(calls_urgent_expected) > 0
       THEN ROUND(100 * (SUM(calls_urgent) / SUM(calls_urgent_expected) - 1), 1) END AS calls_urgent_pct,
  CASE WHEN SUM(calls_medical_expected) > 0
       THEN ROUND(100 * (SUM(calls_medical) / SUM(calls_medical_expected) - 1), 1) END AS calls_medical_pct,
  CASE WHEN SUM(calls_vehicle_accident_expected) > 0
       THEN ROUND(100 * (SUM(calls_vehicle_accident) / SUM(calls_vehicle_accident_expected) - 1), 1) END AS calls_vehicle_accident_pct,
  CASE WHEN SUM(calls_outdoor_expected) > 0
       THEN ROUND(100 * (SUM(calls_outdoor) / SUM(calls_outdoor_expected) - 1), 1) END AS calls_outdoor_pct
FROM borough_hour_analysis
WHERE has_baseline = 1
  AND weather_category <> 'missing'
GROUP BY weather_category, category_order
ORDER BY category_order;
