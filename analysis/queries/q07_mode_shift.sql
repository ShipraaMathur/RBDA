-- Does weather shift travel between modes? Citi Bike trips per 1,000 subway
-- entries, actual vs. expected from the matched baselines. A lower actual
-- ratio than expected means riders moved away from bikes relative to the
-- subway. Staten Island is left out (no Citi Bike). borough_code ALL is the
-- four boroughs together.
SELECT * FROM (
  SELECT
    borough_code,
    weather_category,
    category_order,
    COUNT(*) AS borough_hours,
    ROUND(1000 * CAST(SUM(citibike_trips) AS DOUBLE) / SUM(subway_ridership), 1) AS citibike_per_1000_subway,
    ROUND(1000 * SUM(citibike_trips_expected) / SUM(subway_ridership_expected), 1) AS expected_citibike_per_1000_subway
  FROM borough_hour_analysis
  WHERE has_baseline = 1
    AND citibike_trips IS NOT NULL
    AND subway_ridership_expected > 0
    AND weather_category <> 'missing'
  GROUP BY borough_code, weather_category, category_order

  UNION ALL

  SELECT
    'ALL' AS borough_code,
    weather_category,
    category_order,
    COUNT(*) AS borough_hours,
    ROUND(1000 * CAST(SUM(citibike_trips) AS DOUBLE) / SUM(subway_ridership), 1) AS citibike_per_1000_subway,
    ROUND(1000 * SUM(citibike_trips_expected) / SUM(subway_ridership_expected), 1) AS expected_citibike_per_1000_subway
  FROM borough_hour_analysis
  WHERE has_baseline = 1
    AND citibike_trips IS NOT NULL
    AND subway_ridership_expected > 0
    AND weather_category <> 'missing'
  GROUP BY weather_category, category_order
) u
ORDER BY borough_code, category_order;
