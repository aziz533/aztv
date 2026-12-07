package com.aztv.player;

import android.graphics.Bitmap;
import android.os.Handler;
import android.os.Looper;
import android.view.TextureView;
import android.view.View;

/**
 * Finds how far apart two channels showing the same match are, from the pictures alone.
 *
 * Both channels carry the same match feed (same camera cuts and movement) under different graphics and commentary.
 * Ten times a second it takes a 48x27 grey thumbnail of each side-by-side picture. Each channel's average thumbnail
 * over the recording is subtracted (what only one channel shows all the time - its score box, logo - cancels out), and
 * the delay is the time shift at which the two picture sequences correlate best, refined to a fraction of a sample.
 */
final class AutoSync {
    interface Listener {
        void onProgress(int secondsLeft);
        /** lagSeconds > 0: the sound channel is behind (the picture must wait); < 0: the picture is behind. */
        void onResult(double lagSeconds, double confidence);
        void onFailed(String reason);
    }

    private static final int W = 48, H = 27, STEP_MS = 100;

    private final TextureView a, b;          // a = picture channel, b = sound channel
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Bitmap bmA = Bitmap.createBitmap(W, H, Bitmap.Config.ARGB_8888), bmB = Bitmap.createBitmap(W, H, Bitmap.Config.ARGB_8888);
    private final int[] px = new int[W * H];
    private float[][] fa, fb;                 // per sample: normalised 16x9 grey thumbnail of each picture
    private int n, total, maxLag;
    private long nextAt;
    private Listener listener;
    private boolean running;

    AutoSync(View pictureSurface, View soundSurface) {
        a = pictureSurface instanceof TextureView ? (TextureView) pictureSurface : null;
        b = soundSurface instanceof TextureView ? (TextureView) soundSurface : null;
    }

    boolean running() { return running; }

    /** Records `seconds` of both pictures and looks for a delay of up to ±maxLagSeconds. */
    void start(int seconds, int maxLagSeconds, Listener l) {
        stop();
        if (a == null || b == null) { l.onFailed("no-preview"); return; }
        listener = l;
        total = seconds * 1000 / STEP_MS;
        maxLag = maxLagSeconds * 1000 / STEP_MS;
        fa = new float[total][]; fb = new float[total][];
        n = 0;
        running = true;
        nextAt = android.os.SystemClock.uptimeMillis();
        handler.post(tick);
    }

    void stop() {
        running = false;
        generation++;
        handler.removeCallbacksAndMessages(null);
    }

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (!running) return;
            float[] ga = grab(a, bmA), gb = grab(b, bmB);
            if (ga == null || gb == null) { running = false; listener.onFailed("no-frame"); return; }
            fa[n] = ga; fb[n] = gb; n++;
            if (n % 10 == 0) listener.onProgress((total - n) * STEP_MS / 1000);
            if (n >= total) {
                running = false;
                final int gen = generation;
                // ~100 million multiply-adds: off the main thread so the remote stays responsive
                new Thread(new Runnable() { @Override public void run() { finish(gen); } }, "AutoSync").start();
                return;
            }
            nextAt += STEP_MS;
            handler.postAtTime(this, nextAt);
        }
    };

    /** 48x27 grab -> 16x9 grey grid, zero mean / unit length (so brightness and contrast differences do not matter). */
    private float[] grab(TextureView v, Bitmap bm) {
        if (!v.isAvailable()) return null;
        try { v.getBitmap(bm); } catch (Exception e) { return null; }
        bm.getPixels(px, 0, W, 0, 0, W, H);
        float[] g = new float[W * H];
        for (int i = 0; i < g.length; i++) {
            int c = px[i];
            g[i] = ((c >> 16) & 255) * 0.299f + ((c >> 8) & 255) * 0.587f + (c & 255) * 0.114f;
        }
        double m = 0; for (float f : g) m += f; m /= g.length;
        for (int i = 0; i < g.length; i++) g[i] = (float) (g[i] - m);
        return g;
    }

    private static float dot(float[] x, float[] y) { float s = 0; for (int i = 0; i < x.length; i++) s += x[i] * y[i]; return s; }

    private float[][] da, db;

    /**
     * Each thumbnail minus that channel's average thumbnail over the recording. What stays still on one channel only
     * (its score box, logo, letterbox) cancels out; what changes with the match (camera moves, cuts) remains.
     */
    private static float[][] centred(float[][] f) {
        int k = f[0].length;
        float[] mean = new float[k];
        for (float[] x : f) for (int j = 0; j < k; j++) mean[j] += x[j];
        for (int j = 0; j < k; j++) mean[j] /= f.length;
        float[][] d = new float[f.length][];
        for (int i = 0; i < f.length; i++) {
            float[] x = new float[k];
            for (int j = 0; j < k; j++) x[j] = f[i][j] - mean[j];
            d[i] = x;
        }
        return d;
    }

    /** Correlation of the two motion fields when the sound channel is shifted by lag samples. */
    private double score(int lag, int minOverlap) {
        int from = Math.max(0, -lag), to = Math.min(total, total - lag);
        if (to - from < minOverlap) return -2;
        double s = 0, na = 0, nb = 0;
        for (int i = from; i < to; i++) {
            float[] x = da[i], y = db[i + lag];
            s += dot(x, y); na += dot(x, x); nb += dot(y, y);
        }
        return na <= 0 || nb <= 0 ? -2 : s / Math.sqrt(na * nb);
    }

    private volatile int generation = 0;

    private void post(final int gen, final Runnable r) {
        handler.post(new Runnable() { @Override public void run() { if (gen == generation) r.run(); } });
    }

    private void finish(final int gen) {
        da = centred(fa); db = centred(fb);
        int minOverlap = Math.max(60, total - maxLag);
        double[] sc = new double[2 * maxLag + 1];
        int best = 0; double bestV = -2;
        for (int lag = -maxLag; lag <= maxLag; lag++) {
            double v = score(lag, minOverlap);
            sc[lag + maxLag] = v;
            if (v > bestV) { bestV = v; best = lag; }
        }
        double second = -2;
        for (int lag = -maxLag; lag <= maxLag; lag++) if (Math.abs(lag - best) > 20) second = Math.max(second, sc[lag + maxLag]);
        double frac = 0;
        int i = best + maxLag;
        if (i > 0 && i < sc.length - 1) {
            double l = sc[i - 1], c = sc[i], r = sc[i + 1], den = l - 2 * c + r;
            if (den < 0) frac = Math.max(-0.5, Math.min(0.5, 0.5 * (l - r) / den));
        }
        double lagSec = (best + frac) * STEP_MS / 1000.0;
        android.util.Log.i("AZDual", "match best=" + bestV + " lag=" + lagSec + " second=" + second);
        // the right shift makes the two pictures clearly more alike than any other shift
        final double lagF = lagSec, bestF = bestV;
        if (bestV < 0.3 || bestV - Math.max(0, second) < 0.1) { post(gen, new Runnable() { @Override public void run() { listener.onFailed("weak"); } }); return; }
        post(gen, new Runnable() { @Override public void run() { listener.onResult(lagF, bestF); } });
    }
}
