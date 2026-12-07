package com.aztv.player;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.media3.common.C;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.analytics.AnalyticsListener;
import androidx.media3.ui.AspectRatioFrameLayout;
import androidx.media3.ui.PlayerView;

import org.json.JSONObject;

import java.util.Locale;

/**
 * Two-channel mode: the picture of one channel with the sound of another (e.g. a UK channel with Arabic commentary).
 * Both pictures are shown side by side so the viewer can line them up (the match clock, a goal), each channel can be
 * paused on its own, and "full screen" then shows the picture channel alone.
 * Quick keys with the menu hidden: OK opens the menu, ◀ delays the sound 0.5 s, ▶ delays the picture 0.5 s, ▲▼ volume.
 */
@UnstableApi
public class DualActivity extends Activity {
    private static final double STEP = 0.5;
    private static final int BUFFER_MB = 28;

    static volatile String pending;

    private ExoPlayer picture, sound;
    private PlayerView pictureView, soundView, fullView;   // side-by-side previews (TextureView) + full screen (SurfaceView)
    private LinearLayout stage, pictureCell, soundCell;
    private TextView pictureLabel, soundLabel, toast;
    private Controls bar;
    private Button picBtn, sndBtn, fullBtn;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private String vUrl, aUrl, videoName = "", audioName = "";

    private double offset = 0;                 // > 0: sound is behind the picture
    private float volume = 1f;
    private boolean full = false, soundVideoOff = false;
    private boolean picturePaused = false, soundPaused = false;
    private long picturePausedAt = 0, soundPausedAt = 0, holdPictureUntil = 0, holdSoundUntil = 0;
    private int pictureAttempts = 0, soundAttempts = 0;
    private boolean swallowUp = false;
    private boolean soundSoftware = false;     // sound channel's picture decoded in software (TVs with one video decoder)
    private boolean autoSyncOnStart = false, synced = false, needSync = false;
    private AutoSync sync;
    private final long[] stallStart = {0, 0};   // [picture, sound]: when a channel started rebuffering while playing
    private Button syncBtn;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        try {
            String json = pending; pending = null;
            if (json == null) { finish(); return; }
            JSONObject o = new JSONObject(json);
            vUrl = o.getJSONObject("video").getString("url"); videoName = o.getJSONObject("video").optString("name");
            aUrl = o.getJSONObject("audio").getString("url"); audioName = o.getJSONObject("audio").optString("name");
            autoSyncOnStart = o.optBoolean("autoSync");
        } catch (Exception e) { finish(); return; }

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);

        stage = new LinearLayout(this);
        stage.setOrientation(LinearLayout.HORIZONTAL);
        stage.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);   // picture channel on the right
        root.addView(stage, new FrameLayout.LayoutParams(-1, -1));

        pictureView = playerView(true);
        pictureLabel = label(18);
        pictureCell = cell(pictureLabel, pictureView);
        soundView = playerView(true);
        soundLabel = label(18);
        soundCell = cell(soundLabel, soundView);
        stage.addView(pictureCell);
        stage.addView(soundCell);
        fullView = playerView(false);
        fullView.setVisibility(View.GONE);
        root.addView(fullView, 0, new FrameLayout.LayoutParams(-1, -1));

        toast = label(18);
        toast.setBackgroundColor(Color.argb(200, 0, 0, 0));
        toast.setPadding(dp(28), dp(12), dp(28), dp(12));
        toast.setVisibility(View.GONE);
        FrameLayout.LayoutParams tp = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        tp.topMargin = dp(14);
        root.addView(toast, tp);

        bar = new Controls(this, root);
        picBtn = bar.button("", new Runnable() { @Override public void run() { togglePicture(); } });
        sndBtn = bar.button("", new Runnable() { @Override public void run() { toggleSound(); } });
        syncBtn = bar.button("🔄  مزامنة تلقائية", new Runnable() { @Override public void run() { runSync(); } });
        fullBtn = bar.button("", new Runnable() { @Override public void run() { setFull(!full); } });
        bar.newRow();
        bar.button("◀  تأخير الصوت ½ث", new Runnable() { @Override public void run() { hold(true); } });
        bar.button("▶  تأخير الصورة ½ث", new Runnable() { @Override public void run() { hold(false); } });
        bar.button("−  خفض الصوت", new Runnable() { @Override public void run() { setVolume(volume - 0.1f); } });
        bar.button("+  رفع الصوت", new Runnable() { @Override public void run() { setVolume(volume + 0.1f); } });
        setContentView(root);

        picture = Players.build(this, BUFFER_MB, false, true, true);
        picture.addAnalyticsListener(new AnalyticsListener() {
            @Override public void onVideoDecoderInitialized(AnalyticsListener.EventTime t, String name, long initializedTimestampMs, long initializationDurationMs) {
                pictureDecoder = name;
                android.util.Log.i("AZDual", "picture decoder " + name + (full ? " (full screen)" : ""));
                if (!soundStarted) startSoundNow.run();
            }
        });
        picture.setVolume(0f);
        picture.setTrackSelectionParameters(picture.getTrackSelectionParameters().buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).build());
        pictureView.setPlayer(picture);
        sound = Players.build(this, BUFFER_MB, false, true);
        soundView.setPlayer(sound);
        picture.addListener(listener(false));
        sound.addListener(listener(true));

        applyLayout();
        start(picture, vUrl);
        // The picture channel opens first so it gets the TV's hardware decoder (the one that passes HDR on);
        // the sound channel follows once that decoder is set up.
        handler.postDelayed(startSoundNow, 3000);
        refresh();
        showBar();
        needSync = autoSyncOnStart;
        flash(autoSyncOnStart ? "🔄 ستتم مزامنة القناتين تلقائياً بعد بدء التشغيل…" : "اضغط «مزامنة تلقائية» (١٥ ثانية) أو طابق بالأزرار، ثم اختر ملء الشاشة", 7000);
    }

    // ---- layout ----

    private boolean soundStarted = false;
    private String pictureDecoder = null;
    private int fullRetries = 0;
    private final Runnable startSoundNow = new Runnable() { @Override public void run() {
        handler.removeCallbacks(this);
        if (soundStarted || sound == null) return;
        soundStarted = true;
        start(sound, aUrl);
    } };

    /**
     * Full screen: moves the picture channel onto the TV's video plane with a decoder of its own. The sound channel's
     * picture is switched off first so its decoder is free; then the picture gets a new hardware decoder on the
     * SurfaceView, which is what makes the TV switch into HDR / Dolby Vision as it does for a single channel.
     */
    private final Runnable moveToFullView = new Runnable() { @Override public void run() {
        if (!full) return;
        if (pictureView.getPlayer() == picture) PlayerView.switchTargetView(picture, pictureView, fullView);
        handler.postDelayed(checkFullDecoder, 2500);
    } };

    /** Still on a software decoder (the hardware one was busy): try once or twice more now that it is free. */
    private final Runnable checkFullDecoder = new Runnable() { @Override public void run() {
        if (!full || !Players.isSoftwareDecoder(pictureDecoder) || fullRetries >= 2) return;
        fullRetries++;
        android.util.Log.i("AZDual", "full screen still on " + pictureDecoder + ", new decoder (try " + fullRetries + ")");
        fullView.setPlayer(null);
        fullView.setPlayer(picture);
        handler.postDelayed(this, 2500);
    } };

    private PlayerView playerView(boolean texture) {
        PlayerView v = texture ? (PlayerView) getLayoutInflater().inflate(R.layout.texture_player, null) : new PlayerView(this);
        v.setUseController(false);
        v.setShowBuffering(PlayerView.SHOW_BUFFERING_WHEN_PLAYING);
        v.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        v.setShutterBackgroundColor(Color.rgb(18, 18, 22));
        return v;
    }

    private LinearLayout cell(TextView label, PlayerView v) {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        label.setGravity(Gravity.CENTER);
        label.setPadding(dp(8), dp(6), dp(8), dp(6));
        c.addView(label, new LinearLayout.LayoutParams(-1, -2));
        c.addView(v, new LinearLayout.LayoutParams(-1, 0));
        return c;
    }

    private TextView label(int sp) {
        TextView t = new TextView(this);
        t.setTextColor(Controls.CREAM);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setShadowLayer(8, 0, 0, Color.BLACK);
        return t;
    }

    private int dp(int v) { return (int) (v * getResources().getDisplayMetrics().density); }

    private void applyLayout() {
        int w = getResources().getDisplayMetrics().widthPixels;
        if (full) {
            // full screen: the picture channel moves to a plain SurfaceView (the TV's own video plane, best quality)
            fullRetries = 0;
            handler.removeCallbacks(moveToFullView);
            handler.postDelayed(moveToFullView, 350);   // after the sound channel's decoder is released (below)
            fullView.setVisibility(View.VISIBLE);
            stage.setVisibility(View.GONE);
        } else {
            handler.removeCallbacks(moveToFullView);
            handler.removeCallbacks(checkFullDecoder);
            if (fullView.getPlayer() == picture) PlayerView.switchTargetView(picture, fullView, pictureView);
            fullView.setVisibility(View.GONE);
            stage.setVisibility(View.VISIBLE);
            int gap = dp(14), cellW = (w - gap * 3) / 2, videoH = cellW * 9 / 16;
            LinearLayout.LayoutParams a = new LinearLayout.LayoutParams(cellW, -2);
            a.setMarginStart(gap);
            LinearLayout.LayoutParams b = new LinearLayout.LayoutParams(cellW, -2);
            b.setMarginStart(gap);
            pictureCell.setLayoutParams(a);
            soundCell.setLayoutParams(b);
            pictureView.setLayoutParams(new LinearLayout.LayoutParams(-1, videoH));
            soundView.setLayoutParams(new LinearLayout.LayoutParams(-1, videoH));
            stage.setPadding(0, dp(24), 0, 0);
        }
        // In full screen the sound channel's picture is not decoded at all (saves the TV's second video decoder).
        boolean noVideo = full || soundVideoOff;
        sound.setTrackSelectionParameters(sound.getTrackSelectionParameters().buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, noVideo).build());
    }

    private void setFull(boolean f) {
        if (!f && soundVideoOff) { flash("هذه الشاشة لا تدعم عرض صورتين معاً", 4000); return; }
        if (f && sync != null && sync.running()) cancelSync("أُلغيت المزامنة");
        full = f;
        applyLayout();
        if (!f && synced && autoSyncOnStart) needSync = true;   // the sound channel restarts its picture: line them up again
        refresh();
    }

    // ---- playback ----

    private Player.Listener listener(final boolean isSound) {
        return new Player.Listener() {
            @Override public void onPlaybackStateChanged(int s) {
                int k = isSound ? 1 : 0;
                ExoPlayer p = isSound ? sound : picture;
                if (s == Player.STATE_BUFFERING && p.getPlayWhenReady() && stallStart[k] == 0) stallStart[k] = System.currentTimeMillis();
                if (s == Player.STATE_READY && stallStart[k] < 0) stallStart[k] = 0;   // fresh start / reconnect: jumps to live, not a stall
                if (s == Player.STATE_READY && stallStart[k] > 0) {
                    // a stall delays only this channel: hold the other one just as long so they stay lined up
                    long stall = System.currentTimeMillis() - stallStart[k];
                    stallStart[k] = 0;
                    if (synced && stall > 150 && (sync == null || !sync.running())) {
                        holdMs(!isSound, stall);
                        if (autoSyncOnStart && stall > 800) handler.postDelayed(new Runnable() { @Override public void run() {
                            if (!full && !soundVideoOff && (sync == null || !sync.running())) { verifyPasses = 2; runSync(true); } } }, stall + 3000);
                    }
                }
                if (s == Player.STATE_READY) { if (isSound) soundAttempts = 0; else pictureAttempts = 0; maybeSync(); }
                if (s == Player.STATE_ENDED) reconnect(isSound);
                refresh();
            }
            @Override public void onPlayerError(PlaybackException error) {
                if (!full && !soundVideoOff && Players.isDecoderError(error)) {
                    if (!soundSoftware) {
                        // one hardware decoder only (e.g. Skyworth): decode the sound channel's preview on the CPU
                        soundSoftware = true;
                        flash("تشغيل الصورة الثانية بطريقة متوافقة مع الشاشة…", 5000);
                        rebuildSound();
                        if (!isSound) start(picture, vUrl);
                        return;
                    }
                    if (isSound) {
                        // not even that: keep the sound, drop the second picture
                        soundVideoOff = true;
                        setFull(true);
                        flash("الشاشة لا تدعم عرض صورتين معاً — تم عرض صورة قناة الصورة فقط", 6000);
                        start(sound, aUrl);
                        return;
                    }
                }
                if (!reconnect(isSound)) flash("تعذر تشغيل " + (isSound ? "قناة الصوت" : "قناة الصورة") + ": " + error.getErrorCodeName(), 8000);
                refresh();
            }
        };
    }

    private void rebuildSound() {
        if (sync != null) sync.stop();
        sound.release();
        sound = Players.build(this, BUFFER_MB, soundSoftware, true);
        sound.setVolume(volume);
        soundView.setPlayer(sound);
        sound.addListener(listener(true));
        boolean noVideo = full || soundVideoOff;
        sound.setTrackSelectionParameters(sound.getTrackSelectionParameters().buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, noVideo).build());
        start(sound, aUrl);
    }

    // ---- automatic sync ----

    private final Runnable syncSoon = new Runnable() { @Override public void run() { if (needSync) runSync(); } };

    /** Starts a pending sync once both channels play (and have settled for a few seconds). */
    private void maybeSync() {
        if (!needSync || full || soundVideoOff) return;
        if (picture.getPlaybackState() != Player.STATE_READY || sound.getPlaybackState() != Player.STATE_READY) return;
        if (sync != null && sync.running()) return;
        handler.removeCallbacks(syncSoon);
        handler.postDelayed(syncSoon, 4000);
    }

    private void cancelSync(String why) {
        if (sync != null && sync.running()) { sync.stop(); if (why != null) flash(why, 2500); }
        syncBtn.setText("🔄  مزامنة تلقائية");
    }

    private int verifyPasses = 0;

    private int weakTries = 0;

    private void runSync() { verifyPasses = 0; weakTries = 0; runSync(false); }

    /** verify: a short second pass that fine-tunes what the first pass applied. */
    private void runSync(final boolean verify) {
        needSync = false;
        handler.removeCallbacks(syncSoon);
        if (soundVideoOff) { flash("المزامنة التلقائية تحتاج عرض الصورتين، وهذه الشاشة لا تدعمه — طابق بالأزرار", 6000); return; }
        if (full) { setFull(false); needSync = true; flash("🔄 عرض القناتين للمزامنة…", 3000); return; }
        if (sync != null && sync.running()) { cancelSync("أُلغيت المزامنة"); return; }
        if (picturePaused) togglePicture();
        if (soundPaused) toggleSound();
        sync = new AutoSync(pictureView.getVideoSurfaceView(), soundView.getVideoSurfaceView());
        final int seconds = verify ? 14 : 15, range = verify ? 4 : 15;
        syncBtn.setText("✕  إيقاف المزامنة");
        flash(verify ? "🔄 تدقيق المزامنة…" : "🔄 جارِ مطابقة القناتين… " + seconds + " ث", 4000);
        sync.start(seconds, range, new AutoSync.Listener() {
            @Override public void onProgress(int left) { flash((verify ? "🔄 تدقيق المزامنة… " : "🔄 جارِ مطابقة القناتين… ") + left + " ث", 1500); }
            @Override public void onResult(double lag, double confidence) {
                android.util.Log.i("AZDual", "sync result lag=" + lag + " conf=" + confidence + " verify=" + verify);
                syncBtn.setText("🔄  مزامنة تلقائية");
                double abs = Math.abs(lag);
                if (verify && abs < 0.2) { synced = true; flash("✓ القناتان متزامنتان — " + offsetText(), 5000); refresh(); return; }
                if (abs >= 0.05) holdMs(lag < 0, (long) Math.round(abs * 1000));
                synced = true;
                flash((lag > 0 ? "✓ تم تأخير الصورة " : "✓ تم تأخير الصوت ") + String.format(Locale.US, "%.1f", abs) + " ث", 4000);
                refresh();
                // check again (and fine-tune) until the two agree, at most three checks
                if (verifyPasses < 3) {
                    verifyPasses++;
                    handler.postDelayed(new Runnable() { @Override public void run() { if (!full && !soundVideoOff) runSync(true); } },
                            (long) (abs * 1000) + 2500);
                }
            }
            @Override public void onFailed(String reason) {
                android.util.Log.i("AZDual", "sync failed " + reason);
                syncBtn.setText("🔄  مزامنة تلقائية");
                if (verify && synced) { flash("✓ تمت المزامنة — " + offsetText(), 4000); return; }
                if ("weak".equals(reason) && !verify && weakTries < 2) {
                    // nothing distinctive happened on screen (slow pan, still shot): look at the next half minute
                    weakTries++;
                    flash("🔄 أحتاج لقطات أوضح… محاولة " + (weakTries + 1) + " من 3", 3000);
                    handler.postDelayed(new Runnable() { @Override public void run() { if (!full && !soundVideoOff) runSync(false); } }, 1000);
                    return;
                }
                flash("no-frame".equals(reason) || "no-preview".equals(reason)
                        ? "تعذرت المزامنة: صورة إحدى القناتين لا تظهر"
                        : "ما قدرت أطابقهم تلقائياً (ربما الصورتان مختلفتان) — طابق بأزرار الإيقاف والتأخير", 7000);
            }
        });
    }

    private void start(ExoPlayer p, String url) {
        if (p == sound) { soundStarted = true; handler.removeCallbacks(startSoundNow); }
        stallStart[p == sound ? 1 : 0] = -1;
        p.setMediaItem(Players.item(url, true, true));
        p.prepare();
        p.setPlayWhenReady(p == sound ? !soundPaused : !picturePaused);
    }

    private boolean reconnect(final boolean isSound) {
        int n = isSound ? ++soundAttempts : ++pictureAttempts;
        if (n > 8) return false;
        flash("انقطعت " + (isSound ? "قناة الصوت" : "قناة الصورة") + " — جارِ إعادة الاتصال…", 4000);
        if (synced && autoSyncOnStart) needSync = true;
        handler.postDelayed(new Runnable() {
            @Override public void run() { if (isSound) start(sound, aUrl); else start(picture, vUrl); }
        }, Players.retryDelay(n));
        return true;
    }

    private void togglePicture() {
        if (sync != null && sync.running()) cancelSync(null);
        if (picturePaused) {
            picturePaused = false;
            offset -= (System.currentTimeMillis() - picturePausedAt) / 1000.0;
            picture.setPlayWhenReady(true);
        } else {
            picturePaused = true; picturePausedAt = System.currentTimeMillis();
            picture.setPlayWhenReady(false);
        }
        refresh();
    }

    private void toggleSound() {
        if (sync != null && sync.running()) cancelSync(null);
        if (soundPaused) {
            soundPaused = false;
            offset += (System.currentTimeMillis() - soundPausedAt) / 1000.0;
            sound.setPlayWhenReady(true);
        } else {
            soundPaused = true; soundPausedAt = System.currentTimeMillis();
            sound.setPlayWhenReady(false);
        }
        refresh();
    }

    /** Holds one channel for STEP seconds; repeated presses add up. */
    private void hold(final boolean isSound) {
        if (sync != null && sync.running()) cancelSync(null);
        holdMs(isSound, (long) (STEP * 1000));
        flash(isSound ? "⏪ تأخير الصوت 0.5 ث — " + offsetText() : "⏩ تأخير الصورة 0.5 ث — " + offsetText(), 2500);
        refresh();
    }

    /** Holds one channel still for ms (it then carries on that much later than before). */
    private void holdMs(final boolean isSound, long ms) {
        long now = System.currentTimeMillis();
        long until = Math.max(now, isSound ? holdSoundUntil : holdPictureUntil) + ms;
        if (isSound) holdSoundUntil = until; else holdPictureUntil = until;
        offset += (isSound ? 1 : -1) * ms / 1000.0;
        final ExoPlayer p = isSound ? sound : picture;
        p.setPlayWhenReady(false);
        handler.postDelayed(new Runnable() {
            @Override public void run() {
                long end = isSound ? holdSoundUntil : holdPictureUntil;
                if (System.currentTimeMillis() < end - 30) return;
                if (isSound ? !soundPaused : !picturePaused) p.setPlayWhenReady(true);
            }
        }, until - now);
    }

    private void setVolume(float v) {
        volume = Math.max(0f, Math.min(1f, Math.round(v * 10) / 10f));
        sound.setVolume(volume);
        flash("🔊 الصوت " + Math.round(volume * 100) + "٪", 1800);
        refresh();
    }

    // ---- text ----

    private String offsetText() {
        double v = Math.abs(offset);
        if (v < 0.05) return "بدون تأخير";
        String s = String.format(Locale.US, "%.1f", v);
        return offset > 0 ? "الصوت مؤخَّر " + s + " ث" : "الصورة مؤخَّرة " + s + " ث";
    }

    private String stateText(ExoPlayer p, boolean paused) {
        if (paused) return "⏸ متوقفة";
        int s = p.getPlaybackState();
        if (s == Player.STATE_BUFFERING) return "… تحميل";
        if (s == Player.STATE_READY) return "● تعمل";
        return "";
    }

    private void refresh() {
        if (picture == null || sound == null) return;
        pictureLabel.setText("🖼 الصورة: " + videoName + "   " + stateText(picture, picturePaused));
        soundLabel.setText("🔊 الصوت: " + audioName + "   " + stateText(sound, soundPaused));
        bar.title.setText("🖼 " + videoName + "   +   🔊 " + audioName);
        bar.details.setText(offsetText() + "   •   الصوت " + Math.round(volume * 100) + "٪   •   "
                + (full ? "ملء الشاشة" : "عرض القناتين") + "   •   بدون القائمة: ◀▶ تأخير سريع، ▲▼ الصوت");
        picBtn.setText(picturePaused ? "▶  تشغيل الصورة" : "⏸  إيقاف الصورة");
        sndBtn.setText(soundPaused ? "▶  تشغيل الصوت" : "⏸  إيقاف الصوت");
        fullBtn.setText(full ? "◫  عرض القناتين" : "⛶  ملء الشاشة");
    }

    private final Runnable hideToast = new Runnable() { @Override public void run() { toast.setVisibility(View.GONE); } };

    private void flash(String text, int ms) {
        toast.setText(text);
        toast.setVisibility(View.VISIBLE);
        handler.removeCallbacks(hideToast);
        handler.postDelayed(hideToast, ms);
    }

    private void showBar() { refresh(); bar.show(picBtn); }

    // ---- keys ----

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        int code = e.getKeyCode();
        boolean down = e.getAction() == KeyEvent.ACTION_DOWN;
        if (code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_ESCAPE) {
            if (!down) {
                if (bar.visible()) bar.hide();
                else { setResult(RESULT_OK, new Intent()); finish(); }
            }
            return true;
        }
        switch (code) {
            case KeyEvent.KEYCODE_VOLUME_UP:
                if (down) setVolume(volume + 0.1f); return true;
            case KeyEvent.KEYCODE_VOLUME_DOWN:
                if (down) setVolume(volume - 0.1f); return true;
            case KeyEvent.KEYCODE_DPAD_UP: case KeyEvent.KEYCODE_DPAD_DOWN:
                if (bar.visible()) break;
                if (down) setVolume(volume + (code == KeyEvent.KEYCODE_DPAD_UP ? 0.1f : -0.1f));
                return true;
            case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
                if (down) toggleSound(); return true;
            default: break;
        }
        if (!down && swallowUp) { swallowUp = false; return true; }
        if (!bar.visible()) {
            if (down) {
                if (code == KeyEvent.KEYCODE_DPAD_LEFT) hold(true);
                else if (code == KeyEvent.KEYCODE_DPAD_RIGHT) hold(false);
                else { showBar(); swallowUp = true; }
            }
            return true;
        }
        bar.bump();
        return super.dispatchKeyEvent(e);
    }

    @Override
    protected void onStop() {
        super.onStop();
        if (!isFinishing()) { if (picture != null) picture.setPlayWhenReady(false); if (sound != null) sound.setPlayWhenReady(false); }
    }

    @Override
    protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if (sync != null) sync.stop();
        if (bar != null) bar.release();
        if (picture != null) picture.release();
        if (sound != null) sound.release();
        super.onDestroy();
    }
}
