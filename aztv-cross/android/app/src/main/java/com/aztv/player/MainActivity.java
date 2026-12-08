package com.aztv.player;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** Hosts the shared AZ TV web interface (assets/web) and hands playback to PlayerActivity. */
public class MainActivity extends Activity {
    static final int REQ_PLAY = 7;
    private WebView web;
    private FrameLayout frame;
    /** Local HTTP server for phone-as-controller (LocalControlServer): started
     *  with the app, stopped in onDestroy, LAN-only. */
    private LocalControlServer controlServer;
    private static boolean crashHookInstalled = false;
    /** Deep-link payload from a home-screen recommendation (aztv://play/<json>),
     *  delivered to the web UI once it has loaded. */
    private String pendingChannel = null;

    /** Keeps the last crash's stack trace in the app's files so the next launch can show it (Settings → About). */
    static void logProblem(android.content.Context c, String what) {
        try {
            File f = new File(c.getFilesDir(), "crash.txt");
            String stamp = new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(new Date());
            FileOutputStream out = new FileOutputStream(f, f.length() < 20000);
            out.write(("[" + stamp + "] AZ TV " + BuildConfig.VERSION_NAME + " • Android " + Build.VERSION.RELEASE + " • " + Build.MANUFACTURER + " " + Build.MODEL + "\n" + what + "\n\n").getBytes("UTF-8"));
            out.close();
        } catch (Exception ignored) { }
    }

    private void installCrashHook() {
        if (crashHookInstalled) return;
        crashHookInstalled = true;
        final android.content.Context app = getApplicationContext();
        final Thread.UncaughtExceptionHandler prev = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler(new Thread.UncaughtExceptionHandler() {
            @Override public void uncaughtException(Thread t, Throwable ex) {
                StringWriter sw = new StringWriter(); ex.printStackTrace(new PrintWriter(sw));
                String trace = sw.toString();
                logProblem(app, "CRASH in " + t.getName() + ":\n" + (trace.length() > 4000 ? trace.substring(0, 4000) : trace));
                if (prev != null) prev.uncaughtException(t, ex);
            }
        });
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        installCrashHook();
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        frame = new FrameLayout(this);
        frame.setBackgroundColor(Color.rgb(15, 15, 18));
        setContentView(frame);
        // Debug builds only: adb shell am start -n com.aztv.player/.MainActivity --es dualVideo URL --es dualAudio URL
        if (BuildConfig.DEBUG && getIntent().hasExtra("dualVideo")) {
            DualActivity.pending = "{\"video\":{\"url\":\"" + getIntent().getStringExtra("dualVideo") + "\",\"name\":\"picture\"},"
                    + "\"audio\":{\"url\":\"" + getIntent().getStringExtra("dualAudio") + "\",\"name\":\"sound\"},\"autoSync\":true}";
            startActivity(new Intent(this, DualActivity.class));
        }
        createWeb(state);
        // Phone-as-controller: serve controller.html + the /aztv-relay queue on
        // the LAN so a phone on the same Wi-Fi can drive the TV. Starts with
        // the app; no-op when there is no LAN address (then the web UI shows a
        // short "unavailable" note instead of a QR).
        controlServer = new LocalControlServer();
        controlServer.start(getApplicationContext());
        hideSystemUi();
        handleDeepLink(getIntent());
    }

    /** aztv://play/<json> from a home-screen recommendation programme. */
    private void handleDeepLink(Intent intent) {
        if (intent == null || intent.getData() == null) return;
        Uri d = intent.getData();
        if (!"aztv".equals(d.getScheme())) return;
        java.util.List<String> seg = d.getPathSegments();
        if (seg.size() >= 2 && "play".equals(seg.get(0))) pendingChannel = Uri.decode(seg.get(1));
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleDeepLink(intent);
        deliverPendingChannel();
    }

    private void deliverPendingChannel() {
        if (pendingChannel == null || web == null) return;
        String ref = pendingChannel; pendingChannel = null;
        web.evaluateJavascript("if(window.AZ && AZ.openChannel) AZ.openChannel(" + JSONObject.quote(ref) + ")", null);
    }

    @SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    private void createWeb(Bundle state) {
        web = new WebView(this);
        web.setBackgroundColor(Color.rgb(15, 15, 18));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setAllowFileAccess(true);
        s.setAllowFileAccessFromFileURLs(true);
        s.setAllowUniversalAccessFromFileURLs(true);   // lets the UI call IPTV / Jellyfin servers directly
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setLoadWithOverviewMode(true);
        s.setUseWideViewPort(true);
        if (Build.VERSION.SDK_INT >= 21) s.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                deliverPendingChannel();
            }
            /* Android may kill the WebView's separate renderer process to free memory (likely while a channel plays).
               Unhandled, that takes the whole app down; instead rebuild the interface and keep the player running. */
            @Override public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                boolean crashed = Build.VERSION.SDK_INT >= 26 && detail != null && detail.didCrash();
                logProblem(MainActivity.this, crashed ? "WebView renderer crashed (recovered)" : "WebView renderer killed for memory (recovered)");
                if (view == web) {
                    frame.removeView(web);
                    web.destroy();
                    web = null;
                    createWeb(null);
                }
                return true;
            }
        });
        web.setWebChromeClient(new WebChromeClient());
        web.addJavascriptInterface(new Bridge(), "AZNative");
        web.setFocusable(true);
        web.setFocusableInTouchMode(true);
        frame.addView(web, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        web.loadUrl("file:///android_asset/web/index.html");
        web.requestFocus();
    }

    private void hideSystemUi() {
        frame.setSystemUiVisibility(View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                | View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) hideSystemUi();
    }

    @Override
    protected void onSaveInstanceState(Bundle out) {
        super.onSaveInstanceState(out);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        int code = e.getKeyCode();
        if (code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_ESCAPE) {
            if (e.getAction() == KeyEvent.ACTION_UP && web != null) web.evaluateJavascript("AZ.back()", null);
            return true;
        }
        // Remote OK / centre buttons arrive as DPAD_CENTER, which WebView does not turn into Enter everywhere.
        if (web != null && (code == KeyEvent.KEYCODE_DPAD_CENTER || code == KeyEvent.KEYCODE_BUTTON_A)) {
            KeyEvent enter = new KeyEvent(e.getDownTime(), e.getEventTime(), e.getAction(), KeyEvent.KEYCODE_ENTER,
                    e.getRepeatCount(), e.getMetaState());
            return web.dispatchKeyEvent(enter);
        }
        return super.dispatchKeyEvent(e);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQ_PLAY || web == null) return;
        JSONObject r = new JSONObject();
        try {
            r.put("posMs", data != null ? data.getLongExtra("posMs", 0) : 0);
            r.put("durMs", data != null ? data.getLongExtra("durMs", 0) : 0);
            r.put("index", data != null ? data.getIntExtra("index", 0) : 0);
        } catch (Exception ignored) { }
        web.evaluateJavascript("AZ.player.nativeClosed(" + JSONObject.quote(r.toString()) + ")", null);
        // Multiview hands back its last layout + channels so the web UI can restore them next time.
        try {
            String mv = data != null ? data.getStringExtra("mvLast") : null;
            if (mv != null) web.evaluateJavascript(
                    "try{if(window.AZ&&AZ.multiview&&AZ.multiview.saveLast)AZ.multiview.saveLast(JSON.parse(" + JSONObject.quote(mv) + "))}catch(e){}", null);
        } catch (Exception ignored) { }
        web.requestFocus();
    }

    @Override
    protected void onDestroy() {
        if (controlServer != null) controlServer.stop();
        if (web != null) web.destroy();
        super.onDestroy();
    }

    /** Methods the web UI can call as window.AZNative.* */
    class Bridge {
        @JavascriptInterface
        public void play(final String json) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    PlayerActivity.clearSubtitles();
                    // The payload carries the whole channel list (thousands of channels = megabytes): Android caps
                    // Intent extras at ~1 MB and crashes with TransactionTooLargeException, so hand it over in memory.
                    PlayerActivity.pending = json;
                    Intent i = new Intent(MainActivity.this, PlayerActivity.class);
                    startActivityForResult(i, REQ_PLAY);
                }
            });
        }

        @JavascriptInterface
        public void setSubtitles(String json) { PlayerActivity.setSubtitles(json); }

        @JavascriptInterface
        public void playDual(final String json) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    DualActivity.pending = json;
                    Intent i = new Intent(MainActivity.this, DualActivity.class);
                    startActivityForResult(i, REQ_PLAY);
                }
            });
        }

        /** Real multi-screen: the web UI already picked the channels and the layout
         *  (AZ.player.multi) and saved them as 'mvLast'; the native grid plays them. */
        @JavascriptInterface
        public void openMultiview(final String json) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    MultiviewActivity.pending = json;
                    Intent i = new Intent(MainActivity.this, MultiviewActivity.class);
                    startActivityForResult(i, REQ_PLAY);
                }
            });
        }

        @JavascriptInterface
        public void openExternal(final String url, final String title) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    Intent i = new Intent(Intent.ACTION_VIEW);
                    i.setDataAndType(Uri.parse(url), "video/*");
                    i.putExtra("title", title);
                    try {
                        startActivity(Intent.createChooser(i, title));
                    } catch (ActivityNotFoundException e) {
                        Toast.makeText(MainActivity.this, "لا يوجد مشغل خارجي مثبت", Toast.LENGTH_LONG).show();
                    }
                }
            });
        }

        /** The problems logged since the last call (crash traces, recovered WebView restarts), then clears them. */
        @JavascriptInterface
        public String lastProblems() {
            File f = new File(getFilesDir(), "crash.txt");
            if (!f.exists()) return "";
            try {
                byte[] b = new byte[(int) f.length()];
                java.io.FileInputStream in = new java.io.FileInputStream(f); int n = in.read(b); in.close();
                f.delete();
                return new String(b, 0, Math.max(n, 0), "UTF-8");
            } catch (Exception e) { return ""; }
        }

        @JavascriptInterface
        public String version() { return BuildConfig.VERSION_NAME; }

        /** Real base URL of the local phone-control server, e.g.
         *  "http://192.168.1.5:8080", or "" when it could not start (no LAN).
         *  The web UI appends /controller.html?s=CODE and draws the QR. */
        @JavascriptInterface
        public String controlUrl() {
            return controlServer != null ? controlServer.url() : "";
        }

        /** Phase 4: publish continue-watching + favourites as the launcher's
         *  AZ TV recommendations row (TvProvider preview channels). */
        @JavascriptInterface
        public void syncHomeChannels(final String json) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    try { HomeChannels.sync(MainActivity.this, new JSONArray(json)); }
                    catch (Exception e) { logProblem(MainActivity.this, "HomeChannels bad payload: " + e); }
                }
            });
        }

        @JavascriptInterface
        public void exit() {
            runOnUiThread(new Runnable() { @Override public void run() { finish(); } });
        }
    }
}
