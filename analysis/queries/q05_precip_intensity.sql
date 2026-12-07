-- Does heavier rain or snow have a larger effect? Rainy and snowy hours split
-- by 1-hour precipitation: light (< 2.5 mm), moderate (2.5-7.6 mm), heavy
-- (>= 7.6 mm). The none group holds hours flagged only by a present-weather code
-- (drizzle or flurries below the measurable threshold).
SELECT
  weather_category,
  precip_intensity,
  CASE precip_intensity WHEN 'none' THEN 0 WHEN 'light' THEN 1 WHEN 'moderate' THEN 2 ELSE 3 END AS intensity_order,
  COUNT(*) AS borough_hours,
  ROUND(AVG(precip_mm), 2) AS avg_precip_mm,
  CASE WHEN SUM(citibike_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_trips) / SUM(citibike_trips_expected) - 1), 1) END AS citibike_pct,
  CASE WHEN SUM(subway_ridership_expected) > 0
       THEN ROUND(100 * (SUM(subway_ridership) / SUM(subway_ridership_expected) - 1), 1) END AS subway_pct,
  CASE WHEN SUM(calls_public_expected) > 0
       THEN ROUND(100 * (SUM(calls_public) / SUM(calls_public_expected) - 1), 1) END AS calls_public_pct,
  CASE WHEN SUM(calls_vehicle_accident_expected) > 0
       THEN ROUND(100 * (SUM(calls_vehicle_accident) / SUM(calls_vehicle_accident_expected) - 1), 1) END AS calls_vehicle_accident_pct
FROM borough_hour_analysis
WHERE has_baseline = 1
  AND weather_category IN ('rainy', 'snowy')
GROUP BY weather_category, precip_intensity
ORDER BY weather_category, intensity_order;
