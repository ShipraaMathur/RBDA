/** Validate NOAA observations and emit normalized reports keyed by station and UTC hour. */
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.List;
import java.util.TreeSet;

import org.apache.hadoop.fs.Path;
import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Mapper;
import org.apache.hadoop.mapreduce.lib.input.FileSplit;

public class WeatherCleanMapper extends Mapper<LongWritable, Text, Text, Text> {
    public enum InputCount {
        HEADERS, DATA_ROWS, MALFORMED_CSV, INVALID_STATION, INVALID_DATE,
        OUTSIDE_YEAR_RANGE, SUMMARY_REPORTS_EXCLUDED, UNKNOWN_REPORTS_EXCLUDED,
        HOURLY_REPORTS_EMITTED, TEMP_MISSING_OR_REJECTED,
        PRECIP_1H_MISSING_OR_REJECTED, PRESENT_WEATHER_MISSING_OR_REJECTED
    }

    static final String NULL = "\\N";
    static final DateTimeFormatter TIME = DateTimeFormatter.ofPattern("uuuu-MM-dd'T'HH:mm:ss");

    private int columnCount;
    private int stationColumn;
    private int dateColumn;
    private int tempColumn;
    private int reportColumn;
    private final List<Integer> precipitationColumns = new ArrayList<>();
    private final List<String> weatherNames = new ArrayList<>();
    private final List<Integer> weatherColumns = new ArrayList<>();

    @Override
    protected void setup(Context context) throws IOException {
        Path file = ((FileSplit) context.getInputSplit()).getPath();
        List<String> header;
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(
                file.getFileSystem(context.getConfiguration()).open(file), StandardCharsets.UTF_8))) {
            String firstLine = reader.readLine();
            if (firstLine == null) {
                throw new IOException("Empty weather file: " + file);
            }
            if (firstLine.startsWith("\uFEFF")) {
                firstLine = firstLine.substring(1);
            }
            header = WeatherProfileMapper.parseCsvLine(firstLine);
        }
        columnCount = header.size();
        stationColumn = WeatherProfileMapper.requireColumn(header, "STATION");
        dateColumn = WeatherProfileMapper.requireColumn(header, "DATE");
        tempColumn = WeatherProfileMapper.requireColumn(header, "TMP");
        reportColumn = WeatherProfileMapper.requireColumn(header, "REPORT_TYPE");
        for (int number = 1; number <= 4; number++) {
            precipitationColumns.add(header.indexOf("AA" + number));
        }
        for (String prefix : new String[] {"AW", "MW"}) {
            int limit = prefix.equals("AW") ? 4 : 7;
            for (int number = 1; number <= limit; number++) {
                weatherNames.add(prefix + number);
                weatherColumns.add(header.indexOf(prefix + number));
            }
        }
    }

    @Override
    public void map(LongWritable offset, Text value, Context context)
            throws IOException, InterruptedException {
        if (offset.get() == 0) {
            context.getCounter(InputCount.HEADERS).increment(1);
            return;
        }
        context.getCounter(InputCount.DATA_ROWS).increment(1);
        List<String> fields;
        try {
            fields = WeatherProfileMapper.parseCsvLine(value.toString());
            if (fields.size() != columnCount) {
                throw new IllegalArgumentException("Wrong column count");
            }
        } catch (IllegalArgumentException invalid) {
            context.getCounter(InputCount.MALFORMED_CSV).increment(1);
            return;
        }
        String station = fields.get(stationColumn);
        if (!station.matches("[0-9]{11}")) {
            context.getCounter(InputCount.INVALID_STATION).increment(1);
            return;
        }
        LocalDateTime observation;
        try {
            observation = LocalDateTime.parse(fields.get(dateColumn));
        } catch (DateTimeParseException invalid) {
            context.getCounter(InputCount.INVALID_DATE).increment(1);
            return;
        }
        if (observation.getYear() < 2000 || observation.getYear() > 2024) {
            context.getCounter(InputCount.OUTSIDE_YEAR_RANGE).increment(1);
            return;
        }
        String report = fields.get(reportColumn).trim();
        if (report.equals("SOD") || report.equals("SOM")) {
            context.getCounter(InputCount.SUMMARY_REPORTS_EXCLUDED).increment(1);
            return;
        }
        // Profiling found marine (FM-13/FM-18) and legacy airways (SAO) reports.
        if (!report.matches("FM-12|FM-13|FM-15|FM-16|FM-18|SAO|SY-MT|AUTO|NSRDB|MESOW")) {
            context.getCounter(InputCount.UNKNOWN_REPORTS_EXCLUDED).increment(1);
            return;
        }

        String temperature = cleanTemperature(fields.get(tempColumn));
        String[] precipitation = cleanPrecipitation(fields);
        String weather = cleanWeather(fields);
        if (temperature.equals(NULL)) {
            context.getCounter(InputCount.TEMP_MISSING_OR_REJECTED).increment(1);
        }
        if (precipitation[0].equals(NULL)) {
            context.getCounter(InputCount.PRECIP_1H_MISSING_OR_REJECTED).increment(1);
        }
        if (weather.equals(NULL)) {
            context.getCounter(InputCount.PRESENT_WEATHER_MISSING_OR_REJECTED).increment(1);
        }

        String key = station + "\t" + observation.truncatedTo(ChronoUnit.HOURS).format(TIME);
        String cleaned = String.join("\t", observation.format(TIME), temperature,
                precipitation[0], precipitation[1], weather, report);
        context.write(new Text(key), new Text(cleaned));
        context.getCounter(InputCount.HOURLY_REPORTS_EMITTED).increment(1);
    }

    static String cleanTemperature(String field) {
        String[] parts = field.split(",", -1);
        if (parts.length != 2 || !parts[0].matches("[+-][0-9]{4}")
                || !parts[1].matches("[01459ACIMPRU]")) {
            return NULL;
        }
        int tenths = Integer.parseInt(parts[0]);
        return tenths >= -932 && tenths <= 618 ? Integer.toString(tenths) : NULL;
    }

    private String[] cleanPrecipitation(List<String> fields) {
        String[] selected = {NULL, NULL};
        for (int column : precipitationColumns) {
            if (column < 0) {
                continue;
            }
            String[] parts = fields.get(column).split(",", -1);
            if (parts.length == 4 && parts[0].equals("01") && parts[1].matches("[0-9]{4}")
                    && !parts[1].equals("9999") && parts[2].matches("[29]")
                    && parts[3].matches("[01459AIMPRU]")) {
                String[] candidate = {Integer.toString(Integer.parseInt(parts[1])),
                        parts[2].equals("2") ? "1" : "0"};
                // A station report can contain several accumulation periods.
                // Choose the first usable one-hour field in AA1..AA4 order.
                selected = candidate;
                break;
            }
        }
        return selected;
    }

    private String cleanWeather(List<String> fields) {
        TreeSet<String> codes = new TreeSet<>();
        for (int index = 0; index < weatherColumns.size(); index++) {
            int column = weatherColumns.get(index);
            if (column < 0) {
                continue;
            }
            String[] parts = fields.get(column).split(",", -1);
            if (parts.length == 2 && parts[0].matches("[0-9]{2}")
                    && parts[1].matches("[01459M]")) {
                codes.add(weatherNames.get(index).substring(0, 2) + parts[0]);
            }
        }
        return codes.isEmpty() ? NULL : String.join(",", codes);
    }
}
