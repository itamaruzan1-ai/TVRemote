import android.content.Context;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.net.wifi.WifiManager;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import java.lang.reflect.Constructor;
import java.lang.reflect.Field;
import java.util.List;

/**
 * Runs on the TV through ADB (app_process, nothing is installed).
 *   get  <package>        prints "TVR <duration ms> <position ms>"
 *   watch <prefix> <idle ms> <max ms>
 *                         waits until an app whose package starts so really plays, and prints
 *                         "TVR playing <duration ms>"; "TVR idle" if no player opened in time
 *   seek <package> <ms>   jumps to that position
 *   hold                  stays running and keeps the CPU and Wi-Fi awake while the TV is off
 */
public class TVMedia {
    static Context context() throws Exception {
        Looper.prepareMainLooper();
        Class<?> at = Class.forName("android.app.ActivityThread");
        Constructor<?> k = at.getDeclaredConstructor();
        k.setAccessible(true);
        Object t = k.newInstance();
        Field cur = at.getDeclaredField("sCurrentActivityThread");
        cur.setAccessible(true);
        cur.set(null, t);
        try {   // registers the media service on Android 11+
            java.lang.reflect.Method init = at.getDeclaredMethod("initializeMainlineModules");
            init.setAccessible(true);
            init.invoke(null);
        } catch (NoSuchMethodException ignored) { }
        try {
            Field sys = at.getDeclaredField("mSystemThread");
            sys.setAccessible(true);
            sys.setBoolean(t, true);
        } catch (NoSuchFieldException ignored) { }
        Context c = (Context) at.getDeclaredMethod("getSystemContext").invoke(t);
        return c.createPackageContext("com.android.shell", 0);
    }

    static void hold() throws Exception {
        Context c = context();
        PowerManager.WakeLock w = ((PowerManager) c.getSystemService(Context.POWER_SERVICE))
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "tvremote:standby");
        w.acquire();
        System.out.println("TVR hold cpu=" + w.isHeld());
        try {
            WifiManager.WifiLock l = ((WifiManager) c.getSystemService(Context.WIFI_SERVICE))
                    .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "tvremote:standby");
            l.acquire();
            System.out.println("TVR hold wifi=" + l.isHeld());
        } catch (Throwable e) {
            System.out.println("TVR hold wifi failed " + e);
        }
        Looper.loop();
    }

    /** Looks every 100 ms from inside the TV: one quiet process instead of asking again and again from outside. */
    static void watch(MediaSessionManager m, String prefix, long idle, long max) throws Exception {
        long start = SystemClock.elapsedRealtime(), playingSince = 0;
        boolean opened = false;
        while (true) {
            long now = SystemClock.elapsedRealtime();
            boolean playing = false;
            for (MediaController c : m.getActiveSessions(null)) {
                if (!c.getPackageName().startsWith(prefix)) continue;
                PlaybackState s = c.getPlaybackState();
                int st = s == null ? PlaybackState.STATE_NONE : s.getState();
                if (st == PlaybackState.STATE_BUFFERING || st == PlaybackState.STATE_CONNECTING) opened = true;
                if (st != PlaybackState.STATE_PLAYING) continue;
                opened = true;
                playing = true;
                if (playingSince == 0) playingSince = now;
                MediaMetadata d = c.getMetadata();
                long length = d == null ? -1 : d.getLong(MediaMetadata.METADATA_KEY_DURATION);
                if (length > 0 || now - playingSince > 2500) {      // some streams don't tell their length
                    System.out.println("TVR playing " + length);
                    return;
                }
            }
            if (!playing) playingSince = 0;
            if (!opened && now - start > idle) { System.out.println("TVR idle"); return; }
            if (now - start > max) { System.out.println("TVR timeout"); return; }
            Thread.sleep(100);
        }
    }

    public static void main(String[] a) {
        try {
            if (a[0].equals("hold")) { hold(); return; }
            MediaSessionManager m = (MediaSessionManager) context().getSystemService(Context.MEDIA_SESSION_SERVICE);
            if (a[0].equals("watch")) {
                watch(m, a[1], Long.parseLong(a[2]), Long.parseLong(a[3]));
                System.exit(0);
            }
            List<MediaController> all = m.getActiveSessions(null);
            for (MediaController c : all) {
                if (!c.getPackageName().equals(a[1])) continue;
                if (a[0].equals("seek")) {
                    c.getTransportControls().seekTo(Long.parseLong(a[2]));
                    System.out.println("TVR ok");
                } else {
                    MediaMetadata d = c.getMetadata();
                    PlaybackState s = c.getPlaybackState();
                    System.out.println("TVR " + (d == null ? -1 : d.getLong(MediaMetadata.METADATA_KEY_DURATION))
                            + " " + (s == null ? -1 : s.getPosition()));
                }
                System.exit(0);
            }
            System.out.println("TVR none");
        } catch (Throwable e) {
            e.printStackTrace(System.out);
        }
        System.exit(0);
    }
}
