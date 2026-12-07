-- Step 5: the joined borough x hour table and the normal-weather baselines.
--
-- borough_hour_weather   calendar + weather + Citi Bike + subway + 911, one
--                        row per borough per local hour (87,710 rows).
--                        Hours with no trips or calls are 0. Citi Bike is
--                        NULL for Staten Island (no service). A dataset that
--                        has not been loaded (has_* = 0) is NULL throughout.
-- baseline_normal        mean of each measure over normal-weather hours, by
--                        borough x year x month x day type x hour of day.
-- borough_hour_analysis  borough_hour_weather plus the matching baseline as
--                        *_expected. This is the table the analysis queries
--                        and Tableau use.
--
-- Why a matched baseline: rain, heat and cold are tied to season and time of
-- day (hot hours are summer afternoons, when Citi Bike is busiest anyway), and
-- Citi Bike grew about 26% from 2023 to 2024. Comparing each hour with normal
-- hours of the same borough, month, year, day type and hour of day removes
-- those effects, so the difference left is the weather.

USE ${hivevar:db};

DROP TABLE IF EXISTS borough_hour_weather;
CREATE EXTERNAL TABLE borough_hour_weather (
  borough_code            STRING,
  borough_name            STRING,
  local_date              STRING,
  local_hour              INT,
  year                    INT,
  month                   INT,
  iso_weekday             INT,
  day_name                STRING,
  is_weekend              INT,
  is_holiday              INT,
  day_type                STRING,
  season                  STRING,
  day_part                STRING,
  day_part_order          INT,
  is_rush_hour            INT,
  temp_c                  DOUBLE,
  precip_mm               DOUBLE,
  has_snow_code           INT,
  has_rain_code           INT,
  temp_source             STRING,
  precip_source           STRING,
  weather_category        STRING,
  category_order          INT,
  precip_intensity        STRING,
  temp_band_c             INT,
  citibike_trips          BIGINT,
  citibike_member_trips   BIGINT,
  citibike_casual_trips   BIGINT,
  citibike_electric_trips BIGINT,
  subway_ridership        BIGINT,
  subway_transfers        BIGINT,
  calls_total             BIGINT,
  calls_public            BIGINT,
  calls_urgent            BIGINT,
  calls_medical           BIGINT,
  calls_vehicle_accident  BIGINT,
  calls_outdoor           BIGINT
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/borough_hour_weather';

INSERT OVERWRITE TABLE borough_hour_weather
SELECT
  d.borough_code, d.borough_name, d.local_date, d.local_hour, d.year, d.month,
  d.iso_weekday, d.day_name, d.is_weekend, d.is_holiday, d.day_type, d.season,
  d.day_part, d.day_part_order, d.is_rush_hour,
  w.temp_c, w.precip_mm, w.has_snow_code, w.has_rain_code, w.temp_source,
  w.precip_source, w.weather_category, w.category_order, w.precip_intensity,
  w.temp_band_c,
  CASE WHEN ${hivevar:has_citibike} = 1 AND d.has_citibike = 1 THEN COALESCE(cb.citibike_trips, 0) END,
  CASE WHEN ${hivevar:has_citibike} = 1 AND d.has_citibike = 1 THEN COALESCE(cb.citibike_member_trips, 0) END,
  CASE WHEN ${hivevar:has_citibike} = 1 AND d.has_citibike = 1 THEN COALESCE(cb.citibike_casual_trips, 0) END,
  CASE WHEN ${hivevar:has_citibike} = 1 AND d.has_citibike = 1 THEN COALESCE(cb.citibike_electric_trips, 0) END,
  CASE WHEN ${hivevar:has_mta} = 1 THEN COALESCE(m.subway_ridership, 0) END,
  CASE WHEN ${hivevar:has_mta} = 1 THEN COALESCE(m.subway_transfers, 0) END,
  CASE WHEN ${hivevar:has_nypd} = 1 THEN COALESCE(n.calls_total, 0) END,
  CASE WHEN ${hivevar:has_nypd} = 1 THEN COALESCE(n.calls_public, 0) END,
  CASE WHEN ${hivevar:has_nypd} = 1 THEN COALESCE(n.calls_urgent, 0) END,
  CASE WHEN ${hivevar:has_nypd} = 1 THEN COALESCE(n.calls_medical, 0) END,
  CASE WHEN ${hivevar:has_nypd} = 1 THEN COALESCE(n.calls_vehicle_accident, 0) END,
  CASE WHEN ${hivevar:has_nypd} = 1 THEN COALESCE(n.calls_outdoor, 0) END
FROM dim_borough_hour d
LEFT JOIN weather_borough_hour w
  ON w.borough_code = d.borough_code AND w.local_date = d.local_date AND w.local_hour = d.local_hour
LEFT JOIN citibike_borough_hour cb
  ON cb.borough_code = d.borough_code AND cb.local_date = d.local_date AND cb.local_hour = d.local_hour
LEFT JOIN mta_borough_hour m
  ON m.borough_code = d.borough_code AND m.local_date = d.local_date AND m.local_hour = d.local_hour
LEFT JOIN nypd_borough_hour n
  ON n.borough_code = d.borough_code AND n.local_date = d.local_date AND n.local_hour = d.local_hour;

DROP TABLE IF EXISTS baseline_normal;
CREATE EXTERNAL TABLE baseline_normal (
  borough_code           STRING,
  year                   INT,
  month                  INT,
  day_type               STRING,
  local_hour             INT,
  normal_hours           INT,
  citibike_trips         DOUBLE,
  citibike_member_trips  DOUBLE,
  citibike_casual_trips  DOUBLE,
  subway_ridership       DOUBLE,
  calls_total            DOUBLE,
  calls_public           DOUBLE,
  calls_urgent           DOUBLE,
  calls_medical          DOUBLE,
  calls_vehicle_accident DOUBLE,
  calls_outdoor          DOUBLE
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/baseline_normal';

INSERT OVERWRITE TABLE baseline_normal
SELECT
  borough_code, year, month, day_type, local_hour,
  CAST(COUNT(*) AS INT),
  AVG(citibike_trips), AVG(citibike_member_trips), AVG(citibike_casual_trips),
  AVG(subway_ridership),
  AVG(calls_total), AVG(calls_public), AVG(calls_urgent), AVG(calls_medical),
  AVG(calls_vehicle_accident), AVG(calls_outdoor)
FROM borough_hour_weather
WHERE weather_category = 'normal'
GROUP BY borough_code, year, month, day_type, local_hour;

DROP TABLE IF EXISTS borough_hour_analysis;
CREATE EXTERNAL TABLE borough_hour_analysis (
  borough_code                    STRING,
  borough_name                    STRING,
  local_date                      STRING,
  local_hour                      INT,
  year                            INT,
  month                           INT,
  iso_weekday                     INT,
  day_name                        STRING,
  is_weekend                      INT,
  is_holiday                      INT,
  day_type                        STRING,
  season                          STRING,
  day_part                        STRING,
  day_part_order                  INT,
  is_rush_hour                    INT,
  temp_c                          DOUBLE,
  precip_mm                       DOUBLE,
  has_snow_code                   INT,
  has_rain_code                   INT,
  temp_source                     STRING,
  precip_source                   STRING,
  weather_category                STRING,
  category_order                  INT,
  precip_intensity                STRING,
  temp_band_c                     INT,
  citibike_trips                  BIGINT,
  citibike_member_trips           BIGINT,
  citibike_casual_trips           BIGINT,
  citibike_electric_trips         BIGINT,
  subway_ridership                BIGINT,
  subway_transfers                BIGINT,
  calls_total                     BIGINT,
  calls_public                    BIGINT,
  calls_urgent                    BIGINT,
  calls_medical                   BIGINT,
  calls_vehicle_accident          BIGINT,
  calls_outdoor                   BIGINT,
  baseline_hours                  INT,     -- normal hours behind the baseline
  has_baseline                    INT,     -- 1 when a baseline exists for this hour
  citibike_trips_expected         DOUBLE,
  citibike_member_trips_expected  DOUBLE,
  citibike_casual_trips_expected  DOUBLE,
  subway_ridership_expected       DOUBLE,
  calls_total_expected            DOUBLE,
  calls_public_expected           DOUBLE,
  calls_urgent_expected           DOUBLE,
  calls_medical_expected          DOUBLE,
  calls_vehicle_accident_expected DOUBLE,
  calls_outdoor_expected          DOUBLE
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/borough_hour_analysis';

INSERT OVERWRITE TABLE borough_hour_analysis
SELECT
  j.borough_code, j.borough_name, j.local_date, j.local_hour, j.year, j.month,
  j.iso_weekday, j.day_name, j.is_weekend, j.is_holiday, j.day_type, j.season,
  j.day_part, j.day_part_order, j.is_rush_hour,
  j.temp_c, j.precip_mm, j.has_snow_code, j.has_rain_code, j.temp_source,
  j.precip_source, j.weather_category, j.category_order, j.precip_intensity,
  j.temp_band_c,
  j.citibike_trips, j.citibike_member_trips, j.citibike_casual_trips,
  j.citibike_electric_trips, j.subway_ridership, j.subway_transfers,
  j.calls_total, j.calls_public, j.calls_urgent, j.calls_medical,
  j.calls_vehicle_accident, j.calls_outdoor,
  b.normal_hours,
  CASE WHEN b.normal_hours IS NULL THEN 0 ELSE 1 END,
  b.citibike_trips, b.citibike_member_trips, b.citibike_casual_trips,
  b.subway_ridership,
  b.calls_total, b.calls_public, b.calls_urgent, b.calls_medical,
  b.calls_vehicle_accident, b.calls_outdoor
FROM borough_hour_weather j
LEFT JOIN baseline_normal b
  ON  b.borough_code = j.borough_code
  AND b.year = j.year
  AND b.month = j.month
  AND b.day_type = j.day_type
  AND b.local_hour = j.local_hour;

SELECT 'borough_hour_analysis rows (expect 87710)' AS check_name, COUNT(*) AS n
FROM borough_hour_analysis;
SELECT 'rows without a baseline' AS check_name, COUNT(*) AS n
FROM borough_hour_analysis WHERE has_baseline = 0;
SELECT 'totals: citibike, subway, calls' AS check_name,
       SUM(citibike_trips) AS citibike, SUM(subway_ridership) AS subway, SUM(calls_total) AS calls
FROM borough_hour_analysis;
