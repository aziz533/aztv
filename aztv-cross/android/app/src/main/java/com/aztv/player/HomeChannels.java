package com.aztv.player;

import android.content.ComponentName;
import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.media.tv.TvContract;
import android.net.Uri;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

/** Publishes AZ TV's continue-watching + favourites as an Android TV
 *  home-screen preview channel (TvProvider), so the launcher shows an
 *  "AZ TV — متابعة المشاهدة" row. Needs API 26+ and WRITE_EPG_DATA.
 *  Best-effort: every failure is swallowed and logged — the app must never
 *  crash because the launcher refused a row. Tapping a programme opens the
 *  app through the aztv://play/<json> deep link handled by MainActivity. */
public final class HomeChannels {
    private HomeChannels() { }

    /** programs: [{title, poster, id, kind}] — kind "channel" (live) or "vod".
     *  The id is a JSON string the web UI builds (see AZ.syncHomeChannels):
     *  {t:'ch', id}, {t:'jf', id} or {t:'x', title, open}. */
    public static void sync(Context ctx, JSONArray programs) {
        if (Build.VERSION.SDK_INT < 26 || programs == null || ctx == null) return;
        try {
            ContentResolver cr = ctx.getContentResolver();
            String inputId = TvContract.buildInputId(new ComponentName(ctx, MainActivity.class));
            Uri channelsUri = TvContract.Channels.CONTENT_URI;
            String sel = TvContract.Channels.COLUMN_INPUT_ID + "=? AND " + TvContract.Channels.COLUMN_TYPE + "=?";
            String[] args = { inputId, String.valueOf(TvContract.Channels.TYPE_PREVIEW) };
            /* Rebuild the row on every sync: drop our old preview channels
               (and their programmes) first, so stale items never linger. */
            Cursor c = null;
            try {
                c = cr.query(channelsUri, new String[]{TvContract.Channels._ID}, sel, args, null);
                while (c != null && c.moveToNext()) {
                    long id = c.getLong(0);
                    cr.delete(TvContract.buildProgramsUriForChannel(id), null, null);
                    cr.delete(TvContract.buildChannelUri(id), null, null);
                }
            } finally { if (c != null) c.close(); }
            if (programs.length() == 0) return;
            ContentValues ch = new ContentValues();
            ch.put(TvContract.Channels.COLUMN_INPUT_ID, inputId);
            ch.put(TvContract.Channels.COLUMN_DISPLAY_NAME, "AZ TV — متابعة المشاهدة");
            ch.put(TvContract.Channels.COLUMN_TYPE, TvContract.Channels.TYPE_PREVIEW);
            ch.put(TvContract.Channels.COLUMN_APP_LINK_INTENT_URI, launcherIntent(ctx));
            Uri channelUri = cr.insert(channelsUri, ch);
            if (channelUri == null) return;
            long channelId = ContentUris.parseId(channelUri);
            Uri programsUri = TvContract.buildProgramsUriForChannel(channelId);
            for (int i = 0; i < programs.length(); i++) {
                JSONObject p = programs.optJSONObject(i);
                if (p == null) continue;
                ContentValues pv = new ContentValues();
                pv.put(TvContract.PreviewPrograms.COLUMN_CHANNEL_ID, channelId);
                pv.put(TvContract.PreviewPrograms.COLUMN_TITLE, p.optString("title", "AZ TV"));
                pv.put(TvContract.PreviewPrograms.COLUMN_TYPE,
                        "vod".equals(p.optString("kind")) ? TvContract.PreviewPrograms.TYPE_MOVIE
                                : TvContract.PreviewPrograms.TYPE_TV_EPISODE);
                if (p.has("poster") && p.optString("poster").length() > 0)
                    pv.put(TvContract.PreviewPrograms.COLUMN_POSTER_ART_URI, p.optString("poster"));
                pv.put(TvContract.PreviewPrograms.COLUMN_INTENT_URI, playIntent(ctx, p.optString("id", "")));
                pv.put(TvContract.PreviewPrograms.COLUMN_INTERNAL_PROVIDER_ID, p.optString("id", ""));
                pv.put(TvContract.PreviewPrograms.COLUMN_START_TIME_UTC_MILLIS, System.currentTimeMillis());
                pv.put(TvContract.PreviewPrograms.COLUMN_DURATION_MILLIS, 3600000L);
                cr.insert(programsUri, pv);
            }
        } catch (Exception e) {
            MainActivity.logProblem(ctx, "HomeChannels sync failed: " + e);
        }
    }

    private static String launcherIntent(Context ctx) {
        Intent i = new Intent(Intent.ACTION_MAIN).setClass(ctx, MainActivity.class);
        return i.toUri(Intent.URI_INTENT_SCHEME);
    }

    /** Deep link back into the app: aztv://play/<url-encoded json>. */
    private static String playIntent(Context ctx, String id) {
        Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse("aztv://play/" + Uri.encode(id)))
                .setClass(ctx, MainActivity.class);
        return i.toUri(Intent.URI_INTENT_SCHEME);
    }
}
