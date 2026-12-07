-- Does the weather effect vary by time of day? Percentage change from the
-- matched normal-weather baseline by day type (weekday vs weekend/holiday),
-- part of the day and weather category. Weekday am_peak and pm_peak are the
-- rush hours.
SELECT
  day_type,
  day_part,
  day_part_order,
  weather_category,
  category_order,
  COUNT(*) AS borough_hours,
  ROUND(AVG(citibike_trips), 1)   AS citibike_avg,
  CASE WHEN SUM(citibike_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_trips) / SUM(citibike_trips_expected) - 1), 1) END AS citibike_pct,
  ROUND(AVG(subway_ridership), 1) AS subway_avg,
  CASE WHEN SUM(subway_ridership_expected) > 0
       THEN ROUND(100 * (SUM(subway_ridership) / SUM(subway_ridership_expected) - 1), 1) END AS subway_pct,
  ROUND(AVG(calls_public), 2)     AS calls_public_avg,
  CASE WHEN SUM(calls_public_expected) > 0
       THEN ROUND(100 * (SUM(calls_public) / SUM(calls_public_expected) - 1), 1) END AS calls_public_pct
FROM borough_hour_analysis
WHERE has_baseline = 1
  AND weather_category <> 'missing'
GROUP BY day_type, day_part, day_part_order, weather_category, category_order
ORDER BY day_type, day_part_order, category_order;
