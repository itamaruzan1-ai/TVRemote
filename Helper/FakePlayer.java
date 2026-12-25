import android.media.MediaMetadata;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.Looper;

/** CI only: a media session that looks like Nuvio's. */
public class FakePlayer {
    static MediaSession s;
    static void state(long pos) {
        s.setPlaybackState(new PlaybackState.Builder().setActions(PlaybackState.ACTION_SEEK_TO)
                .setState(PlaybackState.STATE_PLAYING, pos, 1f).build());
    }
    public static void main(String[] a) throws Exception {
        s = new MediaSession(TVMedia.context(), "fake");
        s.setCallback(new MediaSession.Callback() {
            @Override public void onSeekTo(long p) { System.out.println("SEEKED " + p); state(p); }
        });
        s.setMetadata(new MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, "גולסטאר")
                .putString(MediaMetadata.METADATA_KEY_ARTIST, "S13:E16 – פרק 16")
                .putLong(MediaMetadata.METADATA_KEY_DURATION, 1488000).build());
        state(19000);
        s.setActive(true);
        System.out.println("READY");
        Looper.loop();
    }
}
