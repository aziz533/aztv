package com.aztv.player;

import android.app.Activity;
import android.content.Context;
import android.os.Build;
import android.view.Surface;
import android.view.SurfaceView;
import android.view.View;
import android.view.WindowManager;

import androidx.media3.common.C;
import androidx.media3.common.ColorInfo;
import androidx.media3.common.Format;
import androidx.media3.common.MimeTypes;
import androidx.media3.common.TrackSelectionParameters;
import androidx.media3.common.Tracks;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.audio.AudioCapabilities;
import androidx.media3.ui.PlayerView;

import java.util.Locale;

/**
 * Phase 5 — the player: what is actually playing, in the best quality the
 * TV and the source allow. Everything here reads the real ExoPlayer
 * {@link Format}; nothing is taken from a title label, and anything the
 * format does not tell us is shown as "غير معروف", never guessed.
 *
 * <p>Dolby Atmos: the only form ExoPlayer can identify for certain is
 * E-AC-3 JOC (sample MIME {@code audio/eac3-joc}) — the JOC extension is
 * what carries the Atmos objects. Plain TrueHD is labelled "TrueHD" only:
 * a TrueHD stream may or may not carry Atmos, and the MIME type alone
 * cannot tell the two apart. When passthrough is on, the TrueHD bitstream
 * still reaches the receiver untouched, so Atmos plays even when the badge
 * cannot name it — the badge never claims more than the format proves.
 */
@UnstableApi
final class StreamQuality {
    private StreamQuality() { }

    // ---- detection from the real format ----

    /** Dolby Atmos, identified for certain: E-AC-3 JOC. */
    static boolean isAtmos(Format f) {
        if (f == null) return false;
        if (MimeTypes.AUDIO_E_AC3_JOC.equals(f.sampleMimeType)) return true;
        return f.codecs != null && f.codecs.toLowerCase(Locale.US).contains("atmos");
    }

    static boolean isTrueHd(Format f) {
        return f != null && MimeTypes.AUDIO_TRUEHD.equals(f.sampleMimeType);
    }

    /** Encoded surround that a receiver can take as a bitstream. */
    static boolean isEncodedSurround(Format f) {
        if (f == null || f.sampleMimeType == null) return false;
        String m = f.sampleMimeType;
        return MimeTypes.AUDIO_AC3.equals(m) || MimeTypes.AUDIO_E_AC3.equals(m)
                || MimeTypes.AUDIO_E_AC3_JOC.equals(m) || MimeTypes.AUDIO_TRUEHD.equals(m)
                || MimeTypes.AUDIO_DTS.equals(m) || MimeTypes.AUDIO_DTS_HD.equals(m);
    }

    /**
     * Can this device bitstream this audio format to a receiver (HDMI
     * ARC/eARC)? Asks the device's own AudioCapabilities; a TV without an
     * ARC receiver, or without the codec, answers no — then the player must
     * decode to PCM (or pick another track) instead of staying silent.
     */
    static boolean supportsPassthrough(Context ctx, Format f) {
        if (ctx == null || f == null || f.sampleMimeType == null) return false;
        try {
            int enc = MimeTypes.getEncoding(f.sampleMimeType, f.codecs);
            if (enc == C.ENCODING_INVALID) return false;
            return AudioCapabilities.getCapabilities(ctx).supportsEncoding(enc);
        } catch (Exception ignored) { return false; }
    }

    /** The AudioFormat encoding for a MIME type, or -1 when there is none. */
    static int audioEncoding(String mimeType, String codecs) {
        if (mimeType == null) return -1;
        try {
            int enc = MimeTypes.getEncoding(mimeType, codecs);
            return enc == C.ENCODING_INVALID ? -1 : enc;
        } catch (Exception ignored) { return -1; }
    }

    static String hdrLabel(Format v) {
        if (v == null) return "غير معروف";
        if (MimeTypes.VIDEO_DOLBY_VISION.equals(v.sampleMimeType)) return "Dolby Vision";
        if (v.colorInfo != null && ColorInfo.isTransferHdr(v.colorInfo)) {
            if (v.colorInfo.colorTransfer == C.COLOR_TRANSFER_ST2084) return "HDR10";
            if (v.colorInfo.colorTransfer == C.COLOR_TRANSFER_HLG) return "HLG";
            return "HDR";
        }
        return "SDR";
    }

    static String resLabel(Format v) {
        if (v == null || v.height <= 0) return "غير معروف";
        if (v.height >= 2000 || v.width >= 3840) return "4K";
        if (v.height <= 576) return "SD";
        return v.height + "p";
    }

    static String videoCodecLabel(String mime) {
        if (mime == null) return "غير معروف";
        if (MimeTypes.VIDEO_DOLBY_VISION.equals(mime)) return "Dolby Vision";
        if (MimeTypes.VIDEO_H265.equals(mime)) return "HEVC";
        if (MimeTypes.VIDEO_H264.equals(mime)) return "H.264";
        if (MimeTypes.VIDEO_AV1.equals(mime)) return "AV1";
        if (MimeTypes.VIDEO_VP9.equals(mime)) return "VP9";
        if (MimeTypes.VIDEO_VP8.equals(mime)) return "VP8";
        if (MimeTypes.VIDEO_MPEG.equals(mime)) return "MPEG";
        if (MimeTypes.VIDEO_MP4V.equals(mime)) return "MPEG-4";
        int slash = mime.indexOf('/');
        return slash >= 0 && slash + 1 < mime.length() ? mime.substring(slash + 1).toUpperCase(Locale.US) : mime;
    }

    static String audioCodecLabel(Format a) {
        if (a == null || a.sampleMimeType == null) return "غير معروف";
        if (isAtmos(a)) return "Dolby Atmos";
        if (isTrueHd(a)) return "TrueHD";
        String m = a.sampleMimeType;
        if (MimeTypes.AUDIO_E_AC3.equals(m)) return "Dolby Digital Plus";
        if (MimeTypes.AUDIO_AC3.equals(m)) return "Dolby Digital";
        if (MimeTypes.AUDIO_DTS_HD.equals(m)) return "DTS-HD";
        if (MimeTypes.AUDIO_DTS.equals(m)) return "DTS";
        if (MimeTypes.AUDIO_AAC.equals(m)) return "AAC";
        if (MimeTypes.AUDIO_OPUS.equals(m)) return "Opus";
        if (MimeTypes.AUDIO_VORBIS.equals(m)) return "Vorbis";
        if (MimeTypes.AUDIO_FLAC.equals(m)) return "FLAC";
        if (MimeTypes.AUDIO_MPEG.equals(m)) return "MP3";
        if (MimeTypes.AUDIO_RAW.equals(m)) return "PCM";
        int slash = m.indexOf('/');
        return slash >= 0 && slash + 1 < m.length() ? m.substring(slash + 1).toUpperCase(Locale.US) : m;
    }

    static String bitrateLabel(int bps) {
        if (bps <= 0) return "غير معروف";
        if (bps >= 1_000_000) return String.format(Locale.US, "%.1f Mbps", bps / 1_000_000f);
        if (bps >= 1000) return (bps / 1000) + " Kbps";
        return bps + " bps";
    }

    private static String fpsLabel(float fps) {
        return fps > 0 ? Math.round(fps) + "fps" : "غير معروف";
    }

    /**
     * The top-left badge: what is actually playing, line by line. `direct`
     * is true while the original file streams untouched (Jellyfin static
     * stream / live source) and false on the transcode fallback — a
     * transcode always loses Atmos, so the badge says so.
     */
    static String badgeText(Format v, Format a, boolean direct, boolean passthroughOn) {
        StringBuilder b = new StringBuilder();
        b.append(resLabel(v)).append("  •  ").append(hdrLabel(v)).append("  •  ").append(fpsLabel(v == null ? 0 : v.frameRate));
        b.append("\n").append(videoCodecLabel(v == null ? null : v.sampleMimeType))
                .append("  •  ").append(bitrateLabel(v == null ? 0 : v.bitrate));
        b.append("\n").append(audioCodecLabel(a));
        if (a != null && a.channelCount > 0) b.append(" ").append(a.channelCount).append("ch");
        b.append("  •  ").append(direct ? "مباشر" : "محوّل (بلا Atmos)");
        if (isAtmos(a)) b.append(passthroughOn ? "  •  تمرير" : "  •  فك ترميز");
        return b.toString();
    }

    // ---- picture quality: the setting really caps the chosen track ----

    /** "best": no cap. "balanced": 1080p / 8 Mbps. "data": 720p / 3 Mbps. */
    static void applyPictureQuality(ExoPlayer p, String quality) {
        if (p == null) return;
        TrackSelectionParameters.Builder b = p.getTrackSelectionParameters().buildUpon();
        if ("balanced".equals(quality)) {
            b.setMaxVideoSize(1920, 1080).setMaxVideoBitrate(8_000_000);
        } else if ("data".equals(quality)) {
            b.setMaxVideoSize(1280, 720).setMaxVideoBitrate(3_000_000);
        } else {
            b.clearVideoSizeConstraints().setMaxVideoBitrate(Integer.MAX_VALUE);
        }
        p.setTrackSelectionParameters(b.build());
    }

    // ---- best audio track: Atmos first, then quality, then Arabic ----

    private static boolean isArabic(Format f) {
        return f != null && f.language != null
                && (f.language.equalsIgnoreCase("ar") || f.language.toLowerCase(Locale.US).startsWith("ar"));
    }

    /**
     * Picks the best audio track from the ones actually offered, and applies
     * it only when it is not already the one playing. Order: an Atmos track
     * wins outright; then the highest bitrate; among tracks within 15% of
     * that bitrate, Arabic wins. When passthrough is on and the device can
     * bitstream a surround track, encoded surround outranks a PCM-decodable
     * track of the same quality; a TrueHD track on a device that cannot pass
     * it through is demoted hard — most TVs cannot decode TrueHD at all, so
     * picking it would mean silence.
     */
    static void selectBestAudio(ExoPlayer p, Context ctx, boolean passthroughOn) {
        if (p == null) return;
        try {
            Tracks tracks = p.getCurrentTracks();
            Tracks.Group bestGroup = null;
            int bestIndex = -1;
            Format bestFormat = null;
            int bestBitrate = -1;
            // First pass: the highest bitrate among supported audio tracks.
            for (Tracks.Group g : tracks.getGroups()) {
                if (g.getType() != C.TRACK_TYPE_AUDIO) continue;
                for (int i = 0; i < g.length; i++) {
                    if (!g.isTrackSupported(i)) continue;
                    Format f = g.getTrackFormat(i);
                    if (f.bitrate > bestBitrate) bestBitrate = f.bitrate;
                }
            }
            if (bestBitrate < 0) return;
            int floor = (int) (bestBitrate * 0.85);
            for (Tracks.Group g : tracks.getGroups()) {
                if (g.getType() != C.TRACK_TYPE_AUDIO) continue;
                for (int i = 0; i < g.length; i++) {
                    if (!g.isTrackSupported(i)) continue;
                    Format f = g.getTrackFormat(i);
                    if (f.bitrate < floor && !isAtmos(f)) continue;
                    if (isTrueHd(f) && !supportsPassthrough(ctx, f)) continue;   // silence on most TVs
                    if (bestFormat == null || score(f, ctx, passthroughOn) > score(bestFormat, ctx, passthroughOn)) {
                        bestGroup = g; bestIndex = i; bestFormat = f;
                    }
                }
            }
            if (bestGroup == null || bestFormat == null) return;
            if (bestGroup.isTrackSelected(bestIndex)) return;
            p.setTrackSelectionParameters(p.getTrackSelectionParameters().buildUpon()
                    .setOverrideForType(new androidx.media3.common.TrackSelectionOverride(bestGroup.getMediaTrackGroup(), bestIndex))
                    .build());
        } catch (Exception ignored) { /* never break playback for a preference */ }
    }

    private static long score(Format f, Context ctx, boolean passthroughOn) {
        long s = Math.max(0, f.bitrate);
        if (isAtmos(f)) s += 10_000_000L;
        if (passthroughOn && isEncodedSurround(f) && supportsPassthrough(ctx, f)) s += 500_000L;
        if (isArabic(f)) s += 50_000L;
        if (f.channelCount > 2) s += f.channelCount * 1000L;
        return s;
    }

    // ---- frame-rate matching ----

    /**
     * Asks the display to run at the video's own frame rate, where the
     * device allows it: API 30+ via the video surface (the recommended path
     * for video), API 21–29 via the window's preferred refresh rate.
     * Passing 0 restores the display default.
     */
    static void applyFrameRate(Activity activity, PlayerView view, float fps, boolean enabled) {
        if (activity == null || view == null) return;
        try {
            float rate = (enabled && fps > 0) ? fps : 0f;
            if (Build.VERSION.SDK_INT >= 30) {
                View surfaceView = view.getVideoSurfaceView();
                if (surfaceView instanceof SurfaceView) {
                    Surface surface = ((SurfaceView) surfaceView).getHolder().getSurface();
                    if (surface != null && surface.isValid()) {
                        surface.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT);
                    }
                }
            } else if (Build.VERSION.SDK_INT >= 21) {
                WindowManager.LayoutParams lp = activity.getWindow().getAttributes();
                lp.preferredRefreshRate = rate;
                activity.getWindow().setAttributes(lp);
            }
        } catch (Exception ignored) { /* not every TV honours the request */ }
    }
}
