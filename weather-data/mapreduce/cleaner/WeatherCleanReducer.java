/** Consolidate each station-hour using the latest valid measurements and observed weather codes. */
import java.io.IOException;
import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.util.Collections;
import java.util.TreeSet;

import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Reducer;

public class WeatherCleanReducer extends Reducer<Text, Text, Text, Text> {
    public enum OutputCount {
        STATION_HOURS, ADDITIONAL_REPORTS_IN_HOUR, HOURS_WITH_TEMP,
        HOURS_WITH_PRECIP_1H, HOURS_WITH_PRESENT_WEATHER, HOURS_WITH_ALL_MEASUREMENTS_MISSING
    }

    private static final String NULL = WeatherCleanMapper.NULL;
    private static final ZoneId NEW_YORK = ZoneId.of("America/New_York");

    @Override
    public void reduce(Text key, Iterable<Text> values, Context context)
            throws IOException, InterruptedException {
        String temp = NULL;
        String tempTime = NULL;
        String tempRank = "";
        String precip = NULL;
        String precipTime = NULL;
        String precipRank = "";
        String trace = NULL;
        TreeSet<String> weather = new TreeSet<>();
        long reports = 0;

        for (Text value : values) {
            String[] fields = value.toString().split("\t", -1);
            if (fields.length != 6) {
                throw new IOException("Unexpected intermediate row for " + key);
            }
            reports++;
            // Timestamp dominates the choice. A lexical rank resolves same-time
            // conflicts independently of reducer iteration order.
            String rank = fields[0] + "\t" + reportPriority(fields[5]) + "\t"
                    + fields[5] + "\t" + fields[1] + "\t" + fields[2] + "\t" + fields[3];
            if (!fields[1].equals(NULL) && rank.compareTo(tempRank) > 0) {
                temp = fields[1];
                tempTime = fields[0] + "Z";
                tempRank = rank;
            }
            if (!fields[2].equals(NULL) && rank.compareTo(precipRank) > 0) {
                precip = fields[2];
                precipTime = fields[0] + "Z";
                trace = fields[3];
                precipRank = rank;
            }
            if (!fields[4].equals(NULL)) {
                Collections.addAll(weather, fields[4].split(","));
            }
        }

        String[] parts = key.toString().split("\t", -1);
        LocalDateTime hour = LocalDateTime.parse(parts[1]);
        ZonedDateTime local = hour.atZone(ZoneOffset.UTC).withZoneSameInstant(NEW_YORK);
        String codes = weather.isEmpty() ? NULL : String.join(",", weather);

        // Output key contributes station_id and hour_utc as the first two columns.
        Text outputKey = new Text(parts[0] + "\t" + parts[1] + "Z");
        String output = String.join("\t",
                local.format(DateTimeFormatter.ISO_OFFSET_DATE_TIME),
                local.toLocalDate().toString(),
                Integer.toString(local.getHour()),
                Integer.toString(local.getDayOfWeek().getValue()),
                Integer.toString(local.getMonthValue()),
                scaled(temp), tempTime, scaled(precip), precipTime, trace, codes,
                Long.toString(reports));
        context.write(outputKey, new Text(output));

        context.getCounter(OutputCount.STATION_HOURS).increment(1);
        context.getCounter(OutputCount.ADDITIONAL_REPORTS_IN_HOUR).increment(reports - 1);
        if (!temp.equals(NULL)) {
            context.getCounter(OutputCount.HOURS_WITH_TEMP).increment(1);
        }
        if (!precip.equals(NULL)) {
            context.getCounter(OutputCount.HOURS_WITH_PRECIP_1H).increment(1);
        }
        if (!weather.isEmpty()) {
            context.getCounter(OutputCount.HOURS_WITH_PRESENT_WEATHER).increment(1);
        }
        if (temp.equals(NULL) && precip.equals(NULL) && weather.isEmpty()) {
            context.getCounter(OutputCount.HOURS_WITH_ALL_MEASUREMENTS_MISSING).increment(1);
        }
    }

    private static String scaled(String tenths) {
        return tenths.equals(NULL) ? NULL
                : BigDecimal.valueOf(Long.parseLong(tenths), 1).toPlainString();
    }

    private static int reportPriority(String report) {
        switch (report) {
            case "FM-15": return 7;
            case "FM-16": return 6;
            case "FM-12": return 5;
            case "SY-MT": return 4;
            case "AUTO": return 3;
            case "MESOW": return 2;
            case "NSRDB": return 1;
            default: return 0;
        }
    }
}
