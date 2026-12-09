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
import android.widget.ProgressBar;
import android.widget.TextView;

import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.ui.AspectRatioFrameLayout;
import androidx.media3.ui.PlayerView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/**
 * Full-screen ExoPlayer. Sends the VLC User-Agent (some IPTV servers reject everything else),
 * zaps channels with up/down on live TV, and returns the watch position to the web UI.
 */
@UnstableApi
public class PlayerActivity extends Activity {
    private static class Item { String url, name, group; }

    /** Set by MainActivity right before starting this screen (too big for an Intent extra). */
    static volatile String pending;

    private ExoPlayer player;
    private PlayerView view;
    private TextView info, message, badge;
    private ProgressBar spinner;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final List<Item> list = new ArrayList<>();
    private int index = 0;
    private boolean live = false;
    private int attempts = 0;            // reconnect attempts since the stream last played
    private long pausedAt = 0;
    private Controls bar;
    private Button playBtn, prevBtn;
    private String title = "", sub = "";
    private Item current;
    private TextView subView;
    /* Phase 5 — the player: quality settings carried in the play JSON from
       the web UI (see player.js): frameRate "auto"|"off", pictureQuality
       "best"|"balanced"|"data", passthrough (bitstream to the receiver),
       alternates (fallback URLs tried in order), direct (original file vs
       transcode). */
    private String frameRateMode = "auto", pictureQuality = "best";
    private boolean passthroughOn = true, direct = true;
    private final List<String> alternates = new ArrayList<>();
    private int altIndex = 0;
    private boolean badgeVisible = false, badgeWanted = false;

    /* Arabic subtitle cues sent by the web UI: [[startSec, endSec, text], ...] */
    private static volatile double[] subStart = null, subEnd = null;
    private static volatile String[] subText = null;
    private static volatile boolean subsMissing = false;
    private static PlayerActivity live_ = null;

    static void setSubtitles(String json) {
        try {
            JSONArray a = new JSONArray(json);
            double[] s = new double[a.length()], e = new double[a.length()];
            String[] t = new String[a.length()];
            for (int i = 0; i < a.length(); i++) { JSONArray c = a.getJSONArray(i); s[i] = c.getDouble(0); e[i] = c.getDouble(1); t[i] = c.getString(2); }
            subStart = s; subEnd = e; subText = t; subsMissing = a.length() == 0;
        } catch (Exception ignored) { subStart = null; subEnd = null; subText = null; }
        final PlayerActivity a = live_;
        if (a != null) a.handler.post(new Runnable() { @Override public void run() { a.onSubsArrived(); } });
    }

    static void clearSubtitles() { subStart = null; subEnd = null; subText = null; subsMissing = false; }

    private void onSubsArrived() {
        if (subsMissing && !live) { subView.setText("لا توجد ترجمة عربية لهذا العنوان"); handler.postDelayed(new Runnable() { @Override public void run() { if (subsMissing) subView.setText(""); } }, 3000); }
    }

    private final Runnable subTick = new Runnable() {
        @Override public void run() {
            double[] s = subStart, e = subEnd; String[] t = subText;
            if (player != null && s != null && t != null) {
                double now = player.getCurrentPosition() / 1000.0;
                int lo = 0, hi = s.length - 1; String text = "";
                while (lo <= hi) { int mid = (lo + hi) >>> 1; if (now < s[mid]) hi = mid - 1; else if (now > e[mid]) lo = mid + 1; else { text = t[mid]; break; } }
                if (!text.contentEquals(subView.getText())) subView.setText(text);
            }
            handler.postDelayed(this, 200);
        }
    };

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        long startMs = 0;
        try {
            String json = pending; pending = null;
            if (json == null) { finish(); return; }
            JSONObject o = new JSONObject(json);
            live = o.optBoolean("live");
            title = o.optString("title");
            sub = o.optString("sub");
            startMs = o.optLong("startMs");
            index = o.optInt("index");
            JSONArray arr = o.optJSONArray("list");
            if (arr != null) for (int i = 0; i < arr.length(); i++) {
                JSONObject c = arr.getJSONObject(i);
                Item it = new Item(); it.url = c.optString("url"); it.name = c.optString("name"); it.group = c.optString("group");
                list.add(it);
            }
            current = new Item(); current.url = o.optString("url"); current.name = title; current.group = sub;
            if (list.isEmpty()) { list.add(current); index = 0; }
            frameRateMode = o.optString("frameRate", "auto");
            pictureQuality = o.optString("pictureQuality", "best");
            passthroughOn = o.optBoolean("passthrough", true);
            direct = o.optBoolean("direct", true);
            JSONArray alts = o.optJSONArray("alternates");
            if (alts != null) for (int i = 0; i < alts.length(); i++) {
                String u = alts.optString(i);
                if (u != null && u.length() > 0 && !u.equals(current.url)) alternates.add(u);
            }
        } catch (Exception e) {
            finish();
            return;
        }

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        view = new PlayerView(this);
        view.setKeepScreenOn(true);
        view.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        view.setShowBuffering(PlayerView.SHOW_BUFFERING_NEVER);
        view.setControllerShowTimeoutMs(4000);
        view.setUseController(!live);
        root.addView(view, new FrameLayout.LayoutParams(-1, -1));

        spinner = new ProgressBar(this);
        FrameLayout.LayoutParams sp = new FrameLayout.LayoutParams(dp(64), dp(64), Gravity.CENTER);
        root.addView(spinner, sp);

        info = new TextView(this);
        info.setTextColor(Color.rgb(242, 235, 219));
        info.setTextSize(TypedValue.COMPLEX_UNIT_SP, 22);
        info.setTypeface(Typeface.DEFAULT_BOLD);
        info.setShadowLayer(8, 0, 0, Color.BLACK);
        info.setPadding(dp(40), dp(28), dp(40), dp(28));
        info.setGravity(Gravity.RIGHT);
        root.addView(info, new FrameLayout.LayoutParams(-1, -2, Gravity.TOP));

        /* Phase 5 — the quality badge, top-left: what is actually playing
           (resolution, HDR, frame rate, codecs, bitrate, direct vs
           transcode, Atmos), read from the real ExoPlayer Format. Unknown
           values show as "غير معروف", never guessed. */
        badge = new TextView(this);
        badge.setTextColor(Color.rgb(242, 235, 219));
        badge.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20);
        badge.setTypeface(Typeface.DEFAULT_BOLD);
        badge.setShadowLayer(8, 0, 0, Color.BLACK);
        badge.setBackgroundColor(Color.argb(180, 0, 0, 0));
        badge.setPadding(dp(28), dp(18), dp(28), dp(18));
        badge.setGravity(Gravity.LEFT);
        badge.setVisibility(View.GONE);
        FrameLayout.LayoutParams bp = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.LEFT);
        bp.leftMargin = dp(28); bp.topMargin = dp(28);
        root.addView(badge, bp);

        message = new TextView(this);
        message.setTextColor(Color.WHITE);
        message.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18);
        message.setBackgroundColor(Color.argb(200, 0, 0, 0));
        message.setPadding(dp(32), dp(20), dp(32), dp(20));
        message.setGravity(Gravity.CENTER);
        message.setVisibility(View.GONE);
        root.addView(message, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));

        subView = new TextView(this);
        subView.setTextColor(Color.rgb(255, 219, 0));
        subView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 26);
        subView.setTypeface(Typeface.DEFAULT_BOLD);
        subView.setShadowLayer(6, 2, 2, Color.BLACK);
        subView.setGravity(Gravity.CENTER);
        subView.setPadding(dp(60), 0, dp(60), dp(36));
        root.addView(subView, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));
        setContentView(root);
        live_ = this;
        handler.post(subTick);

        if (live) buildBar(root);
        player = Players.build(this, 48);
        player.setVideoScalingMode(C.VIDEO_SCALING_MODE_SCALE_TO_FIT);
        view.setPlayer(player);
        /* VOD: the ExoPlayer controller (4 s) is the menu bar — the quality
           badge and the title at the top follow it exactly: they appear when
           it appears and hide the moment it hides, never staying on screen
           alone. Live uses the bottom Controls bar instead (see buildBar). */
        view.setControllerVisibilityListener(new PlayerView.ControllerVisibilityListener() {
            @Override public void onVisibilityChanged(int visibility) {
                if (live) return;
                if (visibility == View.VISIBLE) showInfo();
                else { handler.removeCallbacks(hideInfo); info.setText(""); hideBadgeWithControls(); }
            }
        });
        player.addListener(new Player.Listener() {
            @Override public void onPlaybackStateChanged(int s) {
                spinner.setVisibility(s == Player.STATE_BUFFERING ? View.VISIBLE : View.GONE);
                if (s == Player.STATE_READY) { message.setVisibility(View.GONE); attempts = 0; showBadge(); }
                if (s == Player.STATE_ENDED) { if (live) reconnect(); else done(true); }
                refreshBar();
            }
            @Override public void onIsPlayingChanged(boolean playing) { refreshBar(); }
            /* Phase 5: tracks are known — pick the best audio track
               (Atmos first, then quality, then Arabic), match the display
               to the video's frame rate, and refresh the badge with the
               real formats. */
            @Override public void onTracksChanged(androidx.media3.common.Tracks tracks) {
                StreamQuality.selectBestAudio(player, PlayerActivity.this, passthroughOn);
                Format v = player.getVideoFormat();
                StreamQuality.applyFrameRate(PlayerActivity.this, view, v == null ? 0 : v.frameRate,
                        "auto".equals(frameRateMode));
                if (badgeVisible) refreshBadge();
            }
            @Override public void onPlayerError(PlaybackException error) {
                spinner.setVisibility(View.GONE);
                if (tryAlternate(error)) return;
                if (live && reconnect()) return;
                showMessage("تعذر تشغيل هذا البث\n" + error.getErrorCodeName() + (live ? "\nاضغط OK لإعادة المحاولة" : ""));
            }
        });
        load(startMs);
    }

    private int dp(int v) { return (int) (v * getResources().getDisplayMetrics().density); }

    private void showMessage(String text) { message.setText(text); message.setVisibility(View.VISIBLE); }

    private final Runnable hideBadge = new Runnable() { @Override public void run() { badge.setVisibility(View.GONE); badgeVisible = false; badgeWanted = false; } };

    private final Runnable hideInfo = new Runnable() { @Override public void run() { info.setText(""); } };

    /* Phase 5 — the quality badge (top-left). Shows on first play and after
       every zap, hides by itself after 6 s; the Info button brings it back. */
    private void refreshBadge() {
        if (player == null) return;
        badge.setText(StreamQuality.badgeText(player.getVideoFormat(), player.getAudioFormat(), direct, passthroughOn));
    }

    private void showBadge() {
        refreshBadge();
        badge.setVisibility(View.VISIBLE);
        badgeVisible = true;
        badgeWanted = true;
        handler.removeCallbacks(hideBadge);
        handler.postDelayed(hideBadge, 6000);
    }

    private void toggleBadge() {
        if (badgeVisible) { handler.removeCallbacks(hideBadge); badge.setVisibility(View.GONE); badgeVisible = false; badgeWanted = false; }
        else showBadge();
    }

    /* The quality badge follows the controls, never outlives them: when the
       bar / controller hides, the badge hides with it in the same moment
       (its own 6 s timer still ends it on its own). */
    private void hideBadgeWithControls() {
        handler.removeCallbacks(hideBadge);
        badge.setVisibility(View.GONE);
        badgeVisible = false;
        badgeWanted = false;
    }

    /**
     * Phase 5 — format fallback: when the current URL fails because the
     * container or codec is not supported, try the next alternate URL
     * (Jellyfin: the transcode stream; live: the other live format) with a
     * short message, instead of a black screen. A transcode loses Atmos by
     * definition, so the badge flips to "محوّل". Network drops on live TV
     * keep the existing reconnect behaviour instead.
     */
    private boolean tryAlternate(PlaybackException error) {
        if (altIndex >= alternates.size()) return false;
        int code = error.errorCode;
        boolean formatError = Players.isDecoderError(error)
                || code == PlaybackException.ERROR_CODE_PARSING_CONTAINER_MALFORMED
                || code == PlaybackException.ERROR_CODE_PARSING_MANIFEST_MALFORMED
                || code == PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED
                || code == PlaybackException.ERROR_CODE_DECODER_INIT_FAILED;
        if (live && !formatError) return false;
        if (!live && !formatError && code != PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED
                && code != PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND) return false;
        current.url = alternates.get(altIndex++);
        direct = false;   // an alternate is never the untouched original file
        attempts = 0;
        showMessage("الصيغة غير مدعومة — جارِ تجربة بديل…");
        handler.removeCallbacks(retry);
        handler.postDelayed(new Runnable() { @Override public void run() { load(0); } }, 1200);
        return true;
    }

    private void showInfo() {
        String t = current.name == null ? "" : current.name;
        if (current.group != null && current.group.length() > 0) t += "\n" + current.group;
        if (live && list.size() > 1) t += "\n" + (index + 1) + " / " + list.size();
        info.setText(t);
        handler.removeCallbacks(hideInfo);
        handler.postDelayed(hideInfo, 4000);
    }

    private void load(long startMs) {
        message.setVisibility(View.GONE);
        handler.removeCallbacks(retry);
        pausedAt = 0;
        StreamQuality.applyPictureQuality(player, pictureQuality);
        player.setMediaItem(Players.item(current.url, live), startMs > 0 ? startMs : C.TIME_UNSET);
        player.prepare();
        player.setPlayWhenReady(true);
        if (live) showBar(); else showInfo();
    }

    private final Runnable retry = new Runnable() { @Override public void run() { load(0); } };

    /** Live streams drop now and then (the provider closes the connection, the network blips): reconnect by itself. */
    private boolean reconnect() {
        if (attempts >= 8) return false;
        attempts++;
        showMessage(attempts == 1 ? "انقطع البث — جارِ إعادة الاتصال…" : "جارِ إعادة الاتصال… (" + attempts + ")");
        handler.removeCallbacks(retry);
        handler.postDelayed(retry, Players.retryDelay(attempts));
        return true;
    }

    // ---- bottom control bar (live channels) ----

    private void buildBar(FrameLayout root) {
        bar = new Controls(this, root);
        prevBtn = bar.button("▲  القناة السابقة", new Runnable() { @Override public void run() { zap(-1); } });
        playBtn = bar.button("⏸  إيقاف", new Runnable() { @Override public void run() { togglePause(); } });
        bar.button("▼  القناة التالية", new Runnable() { @Override public void run() { zap(1); } });
        bar.button("⟳  إعادة تحميل", new Runnable() { @Override public void run() { attempts = 0; load(0); } });
        bar.onHide(new Runnable() { @Override public void run() { handler.removeCallbacks(clock); hideBadgeWithControls(); } });
    }

    private void showBar() {
        info.setText("");
        bar.show(playBtn);
        refreshBar();
        handler.removeCallbacks(clock);
        handler.post(clock);
    }

    private final Runnable clock = new Runnable() {
        @Override public void run() { refreshBar(); if (bar != null && bar.visible()) handler.postDelayed(this, 1000); }
    };

    private void refreshBar() {
        if (bar == null || player == null) return;
        bar.title.setText(current.name == null ? "" : current.name);
        StringBuilder d = new StringBuilder();
        boolean paused = !player.getPlayWhenReady();
        int st = player.getPlaybackState();
        d.append(paused ? "⏸ متوقفة مؤقتاً" : st == Player.STATE_BUFFERING ? "… جارِ التحميل" : st == Player.STATE_READY ? "● مباشر" : "");
        if (current.group != null && current.group.length() > 0) d.append(d.length() > 0 ? "   •   " : "").append(current.group);
        if (list.size() > 1) d.append("   •   القناة ").append(index + 1).append(" من ").append(list.size());
        Format f = player.getVideoFormat();
        if (f != null && f.height > 0) {
            d.append("   •   ").append(f.height >= 2000 ? "4K" : f.height + "p");
            if (f.frameRate > 0) d.append(" ").append(Math.round(f.frameRate)).append("fps");
        }
        d.append("   •   ").append(new SimpleDateFormat("h:mm a", new Locale("ar")).format(new Date()));
        bar.details.setText(d.toString());
        playBtn.setText(paused ? "▶  تشغيل" : "⏸  إيقاف");
        prevBtn.setVisibility(list.size() > 1 ? View.VISIBLE : View.GONE);
    }

    private void togglePause() {
        if (player.getPlayWhenReady()) { player.setPlayWhenReady(false); pausedAt = System.currentTimeMillis(); }
        else if (pausedAt > 0 && System.currentTimeMillis() - pausedAt > 20000) load(0);   // long pause: jump back to live
        else { player.setPlayWhenReady(true); pausedAt = 0; }
        refreshBar();
    }

    private void zap(int step) {
        if (list.size() < 2) return;
        index = (index + step + list.size()) % list.size();
        current = list.get(index);
        attempts = 0;
        handler.removeCallbacksAndMessages(null);
        handler.post(subTick);
        load(0);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        int code = e.getKeyCode();
        boolean down = e.getAction() == KeyEvent.ACTION_DOWN;
        /* Phase 5 — Info button: the quality badge, top-left. INFO first
           brings the controls up, then toggles the badge, so the badge is
           never left on screen while the menu bar is gone. */
        if (code == KeyEvent.KEYCODE_INFO) {
            if (down) { if (live) showBar(); else view.showController(); toggleBadge(); }
            return true;
        }
        if (code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_ESCAPE) {
            if (!live && view.isControllerFullyVisible()) { if (!down) view.hideController(); return true; }
            if (live && bar.visible()) { if (!down) bar.hide(); return true; }
            if (!down) done(false);
            return true;
        }
        if (live) return liveKey(e, code, down);
        // Films and episodes: with the controls hidden, left/right seek and OK pauses.
        if (!view.isControllerFullyVisible() && down) {
            switch (code) {
                case KeyEvent.KEYCODE_DPAD_LEFT: case KeyEvent.KEYCODE_MEDIA_REWIND:
                    player.seekBack(); view.showController(); return true;
                case KeyEvent.KEYCODE_DPAD_RIGHT: case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD:
                    player.seekForward(); view.showController(); return true;
                case KeyEvent.KEYCODE_DPAD_CENTER: case KeyEvent.KEYCODE_ENTER: case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
                    player.setPlayWhenReady(!player.getPlayWhenReady()); view.showController(); return true;
                default: break;
            }
        }
        return view.dispatchKeyEvent(e) || super.dispatchKeyEvent(e);
    }

    private boolean swallowUp = false;

    private boolean liveKey(KeyEvent e, int code, boolean down) {
        switch (code) {
            case KeyEvent.KEYCODE_DPAD_UP: case KeyEvent.KEYCODE_CHANNEL_UP: case KeyEvent.KEYCODE_PAGE_UP:
                if (down) zap(-1); return true;
            case KeyEvent.KEYCODE_DPAD_DOWN: case KeyEvent.KEYCODE_CHANNEL_DOWN: case KeyEvent.KEYCODE_PAGE_DOWN:
                if (down) zap(1); return true;
            case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE: case KeyEvent.KEYCODE_MEDIA_PLAY: case KeyEvent.KEYCODE_MEDIA_PAUSE:
                if (down) { togglePause(); showBar(); } return true;
            default: break;
        }
        if (!down && swallowUp) { swallowUp = false; return true; }
        if (!bar.visible()) {
            if (down) {
                if (message.getVisibility() == View.VISIBLE && attempts >= 8
                        && (code == KeyEvent.KEYCODE_DPAD_CENTER || code == KeyEvent.KEYCODE_ENTER)) { attempts = 0; load(0); }
                showBar(); swallowUp = true;
            }
            return true;
        }
        bar.bump();
        return super.dispatchKeyEvent(e);
    }

    private void done(boolean ended) {
        Intent r = new Intent();
        if (player != null) {
            long dur = player.getDuration();
            r.putExtra("posMs", ended ? 0 : Math.max(0, player.getCurrentPosition()));
            r.putExtra("durMs", dur == C.TIME_UNSET ? 0 : dur);
        }
        r.putExtra("index", index);
        setResult(RESULT_OK, r);
        finish();
    }

    @Override
    protected void onStop() {
        super.onStop();
        if (player != null && !isFinishing()) player.setPlayWhenReady(false);
    }

    @Override
    protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        StreamQuality.applyFrameRate(this, view, 0, false);   // display back to its default rate
        if (bar != null) bar.release();
        if (live_ == this) live_ = null;
        if (player != null) { player.release(); player = null; }
        super.onDestroy();
    }
}
