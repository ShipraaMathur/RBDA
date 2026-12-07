-- Step 4: weather for each borough and local hour, with the weather category.
--
-- 1. weather_station_hour: the stations in ref_weather_station, 2023-2024,
--    keyed by local date and hour. The repeated 1:00 hour in November has two
--    UTC rows. They are combined (mean temperature, summed precipitation).
-- 2. weather_city_hour: mean of the city core stations (Central Park,
--    LaGuardia, JFK).
-- 3. weather_borough_hour: each borough uses its own station
--    (ref_borough.weather_station_id). When that station has no value for an
--    hour, the city mean is used. *_source columns record which was used.
--
-- Present-weather codes (NOAA ISD AW = automated, WMO table 4680, and
-- MW = manual, WMO table 4677):
--   snow: MW68-79, MW83-88, MW93-94, AW67-78, AW85-87
--         (snow, sleet, ice pellets, rain-and-snow mixes, snow showers)
--   rain: MW50-67, MW80-82, MW91-92, MW95, MW97, AW40-48, AW50-66, AW80-84, AW90-96
--         (drizzle, rain, freezing rain, rain showers, thunderstorms)
--
-- Category, first rule that matches (thresholds come from env.sh):
--   snowy      snow code, or precipitation >= rain_mm with temperature <= 0 C
--   rainy      rain code, or precipitation >= rain_mm
--   very_hot   temperature >= hot_c
--   very_cold  temperature <= cold_c
--   normal     everything else with a temperature reading
--   missing    no temperature (cannot tell hot or cold) and no precipitation
-- An hour with no precipitation value counts as dry.

USE ${hivevar:db};

DROP TABLE IF EXISTS weather_station_hour;
CREATE EXTERNAL TABLE weather_station_hour (
  station_id    STRING,
  local_date    STRING,
  local_hour    INT,
  temp_c        DOUBLE,
  precip_mm     DOUBLE,   -- NULL when the station reported no valid 1-hour amount
  precip_trace  INT,
  has_snow_code INT,
  has_rain_code INT,
  utc_hours     INT       -- 2 for the repeated November hour, otherwise 1
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/weather_station_hour';

INSERT OVERWRITE TABLE weather_station_hour
SELECT
  w.station_id,
  w.local_date,
  w.local_hour,
  AVG(w.temperature_c),
  SUM(w.precipitation_1h_mm),
  MAX(CASE WHEN w.precipitation_trace = 1 THEN 1 ELSE 0 END),
  MAX(CASE WHEN w.present_weather_codes RLIKE
        '(MW(6[89]|7[0-9]|8[3-8]|9[34])|AW(6[78]|7[0-8]|8[5-7]))'
      THEN 1 ELSE 0 END),
  MAX(CASE WHEN w.present_weather_codes RLIKE
        '(MW(5[0-9]|6[0-7]|8[0-2]|9[1257])|AW(4[0-8]|5[0-9]|6[0-6]|8[0-4]|9[0-6]))'
      THEN 1 ELSE 0 END),
  CAST(COUNT(*) AS INT)
FROM src_weather_station_hour w
JOIN ref_weather_station s ON w.station_id = s.station_id
WHERE w.local_date BETWEEN '2023-01-01' AND '2024-12-31'
GROUP BY w.station_id, w.local_date, w.local_hour;

DROP TABLE IF EXISTS weather_city_hour;
CREATE EXTERNAL TABLE weather_city_hour (
  local_date           STRING,
  local_hour           INT,
  temp_c               DOUBLE,
  precip_mm            DOUBLE,
  has_snow_code        INT,
  has_rain_code        INT,
  stations_with_temp   INT,
  stations_with_precip INT
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/weather_city_hour';

INSERT OVERWRITE TABLE weather_city_hour
SELECT
  w.local_date,
  w.local_hour,
  AVG(w.temp_c),
  AVG(w.precip_mm),
  MAX(w.has_snow_code),
  MAX(w.has_rain_code),
  CAST(COUNT(w.temp_c) AS INT),
  CAST(COUNT(w.precip_mm) AS INT)
FROM weather_station_hour w
JOIN ref_weather_station s ON w.station_id = s.station_id
WHERE s.is_city_core = 1
GROUP BY w.local_date, w.local_hour;

DROP TABLE IF EXISTS weather_borough_hour;
CREATE EXTERNAL TABLE weather_borough_hour (
  borough_code      STRING,
  local_date        STRING,
  local_hour        INT,
  temp_c            DOUBLE,
  precip_mm         DOUBLE,   -- NULL when neither the station nor the city mean has a value
  has_snow_code     INT,
  has_rain_code     INT,
  temp_source       STRING,   -- station, city, or none
  precip_source     STRING,   -- station, city, or none
  weather_category  STRING,   -- snowy, rainy, very_hot, very_cold, normal, missing
  category_order    INT,
  precip_intensity  STRING,   -- none, light (< 2.5 mm), moderate (2.5-7.6 mm), heavy (>= 7.6 mm)
  temp_band_c       INT       -- lower edge of the 5 C band, e.g. 25 for 25-29.9 C
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/weather_borough_hour';

INSERT OVERWRITE TABLE weather_borough_hour
SELECT
  x.borough_code, x.local_date, x.local_hour,
  x.temp_c, x.precip_mm, x.has_snow_code, x.has_rain_code,
  x.temp_source, x.precip_source,
  CASE
    WHEN x.has_snow_code = 1
      OR (COALESCE(x.precip_mm, 0) >= ${hivevar:rain_mm} AND x.temp_c <= 0) THEN 'snowy'
    WHEN x.has_rain_code = 1 OR COALESCE(x.precip_mm, 0) >= ${hivevar:rain_mm} THEN 'rainy'
    WHEN x.temp_c >= ${hivevar:hot_c}  THEN 'very_hot'
    WHEN x.temp_c <= ${hivevar:cold_c} THEN 'very_cold'
    WHEN x.temp_c IS NOT NULL THEN 'normal'
    ELSE 'missing'
  END,
  CASE
    WHEN x.has_snow_code = 1
      OR (COALESCE(x.precip_mm, 0) >= ${hivevar:rain_mm} AND x.temp_c <= 0) THEN 2
    WHEN x.has_rain_code = 1 OR COALESCE(x.precip_mm, 0) >= ${hivevar:rain_mm} THEN 1
    WHEN x.temp_c >= ${hivevar:hot_c}  THEN 3
    WHEN x.temp_c <= ${hivevar:cold_c} THEN 4
    WHEN x.temp_c IS NOT NULL THEN 0
    ELSE 9
  END,
  CASE
    WHEN COALESCE(x.precip_mm, 0) < ${hivevar:rain_mm} THEN 'none'
    WHEN x.precip_mm < 2.5 THEN 'light'
    WHEN x.precip_mm < 7.6 THEN 'moderate'
    ELSE 'heavy'
  END,
  CAST(FLOOR(x.temp_c / 5) * 5 AS INT)
FROM (
  SELECT
    d.borough_code, d.local_date, d.local_hour,
    COALESCE(st.temp_c, ct.temp_c) AS temp_c,
    COALESCE(st.precip_mm, ct.precip_mm) AS precip_mm,
    COALESCE(st.has_snow_code, ct.has_snow_code, 0) AS has_snow_code,
    COALESCE(st.has_rain_code, ct.has_rain_code, 0) AS has_rain_code,
    CASE WHEN st.temp_c IS NOT NULL THEN 'station'
         WHEN ct.temp_c IS NOT NULL THEN 'city' ELSE 'none' END AS temp_source,
    CASE WHEN st.precip_mm IS NOT NULL THEN 'station'
         WHEN ct.precip_mm IS NOT NULL THEN 'city' ELSE 'none' END AS precip_source
  FROM dim_borough_hour d
  LEFT JOIN weather_station_hour st
    ON  st.station_id = d.weather_station_id
    AND st.local_date = d.local_date
    AND st.local_hour = d.local_hour
  LEFT JOIN weather_city_hour ct
    ON  ct.local_date = d.local_date
    AND ct.local_hour = d.local_hour
) x;

SELECT weather_category, COUNT(*) AS borough_hours,
       ROUND(AVG(temp_c), 1) AS avg_temp_c, ROUND(AVG(precip_mm), 2) AS avg_precip_mm
FROM weather_borough_hour
GROUP BY weather_category
ORDER BY borough_hours DESC;

SELECT temp_source, precip_source, COUNT(*) AS borough_hours
FROM weather_borough_hour
GROUP BY temp_source, precip_source
ORDER BY borough_hours DESC;
