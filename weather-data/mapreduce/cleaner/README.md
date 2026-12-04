# Station-hour weather cleaning

Input: the original CSVs in HDFS `nyc-weather-profiling/raw/`.
Output: one row per station and UTC hour, partitioned across four reducers under
`nyc-weather-profiling/clean/`. The parts form one table and contain no headers.

## Task design

| Task | Input key/value | Output key/value |
|---|---|---|
| Mapper | `LongWritable` file offset, `Text` CSV row | `Text` station/hour, `Text` normalized observation |
| Reducer | `Text` station/hour, `Iterable<Text>` observations | `Text` station/hour, `Text` remaining output fields |

The serialized mapper value contains observation time, temperature in tenths C,
precipitation in tenths mm, trace flag, weather codes, and report type.
The output key contributes two columns; the output value contributes twelve.

## Rules

- Skip headers, malformed rows, invalid IDs/dates, and observations outside 2000-2024 UTC.
- Exclude SOD/SOM daily/monthly summaries. Keep observed FM-12, FM-13, FM-15, FM-16,
  FM-18, SAO, SY-MT, AUTO, NSRDB, and MESOW reports. Count unknown types separately.
- Use the same field-quality checks as the profiler. Missing and rejected fields become `\N`.
  Unreported precipitation stays missing; observed zero precipitation remains zero.
- Temperature accepts quality codes `01459ACIMPRU` and values from -93.2 to 61.8 C;
  the `+9999` missing sentinel is excluded.
- Precipitation requires period `01`, a non-`9999` amount, condition `2` or `9`,
  and quality `01459AIMPRU`. Weather codes accept quality `01459M` and retain code `99`.
- Group reports by station ID and their UTC timestamp rounded down to the hour.
- Select the latest valid temperature and the latest valid one-hour precipitation
  independently. Keep both original measurement timestamps and the precipitation trace flag.
  Equal timestamps use fixed report-type priorities, then a lexical tie-break.
- Retain distinct quality-accepted AW/MW weather codes observed anywhere in the hour.
- Convert temperature/precipitation from tenths into C/mm. Add New York time with its UTC
  offset, local date/hour/month, and ISO weekday (Monday=1).
- Keep reported hours even when all selected measurements are missing. Count source reports.

The precipitation window ends at its observation timestamp and can cross clock-hour
boundaries. Overlapping one-hour totals are not summed. Consolidated reports can be
legitimate sub-hourly observations; they are not classified as exact duplicates.
Hours with no source observations are not generated or imputed.

Run `bash scripts/07_run_cleaning.sh`. The script writes `logs/clean.log`,
`results/clean-schema.tsv`, and a header plus five sample rows in `results/clean-sample.tsv`.

Java rule checks passed using lightweight Hadoop API test stand-ins; full Hadoop
execution is verified by running script 07 on Dataproc.

Field definitions: [NOAA ISD format](https://www.ncei.noaa.gov/pub/data/noaa/isd-format-document.pdf).
