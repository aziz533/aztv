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
  var badgeTimer = null, badgeShownFor = null;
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
    clearTimeout(badgeTimer);
    badgeTimer = setTimeout(function () { n.classList.add('hidden'); }, ms || 6000);
  }
  function hideBadge() { var n = $('#pl-badge'); if (n) n.classList.add('hidden'); clearTimeout(badgeTimer); }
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

  function osd(forceMs) {
    show('#pl-osd', true);
    clearTimeout(osdTimer);
    osdTimer = setTimeout(function () { if (video && !video.paused) show('#pl-osd', false); }, forceMs || 4000);
  }

  function renderOsd() {
    if (!cur) return;
    $('#pl-title').textContent = cur.title || '';
    $('#pl-sub').textContent = cur.sub || '';
    var live = cur.live;
    $('.pl-bar').style.visibility = live ? 'hidden' : '';
    $('.pl-times').style.visibility = live ? 'hidden' : '';
    $('#pl-hint').textContent = live ? '▲ ▼ لتغيير القناة  •  رجوع للخروج' : 'OK إيقاف/تشغيل  •  ◀ ▶ تقديم وترجيع 10 ث  •  رجوع للخروج';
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
    /* Phase 5 — Info button: the quality badge, top-left (live and VOD). */
    if (AZ.isKey(code, K.INFO)) { toggleBadge(); return true; }
    if (AZ.isKey(code, K.BACK)) { close(); return true; }
    if (cur.live) {
      if (code === K.UP || AZ.isKey(code, K.CHUP)) { zap(-1); return true; }
      if (code === K.DOWN || AZ.isKey(code, K.CHDOWN)) { zap(1); return true; }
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
    if (cur.multi) { mvStop(); return; }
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

  /* ---------- Two-channel mode: picture from one channel, sound from another ---------- */
  var dualState = null;
  function dualStart(vch, ach) {
    var v = $('#video'), a = $('#video2');
    dualState = { v: vch, a: ach, offset: 0, step: 0.5, volume: 1, audioPaused: false, untilA: 0, untilV: 0 };
    cur = { live: true, title: vch.name, sub: '🔊 ' + ach.name, url: vch.url };
    video = v;
    msg(''); show('#player', true); show('#pl-spin', true);
    $('#pl-title').textContent = '🖼 ' + vch.name;
    $('#pl-sub').textContent = '🔊 ' + ach.name;
    $('.pl-bar').style.visibility = 'hidden'; $('.pl-times').style.visibility = 'hidden';
    $('#pl-hint').textContent = 'OK إيقاف/تشغيل الصوت للمزامنة  •  ◀ تأخير الصوت  •  ▶ تأخير الصورة  •  ▲ ▼ مستوى الصوت  •  رجوع للخروج';
    osd(8000);
    v.muted = true; v.src = vch.url; v.load(); safePlay();
    a.muted = false; a.volume = 1; a.src = ach.url; a.load();
    try { var p = a.play(); if (p && p.catch) p.catch(function () { }); } catch (e) { }
    AZ.onKey = dualKey;
  }
  function offsetText() {
    var o = dualState.offset, v = Math.abs(o).toFixed(2);
    return Math.abs(o) < 0.05 ? 'بدون تأخير' : o > 0 ? 'الصوت مؤخَّر ' + v + ' ث' : 'الصورة مؤخَّرة ' + v + ' ث';
  }
  /* Pauses one stream for a moment; repeated presses add up (2 × 0.5 s = a real 1 s hold). */
  function hold(isAudio) {
    var d = dualState, node = isAudio ? $('#video2') : $('#video'), key = isAudio ? 'untilA' : 'untilV', now = Date.now();
    var until = Math.max(now, d[key] || 0) + d.step * 1000;
    d[key] = until;
    d.offset += isAudio ? d.step : -d.step;
    node.pause();
    setTimeout(function () {
      if (dualState !== d || Date.now() < d[key] - 30) return;
      if (!isAudio || !d.audioPaused) { var p = node.play(); if (p && p.catch) p.catch(function () { }); }
    }, until - now);
  }
  function dualKey(code) {
    var K = AZ.keys, d = dualState, a = $('#video2');
    if (AZ.isKey(code, K.BACK)) { dualStop(); return true; }
    if (code === K.LEFT) { hold(true); AZ.toast('⏪ تأخير الصوت ' + d.step + ' ث — ' + offsetText()); }
    else if (code === K.RIGHT) { hold(false); AZ.toast('⏩ تأخير الصورة ' + d.step + ' ث — ' + offsetText()); }
    else if (code === K.UP || code === K.DOWN) {
      d.volume = Math.max(0, Math.min(1, Math.round((d.volume + (code === K.UP ? 0.1 : -0.1)) * 10) / 10));
      a.volume = d.volume; AZ.toast('🔊 الصوت ' + Math.round(d.volume * 100) + '٪');
    } else if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
      if (d.audioPaused) { d.audioPaused = false; d.offset += (Date.now() - d.pausedAt) / 1000; a.play(); AZ.toast('▶️ الصوت يعمل — ' + offsetText()); }
      else { d.audioPaused = true; d.pausedAt = Date.now(); a.pause(); AZ.toast('⏸ قناة الصوت متوقفة — اضغط مرة أخرى عند التطابق', 4000); }
    } else osd(8000);
    return true;
  }
  function dualStop() {
    var a = $('#video2');
    a.pause(); a.removeAttribute('src'); try { a.load(); } catch (e) { }
    video.muted = false;
    dualState = null;
    close();
  }

  /* ---------- Multiview (Phase 3, web player: webOS / browser; Phase 4: safe count + tile errors) ----------
     Up to 4 live channels in a grid; the sound follows the focused tile.
     Android uses the native DualActivity (2 channels, ExoPlayer) instead: the
     WebView <video> element cannot play MPEG-TS live streams, and a TV has
     only one or two hardware video decoders — 4 ExoPlayers would stall or
     crash on most Android TVs. So on Android, multi() with >2 channels falls
     back to the native dual mode with the first two channels + a toast.
     Phase 4: the safe tile count is capped by device capability (webOS and
     weak boxes: 2), and by the provider's max_connections when the account
     told us at login — a 1-connection subscription simply cannot play two
     of its channels at once. A tile that fails to play shows why instead of
     staying black and silent. */
  var mvState = null;
  function safeMvCount() {
    if (AZ.platform === 'android') return { max: 2, reason: 'android-dual' };
    if (AZ.platform === 'webos') return { max: 2, reason: 'webos' };
    var cores = (typeof navigator !== 'undefined' && navigator.hardwareConcurrency) || 4;
    var mem = (typeof navigator !== 'undefined' && navigator.deviceMemory) || 8;
    if (cores <= 2 || mem <= 2) return { max: 2, reason: 'weak-device' };
    return { max: 4, reason: 'ok' };
  }
  function mvStop() {
    if (!mvState) return;
    mvState.tiles.forEach(function (t) {
      try { t.video.pause(); t.video.removeAttribute('src'); t.video.load(); } catch (e) { }
      t.video.muted = true;
      t.video.onerror = null; t.video.onplaying = null;
      /* Put the <video> elements back under #player before the grid is
         cleared — clearing would detach them from the document entirely. */
      var pl = $('#player');
      if (pl && t.video.parentNode !== pl) pl.appendChild(t.video);
    });
    var g = $('#mv-grid');
    if (g) { clear(g); g.classList.add('hidden'); }
    show('#pl-osd', false);
    var done = cur && cur.onClose; cur = null; mvState = null;
    AZ.onKey = null;
    show('#player', false);
    if (done) done();
    refocus();
  }
  function mvFocus(i) {
    if (!mvState) return;
    var n = mvState.tiles.length;
    mvState.focus = Math.max(0, Math.min(n - 1, i));
    mvState.tiles.forEach(function (t, j) {
      t.video.muted = j !== mvState.focus;
      if (t.tile) t.tile.classList.toggle('on', j === mvState.focus);
    });
  }
  function mvKey(code) {
    var K = AZ.keys;
    if (AZ.isKey(code, K.BACK)) { mvStop(); return true; }
    if (!mvState) return true;
    var cols = mvState.tiles.length > 1 ? 2 : 1, f = mvState.focus;
    if (code === K.LEFT) mvFocus(f - 1);
    else if (code === K.RIGHT) mvFocus(f + 1);
    else if (code === K.UP) mvFocus(f - cols);
    else if (code === K.DOWN) mvFocus(f + cols);
    else if (code === K.ENTER) {
      var t = mvState.tiles[mvState.focus];
      var list = mvState.channels;
      mvStop();
      AZ.player.play({ url: t.ch.url, title: t.ch.name, sub: t.ch.group, live: true, list: list, index: mvState ? 0 : list.indexOf(t.ch) });
      return true;
    }
    return true;
  }
  function multiStart(channels) {
    if (AZ.platform === 'android') {
      AZ.toast('أندرويد يدعم قناتين معاً — سيتم عرض أول قناتين', 5000);
      AZ.player.dual(channels[0], channels[1], {});
      return;
    }
    returnFocus = document.activeElement;
    cur = { live: true, multi: true, title: 'عرض متعدد' };
    var grid = $('#mv-grid');
    clear(grid);
    grid.className = 'mv-' + channels.length;
    var vids = [$('#video'), $('#video2'), $('#video3'), $('#video4')];
    var tiles = channels.map(function (ch, i) {
      var v = vids[i];
      v.muted = i !== 0; v.src = ch.url; v.load();
      try { var p = v.play(); if (p && p.catch) p.catch(function () { }); } catch (e) { }
      var tile = el('div.mv-tile' + (i === 0 ? '.on' : ''), null, [el('div.mv-label', { text: ch.name })]);
      tile.appendChild(v);
      grid.appendChild(tile);
      var t = { ch: ch, video: v, tile: tile, err: null };
      /* A failed tile says so on the tile (and once as a toast) instead of
         staying black: usually the provider's connection limit or an
         unsupported format, not a bug in the grid. Property assignment (not
         addEventListener) so repeated multiview sessions don't pile up
         listeners on the four reused <video> elements. */
      v.onerror = function () {
        if (t.err) return;
        t.err = el('div.mv-err', { text: 'تعذر تشغيل هذه القناة' });
        tile.appendChild(t.err);
        if (!mvState || !mvState.warned) {
          if (mvState) mvState.warned = true;
          AZ.toast('تعذّر تشغيل قناة — قد يكون حد اتصالات الاشتراك أو صيغة غير مدعومة', 5000);
        }
      };
      v.onplaying = function () { if (t.err) { t.err.parentNode.removeChild(t.err); t.err = null; } };
      return t;
    });
    grid.classList.remove('hidden');
    show('#player', true); show('#pl-spin', false); show('#pl-osd', false);
    msg('');
    mvState = { channels: channels, tiles: tiles, focus: 0 };
    AZ.onKey = mvKey;
    AZ.toast('الأسهم للتنقل بين القنوات • OK لمشاهدة قناة بملء الشاشة • رجوع للخروج', 5000);
  }

  return {
    safeMvCount: safeMvCount,
    multi: function (channels) {
      channels = (channels || []).slice(0, 4);
      if (channels.length < 2) { AZ.toast('اختر قناتين على الأقل'); return; }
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
      if (kept.length < 2) {
        AZ.toast('اشتراكك يسمح ببث واحد في نفس الوقت — العرض المتعدد يحتاج اتصالين على الأقل', 5000);
        return;
      }
      if (trimmed) AZ.toast('هذا الجهاز يعرض ' + safe.max + ' قنوات معاً بأمان — تم عرض أول ' + safe.max, 5000);
      else if (droppedForLimit) AZ.toast('بعض القنوات أُسقطت لأن اشتراكك يحد عدد البثوث المتزامنة', 5000);
      multiStart(kept);
    },
    /* Picture from vch, sound from ach. */
    /* opts.autoSync: line the two channels up automatically as soon as both play. */
    dual: function (vch, ach, opts) {
      returnFocus = document.activeElement;
      if (AZ.platform === 'android' && window.AZNative.playDual) {
        nativeOpen = true; cur = { live: true };
        window.AZNative.playDual(JSON.stringify({ video: { url: vch.url, name: vch.name }, audio: { url: ach.url, name: ach.name },
          autoSync: !!(opts && opts.autoSync) }));
        return;
      }
      dualStart(vch, ach);
    },
    init: init,
    isOpen: function () { return !!cur && !nativeOpen; },
    close: close,
    /* opts: {url, title, sub, live, list, index, startAt, progress:{key,title,sub,poster,open}, jfId, onClose} */
    play: function (opts) {
      cur = opts;
      returnFocus = document.activeElement;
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
