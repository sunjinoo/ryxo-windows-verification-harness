// Feeds a real PresentMon CSV through the app's own reader, not a copy of it.
//
//   java -cp "<pkg>/lib/ryxo.jar;<pkg>/lib/*" FrameCsvProbe <csv>
//
// It uses PresentMonCsv exactly as PresentMonProvider does - isHeader to find the header, frameIntervalMs per row,
// presentRuntime and processId for the row facts - and then asks PresentMonProvider.decide() the same question the
// provider asks itself, so the answer printed here is the state the app would report.
import com.dsx.sensors.PresentMonCsv;
import com.dsx.sensors.PresentMonProvider;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

public final class FrameCsvProbe {
    public static void main(String[] a) throws Exception {
        List<String> lines = Files.readAllLines(Path.of(a[0]), StandardCharsets.UTF_8);
        String header = null;
        for (String l : lines) { if (PresentMonCsv.isHeader(l)) { header = l; break; } }
        System.out.println("lines: " + lines.size());
        System.out.println("header found: " + (header != null));
        if (header == null) {
            System.out.println("decide(hasProcess=true, alive=true, frames=0) = " + PresentMonProvider.decide(true, true, 0, PresentMonProvider.CaptureState.NOT_STARTED));
            return;
        }
        System.out.println("header: " + header);
        int rows = 0, withMs = 0;
        double sum = 0, min = Double.MAX_VALUE, max = 0;
        String runtime = null; long pid = 0;
        for (String l : lines) {
            if (l.isBlank() || PresentMonCsv.isHeader(l)) continue;
            rows++;
            Double ms = PresentMonCsv.frameIntervalMs(header, l);
            if (ms != null && ms > 0) { withMs++; sum += ms; min = Math.min(min, ms); max = Math.max(max, ms); }
            if (runtime == null) runtime = PresentMonCsv.presentRuntime(header, l);
            if (pid == 0) pid = PresentMonCsv.processId(header, l);
            if (rows <= 3) System.out.println("row " + rows + ": " + l);
        }
        System.out.println("data rows: " + rows + "  rows with a positive frame interval: " + withMs);
        if (withMs > 0) {
            System.out.printf("frame interval ms: min %.3f mean %.3f max %.3f%n", min, sum / withMs, max);
        }
        System.out.println("presentRuntime on the first row: " + runtime + "  processId: " + pid);
        System.out.println("decide(hasProcess=true, alive=true, frames=" + withMs + ") = " + PresentMonProvider.decide(true, true, withMs, PresentMonProvider.CaptureState.NOT_STARTED));
        System.out.println("sentence for RUNNING_NO_FRAMES: " + new PresentMonProvider().sentenceFor(PresentMonProvider.CaptureState.RUNNING_NO_FRAMES));
        System.out.println("sentence for READING: " + new PresentMonProvider().sentenceFor(PresentMonProvider.CaptureState.READING));
    }
}
