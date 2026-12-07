-- The 25 days with the largest rise in public (non-officer-initiated) 911
-- calls against the matched baselines, with the weather of the day. Holidays and
-- events also raise call volume, so check each date before attributing it to
-- the weather.
SELECT * FROM (
  SELECT
    local_date,
    MAX(day_name) AS day_name,
    MAX(is_holiday) AS is_holiday,
    ROUND(MIN(CASE WHEN borough_code = 'MN' THEN temp_c END), 1)                 AS min_temp_c,
    ROUND(MAX(CASE WHEN borough_code = 'MN' THEN temp_c END), 1)                 AS max_temp_c,
    ROUND(SUM(CASE WHEN borough_code = 'MN' THEN COALESCE(precip_mm, 0) END), 1) AS precip_mm,
    SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'very_hot' THEN 1 ELSE 0 END)  AS very_hot_hours,
    SUM(CASE WHEN borough_code = 'MN' AND weather_category = 'very_cold' THEN 1 ELSE 0 END) AS very_cold_hours,
    SUM(calls_public) AS calls_public,
    ROUND(SUM(calls_public_expected), 0) AS calls_public_expected,
    CASE WHEN SUM(calls_public_expected) > 0
         THEN ROUND(100 * (SUM(CASE WHEN has_baseline = 1 THEN calls_public END)
                           / SUM(calls_public_expected) - 1), 1) END AS calls_public_pct,
    CASE WHEN SUM(calls_medical_expected) > 0
         THEN ROUND(100 * (SUM(CASE WHEN has_baseline = 1 THEN calls_medical END)
                           / SUM(calls_medical_expected) - 1), 1) END AS calls_medical_pct
  FROM borough_hour_analysis
  GROUP BY local_date
) d
WHERE calls_public_pct IS NOT NULL
ORDER BY calls_public_pct DESC
LIMIT 25;
