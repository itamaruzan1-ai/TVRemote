import android.content.Context;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Looper;
import java.lang.reflect.Constructor;
import java.lang.reflect.Field;
import java.util.List;

/**
 * Runs on the TV through ADB (app_process, nothing is installed).
 *   get  <package>        prints "TVR <duration ms> <position ms>"
 *   seek <package> <ms>   jumps to that position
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

    public static void main(String[] a) {
        try {
            MediaSessionManager m = (MediaSessionManager) context().getSystemService(Context.MEDIA_SESSION_SERVICE);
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
