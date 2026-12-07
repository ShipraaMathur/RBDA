-- Step 3: aggregate the transportation and 911 data to borough x local hour.
-- Citi Bike is already at this grain. NYPD calls and MTA station-hours are
-- counted and summed here. All three use New York local time.

USE ${hivevar:db};

-- ---------------------------------------------------------------------------
-- Citi Bike (Non-NYC trips from Jersey City and Hoboken are dropped by the join)
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS citibike_borough_hour;
CREATE EXTERNAL TABLE citibike_borough_hour (
  borough_code           STRING,
  local_date             STRING,
  local_hour             INT,
  citibike_trips         BIGINT,
  citibike_member_trips  BIGINT,
  citibike_casual_trips  BIGINT,
  citibike_electric_trips BIGINT,
  citibike_duration_sec  BIGINT
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/citibike_borough_hour';

INSERT OVERWRITE TABLE citibike_borough_hour
SELECT
  b.borough_code,
  s.trip_date,
  s.trip_hour,
  SUM(s.trips),
  SUM(s.member_trips),
  SUM(s.casual_trips),
  SUM(s.electric_trips),
  SUM(s.total_duration_sec)
FROM src_citibike_hour s
JOIN ref_borough b ON s.borough = b.citibike_name
GROUP BY b.borough_code, s.trip_date, s.trip_hour;

-- ---------------------------------------------------------------------------
-- NYPD calls for service
--   calls_total             every cleaned call
--   calls_public            calls not initiated by officers (radio code not 75*)
--   calls_urgent            priority CRITICAL or SERIOUS
--   calls_medical           ambulance cases (AMBULANCE ..., VERIFY AMB ...)
--   calls_vehicle_accident  VEHICLE ACCIDENT ...
--   calls_outdoor           call types that mention OUTSIDE (e.g. DISPUTE: OUTSIDE)
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS nypd_borough_hour;
CREATE EXTERNAL TABLE nypd_borough_hour (
  borough_code           STRING,
  local_date             STRING,
  local_hour             INT,
  calls_total            BIGINT,
  calls_public           BIGINT,
  calls_urgent           BIGINT,
  calls_medical          BIGINT,
  calls_vehicle_accident BIGINT,
  calls_outdoor          BIGINT
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/nypd_borough_hour';

INSERT OVERWRITE TABLE nypd_borough_hour
SELECT
  b.borough_code,
  c.incident_date,
  c.hour_of_day,
  COUNT(*),
  SUM(CASE WHEN c.is_officer_initiated = 0 THEN 1 ELSE 0 END),
  SUM(CASE WHEN c.priority IN ('CRITICAL', 'SERIOUS') THEN 1 ELSE 0 END),
  SUM(CASE WHEN c.call_type LIKE 'AMBULANCE%' OR c.call_type LIKE 'VERIFY AMB%' THEN 1 ELSE 0 END),
  SUM(CASE WHEN c.call_type LIKE 'VEHICLE ACCIDENT%' THEN 1 ELSE 0 END),
  SUM(CASE WHEN c.call_type LIKE '%OUTSIDE%' THEN 1 ELSE 0 END)
FROM src_nypd_calls c
JOIN ref_borough b ON c.borough = b.nypd_name
GROUP BY b.borough_code, c.incident_date, c.hour_of_day;

-- ---------------------------------------------------------------------------
-- MTA subway ridership. Summing all stations in a borough also merges the
-- rows that the MTA pipeline left split for 27 multi-entrance stations
-- (see mta-data/docs/data_description.md, section 3.6).
-- ---------------------------------------------------------------------------
DROP TABLE IF EXISTS mta_borough_hour;
CREATE EXTERNAL TABLE mta_borough_hour (
  borough_code      STRING,
  local_date        STRING,
  local_hour        INT,
  subway_ridership  BIGINT,
  subway_transfers  BIGINT,
  subway_stations   INT       -- stations with at least one entry in the hour
)
STORED AS ORC
LOCATION '${hivevar:warehouse}/tables/mta_borough_hour';

INSERT OVERWRITE TABLE mta_borough_hour
SELECT
  b.borough_code,
  substr(m.transit_timestamp, 1, 10),
  CAST(substr(m.transit_timestamp, 12, 2) AS INT),
  CAST(ROUND(SUM(CAST(m.ridership AS DOUBLE))) AS BIGINT),
  CAST(ROUND(SUM(CAST(m.transfers AS DOUBLE))) AS BIGINT),
  CAST(COUNT(DISTINCT m.station_complex_id) AS INT)
FROM src_mta_station_hour m
JOIN ref_borough b ON m.borough = b.mta_code
WHERE substr(m.transit_timestamp, 1, 4) IN ('2023', '2024')
GROUP BY b.borough_code, substr(m.transit_timestamp, 1, 10),
         CAST(substr(m.transit_timestamp, 12, 2) AS INT);

SELECT 'citibike_borough_hour' AS table_name, COUNT(*) AS borough_hours, SUM(citibike_trips) AS total
FROM citibike_borough_hour;
SELECT 'nypd_borough_hour' AS table_name, COUNT(*) AS borough_hours, SUM(calls_total) AS total
FROM nypd_borough_hour;
SELECT 'mta_borough_hour' AS table_name, COUNT(*) AS borough_hours, SUM(subway_ridership) AS total
FROM mta_borough_hour;
