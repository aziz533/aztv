/* Arabic subtitles: finds a subtitle file (Jellyfin's Arabic tracks, the viewer's subtitle folder, or a file next to the video),
   decodes it (UTF-8 or Windows-1256), parses SRT / VTT / ASS, and hands the cues to the player. Ported from the Apple TV app. */
AZ.subs = (function () {
  function isArabic(v) { v = String(v || '').toLowerCase(); return v === 'ar' || v === 'ara' || v.indexOf('ar-') === 0 || v.indexOf('arabic') >= 0 || v.indexOf('عرب') >= 0; }

  function fetchBytes(url) {
    return new Promise(function (resolve, reject) {
      var target = AZ.devProxy && /^https?:\/\//i.test(url) ? '/proxy?u=' + encodeURIComponent(url) : url;
      var x = new XMLHttpRequest();
      x.open('GET', target, true);
      x.responseType = 'arraybuffer';
      x.timeout = 8000;
      x.onload = function () { if (x.status >= 200 && x.status < 300 && x.response && x.response.byteLength > 20) resolve(x.response); else reject(new Error('HTTP ' + x.status)); };
      x.onerror = x.ontimeout = function () { reject(new Error('network')); };
      x.send();
    });
  }

  function decode(buf) {
    var bytes = new Uint8Array(buf);
    if (window.TextDecoder) {
      try { return new TextDecoder('utf-8', { fatal: true }).decode(bytes); } catch (e) { }
      try { return new TextDecoder('windows-1256').decode(bytes); } catch (e) { }
      return new TextDecoder('utf-8').decode(bytes);
    }
    var s = ''; for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
    try { return decodeURIComponent(escape(s)); } catch (e) { return s; }
  }

  function time(raw) {
    var m = String(raw).trim().match(/^(?:(\d+):)?(\d{1,2}):(\d{1,2})(?:[.,](\d{1,3}))?/);
    if (!m) return null;
    var frac = m[4] ? parseInt(m[4], 10) / Math.pow(10, m[4].length) : 0;
    return (parseInt(m[1] || '0', 10) * 3600) + parseInt(m[2], 10) * 60 + parseInt(m[3], 10) + frac;
  }
  function clean(t) { return t.replace(/\{[^}]*\}/g, '').replace(/<[^>]+>/g, '').replace(/\\N/gi, '\n').replace(/&nbsp;/g, ' ').trim(); }

  function parse(text) {
    text = text.replace(/^﻿/, '').replace(/\r/g, '');
    var cues = [];
    if (/^\[Script Info\]/m.test(text) || /^Dialogue:/m.test(text)) {
      text.split('\n').forEach(function (line) {
        if (line.indexOf('Dialogue:') !== 0) return;
        var parts = line.slice(9).split(',');
        if (parts.length < 10) return;
        var s = time(parts[1]), e = time(parts[2]);
        var t = clean(parts.slice(9).join(','));
        if (s !== null && e !== null && t) cues.push([s, e, t]);
      });
    } else {
      text.split(/\n\s*\n/).forEach(function (block) {
        var lines = block.split('\n'), i = 0;
        while (i < lines.length && lines[i].indexOf('-->') < 0) i++;
        if (i >= lines.length) return;
        var tm = lines[i].split('-->');
        var s = time(tm[0]), e = time(tm[1]);
        var t = clean(lines.slice(i + 1).join('\n'));
        if (s !== null && e !== null && t) cues.push([s, e, t]);
      });
    }
    return cues.sort(function (a, b) { return a[0] - b[0]; });
  }

  /* First candidate that loads and parses. candidates: array of URLs or a Promise of one. */
  function load(candidates) {
    return Promise.resolve(candidates).then(function (urls) {
      urls = (urls || []).filter(Boolean);
      var i = 0;
      function next() {
        if (i >= urls.length) return null;
        var u = urls[i++];
        return fetchBytes(u).then(function (b) { var c = parse(decode(b)); return c.length ? c : next(); }, next);
      }
      return next();
    });
  }

  /* Folder on the viewer's own server + a file next to the video (movie.mkv → movie.ar.srt). */
  function lookup(title, id, mediaUrl) {
    var urls = [], folder = (AZ.store.settings().subFolder || '').trim();
    var suffixes = ['.ar.srt', '.ara.srt', '.arabic.srt', '.srt', '.ar.vtt', '.vtt', '.ar.ass', '.ass'];
    if (folder) {
      if (!/^https?:\/\//i.test(folder)) folder = 'http://' + folder;
      folder = folder.replace(/\/+$/, '');
      [title, id].filter(Boolean).forEach(function (n) { suffixes.forEach(function (s) { urls.push(folder + '/' + encodeURIComponent(String(n).trim()) + s); }); });
    }
    if (mediaUrl && !/\.m3u8(\?|$)/i.test(mediaUrl)) {
      var m = mediaUrl.match(/^([^?#]+?)(\.[A-Za-z0-9]{2,4})?([?#].*)?$/);
      if (m && m[2]) ['.ar.srt', '.srt', '.ar.vtt', '.vtt'].forEach(function (s) { urls.push(m[1] + s + (m[3] || '')); });
    }
    return urls;
  }

  /* Jellyfin: Arabic text tracks from PlaybackInfo (they may be listed on any one copy), then the folder. */
  function forJellyfin(it) {
    var s = AZ.store.jellyfin();
    if (!s) return [];
    return AZ.jf.post ? AZ.json(s.server + '/Items/' + it.Id + '/PlaybackInfo?UserId=' + s.userId, { headers: { 'X-Emby-Authorization': AZ.jf.auth(s.token) }, timeout: 8000 })
      .then(function (info) {
        var urls = [];
        (info.MediaSources || []).forEach(function (src) {
          (src.MediaStreams || []).forEach(function (st) {
            if (st.Type !== 'Subtitle' || st.IsTextSubtitleStream !== true || !(isArabic(st.Language) || isArabic(st.DisplayTitle))) return;
            if (st.DeliveryUrl) {
              var u = /^https?:/i.test(st.DeliveryUrl) ? st.DeliveryUrl : s.server + (st.DeliveryUrl.charAt(0) === '/' ? '' : '/') + st.DeliveryUrl;
              if (u.indexOf('api_key=') < 0) u += (u.indexOf('?') < 0 ? '?' : '&') + 'api_key=' + encodeURIComponent(s.token);
              urls.push(u);
            } else if (st.Index !== undefined) {
              urls.push(s.server + '/Videos/' + it.Id + '/' + src.Id + '/Subtitles/' + st.Index + '/0/Stream.srt?api_key=' + encodeURIComponent(s.token));
            }
          });
        });
        return urls.filter(function (u, i) { return urls.indexOf(u) === i; }).concat(lookup(it.Name, it.Id, null));
      }).catch(function () { return lookup(it.Name, it.Id, null); }) : [];
  }

  /* Cue showing at time t (binary search). */
  function at(cues, t) {
    var lo = 0, hi = cues.length - 1;
    while (lo <= hi) {
      var mid = (lo + hi) >> 1, c = cues[mid];
      if (t < c[0]) hi = mid - 1; else if (t > c[1]) lo = mid + 1; else return c[2];
    }
    return '';
  }

  return { load: load, lookup: lookup, forJellyfin: forJellyfin, at: at, parse: parse, enabled: function () { return AZ.store.settings().subs !== 'off'; } };
})();
