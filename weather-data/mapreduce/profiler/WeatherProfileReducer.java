/** Merge counts by summing, and merge minimum/maximum metrics accordingly. */
import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Reducer;

import java.io.IOException;

public class WeatherProfileReducer extends Reducer<Text, LongWritable, Text, LongWritable> {
    @Override
    public void reduce(Text key, Iterable<LongWritable> values, Context context)
            throws IOException, InterruptedException {
        String keyString = key.toString();
        String metric = keyString.substring(keyString.lastIndexOf('\t') + 1);
        boolean minimum = metric.startsWith("min_");
        boolean maximum = metric.startsWith("max_");
        long result = minimum ? Long.MAX_VALUE : maximum ? Long.MIN_VALUE : 0;
        for (LongWritable value : values) {
            long number = value.get();
            if (minimum) {
                result = Math.min(result, number);
            } else if (maximum) {
                result = Math.max(result, number);
            } else {
                result += number;
            }
        }
        context.write(key, new LongWritable(result));
    }
}
