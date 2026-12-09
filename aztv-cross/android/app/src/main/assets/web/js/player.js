/* Playback. Android hands the stream to the native ExoPlayer screen (it can send the VLC User-Agent that some
   IPTV servers require); LG webOS and browsers use the TV's own <video> element. */
AZ.player = (function () {
  var cur = null;            // {url, title, sub, live, list, index, progress, jfId, startAt}
  var osdTimer = null, saveTimer = null, retried = false, nativeOpen = false;
  var video = null, returnFocus = null, cues = null, subToken = 0;

  /* Arabic subtitles: load the first file that works and show it (web) or hand it to the Android player. */
  function loadSubs(opts) {
    cues = null; setSub('');
    var my = ++subToken;
    if (opts.live || !opts.subs || !AZ.subs || !AZ.subs.enabled()) return;
    AZ.subs.load(opts.subs).then(function (c) {
      if (my !== subToken) return;
      cues = c && c.length ? c : null;
      if (AZ.platform === 'android' && window.AZNative.setSubtitles) window.AZNative.setSubtitles(JSON.stringify(cues || []));
      else if (!cues && cur) AZ.toast('لا توجد ترجمة عربية لهذا العنوان');
    }).catch(function () { if (AZ.platform === 'android' && window.AZNative.setSubtitles) window.AZNative.setSubtitles('[]'); });
  }
  function setSub(t) { var n = $('#pl-subs'); if (n && n.textContent !== t) n.textContent = t; }

  function refocus() {
    setTimeout(function () {
      var ae = document.activeElement;
      if (ae && ae.classList && ae.classList.contains('f') && document.body.contains(ae)) return;
      var visibleScreen = $all('#screen > .screen-node').filter(function (n) { return n.style.display !== 'none'; }).pop();
      AZ.nav.restore(returnFocus, visibleScreen);
    }, 0);
  }

  /* ---------- Phase 5 — the quality badge (top-left) ----------
     Web: resolution comes from the <video> element itself (what is really
     on screen); frame rate, codecs, HDR range, bitrate and Atmos come from
     the Jellyfin stream data (cur.jfStreams) when the item has it. For live
     IPTV there is no such data, so those fields honestly read "غير معروف".
     Dropped frames come from getVideoPlaybackQuality() — a real count of
     frames the TV failed to show. Android native playback shows its own
     badge from the ExoPlayer Format instead (PlayerActivity). */
  var badgeTimer = null, badgeShownFor = null, badgeWanted = false;
  function badgeText() {
    if (!video || !cur) return '';
    var w = video.videoWidth || 0, h = video.videoHeight || 0;
    var res = h >= 2000 || w >= 3840 ? '4K' : h > 0 ? (h <= 576 ? 'SD' : h + 'p') : 'غير معروف';
    var s = cur.jfStreams || null;
    var hdr = 'غير معروف';
    if (s && s.range) {
      var r = String(s.range).toLowerCase();
      hdr = r.indexOf('dolby') >= 0 ? 'Dolby Vision' : r.indexOf('hdr10') >= 0 ? 'HDR10' : r.indexOf('hlg') >= 0 ? 'HLG' : r.indexOf('sdr') >= 0 ? 'SDR' : s.range;
    }
    var fps = s && s.frameRate ? Math.round(s.frameRate) + 'fps' : 'غير معروف';
    var vcodec = s && s.vCodec ? s.vCodec.toUpperCase() : 'غير معروف';
    var br = s && s.bitRate ? (s.bitRate >= 1000000 ? (s.bitRate / 1000000).toFixed(1) + ' Mbps' : Math.round(s.bitRate / 1000) + ' Kbps') : 'غير معروف';
    var acodec = 'غير معروف';
    if (s && s.audio) acodec = s.audio.atmos ? 'Dolby Atmos' : s.audio.codec ? s.audio.codec.toUpperCase() : 'غير معروف';
    var direct = cur.jfDirect === false ? 'محوّل (بلا Atmos)' : 'مباشر';
    var lines = res + '  •  ' + hdr + '  •  ' + fps + '\n' + vcodec + '  •  ' + br + '\n' + acodec + '  •  ' + direct;
    try {
      var q = video.getVideoPlaybackQuality ? video.getVideoPlaybackQuality() : null;
      if (q && q.droppedVideoFrames > 0) lines += '\nإطارات مُسقطة: ' + q.droppedVideoFrames;
    } catch (e) { }
    return lines;
  }
  function renderBadge() { var n = $('#pl-badge'); if (n) n.textContent = badgeText(); }
  function showBadge(ms) {
    renderBadge();
    var n = $('#pl-badge'); if (!n) return;
    n.classList.remove('hidden');
    badgeWanted = true;
    clearTimeout(badgeTimer);
    badgeTimer = setTimeout(function () { n.classList.add('hidden'); badgeWanted = false; }, ms || 6000);
  }
  function hideBadge() { var n = $('#pl-badge'); if (n) n.classList.add('hidden'); clearTimeout(badgeTimer); badgeWanted = false; }
  /* The badge follows the menu bar, not the other way round: when the OSD
     hides, the badge hides with it (same moment); when the OSD shows again
     while the badge is still wanted for this content, it comes back with it.
     The badge's own 6 s timer still ends it on its own (badgeWanted=false),
     so it is never resurrected after its time is up. */
  function hideBadgeWithOsd() { var n = $('#pl-badge'); if (n) n.classList.add('hidden'); clearTimeout(badgeTimer); }
  function toggleBadge() { var n = $('#pl-badge'); if (n && n.classList.contains('hidden')) showBadge(); else hideBadge(); }

  /* Live alternate: the other live format (Xtream serves the same channel
     as .ts and as .m3u8). When one container will not play on this TV, the
     other often will. Returns null for URLs with no such twin. */
  function liveAltUrl(url) {
    if (!url) return null;
    if (/\.m3u8(\?|$)/i.test(url)) return url.replace(/\.m3u8/i, '.ts');
    if (/\.ts(\?|$)/i.test(url)) return url.replace(/\.ts/i, '.m3u8');
    return null;
  }
  var altIndex = 0;
  function tryAlternate() {
    if (!cur || !cur.alternates || altIndex >= cur.alternates.length) return false;
    var u = cur.alternates[altIndex++];
    cur.jfDirect = false;   /* an alternate is never the untouched original */
    msg('الصيغة غير مدعومة — جارِ تجربة بديل…');
    show('#pl-spin', true);
    video.src = u; video.load(); safePlay();
    return true;
  }

  function show(id, on) { var n = $(id); if (on) n.classList.remove('hidden'); else n.classList.add('hidden'); }
  function msg(text) { $('#pl-msg').textContent = text || ''; show('#pl-msg', !!text); }

  /* Phase 7 fix (found while wiring Dual Audio): safePlay() was called in
     seven places but defined nowhere — any web playback threw a
     ReferenceError at the first play() call. It plays the main <video> and
     swallows the promise rejection browsers throw when play() races a
     load/pause; the dual-audio helpers below use the same pattern. */
  function safePlay() {
    if (!video) return;
    try { var p = video.play(); if (p && p.catch) p.catch(function () { }); } catch (e) { }
  }

  function osd(forceMs) {
    show('#pl-osd', true);
    if (badgeWanted && badgeShownFor === cur) showBadge();
    clearTimeout(osdTimer);
    osdTimer = setTimeout(function () { if (video && !video.paused) { show('#pl-osd', false); hideBadgeWithOsd(); } }, forceMs || 4000);
  }

  function renderOsd() {
    if (!cur) return;
    $('#pl-title').textContent = cur.title || '';
    $('#pl-sub').textContent = cur.sub || '';
    var live = cur.live;
    $('.pl-bar').style.visibility = live ? 'hidden' : '';
    $('.pl-times').style.visibility = live ? 'hidden' : '';
    $('#pl-hint').textContent = live ? '▲ ▼ لتغيير القناة  •  الأخضر: شاشة متعددة  •  الأصفر: صوت ثانٍ  •  رجوع للخروج' : 'OK إيقاف/تشغيل  •  ◀ ▶ تقديم وترجيع 10 ث  •  رجوع للخروج';
  }

  /* Skip-intro / skip-credits pill (Phase 3, web player only; Phase 4: real
     positions when the Jellyfin server knows them). `segments` is filled
     from Jellyfin chapters (or the Intro Skipper plugin) when the item
     plays; without segments the pill keeps its documented fixed-time
     shortcut (intro = 1:25, credits = last 90 s). Xtream VOD has no chapter
     data at all, so it always uses the fallback. It is off in Settings. */
  var introSkipped = false, segments = null;
  function loadSegments() {
    segments = null;
    if (!cur || cur.live || !cur.jfId || !AZ.jf || !AZ.jf.chapters) return;
    AZ.jf.chapters(cur.jfId).then(function (s) { if (cur && cur.jfId) segments = s; }).catch(function () { });
  }
  function updateSkipPill() {
    var pill = $('#pl-skip');
    if (!pill) return;
    var s = AZ.store.settings();
    if (!cur || cur.live || !s.skipIntro || !video) { pill.classList.add('hidden'); return; }
    var d = video.duration || 0, t = video.currentTime || 0;
    if (!d || !isFinite(d)) { pill.classList.add('hidden'); return; }
    var introEnd = segments && segments.introEnd ? segments.introEnd : 85;
    var creditsAt = segments && segments.creditsStart ? segments.creditsStart : d - 90;
    if (!introSkipped && t >= 5 && t < introEnd) {
      pill.textContent = '⏭ تخطي المقدمة — الزر الأخضر';
      pill.classList.remove('hidden');
    } else if (t >= creditsAt && d - t > 5) {
      pill.textContent = '⏭ تخطي النهاية — الزر الأصفر';
      pill.classList.remove('hidden');
    } else pill.classList.add('hidden');
  }

  function tick() {
    if (!video || !cur || cur.live) return;
    var d = video.duration || 0, t = video.currentTime || 0;
    $('#pl-fill').style.width = d ? (t / d * 100) + '%' : '0';
    $('#pl-cur').textContent = AZ.fmtTime(t);
    $('#pl-dur').textContent = d && isFinite(d) ? AZ.fmtTime(d) : '';
    updateSkipPill();
  }

  /* Live rewind: seek inside the buffered window when the stream allows it
     (HLS windows do; plain MPEG-TS usually does not — then nothing happens). */
  function seekLive(delta) {
    if (!video) return;
    try {
      var s = video.seekable;
      if (s && s.length) {
        var t = Math.max(s.start(0), Math.min((video.currentTime || 0) + delta, s.end(s.length - 1) - 2));
        video.currentTime = t;
      } else if (video.duration && isFinite(video.duration)) {
        video.currentTime = Math.max(0, Math.min((video.currentTime || 0) + delta, video.duration - 2));
      }
    } catch (e) { }
    osd();
  }

  function saveProgress(pos, dur) {
    if (!cur || cur.live) return;
    var tr = cur.trakt || (cur.progress && cur.progress.trakt);
    if (tr && AZ.trakt && dur) AZ.trakt.scrobble('stop', tr, pos / dur * 100);
    if (!cur.progress) return;
    var e = {};
    Object.keys(cur.progress).forEach(function (k) { e[k] = cur.progress[k]; });
    e.pos = pos; e.dur = dur;
    AZ.store.saveProgress(e);
    if (cur.jfId) AZ.jf.reportStopped(cur.jfId, pos);
  }

  function startWeb() {
    video = $('#video');
    introSkipped = false;
    retried = false;
    altIndex = 0; badgeShownFor = null; hideBadge();
    msg('');
    show('#player', true);
    show('#pl-spin', true);
    renderOsd();
    osd(5000);
    video.src = cur.url;
    video.load();
    safePlay();
    loadSegments();
    clearInterval(saveTimer);
    saveTimer = setInterval(function () { tick(); }, 1000);
  }

  function onCanPlay() {
    show('#pl-spin', false);
    if (cur && cur.startAt && !cur.live && video.currentTime < 1) { try { video.currentTime = cur.startAt; } catch (e) { } cur.startAt = 0; }
    if (cur && badgeShownFor !== cur) { badgeShownFor = cur; showBadge(); }
  }
  function onError() {
    show('#pl-spin', false);
    /* Phase 7 — a picture error in dual mode must stop the second audio too:
       without this the commentary would keep playing over a dead picture. */
    if (dualState) { AZ.toast('تعذّر تشغيل قناة الصورة — توقف الصوت الثاني', 5000); dualStop(); return; }
    /* Phase 5 — fallback chain, not a black screen: live retries the same
       URL once (the provider may still count the old connection), then
       tries the alternate format / the Jellyfin transcode; VOD goes
       straight to the alternate. A transcode loses Atmos — the badge says
       "محوّل" when it is playing. */
    if (cur && cur.live && !retried) {           // the provider may still count the last connection for ~10 s
      retried = true;
      msg('جارِ إعادة المحاولة…');
      setTimeout(function () { if (cur) { video.src = cur.url; video.load(); safePlay(); } }, 3500);
      return;
    }
    if (tryAlternate()) return;
    msg('تعذر تشغيل هذا البث على هذه الشاشة.\nقد تكون الصيغة غير مدعومة أو السيرفر رفض الاتصال.');
  }

  function zap(step) {
    if (!cur || !cur.list || cur.list.length < 2) return;
    var i = (cur.index + step + cur.list.length) % cur.list.length;
    var ch = cur.list[i];
    cur.index = i; cur.url = ch.url; cur.title = ch.name; cur.sub = ch.group;
    cur.jfStreams = null; cur.jfDirect = true;
    retried = false; altIndex = 0; badgeShownFor = null; hideBadge(); msg('');
    renderOsd(); osd();
    show('#pl-spin', true);
    video.src = ch.url; video.load(); safePlay();
  }

  function webKey(code) {
    var K = AZ.keys;
    /* Phase 5 — Info button: the quality badge, top-left (live and VOD).
       The badge appears with the menu bar: INFO toggles the badge, then
       brings the OSD up — in this order, so osd()'s re-show of a wanted
       badge cannot cancel the toggle. A badge hidden with the OSD stays
       wanted, so it comes back with the bar on the next INFO. */
    if (AZ.isKey(code, K.INFO)) { toggleBadge(); osd(); return true; }
    if (AZ.isKey(code, K.BACK)) { close(); return true; }
    if (cur.live) {
      if (code === K.UP || AZ.isKey(code, K.CHUP)) { zap(-1); return true; }
      if (code === K.DOWN || AZ.isKey(code, K.CHDOWN)) { zap(1); return true; }
      /* Green opens the multiview grid with this channel in the first
         slot (plus the last saved layout when there is one). The grid is
         its own system — it never touches Dual Audio. */
      if (AZ.isKey(code, K.GREEN)) { openMultiviewFromPlayer(); return true; }
      /* Phase 7 — Yellow opens the Dual Audio picker while watching: pick a
         second channel for the commentary sound, without stopping the picture. */
      if (AZ.isKey(code, K.YELLOW)) { openDualPicker('attach'); return true; }
      if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE) || AZ.isKey(code, K.PLAY) || AZ.isKey(code, K.PAUSE)) {
        if (video.paused) safePlay(); else video.pause();
        osd(video.paused ? 60000 : 3000);
        return true;
      }
      if (code === K.LEFT) { seekLive(-30); return true; }
      if (code === K.RIGHT) { seekLive(30); return true; }
      osd();
      return true;
    }
    /* Green = skip intro (real chapter end when Jellyfin knows it, else
       the documented 1:25 shortcut), Yellow = skip to the end credits tail. */
    if (AZ.isKey(code, K.GREEN) && AZ.store.settings().skipIntro) {
      if (video && video.duration && isFinite(video.duration)) {
        var jump = segments && segments.introEnd ? segments.introEnd : 85;
        video.currentTime = Math.min(jump, video.duration - 10);
        introSkipped = true; tick(); osd();
      }
      return true;
    }
    if (AZ.isKey(code, K.YELLOW) && AZ.store.settings().skipIntro) {
      if (video && video.duration && isFinite(video.duration)) {
        video.currentTime = Math.max(0, video.duration - 5);
        tick(); osd();
      }
      return true;
    }
    var step = 0;
    if (code === K.RIGHT) step = 10; else if (code === K.LEFT) step = -10;
    else if (AZ.isKey(code, K.FF)) step = 30; else if (AZ.isKey(code, K.RW)) step = -30;
    else if (code === K.UP || code === K.DOWN) step = code === K.UP ? 60 : -60;
    if (step) {
      var d = video.duration || 0;
      var t = Math.max(0, Math.min((video.currentTime || 0) + step, d ? d - 2 : 1e9));
      try { video.currentTime = t; } catch (e) { }
      tick(); osd();
      return true;
    }
    if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE) || AZ.isKey(code, K.PLAY) || AZ.isKey(code, K.PAUSE)) {
      if (video.paused) safePlay(); else video.pause();
      osd(video.paused ? 60000 : 3000);
      return true;
    }
    osd();
    return true;
  }

  function close() {
    if (!cur) return;
    if (cur.multi) { if (AZ.multiview) AZ.multiview.stop(); return; }
    /* Phase 7 — a direct close while dual audio is on stops the second
       audio element too (dualStop() already clears dualState first, so this
       only fires for closes that bypass it). */
    if (dualState) { stopAudioEl(); dualState = null; dualPanelOpen = false; dualPicker = null; show('#pl-dual', false); show('#pl-dual-pick', false); }
    if (video) {
      saveProgress(video.currentTime || 0, isFinite(video.duration) ? video.duration : 0);
      video.pause();
      video.removeAttribute('src');
      try { video.load(); } catch (e) { }
    }
    clearInterval(saveTimer);
    hideBadge();
    show('#player', false); show('#pl-osd', false); msg('');
    AZ.onKey = null;
    cues = null; subToken++; setSub('');
    var done = cur.onClose; cur = null;
    if (done) done();
    refocus();
  }

  function init() {
    video = $('#video');
    video.addEventListener('canplay', onCanPlay);
    video.addEventListener('playing', function () {
      show('#pl-spin', false); msg('');
      /* Dimensions are certain now — show the badge, or refresh it if the
         earlier canplay read them before they arrived. */
      if (cur && badgeShownFor !== cur) { badgeShownFor = cur; showBadge(); }
      else if (cur) renderBadge();
    });
    video.addEventListener('waiting', function () { show('#pl-spin', true); });
    video.addEventListener('error', onError);
    $('#video2').addEventListener('error', function () { if (dualState) AZ.toast('تعذر تشغيل قناة الصوت', 5000); });
    video.addEventListener('timeupdate', function () { if (cues) setSub(AZ.subs.at(cues, video.currentTime || 0)); });
    video.addEventListener('ended', function () { if (cur && !cur.live) { saveProgress(0, 0); close(); } });
  }

  /* ---------- Two-channel mode / Dual Audio (Phase 7) ----------
     Picture from one channel, sound from another (e.g. a match picture with
     Arabic commentary from a second channel). Web player (webOS / browser):
     the picture keeps playing in #video (muted) while a second, independent
     <audio> element — #video2 — plays the sound channel in parallel.
     Android native playback goes to DualActivity instead (see AZ.player.dual
     below); the web panel/picker/combos below only run where the web player
     runs — the native gap is documented in AZTV-CROSS-CHANGES.md §Phase 7.
     Phase 7 adds, on top of the Phase 3 dual mode:
     - an audio-source picker INSIDE the player (Yellow while watching, or
       from the dual panel) — saved combos first, then channels;
     - switching the audio source without restarting the picture
       (dualSwitchAudio only reloads #video2);
     - a separate volume for each source (picture sound + commentary);
     - audio sync as a real offset, -5…+5 s in 0.1 s steps (was: 0.5 s steps,
       unbounded), applied by briefly holding the stream that is ahead;
     - saved picture+sound combos in AZ.store (dualCombos);
     - pause-both (Green) and stop-audio-only, so the second audio never
       outlives the picture: a picture error, a direct close, or exiting the
       player all stop #video2. */
  var dualState = null;          /* {v, a, offset, step, volV, volA, audioPaused, pausedBoth, untilA, untilV} */
  var dualPanelOpen = false, dualPanelRow = 0;
  var dualPicker = null;         /* {mode, pic, items, sel, loaded, channels, prev} */
  var DUAL_OFFSET_MAX = 5;       /* seconds, either way */

  function dualHint() {
    return 'OK إيقاف الصوت مؤقتاً  •  الأخضر إيقاف الصورة والصوت  •  ◀ ▶ تأخير 0.1 ث  •  ▲ ▼ صوت المعلق  •  الأصفر لوحة الصوت  •  رجوع للخروج';
  }
  function stopAudioEl() {
    var a = $('#video2');
    try { a.pause(); a.removeAttribute('src'); a.load(); } catch (e) { }
  }
  function playEl(node) {
    try { var p = node.play(); if (p && p.catch) p.catch(function () { }); } catch (e) { }
  }
  function clampOffset(v) { return Math.max(-DUAL_OFFSET_MAX, Math.min(DUAL_OFFSET_MAX, Math.round(v * 10) / 10)); }

  function dualStart(vch, ach) {
    var v = $('#video'), a = $('#video2');
    dualState = { v: vch, a: ach, offset: 0, step: 0.1, volV: 0, volA: 1, audioPaused: false, pausedBoth: false, untilA: 0, untilV: 0 };
    cur = { live: true, title: vch.name, sub: '🔊 ' + ach.name, url: vch.url };
    video = v;
    msg(''); show('#player', true); show('#pl-spin', true);
    $('#pl-title').textContent = '🖼 ' + vch.name;
    $('#pl-sub').textContent = '🔊 ' + ach.name;
    $('.pl-bar').style.visibility = 'hidden'; $('.pl-times').style.visibility = 'hidden';
    $('#pl-hint').textContent = dualHint();
    osd(8000);
    v.muted = true; v.volume = 0; v.src = vch.url; v.load(); safePlay();
    a.muted = false; a.volume = 1; a.src = ach.url; a.load();
    playEl(a);
    AZ.onKey = dualKey;
  }
  /* Attach a second audio source to the channel ALREADY playing: the picture
     element is only muted — its stream is never reloaded, so the picture
     does not restart. Used by the in-player picker (Yellow while watching). */
  function dualAttachAudio(ach) {
    if (!cur || !cur.live || !video) return;
    if (ach.url === cur.url) { AZ.toast('اختر قناة مختلفة للصوت'); return; }
    var vch = { id: '', url: cur.url, name: cur.title, group: cur.sub || '', src: '' };
    var a = $('#video2');
    dualState = { v: vch, a: ach, offset: 0, step: 0.1, volV: 0, volA: 1, audioPaused: false, pausedBoth: false, untilA: 0, untilV: 0 };
    cur.title = vch.name; cur.sub = '🔊 ' + ach.name;
    var v = $('#video');
    v.muted = true; v.volume = 0;
    a.muted = false; a.volume = 1; a.src = ach.url; a.load();
    playEl(a);
    renderOsd();
    $('#pl-hint').textContent = dualHint();
    osd(8000);
    AZ.onKey = dualKey;
    AZ.toast('🔊 الصوت الآن من: ' + ach.name, 4000);
  }
  /* Switch the commentary channel mid-match: only #video2 is reloaded, the
     picture element is untouched. The offset resets — a new channel has a
     new delay of its own. */
  function dualSwitchAudio(ach) {
    var d = dualState; if (!d) return;
    if (ach.url === d.a.url) { AZ.toast('هذه هي قناة الصوت الحالية'); return; }
    var a = $('#video2');
    try { a.pause(); } catch (e) { }
    d.a = ach; d.offset = 0; d.untilA = 0; d.untilV = 0; d.audioPaused = false;
    a.muted = false; a.volume = d.volA;
    a.src = ach.url; a.load();
    playEl(a);
    if (cur) cur.sub = '🔊 ' + ach.name;
    var t = $('#pl-title'); if (t) t.textContent = '🖼 ' + d.v.name;
    var s = $('#pl-sub'); if (s) s.textContent = '🔊 ' + ach.name;
    if (dualPanelOpen) renderDualPanel();
    AZ.toast('🔊 الصوت الآن من: ' + ach.name, 4000);
  }
  /* Stop the second audio and go back to single-channel playback of the
     picture channel — the player stays open, the picture never restarts. */
  function dualStopAudioOnly() {
    if (!dualState) return;
    var d = dualState;
    stopAudioEl();
    var v = $('#video');
    v.muted = false; v.volume = 1;
    dualState = null; dualPanelOpen = false;
    show('#pl-dual', false); show('#pl-dual-pick', false);
    if (cur) { cur.title = d.v.name; cur.sub = d.v.group || ''; }
    renderOsd();
    AZ.onKey = function (code) { return webKey(code); };
    osd(4000);
    AZ.toast('تم إيقاف الصوت الثاني — الصوت الآن من قناة الصورة', 4000);
  }
  function togglePauseBoth() {
    var d = dualState; if (!d) return;
    var v = $('#video'), a = $('#video2');
    if (d.pausedBoth) {
      d.pausedBoth = false;
      playEl(v);
      if (!d.audioPaused) playEl(a);
      AZ.toast('▶ الصورة والصوت يعملان');
    } else {
      d.pausedBoth = true;
      try { v.pause(); } catch (e) { }
      try { a.pause(); } catch (e) { }
      AZ.toast('⏸ الصورة والصوت متوقفان — الأخضر للمتابعة', 4000);
    }
  }
  function offsetText() {
    var o = dualState.offset, v = Math.abs(o).toFixed(1);
    return Math.abs(o) < 0.05 ? 'بدون تأخير' : o > 0 ? 'الصوت مؤخَّر ' + v + ' ث' : 'الصورة مؤخَّرة ' + v + ' ث';
  }
  /* Hold one stream still for `secs` seconds; repeated presses add up.
     Pausing a live stream then resuming is how the web player delays one
     channel against the other — there is no audio-delay API for a <video>
     element, and routing the stream through Web Audio would silence it
     (cross-origin media without CORS). The hold lasts only until the live
     window slides and the player jumps back to the live edge; the viewer
     then re-adjusts with the same keys. */
  function holdFor(isAudio, secs) {
    var d = dualState; if (!d || !secs) return 0;
    var node = isAudio ? $('#video2') : $('#video'), key = isAudio ? 'untilA' : 'untilV', now = Date.now();
    var until = Math.max(now, d[key] || 0) + secs * 1000;
    d[key] = until;
    d.offset = clampOffset(d.offset + (isAudio ? secs : -secs));
    node.pause();
    setTimeout(function () {
      if (dualState !== d || Date.now() < d[key] - 30) return;
      if (d.pausedBoth) return;
      if (!isAudio || !d.audioPaused) playEl(node);
    }, until - now);
    return secs;
  }
  /* One 0.1 s step, clamped to ±5 s. Returns the seconds actually applied
     (0 at the limit, so the caller can skip its toast). */
  function hold(isAudio) {
    var d = dualState; if (!d) return 0;
    var target = clampOffset(d.offset + (isAudio ? d.step : -d.step));
    var delta = Math.round((target - d.offset) * 10) / 10;
    if (Math.abs(delta) < 0.001) { AZ.toast('وصلت لأقصى تأخير (5 ثوانٍ)'); return 0; }
    return holdFor(isAudio, Math.abs(delta));
  }
  /* Set the offset to an exact value (-5…+5 s, 0.1 s steps) by holding the
     stream that is ahead for the difference. */
  function setOffset(target) {
    var d = dualState; if (!d) return;
    target = clampOffset(target);
    var delta = Math.round((target - d.offset) * 10) / 10;
    if (Math.abs(delta) < 0.001) return;
    holdFor(delta > 0, Math.abs(delta));
    if (dualPanelOpen) renderDualPanel();
  }
  /* Per-source volumes (0…1, 0.1 steps). The picture channel starts muted
     in dual mode; raising its volume mixes it under the commentary. */
  function setVolV(x) {
    var d = dualState; if (!d) return;
    d.volV = Math.max(0, Math.min(1, Math.round(x * 10) / 10));
    var v = $('#video');
    v.volume = d.volV; v.muted = d.volV <= 0;
    if (dualPanelOpen) renderDualPanel();
  }
  function setVolA(x) {
    var d = dualState; if (!d) return;
    d.volA = Math.max(0, Math.min(1, Math.round(x * 10) / 10));
    var a = $('#video2');
    a.volume = d.volA; a.muted = d.volA <= 0;
    if (dualPanelOpen) renderDualPanel();
  }

  /* ---------- Dual Audio control panel (Yellow in dual mode) ---------- */
  function dualPanelRows() {
    var d = dualState;
    return [
      { id: 'src', label: 'مصدر الصوت', value: d.a.name, act: function () { openDualPicker('switch'); } },
      { id: 'volV', label: '🖼 صوت الصورة', value: Math.round(d.volV * 100) + '٪', adj: function (dir) { setVolV(d.volV + dir * 0.1); } },
      { id: 'volA', label: '🔊 صوت المعلق', value: Math.round(d.volA * 100) + '٪', adj: function (dir) { setVolA(d.volA + dir * 0.1); } },
      /* ◀ delays the sound (offset +), ▶ delays the picture (offset −) —
         the same directions as the quick keys outside the panel. */
      { id: 'off', label: '⏱ تأخير الصوت', value: offsetText(), adj: function (dir) { setOffset(d.offset - dir * 0.1); } },
      { id: 'save', label: '💾 حفظ هذه التركيبة', value: '', act: function () { var c = AZ.store.addDualCombo(d.v, d.a); AZ.toast('💾 حُفظت التركيبة: ' + c.name, 4000); } },
      { id: 'stop', label: '⏹ إيقاف الصوت الثاني', value: '', act: function () { dualStopAudioOnly(); } },
      { id: 'close', label: '✕ إغلاق اللوحة', value: '', act: function () { closeDualPanel(); } }
    ];
  }
  function renderDualPanel() {
    var box = $('#pl-dual'); if (!box || !dualState) return;
    clear(box);
    box.appendChild(el('h3', { text: '🔊 الصوت الثنائي' }));
    dualPanelRows().forEach(function (r, i) {
      box.appendChild(el('div.da-row' + (i === dualPanelRow ? '.sel' : ''), null, [
        el('span', { text: r.label }), el('span.v', { text: r.value })
      ]));
    });
    box.appendChild(el('div.da-foot', { text: '▲ ▼ تنقل  •  ◀ ▶ تعديل  •  OK تنفيذ  •  رجوع إغلاق' }));
  }
  function openDualPanel() {
    if (!dualState) return;
    dualPanelOpen = true; dualPanelRow = 0;
    renderDualPanel(); show('#pl-dual', true); osd(60000);
  }
  function closeDualPanel() { dualPanelOpen = false; show('#pl-dual', false); osd(3000); }
  function dualPanelKey(code) {
    var K = AZ.keys, rows = dualPanelRows();
    if (AZ.isKey(code, K.BACK)) { closeDualPanel(); return true; }
    if (code === K.UP) { dualPanelRow = (dualPanelRow + rows.length - 1) % rows.length; renderDualPanel(); return true; }
    if (code === K.DOWN) { dualPanelRow = (dualPanelRow + 1) % rows.length; renderDualPanel(); return true; }
    if (code === K.LEFT || code === K.RIGHT) {
      var r = rows[dualPanelRow];
      if (r.adj) { r.adj(code === K.RIGHT ? 1 : -1); renderDualPanel(); }
      return true;
    }
    if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
      var r2 = rows[dualPanelRow];
      if (r2.act) r2.act();
      if (dualState && dualPanelOpen) renderDualPanel();
      return true;
    }
    return true;
  }

  /* ---------- Dual Audio source picker (inside the player) ----------
     Saved combos first, then channels. The picture channel is always
     excluded from the list. If the current play list has fewer than two
     channels (e.g. a single match channel), the full subscription list is
     loaded instead — otherwise the picker would open empty. With no
     channels at all it says so plainly and the player keeps running. */
  function dualPickerChannels(done) {
    var list = cur && cur.list && cur.list.length >= 2 ? cur.list : null;
    if (list) { done(list); return; }
    if (AZ.channels && AZ.channels.load) {
      AZ.channels.load().then(function (d) { done(d.channels || []); }).catch(function () { done([]); });
    } else done([]);
  }
  function buildDualPickerItems(channels) {
    var items = [], picUrl = dualPicker.pic.url;
    if (dualPicker.mode !== 'switch') {
      AZ.store.dualCombos().forEach(function (c) {
        items.push({ kind: 'combo', combo: c, name: c.name, group: '🖼 ' + c.video.name + '  •  🔊 ' + c.audio.name });
      });
    }
    (channels || []).forEach(function (ch) {
      if (ch.url === picUrl) return;
      items.push({ kind: 'ch', ch: ch, name: ch.name, group: ch.group || '' });
    });
    dualPicker.items = items.slice(0, 60);
    dualPicker.sel = 0;
    dualPicker.loaded = true;
    renderDualPicker();
  }
  function renderDualPicker() {
    var box = $('#pl-dual-pick'); if (!box || !dualPicker) return;
    clear(box);
    box.appendChild(el('h3', { text: '🔊 اختر قناة الصوت' }));
    box.appendChild(el('div.da-sec', { text: 'الصورة: ' + dualPicker.pic.name }));
    if (!dualPicker.loaded) { box.appendChild(el('div.da-pick', { text: 'جارِ تحميل القنوات…' })); return; }
    var items = dualPicker.items;
    if (!items.length) {
      box.appendChild(el('div.muted', { text: 'لا توجد قناة أخرى متاحة للصوت — أضف اشتراك قنوات من الإعدادات.' }));
    }
    var lastSec = '';
    items.forEach(function (it, i) {
      var sec = it.kind === 'combo' ? '★ تركيبات محفوظة' : 'كل القنوات';
      if (sec !== lastSec) { box.appendChild(el('div.da-sec', { text: sec })); lastSec = sec; }
      box.appendChild(el('div.da-pick' + (i === dualPicker.sel ? '.sel' : ''), null, [
        el('span', { text: (it.kind === 'combo' ? '▶ ' : '') + it.name }),
        el('span.g', { text: it.group || '' })
      ]));
    });
    box.appendChild(el('div.da-foot', { text: '▲ ▼ اختيار  •  OK تأكيد  •  الأحمر حذف تركيبة محفوظة  •  رجوع إلغاء' }));
  }
  function openDualPicker(mode) {
    if (dualPicker) return;
    var pic = dualState ? dualState.v : (cur && cur.live ? { url: cur.url, name: cur.title, group: cur.sub || '', src: '' } : null);
    if (!pic) return;
    dualPicker = { mode: mode, pic: pic, items: [], sel: 0, loaded: false, channels: [], prev: AZ.onKey };
    AZ.onKey = dualPickerKey;
    show('#pl-dual-pick', true);
    renderDualPicker();
    dualPickerChannels(function (chs) {
      if (!dualPicker) return;
      dualPicker.channels = chs;
      buildDualPickerItems(chs);
    });
  }
  function closeDualPicker() {
    if (!dualPicker) return;
    var prev = dualPicker.prev;
    dualPicker = null;
    show('#pl-dual-pick', false);
    AZ.onKey = prev || null;
    osd(3000);
  }
  function dualPickerKey(code) {
    var K = AZ.keys, p = dualPicker;
    if (!p) return true;
    if (AZ.isKey(code, K.BACK)) { closeDualPicker(); return true; }
    if (!p.loaded) return true;
    if (code === K.UP) { p.sel = (p.sel + p.items.length - 1) % Math.max(1, p.items.length); renderDualPicker(); return true; }
    if (code === K.DOWN) { p.sel = (p.sel + 1) % Math.max(1, p.items.length); renderDualPicker(); return true; }
    if (AZ.isKey(code, K.RED)) {
      var del = p.items[p.sel];
      if (del && del.kind === 'combo') {
        AZ.store.removeDualCombo(del.combo.id);
        buildDualPickerItems(p.channels);
        AZ.toast('حُذفت التركيبة');
      }
      return true;
    }
    if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
      var it = p.items[p.sel];
      if (!it) return true;
      var mode = p.mode;
      closeDualPicker();
      if (it.kind === 'combo') {
        var c = it.combo;
        if (dualState && c.video.url === dualState.v.url) dualSwitchAudio(c.audio);
        else if (!dualState && cur && cur.live && c.video.url === cur.url) dualAttachAudio(c.audio);
        else dualStart(c.video, c.audio);
      } else if (mode === 'switch' || dualState) dualSwitchAudio(it.ch);
      else dualAttachAudio(it.ch);
      return true;
    }
    return true;
  }

  function dualKey(code) {
    var K = AZ.keys, d = dualState, a = $('#video2');
    if (dualPicker) return dualPickerKey(code);
    if (dualPanelOpen) return dualPanelKey(code);
    if (AZ.isKey(code, K.BACK)) { dualStop(); return true; }
    if (AZ.isKey(code, K.YELLOW)) { openDualPanel(); return true; }
    if (AZ.isKey(code, K.GREEN)) { togglePauseBoth(); return true; }
    if (AZ.isKey(code, K.INFO)) { toggleBadge(); osd(); return true; }
    if (code === K.LEFT) { if (hold(true)) AZ.toast('⏪ تأخير الصوت ' + d.step + ' ث — ' + offsetText()); }
    else if (code === K.RIGHT) { if (hold(false)) AZ.toast('⏩ تأخير الصورة ' + d.step + ' ث — ' + offsetText()); }
    else if (code === K.UP || code === K.DOWN) {
      d.volA = Math.max(0, Math.min(1, Math.round((d.volA + (code === K.UP ? 0.1 : -0.1)) * 10) / 10));
      a.volume = d.volA; a.muted = d.volA <= 0;
      AZ.toast('🔊 صوت المعلق ' + Math.round(d.volA * 100) + '٪');
    } else if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
      if (d.pausedBoth) { togglePauseBoth(); return true; }
      if (d.audioPaused) { d.audioPaused = false; d.offset += (Date.now() - d.pausedAt) / 1000; playEl(a); AZ.toast('▶️ الصوت يعمل — ' + offsetText()); }
      else { d.audioPaused = true; d.pausedAt = Date.now(); a.pause(); AZ.toast('⏸ قناة الصوت متوقفة — اضغط مرة أخرى عند التطابق', 4000); }
    } else osd(8000);
    return true;
  }
  function dualStop() {
    stopAudioEl();
    var v = $('#video');
    v.muted = false; v.volume = 1;
    dualState = null; dualPanelOpen = false; dualPicker = null;
    show('#pl-dual', false); show('#pl-dual-pick', false);
    close();
  }

  /* ---------- Multiview — delegated to AZ.multiview (js/multiview.js) ----------
     The grid is its own system now, separate from Dual Audio: its own
     layouts, per-tile channel picker, audio-focus badge, swap/close and
     its own options panel. This file keeps only the entry points —
     safeMvCount() (the channels screen reads it), multi() (caps + the
     provider connection limit, then hands over), and multiStart().
     Android: the grid is a NATIVE grid — multi() hands the capped
     channels + layout to AZNative.openMultiview (MultiviewActivity,
     Java side) instead of the web grid, because the WebView <video>
     cannot play MPEG-TS live streams. On an old build without that
     bridge, multi() says to update the app instead of opening
     DualActivity (a Dual Audio screen, not a grid). See the header
     of multiview.js for the full picture. */
  function safeMvCount() {
    if (AZ.platform === 'webos') return { max: 2, reason: 'webos' };
    var cores = (typeof navigator !== 'undefined' && navigator.hardwareConcurrency) || 4;
    var mem = (typeof navigator !== 'undefined' && navigator.deviceMemory) || 8;
    if (cores <= 2 || mem <= 2) return { max: 2, reason: AZ.platform === 'android' ? 'android-weak' : 'weak-device' };
    return { max: 4, reason: AZ.platform === 'android' ? 'android-native' : 'ok' };
  }
  /* Green while watching live: open the multiview grid with this channel
     in the first slot (plus the last saved layout when there is one).
     The single player is closed first; the grid then owns the screen. */
  function openMultiviewFromPlayer() {
    if (!cur || !cur.live || !video) return;
    var seed = { id: '', url: cur.url, name: cur.title, group: cur.sub || '', src: '' };
    close();
    AZ.player.multi([seed], { seed: seed });
  }
  function multiStart(channels, layout, seed) {
    if (!AZ.multiview || !AZ.multiview.start) { AZ.toast('تعذر تحميل نظام العرض المتعدد'); return; }
    returnFocus = document.activeElement;
    cur = { live: true, multi: true, title: 'عرض متعدد' };
    var ok = AZ.multiview.start(channels, {
      layout: layout, seed: seed,
      onClose: function () {
        cur = null; AZ.onKey = null;
        show('#player', false);
        refocus();
      }
    });
    if (!ok) { cur = null; refocus(); }
  }

  return {
    safeMvCount: safeMvCount,
    multi: function (channels, opts) {
      /* Caps first (device-safe cap, then the provider connection limit),
         then branch: Android hands the capped channels to the native
         grid (AZNative.openMultiview, built on the Java side); webOS /
         the browser open the web grid via multiStart(). Nothing here
         opens DualActivity — that is a Dual Audio screen, not a grid. */
      channels = (channels || []).slice(0, 4);
      var layout = null, seed = opts && opts.seed ? opts.seed : null;
      if (channels.length < 2) {
        /* No fresh pick: restore the last saved layout + channels. With
           no saved layout either, a lone seed (Green while watching)
           opens the grid with that channel and an empty slot to fill. */
        var saved = AZ.multiview && AZ.multiview.lastSaved ? AZ.multiview.lastSaved() : null;
        if (saved && saved.channels && saved.channels.length >= 2) {
          channels = saved.channels.slice(0, 4);
          layout = saved.layout;
        } else if (!seed) {
          AZ.toast('اختر قناتين على الأقل من شاشة القنوات لبدء العرض المتعدد', 5000);
          return;
        }
      }
      var wanted = channels.length;
      /* Device-safe cap first (webOS / weak box: 2 tiles). */
      var safe = safeMvCount(), trimmed = false;
      if (channels.length > safe.max) { channels = channels.slice(0, safe.max); trimmed = true; }
      /* Provider connection limit (known from login): never start more
         simultaneous streams from one account than it allows. */
      var limits = {};
      AZ.store.accounts().forEach(function (a) { if (a.maxConnections) limits[a.id] = Number(a.maxConnections) || 0; });
      var kept = [], perAcc = {}, droppedForLimit = false;
      channels.forEach(function (ch) {
        var lim = limits[ch.src];
        if (lim) {
          perAcc[ch.src] = (perAcc[ch.src] || 0) + 1;
          if (perAcc[ch.src] > lim) { droppedForLimit = true; return; }
        }
        kept.push(ch);
      });
      if (kept.length < 2 && wanted >= 2) {
        AZ.toast('اشتراكك يسمح ببث واحد في نفس الوقت — العرض المتعدد يحتاج اتصالين على الأقل', 5000);
        return;
      }
      if (!kept.length) { AZ.toast('لا توجد قناة لعرضها'); return; }
      if (trimmed) AZ.toast('هذا الجهاز يعرض ' + safe.max + ' قنوات معاً بأمان — تم عرض أول ' + safe.max, 5000);
      else if (droppedForLimit) AZ.toast('بعض القنوات أُسقطت لأن اشتراكك يحد عدد البثوث المتزامنة', 5000);
      if (AZ.platform === 'android') {
        /* Native grid (MultiviewActivity, Java side): same capped
           channels, same shape as the web grid's saved state — only
           channel identity (id/url/name/group/src), no tokens. Save
           first so the layout + channels are restored when the web
           grid is opened later, then hand over to the bridge. */
        var layoutId = layout || (kept.length >= 4 ? '4' : kept.length === 3 ? '3' : '2h');
        var picked = kept.map(function (c) { return { id: c.id || '', url: c.url, name: c.name, group: c.group || '', src: c.src || '' }; });
        AZ.store.set('mvLast', { layout: layoutId, channels: picked, at: Date.now() });
        if (window.AZNative && window.AZNative.openMultiview) {
          window.AZNative.openMultiview(JSON.stringify({ channels: picked, layout: layoutId }));
          return;
        }
        /* Old build without the native grid: do not fall back to the
           web grid (its <video> cannot play MPEG-TS) or to DualAudio. */
        AZ.toast('العرض المتعدد يحتاج أحدث نسخة من التطبيق — حدّث التطبيق ثم حاول مجدداً', 5000);
        return;
      }
      multiStart(kept, layout, seed);
    },
    /* Picture from vch, sound from ach. */
    /* opts.autoSync: line the two channels up automatically as soon as both play. */
    dual: function (vch, ach, opts) {
      returnFocus = document.activeElement;
      /* قناة الصورة تدخل سجل «آخر القنوات» أيضاً (dual لا يمر بـ play). */
      if (vch) AZ.store.recordChannel(vch);
      if (AZ.platform === 'android' && window.AZNative.playDual) {
        nativeOpen = true; cur = { live: true };
        window.AZNative.playDual(JSON.stringify({ video: { url: vch.url, name: vch.name }, audio: { url: ach.url, name: ach.name },
          autoSync: !!(opts && opts.autoSync) }));
        return;
      }
      dualStart(vch, ach);
    },
    /* Phase 7 — web player only (on Android the native DualActivity owns
       dual audio): attach/switch the second audio source without
       restarting the picture. */
    dualAttachAudio: dualAttachAudio,
    dualSwitchAudio: dualSwitchAudio,
    init: init,
    isOpen: function () { return !!cur && !nativeOpen; },
    close: close,
    /* opts: {url, title, sub, live, list, index, startAt, progress:{key,title,sub,poster,open}, jfId, onClose} */
    play: function (opts) {
      cur = opts;
      returnFocus = document.activeElement;
      /* 2026-12-08 — سجل «آخر القنوات اللي شفتها»: القنوات المباشرة لا
         تدخل سجل التقدّم (saveProgress يتجاهل live)، فسجّلها هنا — نقطة
         الدخول الوحيدة لكل تشغيل (شاشة القنوات، البحث، الدليل، المباريات،
         لوحتي، الرابط العميق) — وقبل تفرّع المشغل، فيعمل مع المشغل
         المدمج والخارجي والنيتف على حد سواء. القناة الكاملة من
         list[index] حين توفّرت، وإلا الاسم والرابط من opts. */
      if (opts.live) {
        var rc = (opts.list && opts.list[opts.index || 0]) || null;
        AZ.store.recordChannel(rc && rc.url ? rc : { url: opts.url, name: opts.title || '', group: opts.sub || '' });
      }
      if (opts.jfId) AZ.jf.reportStart(opts.jfId, opts.startAt || 0);
      if (opts.trakt && opts.progress) opts.progress.trakt = opts.trakt;
      var tr0 = opts.trakt || (opts.progress && opts.progress.trakt);
      if (tr0 && AZ.trakt) AZ.trakt.scrobble('start', tr0, 1);
      loadSubs(opts);
      var s = AZ.store.settings();
      if (AZ.platform === 'android') {
        if (s.player === 'external' && window.AZNative.openExternal) {
          window.AZNative.openExternal(opts.url, opts.title || '');
          cur = null;
          return;
        }
        nativeOpen = true;
        var list = opts.live && opts.list ? opts.list.map(function (c) { return { url: c.url, name: c.name, group: c.group }; }) : [];
        /* Phase 5 — hand the native player the quality settings and the
           fallback URLs with the play request: the native screen applies
           frame-rate matching, picture-quality caps, passthrough and the
           best-audio choice itself, and tries the alternates when the first
           format fails. Live alternates: the other live container. */
        var alts = (opts.alternates || []).slice();
        if (opts.live) { var la = liveAltUrl(opts.url); if (la) alts.push(la); }
        window.AZNative.play(JSON.stringify({ url: opts.url, title: opts.title || '', sub: opts.sub || '', live: !!opts.live,
          startMs: Math.floor((opts.startAt || 0) * 1000), list: list, index: opts.index || 0,
          frameRate: s.frameRate || 'auto', pictureQuality: s.pictureQuality || 'best',
          passthrough: s.audioPassthrough !== false, direct: opts.jfDirect !== false,
          alternates: alts }));
        return;
      }
      /* Phase 5 — live web playback gets the other live container as its
         fallback, same as the native player. */
      if (opts.live && !opts.alternates) { var la = liveAltUrl(opts.url); if (la) opts.alternates = [la]; }
      AZ.onKey = function (code) { return webKey(code); };
      startWeb();
    },
    /* Called by the Android app when its player screen closes. */
    nativeClosed: function (json) {
      nativeOpen = false;
      if (!cur) return;
      var r = typeof json === 'string' ? JSON.parse(json) : (json || {});
      saveProgress((r.posMs || 0) / 1000, (r.durMs || 0) / 1000);
      var done = cur.onClose; cur = null;
      if (done) done();
      refocus();
    }
  };
})();
