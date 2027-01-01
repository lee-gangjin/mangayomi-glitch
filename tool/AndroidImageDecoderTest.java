import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.os.Debug;
import android.os.Build;
import java.io.File;
import java.io.FileOutputStream;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;

public final class AndroidImageDecoderTest {
    private static native String check(String library, String directory);
    private static void save(Bitmap bitmap, File file, Bitmap.CompressFormat format) throws Exception {
        try (FileOutputStream output = new FileOutputStream(file)) {
            if (!bitmap.compress(format, 100, output)) throw new AssertionError(file);
        }
    }
    public static void main(String[] args) throws Exception {
        File directory = new File(args[2]);
        if (!directory.isDirectory() && !directory.mkdirs()) throw new AssertionError(directory);
        for (int height : new int[] {512, 60000}) {
            Bitmap bitmap = Bitmap.createBitmap(256, height, Bitmap.Config.RGB_565);
            Canvas canvas = new Canvas(bitmap);
            Paint paint = new Paint();
            paint.setColor(Color.RED);
            canvas.drawRect(0, 0, 256, height / 2, paint);
            paint.setColor(Color.GREEN);
            canvas.drawRect(0, height / 2, 256, height, paint);
            String name = height == 512 ? "page" : "long";
            save(bitmap, new File(directory, name + ".png"), Bitmap.CompressFormat.PNG);
            save(bitmap, new File(directory, name + ".jpg"), Bitmap.CompressFormat.JPEG);
            if (height == 512) save(bitmap, new File(directory, "한글😀.png"), Bitmap.CompressFormat.PNG);
            bitmap.recycle();
        }
        Bitmap border = Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888);
        border.eraseColor(Color.WHITE);
        Canvas canvas = new Canvas(border);
        Paint paint = new Paint();
        paint.setColor(Color.RED);
        canvas.drawRect(64, 64, 192, 192, paint);
        save(border, new File(directory, "border.png"), Bitmap.CompressFormat.PNG);
        border.recycle();
        System.load(args[0]);
        System.load(args[1]);
        System.gc();
        System.runFinalization();
        Thread.sleep(200);
        long before = Debug.getNativeHeapAllocatedSize();
        AtomicBoolean running = new AtomicBoolean(true);
        AtomicLong peak = new AtomicLong(before);
        Thread monitor = new Thread(() -> {
            while (running.get()) {
                peak.accumulateAndGet(Debug.getNativeHeapAllocatedSize(), Math::max);
                try { Thread.sleep(5); } catch (InterruptedException error) { return; }
            }
        });
        monitor.start();
        String result = check(args[0], args[2]);
        running.set(false);
        monitor.join();
        long retained = Debug.getNativeHeapAllocatedSize() - before;
        long increase = peak.get() - before;
        long limit = Build.VERSION.SDK_INT < 30 ? 32L * 1024 * 1024 : 256L * 60000 * 4 + 16L * 1024 * 1024;
        System.out.println(result + " retained_native_bytes=" + retained + " peak_increase_bytes=" + increase);
        if (!result.equals("ANDROID_DECODER_PASSED") || retained > 32L * 1024 * 1024 || increase > limit) throw new AssertionError(result + " retained=" + retained + " peak=" + increase);
    }
}
