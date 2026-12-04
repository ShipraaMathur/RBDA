/** Profile NOAA observation rows by station, year, and metric. */
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;

import org.apache.hadoop.fs.Path;
import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Mapper;
import org.apache.hadoop.mapreduce.lib.input.FileSplit;

public class WeatherProfileMapper extends Mapper<LongWritable, Text, Text, LongWritable> {
    public enum InputCount { HEADERS, DATA_ROWS, MALFORMED_CSV, INVALID_STATION, INVALID_DATE }

    // The NOAA station-year files represent each observation on one physical line.
    static List<String> parseCsvLine(String line) {
        List<String> fields = new ArrayList<>();
        int index = 0;
        while (true) {
            StringBuilder field = new StringBuilder();
            if (index < line.length() && line.charAt(index) == '"') {
                index++;
                boolean closed = false;
                while (index < line.length()) {
                    char current = line.charAt(index++);
                    if (current != '"') {
                        field.append(current);
                    } else if (index < line.length() && line.charAt(index) == '"') {
                        field.append('"');
                        index++;
                    } else {
                        closed = true;
                        break;
                    }
                }
                if (!closed || (index < line.length() && line.charAt(index) != ',')) {
                    throw new IllegalArgumentException("Invalid quoted CSV field");
                }
            } else {
                while (index < line.length() && line.charAt(index) != ',') {
                    char current = line.charAt(index++);
                    if (current == '"') {
                        throw new IllegalArgumentException("Unexpected quote in CSV field");
                    }
                    field.append(current);
                }
            }
            fields.add(field.toString());
            if (index == line.length()) {
                return fields;
            }
            index++;
        }
    }

    private List<String> readHeader(Context context) throws IOException {
        Path file = ((FileSplit) context.getInputSplit()).getPath();
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(
                file.getFileSystem(context.getConfiguration()).open(file), StandardCharsets.UTF_8))) {
            String header = reader.readLine();
            if (header == null) {
                throw new IOException("Empty weather file: " + file);
            }
            return parseCsvLine(header.startsWith("\uFEFF") ? header.substring(1) : header);
        }
    }

    static int requireColumn(List<String> header, String name) throws IOException {
        int index = header.indexOf(name);
        if (index < 0) {
            throw new IOException("Required NOAA column is missing: " + name);
        }
        return index;
    }

    private static final Pattern STATION_ID = Pattern.compile("[0-9]{11}");
    private static final Pattern TEMPERATURE = Pattern.compile("[+-][0-9]{4}");
    private static final Pattern QUALITY = Pattern.compile("[0-9A-Z]");
    private final Text outputKey = new Text();
    private final LongWritable outputValue = new LongWritable();
    private int stationColumn;
    private int dateColumn;
    private int tempColumn;
    private int columnCount;
    private int reportColumn;
    private final List<String> precipitationNames = new ArrayList<>();
    private final List<Integer> precipitationColumns = new ArrayList<>();
    private final List<String> weatherNames = new ArrayList<>();
    private final List<Integer> weatherColumns = new ArrayList<>();

    @Override
    protected void setup(Context context) throws IOException {
        List<String> header = readHeader(context);
        stationColumn = requireColumn(header, "STATION");
        dateColumn = requireColumn(header, "DATE");
        tempColumn = requireColumn(header, "TMP");
        columnCount = header.size();
        reportColumn = header.indexOf("REPORT_TYPE");
        for (int number = 1; number <= 4; number++) {
            String name = "AA" + number;
            precipitationNames.add(name);
            precipitationColumns.add(header.indexOf(name));
        }
        for (String prefix : new String[] {"AW", "MW"}) {
            int limit = prefix.equals("AW") ? 4 : 7;
            for (int number = 1; number <= limit; number++) {
                String name = prefix + number;
                weatherNames.add(name);
                weatherColumns.add(header.indexOf(name));
            }
        }
    }

    @Override
    public void map(LongWritable offset, Text line, Context context)
            throws IOException, InterruptedException {
        if (offset.get() == 0) {
            context.getCounter(InputCount.HEADERS).increment(1);
            return;
        }
        context.getCounter(InputCount.DATA_ROWS).increment(1);
        List<String> fields;
        try {
            fields = parseCsvLine(line.toString());
            if (fields.size() != columnCount) {
                throw new IllegalArgumentException("Wrong number of CSV fields");
            }
        } catch (IllegalArgumentException invalid) {
            context.getCounter(InputCount.MALFORMED_CSV).increment(1);
            return;
        }

        String station = fields.get(stationColumn);
        if (!STATION_ID.matcher(station).matches()) {
            context.getCounter(InputCount.INVALID_STATION).increment(1);
            return;
        }
        LocalDateTime date;
        try {
            date = LocalDateTime.parse(fields.get(dateColumn));
        } catch (DateTimeParseException invalid) {
            context.getCounter(InputCount.INVALID_DATE).increment(1);
            return;
        }

        // Every output key identifies a station, a year, and one profiling metric.
        String group = station + "\t" + date.getYear();
        emit(context, group, "rows", 1);
        long epochSeconds = date.toEpochSecond(ZoneOffset.UTC);
        emit(context, group, "min_date_epoch_seconds", epochSeconds);
        emit(context, group, "max_date_epoch_seconds", epochSeconds);
        profileTemperature(fields.get(tempColumn), group, context);
        profileReportType(fields, group, context);
        boolean hasHourlyPrecipitation = false;
        for (int index = 0; index < precipitationNames.size(); index++) {
            boolean usable = profilePrecipitation(fields, precipitationColumns.get(index),
                    precipitationNames.get(index), group, context);
            hasHourlyPrecipitation |= usable;
        }
        emit(context, group, hasHourlyPrecipitation
                ? "rows_with_valid_1h_precip" : "rows_without_valid_1h_precip", 1);

        boolean hasWeather = false;
        for (int index = 0; index < weatherNames.size(); index++) {
            boolean usable = profileWeather(fields, weatherColumns.get(index),
                    weatherNames.get(index), group, context);
            hasWeather |= usable;
        }
        emit(context, group, hasWeather
                ? "rows_with_valid_present_weather" : "rows_without_valid_present_weather", 1);
    }

    private void profileTemperature(String field, String group, Context context)
            throws IOException, InterruptedException {
        if (field.trim().isEmpty()) {
            emit(context, group, "tmp_blank", 1);
            return;
        }
        String[] parts = field.split(",", -1);
        if (parts.length != 2 || !TEMPERATURE.matcher(parts[0]).matches()
                || !QUALITY.matcher(parts[1]).matches()) {
            emit(context, group, "tmp_malformed", 1);
            return;
        }
        String quality = parts[1];
        emit(context, group, "tmp_quality_" + quality, 1);
        int tenthsC = Integer.parseInt(parts[0]);
        if (tenthsC == 9999) {
            emit(context, group, "tmp_missing_sentinel", 1);
        } else if (tenthsC < -932 || tenthsC > 618) {
            emit(context, group, "tmp_out_of_range", 1);
        } else if ("01459ACIMPRU".indexOf(quality.charAt(0)) < 0) {
            emit(context, group, "tmp_quality_rejected", 1);
        } else {
            emit(context, group, "tmp_valid", 1);
            emit(context, group, "min_tmp_tenths_c", tenthsC);
            emit(context, group, "max_tmp_tenths_c", tenthsC);
        }
    }


    private void profileReportType(List<String> fields, String group, Context context)
            throws IOException, InterruptedException {
        if (reportColumn < 0) {
            emit(context, group, "report_type_column_absent", 1);
            return;
        }
        String report = fields.get(reportColumn).trim();
        if (report.isEmpty()) {
            emit(context, group, "report_type_blank", 1);
        } else if (!report.matches("[A-Z0-9 -]{1,10}")) {
            emit(context, group, "report_type_malformed", 1);
        } else {
            emit(context, group, "report_type_" + report.replace(' ', '_'), 1);
        }
    }

    // Each column gets exactly one status per row, plus component frequencies.
    private boolean profilePrecipitation(List<String> fields, int column, String name,
            String group, Context context) throws IOException, InterruptedException {
        String prefix = name.toLowerCase(java.util.Locale.ROOT);
        if (column < 0) {
            emit(context, group, prefix + "_column_absent", 1);
            return false;
        }
        String field = fields.get(column);
        if (field.trim().isEmpty()) {
            emit(context, group, prefix + "_blank", 1);
            return false;
        }
        String[] parts = field.split(",", -1);
        if (parts.length != 4 || !parts[0].matches("[0-9]{2}")
                || !parts[1].matches("[0-9]{4}") || !QUALITY.matcher(parts[2]).matches()
                || !QUALITY.matcher(parts[3]).matches()) {
            emit(context, group, prefix + "_malformed", 1);
            return false;
        }
        int hours = Integer.parseInt(parts[0]);
        int depth = Integer.parseInt(parts[1]);
        String condition = parts[2];
        String quality = parts[3];
        emit(context, group, prefix + "_period_hours_" + parts[0], 1);
        emit(context, group, prefix + "_condition_" + condition, 1);
        emit(context, group, prefix + "_quality_" + quality, 1);

        if (hours == 99 || depth == 9999) {
            emit(context, group, prefix + "_missing_sentinel", 1);
        } else if ("01459AIMPRU".indexOf(quality.charAt(0)) < 0) {
            emit(context, group, prefix + "_quality_rejected", 1);
        } else if (!condition.equals("9") && !condition.equals("2")) {
            // Exclude inaccurate, incomplete, accumulated-period and estimated values.
            emit(context, group, prefix + "_condition_excluded", 1);
        } else if (hours != 1) {
            emit(context, group, prefix + "_non_1h_period", 1);
        } else {
            emit(context, group, prefix + "_valid_1h", 1);
            emit(context, group, "min_" + prefix + "_1h_tenths_mm", depth);
            emit(context, group, "max_" + prefix + "_1h_tenths_mm", depth);
            if (condition.equals("2")) {
                emit(context, group, prefix + "_1h_trace", 1);
            } else if (depth == 0) {
                emit(context, group, prefix + "_1h_zero", 1);
            } else {
                emit(context, group, prefix + "_1h_positive", 1);
            }
            return true;
        }
        return false;
    }

    private boolean profileWeather(List<String> fields, int column, String name,
            String group, Context context) throws IOException, InterruptedException {
        String prefix = name.toLowerCase(java.util.Locale.ROOT);
        if (column < 0) {
            emit(context, group, prefix + "_column_absent", 1);
            return false;
        }
        String field = fields.get(column);
        if (field.trim().isEmpty()) {
            emit(context, group, prefix + "_blank", 1);
            return false;
        }
        String[] parts = field.split(",", -1);
        if (parts.length != 2 || !parts[0].matches("[0-9]{2}")
                || !QUALITY.matcher(parts[1]).matches()) {
            emit(context, group, prefix + "_malformed", 1);
            return false;
        }
        emit(context, group, prefix + "_code_" + parts[0], 1);
        emit(context, group, prefix + "_quality_" + parts[1], 1);
        if ("01459M".indexOf(parts[1].charAt(0)) < 0) {
            emit(context, group, prefix + "_quality_rejected", 1);
        } else {
            // AW and MW codes retain separate prefixes because their meanings differ.
            emit(context, group, prefix + "_valid", 1);
            emit(context, group, prefix + "_valid_code_" + parts[0], 1);
            return true;
        }
        return false;
    }

    private void emit(Context context, String group, String metric, long value)
            throws IOException, InterruptedException {
        outputKey.set(group + "\t" + metric);
        outputValue.set(value);
        context.write(outputKey, outputValue);
    }
}
