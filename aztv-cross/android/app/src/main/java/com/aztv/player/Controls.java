package com.aztv.player;

import android.app.Activity;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * The on-screen control bar at the bottom of the player: a title, a details line and a row of
 * remote-friendly buttons (D-pad left/right moves between them, OK presses). Hides itself after a few seconds.
 */
class Controls {
    static final int YELLOW = Color.rgb(255, 219, 0), CREAM = Color.rgb(242, 235, 219);
    private static final int HIDE_MS = 8000;

    final LinearLayout root;
    final TextView title, details;
    private LinearLayout row;
    private final java.util.List<LinearLayout> rows = new java.util.ArrayList<>();
    private final Activity a;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable hide = new Runnable() { @Override public void run() { hide(); } };
    private Runnable onHide;
    private View last;   // the button focused when the bar last closed, focused again when it reopens

    Controls(Activity a, FrameLayout parent) {
        this.a = a;
        root = new LinearLayout(a);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
        GradientDrawable bg = new GradientDrawable(GradientDrawable.Orientation.BOTTOM_TOP,
                new int[]{Color.argb(235, 0, 0, 0), Color.argb(170, 0, 0, 0), Color.argb(0, 0, 0, 0)});
        root.setBackground(bg);
        root.setPadding(dp(48), dp(40), dp(48), dp(26));

        title = text(26, CREAM);
        root.addView(title);
        details = text(17, Color.rgb(200, 195, 185));
        details.setPadding(0, dp(2), 0, dp(14));
        root.addView(details);

        newRow();

        parent.addView(root, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));
        root.setVisibility(View.GONE);
    }

    /** Starts another row of buttons under the current one. */
    void newRow() {
        row = new LinearLayout(a);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        if (!rows.isEmpty()) lp.topMargin = dp(12);
        root.addView(row, lp);
        rows.add(row);
    }

    private int dp(int v) { return (int) (v * a.getResources().getDisplayMetrics().density); }

    private TextView text(int sp, int color) {
        TextView t = new TextView(a);
        t.setTextColor(color);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setGravity(Gravity.RIGHT);
        t.setTextDirection(View.TEXT_DIRECTION_RTL);
        return t;
    }

    Button button(String label, final Runnable action) {
        Button b = new Button(a);
        b.setText(label);
        b.setAllCaps(false);
        b.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setTextColor(new ColorStateList(new int[][]{{android.R.attr.state_focused}, {}}, new int[]{Color.rgb(20, 20, 24), CREAM}));
        GradientDrawable on = new GradientDrawable(); on.setColor(YELLOW); on.setCornerRadius(dp(10));
        GradientDrawable off = new GradientDrawable(); off.setColor(Color.argb(60, 255, 255, 255)); off.setCornerRadius(dp(10));
        StateListDrawable s = new StateListDrawable();
        s.addState(new int[]{android.R.attr.state_focused}, on);
        s.addState(new int[]{}, off);
        b.setBackground(s);
        b.setStateListAnimator(null);
        b.setPadding(dp(22), dp(10), dp(22), dp(10));
        b.setMinHeight(0); b.setMinimumHeight(0); b.setMinWidth(0); b.setMinimumWidth(0);
        b.setFocusable(true);
        b.setOnFocusChangeListener(new View.OnFocusChangeListener() { @Override public void onFocusChange(View v, boolean has) { if (has) last = v; } });
        b.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { action.run(); bump(); } });
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.setMarginStart(dp(12));
        row.addView(b, lp);
        return b;
    }

    void onHide(Runnable r) { onHide = r; }

    boolean visible() { return root.getVisibility() == View.VISIBLE; }

    /** Shows the bar and focuses the given button (or keeps the focused one). */
    void show(View focus) {
        boolean was = visible();
        root.setVisibility(View.VISIBLE);
        if (!was || !root.hasFocus()) {
            View f = last != null && last.getVisibility() == View.VISIBLE ? last : focus;
            if (f != null) f.requestFocus();
        }
        else if (!root.hasFocus() && rows.get(0).getChildCount() > 0) rows.get(0).getChildAt(0).requestFocus();
        bump();
    }

    /** Restarts the auto-hide timer. */
    void bump() {
        handler.removeCallbacks(hide);
        handler.postDelayed(hide, HIDE_MS);
    }

    void hide() {
        handler.removeCallbacks(hide);
        if (!visible()) return;
        root.setVisibility(View.GONE);
        if (onHide != null) onHide.run();
    }

    void release() { handler.removeCallbacksAndMessages(null); }

}
