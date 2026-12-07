package com.aztv.player;

import android.content.Context;
import android.net.Uri;

import androidx.media3.common.MediaItem;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.datasource.DefaultHttpDataSource;
import androidx.media3.exoplayer.DefaultLoadControl;
import androidx.media3.exoplayer.DefaultRenderersFactory;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.mediacodec.MediaCodecInfo;
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import androidx.media3.common.MimeTypes;
import androidx.media3.exoplayer.Renderer;
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer;
import androidx.media3.exoplayer.video.VideoRendererEventListener;
import android.os.Handler;

import java.util.ArrayList;
import java.util.List;

/** Builds the ExoPlayers used by the full-screen and two-channel players. */
@UnstableApi
final class Players {
    static final String UA = "VLC/3.0.24 LibVLC/3.0.24";

    private Players() { }

    /**
     * The player keeps its buffer in app memory. ExoPlayer's default lets a video buffer grow past 100 MB,
     * which (twice over in two-channel mode, next to the WebView) gets the app killed on TVs with little RAM.
     * The cap only limits how far ahead it reads; picture and sound quality are unchanged.
     */
    static ExoPlayer build(Context c, int bufferMb) { return build(c, bufferMb, false, false); }

    /**
     * Video decoders in software first. Many TVs (e.g. Skyworth) have a single hardware decoder for HEVC/H.264, so a
     * second picture on screen fails; the CPU decoder is enough for the small side-by-side preview.
     */
    static final MediaCodecSelector SOFTWARE_VIDEO_FIRST = new MediaCodecSelector() {
        @Override public List<MediaCodecInfo> getDecoderInfos(String mime, boolean secure, boolean tunneling)
                throws androidx.media3.exoplayer.mediacodec.MediaCodecUtil.DecoderQueryException {
            List<MediaCodecInfo> all = MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunneling);
            if (!MimeTypes.isVideo(mime)) return all;
            List<MediaCodecInfo> sw = new ArrayList<>(), hw = new ArrayList<>();
            for (MediaCodecInfo i : all) (i.softwareOnly ? sw : hw).add(i);
            sw.addAll(hw);
            return sw;
        }
    };

    /**
     * fixedSpeed: always play at exactly 1x. ExoPlayer otherwise nudges a live stream's speed to keep a set distance from
     * the live edge, which slowly undoes the delays the two-channel screen adds to line its channels up.
     */
    static ExoPlayer build(Context c, int bufferMb, boolean softwareVideo, boolean fixedSpeed) {
        return build(c, bufferMb, softwareVideo, fixedSpeed, false);
    }

    /** Hardware video decoders first: only they hand HDR10 / Dolby Vision to the TV (software decoding looks washed out). */
    static final MediaCodecSelector HARDWARE_VIDEO_FIRST = new MediaCodecSelector() {
        @Override public List<MediaCodecInfo> getDecoderInfos(String mime, boolean secure, boolean tunneling)
                throws androidx.media3.exoplayer.mediacodec.MediaCodecUtil.DecoderQueryException {
            List<MediaCodecInfo> all = MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunneling);
            if (!MimeTypes.isVideo(mime)) return all;
            List<MediaCodecInfo> sw = new ArrayList<>(), hw = new ArrayList<>();
            for (MediaCodecInfo i : all) (i.softwareOnly ? sw : hw).add(i);
            hw.addAll(sw);
            return hw;
        }
    };

    static boolean isSoftwareDecoder(String name) {
        String n = name == null ? "" : name.toLowerCase(java.util.Locale.US);
        return n.startsWith("omx.google.") || n.startsWith("c2.android.") || n.startsWith("c2.google.") || n.contains("ffmpeg") || n.contains(".sw.");
    }

    /**
     * newDecoderPerSurface: the video decoder is created again whenever the picture moves to another view, instead of
     * redirecting the old one. A decoder that started on a TextureView (the side-by-side preview) stays in the GPU path
     * on many TV chips, so the TV never sees HDR / Dolby Vision even after the picture moves to the full-screen
     * SurfaceView. A fresh decoder on the SurfaceView gets the TV's video plane, exactly like a single channel.
     */
    static ExoPlayer build(Context c, int bufferMb, boolean softwareVideo, boolean fixedSpeed, final boolean newDecoderPerSurface) {
        DefaultHttpDataSource.Factory http = new DefaultHttpDataSource.Factory()
                .setUserAgent(UA)
                .setAllowCrossProtocolRedirects(true)
                .setConnectTimeoutMs(15000)
                .setReadTimeoutMs(30000);
        DefaultRenderersFactory renderers = new DefaultRenderersFactory(c) {
            @Override protected void buildVideoRenderers(Context ctx, int mode, MediaCodecSelector selector, boolean fallback,
                    Handler handler, VideoRendererEventListener events, long joiningMs, ArrayList<Renderer> out) {
                if (!newDecoderPerSurface) { super.buildVideoRenderers(ctx, mode, selector, fallback, handler, events, joiningMs, out); return; }
                out.add(new MediaCodecVideoRenderer(ctx, getCodecAdapterFactory(), selector, joiningMs, fallback, handler, events, 50) {
                    @Override protected boolean codecNeedsSetOutputSurfaceWorkaround(String name) { return true; }
                });
            }
        }
                .setEnableDecoderFallback(true)
                .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER);
        renderers.setMediaCodecSelector(softwareVideo ? SOFTWARE_VIDEO_FIRST : HARDWARE_VIDEO_FIRST);
        DefaultLoadControl load = new DefaultLoadControl.Builder()
                .setBufferDurationsMs(15000, 40000, 2500, 5000)
                .setTargetBufferBytes(bufferMb * 1024 * 1024)
                .setPrioritizeTimeOverSizeThresholds(false)
                .build();
        ExoPlayer.Builder b = new ExoPlayer.Builder(c, renderers);
        if (fixedSpeed) b.setLivePlaybackSpeedControl(new androidx.media3.exoplayer.DefaultLivePlaybackSpeedControl.Builder()
                .setFallbackMinPlaybackSpeed(1f).setFallbackMaxPlaybackSpeed(1f).setMaxLiveOffsetErrorMsForUnitSpeed(Long.MAX_VALUE / 4).build());
        return b
                .setMediaSourceFactory(new DefaultMediaSourceFactory(http))
                .setLoadControl(load)
                .setSeekBackIncrementMs(10000)
                .setSeekForwardIncrementMs(10000)
                .build();
    }

    static MediaItem item(String url, boolean live) { return item(url, live, false); }

    static MediaItem item(String url, boolean live, boolean fixedSpeed) {
        MediaItem.Builder b = new MediaItem.Builder().setUri(Uri.parse(url));
        /* Phase 5: tell ExoPlayer the container when the URL names it, so it
           does not have to sniff — and so an unsupported container fails
           fast with a clear error instead of a black screen. Containers
           ExoPlayer has no extractor for (AVI, WMV, RMVB…) still fail; the
           caller then tries the next alternate URL. */
        String u = url.toLowerCase(java.util.Locale.US);
        if (u.contains(".m3u8")) b.setMimeType(MimeTypes.APPLICATION_M3U8);
        else if (u.contains(".mpd")) b.setMimeType(MimeTypes.APPLICATION_MPD);
        else if (u.contains(".mkv")) b.setMimeType(MimeTypes.VIDEO_MATROSKA);
        else if (u.contains(".webm")) b.setMimeType(MimeTypes.VIDEO_WEBM);
        else if (u.contains(".mp4") || u.contains(".m4v") || u.contains(".mov")) b.setMimeType(MimeTypes.VIDEO_MP4);
        else if (u.contains(".ts") || u.contains(".m2ts")) b.setMimeType(MimeTypes.VIDEO_MP2T);
        else if (u.contains(".flv")) b.setMimeType(MimeTypes.VIDEO_FLV);
        else if (u.contains(".mp3")) b.setMimeType(MimeTypes.AUDIO_MPEG);
        else if (u.contains(".flac")) b.setMimeType(MimeTypes.AUDIO_FLAC);
        else if (u.contains(".ogg") || u.contains(".opus")) b.setMimeType(MimeTypes.AUDIO_OPUS);
        if (live && fixedSpeed) b.setLiveConfiguration(new MediaItem.LiveConfiguration.Builder().setMinPlaybackSpeed(1f).setMaxPlaybackSpeed(1f).build());
        else if (live) b.setLiveConfiguration(new MediaItem.LiveConfiguration.Builder().setTargetOffsetMs(8000).build());
        return b.build();
    }

    static boolean isDecoderError(PlaybackException e) {
        int c = e.errorCode;
        return c == PlaybackException.ERROR_CODE_DECODER_INIT_FAILED || c == PlaybackException.ERROR_CODE_DECODER_QUERY_FAILED
                || c == PlaybackException.ERROR_CODE_DECODING_FAILED || c == PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES;
    }

    /** Wait before reconnect attempt n (1-based): the provider can keep counting the old connection for a few seconds. */
    static long retryDelay(int attempt) { return Math.min(3500L + (attempt - 1) * 2500L, 12000L); }
}
