/* Small helpers shared by every file. Written as ES2015 without async/await so it runs on older LG (webOS 4+) browsers. */
var AZ = window.AZ || {};
window.AZ = AZ;

AZ.platform = (function () {
  if (window.AZNative) return 'android';
  if (window.PalmSystem || /Web0S|webOS/i.test(navigator.userAgent)) return 'webos';
  return 'web';
})();

/* When the UI is opened from the local dev server, cross-site requests go through its /proxy. */
AZ.devProxy = /^https?:$/.test(location.protocol) && location.port === '8765';

function $(sel, root) { return (root || document).querySelector(sel); }
function $all(sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }

/* el('div.card.f', {tabindex: 0, onclick: fn}, [children or text]) */
function el(spec, attrs, kids) {
  var parts = spec.split('.');
  var node = document.createElement(parts[0] || 'div');
  if (parts.length > 1) node.className = parts.slice(1).join(' ');
  if (attrs) {
    Object.keys(attrs).forEach(function (k) {
      var v = attrs[k];
      if (v === undefined || v === null || v === false) return;
      if (k.indexOf('on') === 0 && typeof v === 'function') node.addEventListener(k.slice(2), v);
      else if (k === 'style' && typeof v === 'object') Object.keys(v).forEach(function (s) { node.style[s] = v[s]; });
      else if (k === 'text') node.textContent = v;
      else if (k === 'html') node.innerHTML = v;
      else node.setAttribute(k, v === true ? '' : v);
    });
  }
  if (kids !== undefined && kids !== null) {
    (Array.isArray(kids) ? kids : [kids]).forEach(function (c) {
      if (c === null || c === undefined || c === false) return;
      node.appendChild(typeof c === 'string' || typeof c === 'number' ? document.createTextNode(String(c)) : c);
    });
  }
  return node;
}

function clear(node) { while (node.firstChild) node.removeChild(node.firstChild); return node; }

function cssUrl(u) { return u ? 'url("' + String(u).replace(/"/g, '%22') + '")' : ''; }

/* HTTP: returns a Promise of the response text. opts: {method, body, headers, timeout} */
AZ.http = function (url, opts) {
  opts = opts || {};
  return new Promise(function (resolve, reject) {
    var target = AZ.devProxy && /^https?:\/\//i.test(url) ? '/proxy?u=' + encodeURIComponent(url) : url;
    var xhr = new XMLHttpRequest();
    xhr.open(opts.method || 'GET', target, true);
    xhr.timeout = opts.timeout || 30000;
    var h = opts.headers || {};
    Object.keys(h).forEach(function (k) {
      if (AZ.devProxy) xhr.setRequestHeader('X-Fwd-' + k, h[k]); else xhr.setRequestHeader(k, h[k]);
    });
    xhr.onload = function () {
      if (xhr.status >= 200 && xhr.status < 300) resolve(xhr.responseText);
      else { var e = new Error('HTTP ' + xhr.status); e.status = xhr.status; e.body = xhr.responseText; reject(e); }
    };
    xhr.onerror = function () { var e = new Error('network'); e.status = 0; reject(e); };
    xhr.ontimeout = function () { var e = new Error('timeout'); e.status = 0; reject(e); };
    xhr.send(opts.body || null);
  });
};

AZ.json = function (url, opts) {
  return AZ.http(url, opts).then(function (t) {
    try { return JSON.parse(t); } catch (e) { var err = new Error('notjson'); err.body = t; throw err; }
  });
};

/* Stable colour per name (same palette as the Apple TV app). */
/* Phase 8 — placeholder palettes in red/neutral only (was red/cobalt/yellow/cream). */
AZ.palettes = [['#e6332a', '#f2ebdb'], ['#7a1f1b', '#f2ebdb'], ['#33302f', '#f2ebdb'], ['#f2ebdb', '#e6332a']];
AZ.paletteFor = function (key) {
  var sum = 0, s = String(key || '');
  for (var i = 0; i < s.length; i++) sum = (sum * 31 + s.charCodeAt(i)) & 0x7fffffff;
  return AZ.palettes[sum % AZ.palettes.length];
};

AZ.initials = function (name) {
  var clean = String(name || '').replace(/[\[\(\|].*$/, '').replace(/^[A-Z]{2,3}\s*[:|\-]\s*/, '').trim();
  return clean.slice(0, 2) || '?';
};

/* Phase 9 — unified search: normalise a title for cross-source dedup.
   Lowercase, strip Arabic diacritics, unify alef/teh/yeh forms, drop
   bracketed tags and trailing year/quality tokens ("(2021)", "1080p",
   "4K") and the leading article ("the", "ال") — so "Dune (2021)",
   "DUNE 1080p" and "Dune" all key the same. Only the merge key is
   normalised; the displayed title is never changed. */
AZ.normTitle = function (t) {
  var s = String(t || '').toLowerCase();
  s = s.replace(/[ً-ٰٓ]/g, '');                    /* tashkeel */
  s = s.replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي');
  s = s.replace(/\[[^\]]*\]/g, ' ').replace(/\([^)]*\)/g, ' ');
  s = s.replace(/[^\w\u0600-\u06FF]+/g, ' ');     /* punctuation -> space (keeps Arabic + Latin + digits) */
  s = s.replace(/\s+/g, ' ').trim();
  s = s.replace(/^the\s+/, '').replace(/^ال/, '');
  var tail = /\s+(19\d{2}|20\d{2}|4k|2160p|1440p|1080p|720p|576p|480p|bluray|web[\s-]?dl|hdrip|hdtv|x26[45]|hevc|remux)$/;
  var prev;
  do { prev = s; s = s.replace(tail, ''); } while (s !== prev);
  return s.replace(/\s+/g, ' ').trim();
};

/* Phase 9 — merge one title across sources into a single card.
   entries: [{title, year, kind, poster, rating, source: {key, label, quality, qualityH, open}}].
   Same normalised title + kind merge when the years agree or one side has
   no year; two known different years never merge. First entry wins the
   displayed title/poster; every distinct source is kept for the picker. */
AZ.mergeSearchEntries = function (entries) {
  var groups = [];
  (entries || []).forEach(function (e) {
    if (!e || !e.source) return;
    var norm = AZ.normTitle(e.title);
    if (!norm) return;
    var year = e.year ? String(e.year) : '';
    var found = null;
    for (var i = 0; i < groups.length; i++) {
      var g = groups[i];
      if (g.kind !== e.kind || g.norm !== norm) continue;
      if (g.year && year && g.year !== year) continue;
      found = g; break;
    }
    if (!found) {
      found = { title: e.title, norm: norm, year: year, kind: e.kind, poster: e.poster || '', rating: e.rating || null, sources: [] };
      groups.push(found);
    }
    if (!found.year && year) found.year = year;
    if (!found.poster && e.poster) found.poster = e.poster;
    if (!found.rating && e.rating) found.rating = e.rating;
    var dup = false;
    found.sources.forEach(function (s) { if (s.key === e.source.key) dup = true; });
    if (!dup) found.sources.push(e.source);
  });
  return groups;
};

AZ.fmtTime = function (s) {
  s = Math.max(0, Math.floor(s || 0));
  var h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = s % 60;
  function two(n) { return n < 10 ? '0' + n : '' + n; }
  return (h ? h + ':' + two(m) : m) + ':' + two(x);
};

AZ.fmtClock = function (d) {
  d = d instanceof Date ? d : new Date(d);
  if (isNaN(d.getTime())) return '';
  var h = d.getHours(), m = d.getMinutes();
  return (h % 12 || 12) + ':' + (m < 10 ? '0' + m : m) + (h < 12 ? ' ص' : ' م');
};

AZ.toast = (function () {
  var timer;
  return function (text, ms) {
    var t = $('#toast');
    t.textContent = text;
    t.classList.remove('hidden');
    clearTimeout(timer);
    timer = setTimeout(function () { t.classList.add('hidden'); }, ms || 2600);
  };
})();

AZ.uid = function () { return Date.now().toString(36) + Math.random().toString(36).slice(2, 7); };

/* SHA-256 (FIPS 180-4), synchronous, no dependencies — profile PINs are
   stored as a salted hash, never as plain text. ASCII input only (the PIN
   hash input is always hex salt + digits). Standard implementation. */
AZ.sha256 = function (ascii) {
  function rr(v, a) { return (v >>> a) | (v << (32 - a)); }
  var maxWord = Math.pow(2, 32), result = '';
  var words = [], asciiBitLength = ascii.length * 8;
  var hash = AZ.sha256.h = AZ.sha256.h || [], k = AZ.sha256.k = AZ.sha256.k || [];
  var primeCounter = k.length, isComposite = {};
  for (var candidate = 2; primeCounter < 64; candidate++) {
    if (!isComposite[candidate]) {
      for (var i = 0; i < 313; i += candidate) isComposite[i] = candidate;
      hash[primeCounter] = (Math.pow(candidate, 0.5) * maxWord) | 0;
      k[primeCounter++] = (Math.pow(candidate, 1 / 3) * maxWord) | 0;
    }
  }
  ascii += '\x80';
  while (ascii.length % 64 - 56) ascii += '\x00';
  for (var i = 0; i < ascii.length; i++) {
    var j = ascii.charCodeAt(i);
    if (j >> 8) return '';   /* ASCII only */
    words[i >> 2] |= j << ((3 - i) % 4) * 8;
  }
  words[words.length] = ((asciiBitLength / maxWord) | 0);
  words[words.length] = (asciiBitLength);
  for (var j = 0; j < words.length;) {
    var w = words.slice(j, j += 16), oldHash = hash;
    hash = hash.slice(0, 8);
    for (var i = 0; i < 64; i++) {
      var w15 = w[i - 15], w2 = w[i - 2];
      var a = hash[0], e = hash[4];
      var temp1 = hash[7]
        + (rr(e, 6) ^ rr(e, 11) ^ rr(e, 25))
        + ((e & hash[5]) ^ ((~e) & hash[6]))
        + k[i]
        + (w[i] = (i < 16) ? w[i] : (w[i - 16] + (rr(w15, 7) ^ rr(w15, 18) ^ (w15 >>> 3)) + w[i - 7] + (rr(w2, 17) ^ rr(w2, 19) ^ (w2 >>> 10))) | 0);
      var temp2 = (rr(a, 2) ^ rr(a, 13) ^ rr(a, 22)) + ((a & hash[1]) ^ (a & hash[2]) ^ (hash[1] & hash[2]));
      hash = [(temp1 + temp2) | 0].concat(hash);
      hash[4] = (hash[4] + temp1) | 0;
    }
    for (var i = 0; i < 8; i++) hash[i] = (hash[i] + oldHash[i]) | 0;
  }
  for (var i = 0; i < 8; i++) {
    for (var j = 3; j + 1; j--) {
      var b = (hash[i] >> (j * 8)) & 255;
      result += ((b < 16) ? 0 : '') + b.toString(16);
    }
  }
  return result;
};

AZ.errorText = function (e) {
  if (!e) return 'حدث خطأ غير معروف.';
  if (e.userText) return e.userText;
  if (e.status === 401 || e.status === 403) return 'اسم المستخدم أو كلمة المرور غير صحيحة.';
  if (e.status === 0 || e.message === 'network') return 'تعذر الاتصال بالسيرفر. تأكد من الرابط والإنترنت.';
  if (e.message === 'timeout') return 'السيرفر لم يرد في الوقت المحدد.';
  if (e.message === 'notjson') return 'السيرفر رد بصيغة غير متوقعة. تأكد من الرابط والمنفذ.';
  return 'خطأ: ' + (e.message || e);
};
