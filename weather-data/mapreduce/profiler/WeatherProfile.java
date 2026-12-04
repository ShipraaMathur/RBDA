/** Configure the mapper, combiner, and reducer for the supplied HDFS paths. */
import org.apache.hadoop.fs.Path;
import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Job;
import org.apache.hadoop.mapreduce.lib.input.FileInputFormat;
import org.apache.hadoop.mapreduce.lib.output.FileOutputFormat;

import java.io.IOException;

public class WeatherProfile {
    public static void main(String[] args) throws IOException, InterruptedException, ClassNotFoundException {
        if (args.length != 2) {
            System.err.println("Usage: WeatherProfile <input path> <output path>");
            System.exit(2);
        }

        Job job = Job.getInstance();
        job.setJarByClass(WeatherProfile.class);
        job.setJobName("NOAA weather profiling");

        FileInputFormat.addInputPath(job, new Path(args[0]));
        FileOutputFormat.setOutputPath(job, new Path(args[1]));

        // Counts, minima, and maxima can be combined locally before the shuffle.
        job.setMapperClass(WeatherProfileMapper.class);
        job.setReducerClass(WeatherProfileReducer.class);
        job.setCombinerClass(WeatherProfileReducer.class);

        job.setOutputKeyClass(Text.class);
        job.setOutputValueClass(LongWritable.class);
        job.setNumReduceTasks(1);

        System.exit(job.waitForCompletion(true) ? 0 : 1);
    }
}
