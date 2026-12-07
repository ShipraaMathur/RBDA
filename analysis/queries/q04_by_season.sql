-- Does the weather effect vary by season? Percentage change from the matched
-- normal-weather baseline by season and weather category. Some combinations
-- do not occur (for example snowy summer hours) and are simply absent.
SELECT
  season,
  CASE season WHEN 'winter' THEN 1 WHEN 'spring' THEN 2 WHEN 'summer' THEN 3 ELSE 4 END AS season_order,
  weather_category,
  category_order,
  COUNT(*) AS borough_hours,
  ROUND(AVG(temp_c), 1) AS avg_temp_c,
  CASE WHEN SUM(citibike_trips_expected) > 0
       THEN ROUND(100 * (SUM(citibike_trips) / SUM(citibike_trips_expected) - 1), 1) END AS citibike_pct,
  CASE WHEN SUM(subway_ridership_expected) > 0
       THEN ROUND(100 * (SUM(subway_ridership) / SUM(subway_ridership_expected) - 1), 1) END AS subway_pct,
  CASE WHEN SUM(calls_total_expected) > 0
       THEN ROUND(100 * (SUM(calls_total) / SUM(calls_total_expected) - 1), 1) END AS calls_total_pct,
  CASE WHEN SUM(calls_public_expected) > 0
       THEN ROUND(100 * (SUM(calls_public) / SUM(calls_public_expected) - 1), 1) END AS calls_public_pct
FROM borough_hour_analysis
WHERE has_baseline = 1
  AND weather_category <> 'missing'
GROUP BY season, weather_category, category_order
ORDER BY season_order, category_order;
