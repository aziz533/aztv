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
import androidx.media3.common.Format;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.ui.AspectRatioFrameLayout;
import androidx.media3.ui.PlayerView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * Real multi-screen on Android TV: up to 4 live channels at once, each with its own
 * ExoPlayer (small software-decoded cells — most TV chips have a single hardware
 * video decoder, so the focused picture is the only one that could ever go
 * hardware). Only the focused cell's sound plays; the arrows move the focus (and
 * the sound with it). Launched from the web UI as window.AZNative.openMultiview
 * with {channels: [{id,url,name,group,src}], layout: '2h'|'2v'|'3'|'4'} — the same
 * shape the web multiview grid uses on webOS, so the picker and the limits are
 * shared. The last layout + channels are handed back to the web UI (intent extra
 * "mvLast") so AZ.multiview.saveLast can restore them next time.
 *
 * Remote: arrows move focus • OK pauses/resumes the focused cell • YELLOW swaps
 * the focused cell with the next • GREEN toggles 2h/2v (2 cells only) • RED closes
 * the focused cell • volume keys adjust the focused sound • BACK leaves.
 *
 * Honest limits (no compile or real-TV test was possible here — first build on the
 * user's machine is the verdict): 4 live HEVC streams can overwhelm a weak TV;
 * start-up is staggered and a cell that fails 8 times stays black with its name
 * instead of crashing the grid. No StreamQuality badge yet — the label shows the
 * live resolution from getVideoFormat() instead.
 */
@UnstableApi
public class MultiviewActivity extends Activity {
    private static final int BUFFER_MB = 12;   // per cell: 4 cells = 48 MB of buffer next to the WebView
    private static final int RED = Color.rgb(220, 38, 38);

    static volatile String pending;
    /** Last layout + channels, read by MainActivity.onActivityResult and handed to AZ.multiview.saveLast. */
    static volatile String lastState;

    private static final class Cell {
        ExoPlayer player;
        PlayerView view;
        TextView label;
        LinearLayout box;      // label + view; its background is the red focus frame
        String url, name;
        int attempts = 0;
        boolean paused = false;
        int row, col;
    }

    private final List<Cell> cells = new ArrayList<>();
    private String layoutId = "2h";
    private int focused = 0;
    private float volume = 1f;

    private FrameLayout root;
    private LinearLayout grid;
    private TextView toast;
    private Controls bar;
    private Button pauseBtn, swapBtn, closeBtn, layoutBtn;
    private final Handler handler = new Handler(Looper.getMainLooper());

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        try {
            String json = pending; pending = null;
            if (json == null) { finish(); return; }
            JSONObject o = new JSONObject(json);
            JSONArray arr = o.getJSONArray("channels");
            if (arr.length() < 2) { finish(); return; }
            layoutId = o.optString("layout", "2h");
            int n = Math.min(arr.length(), 4);
            if (n == 2 && !"2h".equals(layoutId) && !"2v".equals(layoutId)) layoutId = "2h";
            if (n == 3) layoutId = "3";
            if (n == 4) layoutId = "4";
            for (int i = 0; i < n; i++) {
                JSONObject c = arr.getJSONObject(i);
                Cell cell = new Cell();
                cell.url = c.getString("url");
                cell.name = c.optString("name", "");
                cells.add(cell);
            }
        } catch (Exception e) { finish(); return; }

        root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        grid = new LinearLayout(this);
        grid.setOrientation(LinearLayout.VERTICAL);
        grid.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
        root.addView(grid, new FrameLayout.LayoutParams(-1, -1));

        toast = label(18);
        toast.setBackgroundColor(Color.argb(200, 0, 0, 0));
        toast.setPadding(dp(28), dp(12), dp(28), dp(12));
        toast.setVisibility(View.GONE);
        FrameLayout.LayoutParams tp = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        tp.topMargin = dp(14);
        root.addView(toast, tp);

        bar = new Controls(this, root);
        pauseBtn = bar.button("", new Runnable() { @Override public void run() { toggleFocused(); } });
        swapBtn = bar.button("⇄  تبديل مع التالية", new Runnable() { @Override public void run() { swapFocused(); } });
        closeBtn = bar.button("✕  إغلاق هذه الشاشة", new Runnable() { @Override public void run() { closeFocused(); } });
        layoutBtn = bar.button("", new Runnable() { @Override public void run() { toggleLayout(); } });
        bar.newRow();
        bar.button("−  خفض الصوت", new Runnable() { @Override public void run() { setVolume(volume - 0.1f); } });
        bar.button("+  رفع الصوت", new Runnable() { @Override public void run() { setVolume(volume + 0.1f); } });
        bar.button("✕  خروج", new Runnable() { @Override public void run() { finishWithState(); } });
        setContentView(root);

        for (Cell cell : cells) buildCell(cell);
        buildGrid();
        applyAudio();
        refresh();
        // Staggered start: one decoder at a time, so the first picture is up
        // before the next one asks for a decoder.
        for (int i = 0; i < cells.size(); i++) {
            final Cell cell = cells.get(i);
            handler.postDelayed(new Runnable() { @Override public void run() { start(cell); } }, i * 900L);
        }
        showBar();
        flash("الأسهم: التنقل • OK: إيقاف/تشغيل • أصفر: تبديل • أخضر: التخطيط • أحمر: إغلاق • رجوع: خروج", 7000);
    }

    // ---- cells ----

    private void buildCell(final Cell cell) {
        cell.player = Players.build(this, BUFFER_MB, true, true);   // software video, fixed 1x (live)
        cell.player.addListener(listener(cell));
        cell.view = playerView();
        cell.view.setPlayer(cell.player);
        cell.label = label(17);
        cell.box = new LinearLayout(this);
        cell.box.setOrientation(LinearLayout.VERTICAL);
        cell.box.setPadding(dp(4), dp(4), dp(4), dp(4));
        cell.label.setGravity(Gravity.CENTER);
        cell.label.setPadding(dp(8), dp(6), dp(8), dp(6));
        cell.box.addView(cell.label, new LinearLayout.LayoutParams(-1, -2));
        cell.box.addView(cell.view, new LinearLayout.LayoutParams(-1, 0, 1f));
    }

    private PlayerView playerView() {
        PlayerView v = (PlayerView) getLayoutInflater().inflate(R.layout.texture_player, null);
        v.setUseController(false);
        v.setShowBuffering(PlayerView.SHOW_BUFFERING_WHEN_PLAYING);
        v.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        v.setShutterBackgroundColor(Color.rgb(18, 18, 22));
        return v;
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

    /** Rebuilds the rows for the current layout, re-parenting the existing cell
     *  views (their players keep playing — TextureView survives a re-parent). */
    private void buildGrid() {
        grid.removeAllViews();
        int n = cells.size();
        int[][] pos;   // {row, col} per cell
        if ("2v".equals(layoutId)) pos = new int[][]{{0, 0}, {1, 0}};
        else if ("3".equals(layoutId)) pos = new int[][]{{0, 0}, {1, 0}, {1, 1}};
        else if ("4".equals(layoutId)) pos = new int[][]{{0, 0}, {0, 1}, {1, 0}, {1, 1}};
        else pos = new int[][]{{0, 0}, {0, 1}};   // 2h
        int rows = 1;
        for (int[] p : pos) rows = Math.max(rows, p[0] + 1);
        for (int r = 0; r < rows; r++) {
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
            grid.addView(row, new LinearLayout.LayoutParams(-1, 0, 1f));
            for (int i = 0; i < n; i++) {
                if (pos[i][0] != r) continue;
                Cell cell = cells.get(i);
                cell.row = pos[i][0]; cell.col = pos[i][1];
                if (cell.box.getParent() != null) ((LinearLayout) cell.box.getParent()).removeView(cell.box);
                row.addView(cell.box, new LinearLayout.LayoutParams(0, -1, 1f));
            }
        }
        if (focused >= n) focused = 0;
    }

    // ---- playback ----

    private void start(Cell cell) {
        if (cell.player == null) return;
        cell.player.setMediaItem(Players.item(cell.url, true, true));
        cell.player.prepare();
        cell.player.setPlayWhenReady(!cell.paused);
    }

    private Player.Listener listener(final Cell cell) {
        return new Player.Listener() {
            @Override public void onPlaybackStateChanged(int s) {
                if (s == Player.STATE_READY) cell.attempts = 0;
                refresh();
            }
            @Override public void onPlayerError(PlaybackException error) {
                if (!reconnect(cell)) {
                    flash("تعذر تشغيل " + cell.name, 5000);
                    refresh();
                }
            }
        };
    }

    private boolean reconnect(final Cell cell) {
        int n = ++cell.attempts;
        if (n > 8) return false;
        flash("انقطعت " + cell.name + " — جارِ إعادة الاتصال…", 4000);
        handler.postDelayed(new Runnable() {
            @Override public void run() { if (cell.player != null) start(cell); }
        }, Players.retryDelay(n));
        return true;
    }

    /** Only the focused cell is heard; the others keep their picture with the audio track disabled. */
    private void applyAudio() {
        for (int i = 0; i < cells.size(); i++) {
            Cell cell = cells.get(i);
            if (cell.player == null) continue;
            boolean focus = i == focused;
            cell.player.setVolume(focus ? volume : 0f);
            cell.player.setTrackSelectionParameters(cell.player.getTrackSelectionParameters().buildUpon()
                    .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, !focus).build());
        }
    }

    private String stateText(Cell cell) {
        if (cell.player == null) return "";
        if (cell.paused) return "⏸ متوقفة";
        int s = cell.player.getPlaybackState();
        if (s == Player.STATE_BUFFERING) return "… تحميل";
        if (s == Player.STATE_READY) return "● تعمل";
        if (cell.attempts > 8) return "✕ تعذر التشغيل";
        return "";
    }

    private String resText(Cell cell) {
        if (cell.player == null) return "";
        Format f = cell.player.getVideoFormat();
        if (f == null || f.width <= 0) return "";
        return "  " + f.width + "×" + f.height;
    }

    private void refresh() {
        for (int i = 0; i < cells.size(); i++) {
            Cell cell = cells.get(i);
            boolean focus = i == focused;
            cell.box.setBackgroundColor(focus ? RED : Color.TRANSPARENT);
            cell.label.setText((focus ? "🔊 الصوت: " : "") + cell.name + resText(cell) + "   " + stateText(cell));
        }
        if (bar != null) {
            Cell f = cells.get(focused);
            bar.title.setText("▦ عرض متعدد — " + cells.size() + " قنوات");
            bar.details.setText("الصوت: " + f.name + "  •  الصوت " + Math.round(volume * 100)
                    + "٪   •   الأسهم: التنقل • OK: إيقاف/تشغيل • أصفر: تبديل • أخضر: التخطيط • أحمر: إغلاق");
            pauseBtn.setText(f.paused ? "▶  تشغيل هذه الشاشة" : "⏸  إيقاف هذه الشاشة");
            layoutBtn.setText("2h".equals(layoutId) ? "▦  فوق بعض" : "▦  جنباً إلى جنب");
            layoutBtn.setVisibility(cells.size() == 2 ? View.VISIBLE : View.GONE);
        }
    }

    private void setVolume(float v) {
        volume = Math.max(0f, Math.min(1f, Math.round(v * 10) / 10f));
        applyAudio();
        flash("🔊 الصوت " + Math.round(volume * 100) + "٪", 1800);
        refresh();
    }

    private void toggleFocused() {
        Cell cell = cells.get(focused);
        cell.paused = !cell.paused;
        if (cell.player != null) cell.player.setPlayWhenReady(!cell.paused);
        refresh();
    }

    private void moveFocus(int dRow, int dCol) {
        Cell cur = cells.get(focused);
        int tr = cur.row + dRow, tc = cur.col + dCol;
        Cell best = null;
        for (Cell c : cells) if (c.row == tr && c.col == tc) { best = c; break; }
        if (best == null && dRow != 0) {   // no cell there: nearest cell on the target row (top cell spans 2 cols)
            for (Cell c : cells) if (c.row == tr) { if (best == null || Math.abs(c.col - tc) < Math.abs(best.col - tc)) best = c; }
        }
        if (best == null) return;
        focused = cells.indexOf(best);
        applyAudio();
        refresh();
    }

    /** Swaps the focused cell with the next one (URLs + names), restarting both players. */
    private void swapFocused() {
        if (cells.size() < 2) return;
        int j = (focused + 1) % cells.size();
        Cell a = cells.get(focused), b = cells.get(j);
        String u = a.url, n = a.name;
        a.url = b.url; a.name = b.name;
        b.url = u; b.name = n;
        a.attempts = 0; b.attempts = 0;
        start(a); start(b);
        flash("⇄ تم التبديل", 2000);
        refresh();
    }

    private void toggleLayout() {
        if (cells.size() != 2) return;
        layoutId = "2h".equals(layoutId) ? "2v" : "2h";
        buildGrid();
        refresh();
    }

    /** Closes the focused cell; down to one screen the grid ends and the web UI returns. */
    private void closeFocused() {
        if (cells.size() <= 2) { finishWithState(); return; }
        Cell cell = cells.remove(focused);
        if (cell.player != null) cell.player.release();
        cell.player = null;
        if (cells.size() == 3) layoutId = "3";
        if (focused >= cells.size()) focused = cells.size() - 1;
        buildGrid();
        applyAudio();
        refresh();
        flash("✕ أُغلقت الشاشة — بقي " + cells.size(), 2500);
    }

    private void finishWithState() {
        try {
            JSONObject o = new JSONObject();
            o.put("layout", layoutId);
            JSONArray arr = new JSONArray();
            for (Cell c : cells) {
                JSONObject ch = new JSONObject();
                ch.put("url", c.url); ch.put("name", c.name);
                arr.put(ch);
            }
            o.put("channels", arr);
            o.put("at", System.currentTimeMillis());
            lastState = o.toString();
            Intent r = new Intent();
            r.putExtra("mvLast", lastState);
            setResult(RESULT_OK, r);
        } catch (Exception ignored) { }
        finish();
    }

    private final Runnable hideToast = new Runnable() { @Override public void run() { toast.setVisibility(View.GONE); } };

    private void flash(String text, int ms) {
        toast.setText(text);
        toast.setVisibility(View.VISIBLE);
        handler.removeCallbacks(hideToast);
        handler.postDelayed(hideToast, ms);
    }

    private void showBar() { refresh(); bar.show(pauseBtn); }

    // ---- keys ----

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        int code = e.getKeyCode();
        boolean down = e.getAction() == KeyEvent.ACTION_DOWN;
        if (code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_ESCAPE) {
            if (!down) {
                if (bar.visible()) bar.hide();
                else finishWithState();
            }
            return true;
        }
        if (!down) return true;
        switch (code) {
            case KeyEvent.KEYCODE_VOLUME_UP: setVolume(volume + 0.1f); return true;
            case KeyEvent.KEYCODE_VOLUME_DOWN: setVolume(volume - 0.1f); return true;
            case KeyEvent.KEYCODE_DPAD_UP: case KeyEvent.KEYCODE_DPAD_DOWN:
            case KeyEvent.KEYCODE_DPAD_LEFT: case KeyEvent.KEYCODE_DPAD_RIGHT:
                if (bar.visible()) break;
                moveFocus(code == KeyEvent.KEYCODE_DPAD_UP ? -1 : code == KeyEvent.KEYCODE_DPAD_DOWN ? 1 : 0,
                        code == KeyEvent.KEYCODE_DPAD_LEFT ? -1 : code == KeyEvent.KEYCODE_DPAD_RIGHT ? 1 : 0);
                return true;
            case KeyEvent.KEYCODE_DPAD_CENTER: case KeyEvent.KEYCODE_ENTER:
                if (bar.visible()) break;
                toggleFocused(); return true;
            case KeyEvent.KEYCODE_PROG_YELLOW: case KeyEvent.KEYCODE_BUTTON_Y:
                if (bar.visible()) break;
                swapFocused(); return true;
            case KeyEvent.KEYCODE_PROG_GREEN: case KeyEvent.KEYCODE_BUTTON_X:
                if (bar.visible()) break;
                toggleLayout(); return true;
            case KeyEvent.KEYCODE_PROG_RED: case KeyEvent.KEYCODE_BUTTON_B:
                if (bar.visible()) break;
                closeFocused(); return true;
            case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
                toggleFocused(); return true;
            default: break;
        }
        if (!bar.visible()) { showBar(); return true; }
        bar.bump();
        return super.dispatchKeyEvent(e);
    }

    @Override
    protected void onStop() {
        super.onStop();
        if (!isFinishing()) for (Cell c : cells) if (c.player != null) c.player.setPlayWhenReady(false);
    }

    @Override
    protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if (bar != null) bar.release();
        for (Cell c : cells) if (c.player != null) c.player.release();
        super.onDestroy();
    }
}
