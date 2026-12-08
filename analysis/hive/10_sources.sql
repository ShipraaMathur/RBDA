-- Step 1: Hive tables over the cleaned output of each dataset pipeline, and
-- over the small reference files in analysis/reference/.
-- Only metadata is created here. The data stays where each pipeline wrote it.
--
-- Variables (set by analysis/run_hive.sh):
--   db, warehouse, citibike_hourly, weather_clean, nypd_clean, mta_clean

CREATE DATABASE IF NOT EXISTS ${hivevar:db}
  COMMENT 'Weather, 911 calls and transportation in NYC (Group 3)'
  LOCATION '${hivevar:warehouse}/db';
USE ${hivevar:db};

-- ---------------------------------------------------------------------------
-- Reference tables (uploaded from analysis/reference/ by run_hive.sh,
-- which drops the header line of each file)
-- ---------------------------------------------------------------------------

-- One row per borough: its name in each dataset and its weather station
DROP TABLE IF EXISTS ref_borough;
CREATE EXTERNAL TABLE ref_borough (
  borough_code         STRING,   -- MN, BX, BK, QN, SI
  borough_name         STRING,
  nypd_name            STRING,   -- NYPD boro_nm, e.g. MANHATTAN
  citibike_name        STRING,   -- Citi Bike borough, NULL for Staten Island (no service)
  mta_code             STRING,   -- MTA borough code after cleaning
  weather_station_id   STRING,   -- NOAA ISD station used for this borough
  weather_station_name STRING
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE
LOCATION '${hivevar:warehouse}/reference/borough';

-- Weather stations used. Stations with is_city_core = 1 form the citywide
-- reading that fills hours when the station of a borough has no value.
DROP TABLE IF EXISTS ref_weather_station;
CREATE EXTERNAL TABLE ref_weather_station (
  station_id   STRING,
  station_name STRING,
  latitude     DOUBLE,
  longitude    DOUBLE,
  is_city_core INT
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE
LOCATION '${hivevar:warehouse}/reference/weather_station';

-- Federal holidays in 2023-2024 (treated like weekend days in the baselines)
DROP TABLE IF EXISTS ref_holiday;
CREATE EXTERNAL TABLE ref_holiday (
  holiday_date STRING,
  holiday_name STRING
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE
LOCATION '${hivevar:warehouse}/reference/holiday';

-- ---------------------------------------------------------------------------
-- Citi Bike: borough x local date x hour (citibike-analytics, clean stage 2)
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS src_citibike_hour;
CREATE EXTERNAL TABLE src_citibike_hour (
  borough            STRING,   -- Manhattan, Brooklyn, Queens, Bronx, Non-NYC
  trip_date          STRING,   -- New York local date, yyyy-MM-dd
  trip_hour          INT,      -- New York local hour 0-23
  trip_year          INT,
  trip_month         INT,
  day_of_week        STRING,
  is_weekend         INT,
  trips              BIGINT,
  member_trips       BIGINT,
  casual_trips       BIGINT,
  electric_trips     BIGINT,
  classic_trips      BIGINT,
  other_type_trips   BIGINT,
  total_duration_sec BIGINT
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE
LOCATION '${hivevar:citibike_hourly}';

-- ---------------------------------------------------------------------------
-- NYPD calls for service: one row per call (nyc-911-data cleaning job).
-- Comma-separated, gzipped, no header, 20 columns.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS src_nypd_calls;
CREATE EXTERNAL TABLE src_nypd_calls (
  cad_evnt_id          BIGINT,
  incident_ts          STRING,   -- yyyy-MM-dd HH:mm:ss, New York local time
  incident_hour        STRING,   -- yyyy-MM-dd HH:00:00
  incident_date        STRING,   -- yyyy-MM-dd
  hour_of_day          INT,
  day_of_week          STRING,
  incident_month       STRING,   -- yyyy-MM
  borough              STRING,   -- BRONX, BROOKLYN, MANHATTAN, QUEENS, STATEN ISLAND
  precinct             INT,
  patrol_borough       STRING,
  radio_code           STRING,
  call_type            STRING,
  priority             STRING,   -- CRITICAL, SERIOUS, NON CRITICAL, NON CIP
  is_officer_initiated INT,      -- 1 when the radio code starts with 75
  add_ts               STRING,
  disp_ts              STRING,
  arrivd_ts            STRING,
  closng_ts            STRING,
  latitude             DOUBLE,
  longitude            DOUBLE
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY ','
STORED AS TEXTFILE
LOCATION '${hivevar:nypd_clean}';

-- ---------------------------------------------------------------------------
-- NOAA weather: one row per station per UTC hour (weather-data, script 07).
-- Tab-separated with no header. \N marks a missing value.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS src_weather_station_hour;
CREATE EXTERNAL TABLE src_weather_station_hour (
  station_id                    STRING,
  hour_utc                      STRING,
  hour_nyc                      STRING,   -- local time with UTC offset
  local_date                    STRING,   -- New York local date
  local_hour                    INT,      -- New York local hour 0-23
  iso_weekday                   INT,
  local_month                   INT,
  temperature_c                 DOUBLE,
  temperature_observed_at_utc   STRING,
  precipitation_1h_mm           DOUBLE,
  precipitation_observed_at_utc STRING,
  precipitation_trace           INT,      -- 1 when the amount is a trace
  present_weather_codes         STRING,   -- e.g. AW61,MW71 (automated / manual codes)
  source_report_count           INT
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE
LOCATION '${hivevar:weather_clean}';

-- ---------------------------------------------------------------------------
-- MTA subway: one row per station per hour (mta-data validate step).
-- CSV with quoted station names and a header line in every part file.
-- OpenCSVSerde reads every column as a string. They are cast in step 3.
-- Its defaults (comma separator, double-quote quoting) match this file, so no
-- SERDEPROPERTIES are given. Writing the quote character out confuses the
-- Hive CLI, which then fails to split the file into statements.
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS src_mta_station_hour;
CREATE EXTERNAL TABLE src_mta_station_hour (
  transit_timestamp  STRING,   -- yyyy-MM-ddTHH:00:00.000, New York local time
  station_complex_id STRING,
  station_complex    STRING,
  borough            STRING,   -- MN, BX, BK, QN, SI
  ridership          STRING,
  transfers          STRING,
  latitude           STRING,
  longitude          STRING
)
ROW FORMAT SERDE 'org.apache.hadoop.hive.serde2.OpenCSVSerde'
STORED AS TEXTFILE
LOCATION '${hivevar:mta_clean}'
TBLPROPERTIES ('skip.header.line.count'='1');
