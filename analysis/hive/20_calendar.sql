-- Step 2: the calendar. One row per New York local hour in 2023-2024, and one
-- row per borough per hour. Every analysis table is left-joined onto
-- dim_borough_hour, so an hour with no trips or calls counts as zero instead
-- of disappearing.
--
-- Daylight saving time: the 2:00 hour does not exist on 2023-03-12 and
-- 2024-03-10, so it is left out (17,542 hours in total). The repeated 1:00
-- hour in November is a single local hour, which matches how Citi Bike,
-- NYPD and MTA record local time.

USE ${hivevar:db};
SET hive.strict.checks.cartesian.product=false;
SET hive.mapred.mode=nonstrict;

DROP TABLE IF EXISTS dim_hour;
CREATE EXTERNAL TABLE dim_hour (
  local_date     STRING,   -- yyyy-MM-dd
  local_hour     INT,      -- 0-23
  year           INT,
  month          INT,
  iso_weekday    INT,      -- 1 = Monday ... 7 = Sunday
  day_name       STRING,
  is_weekend     INT,
  is_holiday     INT,
  day_type       STRING,   -- weekday, or weekend_holiday
  season         STRING,   -- winter (Dec-Feb), spring, summer, fall
  day_part       STRING,   -- overnight 0-5, am_peak 6-9, midday 10-15, pm_peak 16-19, evening 20-23
  day_part_order INT,
  is_rush_hour   INT       -- weekday am_peak or pm_peak
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/dim_hour';

INSERT OVERWRITE TABLE dim_hour
SELECT
  t.local_date,
  t.local_hour,
  CAST(substr(t.local_date, 1, 4) AS INT),
  CAST(substr(t.local_date, 6, 2) AS INT),
  t.iso_weekday,
  CASE t.iso_weekday WHEN 1 THEN 'Mon' WHEN 2 THEN 'Tue' WHEN 3 THEN 'Wed'
       WHEN 4 THEN 'Thu' WHEN 5 THEN 'Fri' WHEN 6 THEN 'Sat' ELSE 'Sun' END,
  CASE WHEN t.iso_weekday >= 6 THEN 1 ELSE 0 END,
  CASE WHEN h.holiday_date IS NULL THEN 0 ELSE 1 END,
  CASE WHEN t.iso_weekday >= 6 OR h.holiday_date IS NOT NULL
       THEN 'weekend_holiday' ELSE 'weekday' END,
  CASE WHEN substr(t.local_date, 6, 2) IN ('12', '01', '02') THEN 'winter'
       WHEN substr(t.local_date, 6, 2) IN ('03', '04', '05') THEN 'spring'
       WHEN substr(t.local_date, 6, 2) IN ('06', '07', '08') THEN 'summer'
       ELSE 'fall' END,
  CASE WHEN t.local_hour <= 5  THEN 'overnight'
       WHEN t.local_hour <= 9  THEN 'am_peak'
       WHEN t.local_hour <= 15 THEN 'midday'
       WHEN t.local_hour <= 19 THEN 'pm_peak'
       ELSE 'evening' END,
  CASE WHEN t.local_hour <= 5  THEN 1
       WHEN t.local_hour <= 9  THEN 2
       WHEN t.local_hour <= 15 THEN 3
       WHEN t.local_hour <= 19 THEN 4
       ELSE 5 END,
  CASE WHEN t.iso_weekday <= 5 AND h.holiday_date IS NULL
        AND ((t.local_hour BETWEEN 6 AND 9) OR (t.local_hour BETWEEN 16 AND 19))
       THEN 1 ELSE 0 END
FROM (
  -- 731 days x 24 hours, generated from two number sequences
  SELECT
    CAST(date_add('2023-01-01', d.pos) AS STRING) AS local_date,
    hr.pos AS local_hour,
    -- 2023-01-02 was a Monday
    pmod(datediff(date_add('2023-01-01', d.pos), '2023-01-02'), 7) + 1 AS iso_weekday
  FROM (SELECT posexplode(split(space(730), ' ')) AS (pos, val)) d
  CROSS JOIN (SELECT posexplode(split(space(23), ' ')) AS (pos, val)) hr
) t
LEFT JOIN ref_holiday h ON t.local_date = h.holiday_date
WHERE NOT (t.local_date IN ('2023-03-12', '2024-03-10') AND t.local_hour = 2);

DROP TABLE IF EXISTS dim_borough_hour;
CREATE EXTERNAL TABLE dim_borough_hour (
  borough_code       STRING,
  borough_name       STRING,
  has_citibike       INT,      -- 0 for Staten Island, which Citi Bike does not serve
  weather_station_id STRING,
  local_date         STRING,
  local_hour         INT,
  year               INT,
  month              INT,
  iso_weekday        INT,
  day_name           STRING,
  is_weekend         INT,
  is_holiday         INT,
  day_type           STRING,
  season             STRING,
  day_part           STRING,
  day_part_order     INT,
  is_rush_hour       INT
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/dim_borough_hour';

INSERT OVERWRITE TABLE dim_borough_hour
SELECT
  b.borough_code, b.borough_name,
  CASE WHEN b.citibike_name IS NULL THEN 0 ELSE 1 END,
  b.weather_station_id,
  d.local_date, d.local_hour, d.year, d.month, d.iso_weekday, d.day_name,
  d.is_weekend, d.is_holiday, d.day_type, d.season, d.day_part,
  d.day_part_order, d.is_rush_hour
FROM ref_borough b
CROSS JOIN dim_hour d;

SELECT 'dim_hour rows (expect 17542)' AS check_name, COUNT(*) AS n FROM dim_hour;
SELECT 'dim_borough_hour rows (expect 87710)' AS check_name, COUNT(*) AS n FROM dim_borough_hour;
