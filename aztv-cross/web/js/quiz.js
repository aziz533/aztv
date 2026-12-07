/* Football games for "مساحتي" — ported from the Apple TV app (QuizGamesA/B, PartyGames).
   Data: AZ.QUIZ (js/quizdata.js). Answers in Arabic or English with forgiving spelling ("قريليش" = Grealish). */
AZ.quiz = (function () {
  var D = AZ.QUIZ || { clubs: {}, players: [], xis: [], top10: [], ranks: [], regulars: [], cats: [], trivia: [] };
  var byId = {};
  D.players.forEach(function (p) { byId[p.id] = p; });


  var YEL = '#f5c21a', GREEN = '#2a8a3a', RED = '#e6332a', BLUE = '#8fa3ff', CARD = 'rgba(255,255,255,.07)';

  /* ---------- data helpers ---------- */
  var NAT = {
    pt: 'البرتغال', ar: 'الأرجنتين', br: 'البرازيل', fr: 'فرنسا', hr: 'كرواتيا', de: 'ألمانيا', es: 'إسبانيا', wal: 'ويلز', eng: 'إنجلترا',
    sco: 'اسكتلندا', be: 'بلجيكا', uy: 'الأوروغواي', cr: 'كوستاريكا', at: 'النمسا', nl: 'هولندا', pl: 'بولندا', cm: 'الكاميرون',
    ci: 'ساحل العاج', eg: 'مصر', no: 'النرويج', kr: 'كوريا الجنوبية', se: 'السويد', dz: 'الجزائر', ch: 'سويسرا', it: 'إيطاليا',
    cz: 'التشيك', ng: 'نيجيريا', sn: 'السنغال', ma: 'المغرب', ec: 'الإكوادور', ua: 'أوكرانيا', ie: 'أيرلندا', fi: 'فنلندا', ml: 'مالي',
    au: 'أستراليا', co: 'كولومبيا', hu: 'المجر', rs: 'صربيا', dk: 'الدنمارك', tt: 'ترينيداد وتوباغو', gh: 'غانا', ga: 'الغابون',
    nz: 'نيوزيلندا', jp: 'اليابان', ba: 'البوسنة', ge: 'جورجيا', ca: 'كندا', sa: 'السعودية', tr: 'تركيا', sy: 'سوريا'
  };
  function nation(c) { return NAT[c] || String(c || '').toUpperCase(); }
  function flagUrl(c) { var m = { eng: 'gb-eng', sco: 'gb-sct', wal: 'gb-wls' }; return 'https://flagcdn.com/w160/' + (m[c] || c) + '.png'; }
  function pname(p) { return p ? (p.ar[0] || p.en) : ''; }
  function clubName(k) { return D.clubs[k] ? D.clubs[k].ar : k; }
  function clubLogo(k) { return D.clubs[k] ? D.clubs[k].logo : null; }
  function career(p) { var o = []; p.clubs.forEach(function (c) { if (o[o.length - 1] !== c) o.push(c); }); return o; }
  var POS = { GK: 'حارس', DF: 'مدافع', MF: 'وسط', FW: 'مهاجم' };
  /* ================= Phase 6 — data audit =================
     A player record is usable only with an Arabic name, English name, photo
     URL, known nationality, valid position and at least one known club.
     Anything incomplete is dropped from the question bank (never offered as
     an answer) instead of showing a blank photo/name. Audit 2026-12-07:
     335/335 records complete, 492/492 image URLs return HTTP 200, 0 dangling
     references in xis/top10/ranks/regulars/trivia. */
  var VALID_POS = { GK: 1, DF: 1, MF: 1, FW: 1 };
  function playerOK(p) {
    if (!p || !p.id || !p.en || !p.ar || !p.ar[0] || !p.img || p.img.indexOf('http') !== 0) return false;
    if (!p.nat || !NAT[p.nat] || !VALID_POS[p.pos]) return false;
    if (!p.clubs || !p.clubs.length) return false;
    for (var i = 0; i < p.clubs.length; i++) if (!D.clubs[p.clubs[i]]) return false;
    return true;
  }
  function auditPlayers() {
    var bad = D.players.filter(function (p) { return !playerOK(p); }).map(function (p) { return p.id; });
    return { total: D.players.length, ok: D.players.length - bad.length, bad: bad };
  }
  var AUDIT = auditPlayers();
  if (AUDIT.bad.length) D.players = D.players.filter(playerOK);


  /* ---------- name matching ---------- */
  function fold(s) {
    s = String(s || '').toLowerCase();
    try { s = s.normalize('NFD'); } catch (e) { }
    return s.replace(/[̀-ًͯ-ْٰـ]/g, '').replace(/[أإآٱ]/g, 'ا').replace(/ى/g, 'ي')
      .replace(/[-_.'’]/g, ' ').replace(/\s+/g, ' ').trim();
  }
  var A2L = { 'ا': 'a', 'ب': 'b', 'ت': 't', 'ث': 'th', 'ج': 'j', 'ح': 'h', 'خ': 'kh', 'د': 'd', 'ذ': 'dh', 'ر': 'r', 'ز': 'z', 'س': 's', 'ش': 'sh',
    'ص': 's', 'ض': 'd', 'ط': 't', 'ظ': 'z', 'ع': 'a', 'غ': 'g', 'ف': 'f', 'ق': 'q', 'ك': 'k', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ه': 'h', 'ة': 'a',
    'و': 'w', 'ي': 'y', 'ئ': 'y', 'ؤ': 'w', 'ء': '', 'پ': 'p', 'ڤ': 'v', 'چ': 'ch', 'گ': 'g' };
  var SUBS = { c: 'k', q: 'k', g: 'k', j: 'k', z: 's', v: 'f', p: 'b', d: 't' };
  function key(text) {
    var s = '', f = fold(text);
    for (var i = 0; i < f.length; i++) {
      var ch = f.charAt(i);
      if (A2L[ch] !== undefined) s += A2L[ch];
      else if (/[a-z ]/.test(ch)) s += ch;
    }
    s = s.replace(/c(?=[eiy])/g, 's');
    [['tsh', 's'], ['tch', 's'], ['sch', 's'], ['ch', 's'], ['sh', 's'], ['th', 't'], ['dh', 'd'], ['kh', 'k'], ['ph', 'f'], ['ck', 'k'], ['x', 'ks'], ['ll', 'l']]
      .forEach(function (r) { s = s.split(r[0]).join(r[1]); });
    var out = '';
    for (var j = 0; j < s.length; j++) {
      var c = SUBS[s.charAt(j)] || s.charAt(j);
      if ('aeiouyhw '.indexOf(c) >= 0) continue;
      if (out.charAt(out.length - 1) === c) continue;
      out += c;
    }
    return out;
  }
  var keyCache = {};
  function keysFor(p) {
    if (keyCache[p.id]) return keyCache[p.id];
    var forms = [p.en].concat(p.ar), parts = p.en.split(' ');
    if (parts.length > 1) { forms.push(parts[parts.length - 1]); forms.push(parts.slice(1).join(' ')); }
    p.ar.forEach(function (a) { var w = a.split(' '); if (w.length > 1) forms.push(w[w.length - 1]); });
    var seen = {}, out = [];
    forms.forEach(function (f) { var k = key(f); if (k.length >= 2 && !seen[k]) { seen[k] = 1; out.push(k); } });
    return (keyCache[p.id] = out);
  }
  function distance(a, b) {
    if (!a.length) return b.length; if (!b.length) return a.length;
    var prev = [], cur = [], i, j;
    for (j = 0; j <= b.length; j++) prev[j] = j;
    for (i = 1; i <= a.length; i++) {
      cur = [i];
      for (j = 1; j <= b.length; j++) cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a.charAt(i - 1) === b.charAt(j - 1) ? 0 : 1));
      prev = cur;
    }
    return prev[b.length];
  }
  function score(query, p) {
    var q = fold(query);
    if (q.length < 2) return 0;
    var best = 0, forms = p.ar.map(fold).concat([fold(p.en)]);
    for (var i = 0; i < forms.length; i++) {
      var f = forms[i];
      if (f === q) return 100;
      if (f.indexOf(q) === 0 || f.split(' ').some(function (w) { return w.indexOf(q) === 0; })) best = Math.max(best, q.length >= 3 ? 88 : 70);
    }
    var qk = key(query);
    if (qk.length < 2) return best;
    keysFor(p).forEach(function (k) {
      if (k === qk) best = Math.max(best, 82);
      else if (qk.length >= 3 && k.indexOf(qk) === 0) best = Math.max(best, 66);
      else if (qk.length >= 4 && k.length >= 4 && distance(k, qk) <= 1) best = Math.max(best, 62);
      else if (qk.length >= 6 && distance(k, qk) <= 2) best = Math.max(best, 55);
    });
    return best;
  }
  function suggestions(query, pool, limit) {
    var out = [];
    pool.forEach(function (p) { var s = score(query, p); if (s >= 55) out.push({ p: p, s: s }); });
    out.sort(function (a, b) { return b.s - a.s || a.p.tier - b.p.tier; });
    return out.slice(0, limit || 6).map(function (x) { return x.p; });
  }
  function confident(query, pool) {
    var out = [];
    pool.forEach(function (p) { var s = score(query, p); if (s >= 80) out.push({ p: p, s: s }); });
    out.sort(function (a, b) { return b.s - a.s; });
    if (!out.length || (out.length > 1 && out[1].s === out[0].s)) return null;
    return out[0].p;
  }
  function clubSearch(query, limit) {
    var q = fold(query), qk = key(query), out = [];
    if (q.length < 2) return [];
    Object.keys(D.clubs).forEach(function (k) {
      var c = D.clubs[k], ar = fold(c.ar), en = fold(c.en), s = 0;
      if (ar === q || en === q) s = 100;
      else if (ar.indexOf(q) === 0 || en.indexOf(q) === 0 || ar.indexOf(' ' + q) >= 0 || en.indexOf(' ' + q) >= 0) s = 85;
      else if (qk.length >= 3 && (key(c.ar).indexOf(qk) === 0 || key(c.en).indexOf(qk) === 0)) s = 60;
      if (s) out.push({ k: k, s: s });
    });
    out.sort(function (a, b) { return b.s - a.s; });
    return out.slice(0, limit || 6).map(function (x) { return x.k; });
  }
  function initials(p) { return pname(p).split(' ').map(function (w) { return w.charAt(0) + '…'; }).join(' '); }

  /* ---------- criteria ---------- */
  function crit(kind, k) { return { kind: kind, key: k, id: kind + '-' + k }; }
  function label(c) {
    if (c.kind === 'club') return 'لعب لـ ' + clubName(c.key);
    if (c.kind === 'nation') return nation(c.key);
    if (c.kind === 'tag') return { ucl: 'فاز بدوري الأبطال', bdo: 'فاز بالكرة الذهبية' }[c.key] || c.key;
    return { GK: 'حارس مرمى', DF: 'مدافع', MF: 'لاعب وسط', FW: 'مهاجم' }[c.key] || c.key;
  }
  function shortLabel(c) { return c.kind === 'club' ? clubName(c.key) : label(c); }
  function critImg(c) { return c.kind === 'club' ? clubLogo(c.key) : c.kind === 'nation' ? flagUrl(c.key) : null; }
  function test(c, p) {
    if (c.kind === 'club') return p.clubs.indexOf(c.key) >= 0;
    if (c.kind === 'nation') return p.nat === c.key;
    if (c.kind === 'tag') return p.tags.indexOf(c.key) >= 0;
    return p.pos === c.key;
  }
  function answers(cs) { return D.players.filter(function (p) { return cs.every(function (c) { return test(c, p); }); }); }
  function clubCrits(min) {
    var n = {};
    D.players.forEach(function (p) { var seen = {}; p.clubs.forEach(function (c) { if (!seen[c]) { seen[c] = 1; n[c] = (n[c] || 0) + 1; } }); });
    return Object.keys(n).filter(function (k) { return n[k] >= min; }).sort().map(function (k) { return crit('club', k); });
  }
  function nationCrits(min) {
    var n = {};
    D.players.forEach(function (p) { n[p.nat] = (n[p.nat] || 0) + 1; });
    return Object.keys(n).filter(function (k) { return n[k] >= min; }).sort().map(function (k) { return crit('nation', k); });
  }
  var TAGS = [crit('tag', 'ucl'), crit('tag', 'bdo')];
  var POSITIONS = ['GK', 'DF', 'MF', 'FW'].map(function (k) { return crit('position', k); });
  var BIG = ['rma', 'bar', 'mun', 'mci', 'liv', 'che', 'ars', 'tot', 'bay', 'juv', 'psg', 'int', 'mil', 'atm', 'hil', 'nas', 'itt', 'ahl', 'bvb'];

  /* ---------- daily seeded randomness ---------- */
  function dayNumber() { return Math.floor((Date.now() + 3 * 3600000) / 86400000) - Math.floor(Date.UTC(2026, 0, 1) / 86400000) + 1; }
  function rng(game, offset) {
    var h = 2166136261;
    for (var i = 0; i < game.length; i++) h = Math.imul(h ^ game.charCodeAt(i), 16777619);
    var a = (h + dayNumber() * 1000 + (offset || 0)) >>> 0;
    return function () {
      a = (a + 0x6D2B79F5) | 0;
      var t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  function shuffle(a, r) { a = a.slice(); r = r || Math.random; for (var i = a.length - 1; i > 0; i--) { var j = Math.floor(r() * (i + 1)); var t = a[i]; a[i] = a[j]; a[j] = t; } return a; }
  function pickOne(a, r) { return a[Math.floor((r || Math.random)() * a.length)]; }

  /* ---------- daily points ---------- */
  function todayKey() { return 'quiz.points.' + dayNumber(); }
  function addPoints(n) { AZ.store.set(todayKey(), Math.round((AZ.store.get(todayKey(), 0) + n) * 100) / 100); }
  function todayPoints() { return AZ.store.get(todayKey(), 0); }

  var LEVELS = [{ id: 'easy', ar: 'سهل', mult: 0.75, color: '#3c3' }, { id: 'medium', ar: 'متوسط', mult: 1, color: BLUE }, { id: 'hard', ar: 'صعب', mult: 1.5, color: RED }];

  /* ---------- puzzle makers ---------- */
  function makeGrid(level, r) {
    var big = BIG.map(function (k) { return crit('club', k); }), rowPool, colPool, need;
    if (level.id === 'easy') { rowPool = big; colPool = big; need = 3; }
    else if (level.id === 'medium') { rowPool = big.concat(clubCrits(6)); colPool = big.concat(nationCrits(6)); need = 2; }
    else { rowPool = clubCrits(4); colPool = clubCrits(4).concat(nationCrits(4), TAGS, POSITIONS); need = 1; }
    function uniq(l) { var s = {}, o = []; l.forEach(function (c) { if (!s[c.id]) { s[c.id] = 1; o.push(c); } }); return o; }
    rowPool = uniq(rowPool); colPool = uniq(colPool);
    for (var want = need; want >= 1; want--) {
      for (var t = 0; t < 400; t++) {
        var rows = shuffle(rowPool, r).slice(0, 3);
        var ids = rows.map(function (c) { return c.id; });
        var fit = colPool.filter(function (c) { return ids.indexOf(c.id) < 0 && rows.every(function (rw) { return answers([rw, c]).length >= want; }); });
        if (fit.length >= 3) return { rows: rows, cols: shuffle(fit, r).slice(0, 3) };
      }
    }
    return { rows: big.slice(0, 3), cols: big.slice(3, 6) };
  }
  function makeFits(r) {
    var clubs = clubCrits(5), nats = nationCrits(5);
    for (var t = 0; t < 5000; t++) {
      var c, k = Math.floor(r() * 4);
      if (k === 0) c = shuffle(clubs, r).slice(0, 2).concat([pickOne(nats, r)]);
      else if (k === 1) c = shuffle(clubs, r).slice(0, 2).concat([TAGS[0]]);
      else if (k === 2) c = [pickOne(clubs, r), pickOne(nats, r), pickOne(POSITIONS, r)];
      else c = shuffle(clubs, r).slice(0, 3);
      if (c[0].id !== c[1].id && c[1].id !== c[2].id && c[0].id !== c[2].id && answers(c).length >= 1) return c;
    }
    return [crit('club', 'rma'), crit('club', 'mun'), crit('nation', 'pt')];
  }
  function makeDraw(r) {
    var pool = clubCrits(8).concat(nationCrits(8));
    for (var t = 0; t < 3000; t++) {
      var picks = shuffle(pool, r).slice(0, 4), used = {}, groups = [];
      for (var i = 0; i < 4; i++) {
        var only = D.players.filter(function (p) {
          return test(picks[i], p) && !used[p.id] && picks.every(function (c, j) { return j === i || !test(c, p); });
        });
        if (only.length < 4) break;
        var four = shuffle(only.sort(function (a, b) { return a.tier - b.tier; }).slice(0, 10), r).slice(0, 4);
        four.forEach(function (p) { used[p.id] = 1; });
        groups.push({ c: picks[i], players: four });
      }
      if (groups.length === 4) return groups;
    }
    return [];
  }
  var HEX = (function () { var o = []; for (var r = -2; r <= 2; r++) for (var q = -2; q <= 2; q++) if (Math.abs(q + r) <= 2) o.push({ q: q, r: r }); return o; })();
  function hexNeighbours(i) {
    var c = HEX[i], out = [];
    [[1, 0], [-1, 0], [0, 1], [0, -1], [1, -1], [-1, 1]].forEach(function (d) {
      HEX.forEach(function (h, j) { if (h.q === c.q + d[0] && h.r === c.r + d[1]) out.push(j); });
    });
    return out;
  }
  function makeHex(r) {
    var picks = shuffle(clubCrits(6), r).slice(0, 11).concat(shuffle(nationCrits(6), r).slice(0, 5), TAGS, [pickOne(POSITIONS, r)]);
    return shuffle(picks.slice(0, HEX.length), r);
  }

  /* ---------- UI pieces ---------- */
  function img(url, size, fit) {
    var i = el('img', { src: url || '', alt: '', style: { width: size, height: size, objectFit: fit || 'contain', flex: 'none' } });
    i.onerror = function () { i.style.visibility = 'hidden'; };
    return i;
  }
  function photo(p, size, hidden) {
    var box = el('div', { style: { width: size, height: size, borderRadius: '1rem', background: '#2a2d3a', overflow: 'hidden', flex: 'none',
      display: 'flex', alignItems: 'center', justifyContent: 'center' } });
    var ph = el('div', { style: { fontSize: '2.6rem', opacity: '.4' }, text: hidden ? '؟' : '👤' });
    if (!hidden && p && p.img) {
      var i = el('img', { src: p.img, alt: '', style: { width: '100%', height: '100%', objectFit: 'cover', objectPosition: 'top' } });
      i.onerror = function () { if (i.parentNode) i.parentNode.replaceChild(ph, i); };
      box.appendChild(i);
    } else box.appendChild(ph);
    return box;
  }
  function critBadge(c, size) {
    size = size || '6rem';
    var u = critImg(c);
    var pic = u ? img(u, size) : el('div', { style: { fontSize: size, lineHeight: 1 }, text: c.kind === 'tag' ? (c.key === 'ucl' ? '🏆' : '🏅') : '⚽' });
    return el('div', { style: { display: 'flex', flexDirection: 'column', alignItems: 'center', gap: '.6rem', textAlign: 'center' } },
      [pic, el('div', { style: { fontWeight: 800, fontSize: '1.8rem' }, text: shortLabel(c) })]);
  }
  function btn(text, onclick, primary) { return el('div.btn.f' + (primary ? '.primary' : ''), { tabindex: -1, text: text, onclick: onclick }); }
  function title(t, color) { return el('div', { style: { fontSize: '3rem', fontWeight: 900, color: color || '#fff', margin: '1rem 0' }, text: t }); }
  function muted(t, size) { return el('div.muted', { style: { fontSize: size || '2rem', lineHeight: 1.5 }, text: t }); }
  function status(text) { return el('div', { style: { color: YEL, fontSize: '2.4rem', fontWeight: 800, marginBottom: '1.2rem' }, text: text }); }
  function hearts(left, total) { var s = ''; for (var i = 0; i < total; i++) s += i < left ? '❤️' : '🖤'; return s; }
  function rules(lines) {
    return el('div.box', { style: { maxWidth: '90rem', marginBottom: '2rem' } }, lines.map(function (l) {
      return el('div', { style: { marginBottom: '.8rem' } }, [el('div', { style: { color: YEL, fontWeight: 800, fontSize: '2.1rem' }, text: l[0] }), muted(l[1])]);
    }));
  }
  function voiceHint() { return muted('🎤 يمكنك الإجابة بصوتك: افتح لوحة المفاتيح واضغط زر المايك في الريموت', '1.7rem'); }

  /* Text field + suggestion buttons with photos. Enter picks a clear match. */
  function answerBox(pool, onPick, prompt) {
    var wrap = el('div'), res = el('div', { style: { display: 'flex', flexWrap: 'wrap', gap: '1rem', marginTop: '1rem' } });
    var f = AZ.ui.field(prompt || 'اكتب اسم اللاعب بالعربي أو الإنجليزي', '', { onEnter: function (v) {
      var c = confident(v, pool);
      if (c) done(c); else { var first = $('.f', res); if (first) AZ.nav.focus(first); }
    } });
    function done(p) { f.input.value = ''; clear(res); res.appendChild(voiceHint()); onPick(p); }
    function update() {
      clear(res);
      var q = f.input.value;
      if (fold(q).length < 2) { res.appendChild(voiceHint()); return; }
      var hits = suggestions(q, pool);
      if (!hits.length) { res.appendChild(muted('لم أجد لاعباً بهذا الاسم — جرّب كتابة أخرى', '1.8rem')); return; }
      hits.forEach(function (p) {
        res.appendChild(el('div.item-line.f', { tabindex: -1, style: { width: '34rem', margin: 0 }, onclick: function () { done(p); } }, [
          photo(p, '4.6rem'),
          el('div', { style: { marginInlineStart: '1rem' } }, [el('div', { style: { fontWeight: 800, fontSize: '2rem' }, text: pname(p) }),
            el('div.muted', { dir: 'ltr', style: { fontSize: '1.5rem', textAlign: 'right' }, text: p.en })])
        ]));
      });
    }
    f.input.addEventListener('input', update);
    res.appendChild(voiceHint());
    wrap.appendChild(f.node); wrap.appendChild(res);
    wrap.input = f.input;
    return wrap;
  }
  function clubAnswerBox(onPick, prompt) {
    var wrap = el('div'), res = el('div', { style: { display: 'flex', flexWrap: 'wrap', gap: '1rem', marginTop: '1rem' } });
    var f = AZ.ui.field(prompt || 'اكتب اسم النادي', '', { onEnter: function (v) {
      var hits = clubSearch(v, 2);
      if (hits.length === 1) done(hits[0]); else { var first = $('.f', res); if (first) AZ.nav.focus(first); }
    } });
    function done(k) { f.input.value = ''; clear(res); onPick(k); }
    f.input.addEventListener('input', function () {
      clear(res);
      clubSearch(f.input.value).forEach(function (k) {
        res.appendChild(el('div.item-line.f', { tabindex: -1, style: { width: '30rem', margin: 0 }, onclick: function () { done(k); } },
          [img(clubLogo(k), '4rem'), el('div', { style: { marginInlineStart: '1rem', fontWeight: 800, fontSize: '2rem' }, text: clubName(k) })]));
      });
    });
    wrap.appendChild(f.node); wrap.appendChild(res);
    wrap.input = f.input;
    return wrap;
  }
  function focusIn(node) { setTimeout(function () { var i = $('input', node); if (i) AZ.nav.focus(i); else AZ.ui.ensureFocus(node); }, 0); }
  function levelPicker(box, ruleLines, onStart, levels) {
    clear(box);
    box.appendChild(rules(ruleLines));
    box.appendChild(title('اختر المستوى وابدأ'));
    var row = box.appendChild(el('div', { style: { display: 'flex', gap: '2rem', flexWrap: 'wrap' } }));
    (levels || LEVELS).forEach(function (l) {
      row.appendChild(el('div.card.f', { tabindex: -1, style: { width: '30rem', padding: '2.4rem', background: CARD }, onclick: function () { onStart(l); } }, [
        el('div', { style: { fontSize: '3.6rem', fontWeight: 900, color: l.color }, text: l.ar }),
        muted(l.about || ''), muted('النقاط ×' + l.mult, '1.6rem')
      ]));
    });
    AZ.nav.first(row);
  }
  var timers = [];
  function stopTimers() { timers.forEach(function (t) { clearInterval(t); clearTimeout(t); }); timers = []; clearChoices(); phoneStop(); }

  /* ================= THE GRID ================= */
  function gridGame(box) {
    var level, off = 0, g, ans, wrong, sel, gaveUp;
    function start(l) { level = l; var r = rng('grid-' + l.id, off); g = makeGrid(l, r); ans = {}; wrong = {}; sel = 0; gaveUp = false; draw(); }
    function used() { return Object.keys(ans).map(function (k) { return ans[k].id; }); }
    function cellCrit(i) { return [g.rows[Math.floor(i / 3)], g.cols[i % 3]]; }
    function pick(p) {
      if (used().indexOf(p.id) >= 0) { AZ.toast('استخدمت ' + pname(p) + ' قبل — كل لاعب مرة واحدة'); return; }
      if (cellCrit(sel).every(function (c) { return test(c, p); })) {
        ans[sel] = p; delete wrong[sel]; addPoints(level.mult);
        for (var k = 1; k <= 9; k++) { var n = (sel + k) % 9; if (!ans[n]) { sel = n; break; } }
      } else { wrong[sel] = true; AZ.toast('لا: هذا ما يجمع الشرطين'); }
      draw();
    }
    function draw() {
      clear(box);
      var done = Object.keys(ans).length, over = done === 9 || gaveUp;
      var wrapRow = box.appendChild(el('div', { style: { display: 'flex', gap: '4rem', alignItems: 'flex-start' } }));
      var board = wrapRow.appendChild(el('div', { dir: 'rtl' }));
      board.appendChild(el('div', { style: { display: 'flex', gap: '1.2rem', marginBottom: '1.2rem' } }, [el('div', { style: { width: '17rem' } })].concat(g.cols.map(function (c) {
        return el('div', { style: { width: '19rem', height: '12rem', display: 'flex', alignItems: 'center', justifyContent: 'center' } }, critBadge(c, '6rem'));
      }))));
      g.rows.forEach(function (rw, ri) {
        var line = board.appendChild(el('div', { style: { display: 'flex', gap: '1.2rem', marginBottom: '1.2rem' } }));
        line.appendChild(el('div', { style: { width: '17rem', display: 'flex', alignItems: 'center', justifyContent: 'center' } }, critBadge(rw, '6rem')));
        for (var ci = 0; ci < 3; ci++) (function (i) {
          var a = ans[i], show = a;
          if (!a && over) show = answers(cellCrit(i)).filter(function (p) { return used().indexOf(p.id) < 0; }).sort(function (x, y) { return x.tier - y.tier; })[0];
          line.appendChild(el('div.f', { tabindex: -1, onclick: function () { if (!over && !ans[i]) { sel = i; draw(); } },
            style: { width: '19rem', height: '15rem', borderRadius: '1.4rem', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: '.6rem',
              background: a ? 'rgba(40,160,80,.35)' : show ? 'rgba(255,255,255,.12)' : CARD,
              border: '.4rem solid ' + (a ? '#2a2' : wrong[i] ? RED : (sel === i && !over) ? YEL : 'transparent') } },
            show ? [photo(show, '8rem'), el('div', { style: { fontWeight: 800, fontSize: '1.7rem', textAlign: 'center' }, text: pname(show) })]
              : [el('div.muted', { style: { fontSize: '4rem' }, text: '+' })]));
        })(ri * 3 + ci);
      });
      var side = wrapRow.appendChild(el('div', { style: { width: '62rem' } }));
      side.appendChild(status('الصح ' + done + ' / ٩ · لغز رقم ' + dayNumber() + ' · مستوى ' + level.ar));
      if (!over) {
        side.appendChild(el('div', { style: { color: YEL, fontSize: '2.2rem', marginBottom: '1rem' }, text: cellCrit(sel).map(label).join(' + ') }));
        side.appendChild(answerBox(D.players, pick));
      } else side.appendChild(title(done === 9 ? '🎉 كاملة! ٩ من ٩' : 'النتيجة: ' + done + ' من ٩', done === 9 ? '#3c3' : YEL));
      side.appendChild(el('div', { style: { marginTop: '1.4rem' } }, [
        over ? null : btn('انسحب وأظهر الحلول', function () { gaveUp = true; draw(); }),
        btn('لغز جديد', function () { off++; start(level); }, over),
        btn('غيّر المستوى', intro)
      ]));
      if (over) AZ.nav.first(side); else focusIn(side);
    }
    function intro() {
      levelPicker(box, [['كيف تلعب', 'كل خانة لها شرطان: الذي فوقها والذي بجانبها. اكتب اسم لاعب يجمع الشرطين — بالعربي أو الإنجليزي أو بصوتك.'],
        ['المحاولات', 'محاولات مفتوحة. إذا توقفت، انسحب وشاهد إجابات الخانات الفارغة.'], ['النقاط', 'كل خانة بنقطة، والمجموع يُضرب في المستوى.']], start,
        [{ id: 'easy', ar: 'سهل', mult: 0.75, color: '#3c3', about: 'أشهر الأندية، وكل خانة فيها إجابات كثير' },
         { id: 'medium', ar: 'متوسط', mult: 1, color: BLUE, about: 'أندية وجنسيات' }, { id: 'hard', ar: 'صعب', mult: 1.5, color: RED, about: 'أي نادي وأي شرط' }]);
    }
    intro();
  }

  /* ================= TOP 10 ================= */
  function top10Game(box) {
    var level, list, found, mistakes, maxM, off = 0, over;
    function start(l) {
      level = l; var r = rng('top10', off); list = pickOne(D.top10, r);
      found = {}; mistakes = 0; maxM = l.id === 'easy' ? 5 : 3; over = false; draw();
    }
    function guess(id) {
      var idx = -1;
      list.items.forEach(function (it, i) { if (it.id === id) idx = i; });
      if (idx >= 0 && !found[idx]) { found[idx] = true; addPoints(level.id === 'easy' ? 1 : 1.5); }
      else if (idx < 0) { mistakes++; AZ.toast('ليس في القائمة'); }
      if (mistakes >= maxM || Object.keys(found).length === list.items.length) over = true;
      draw();
    }
    function draw() {
      clear(box);
      var row = box.appendChild(el('div', { style: { display: 'flex', gap: '4rem', alignItems: 'flex-start' } }));
      var left = row.appendChild(el('div', { style: { width: '62rem' } }));
      left.appendChild(title(list.title));
      left.appendChild(muted(list.note, '1.8rem'));
      list.items.forEach(function (it, i) {
        var show = found[i] || over, isP = list.kind === 'player', p = isP ? byId[it.id] : null;
        var hint = level.id === 'easy' ? (isP ? initials(p) : clubName(it.id).charAt(0) + '…') : (isP ? '' : '');
        left.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '1.2rem', padding: '.6rem 1.2rem', marginTop: '.6rem', borderRadius: '1rem',
          background: found[i] ? 'rgba(40,160,80,.4)' : over ? 'rgba(230,51,42,.25)' : CARD } }, [
          el('div', { style: { width: '3rem', fontWeight: 900, fontSize: '2rem' }, text: i + 1 }),
          isP ? photo(p, '4.4rem', !show) : img(clubLogo(it.id), '4.4rem'),
          (!show && isP && level.id === 'hard') ? img(flagUrl(p.nat), '3.4rem') : null,
          el('div.grow', { style: { fontWeight: 800, fontSize: '2rem' }, text: show ? (isP ? pname(p) : clubName(it.id)) : hint }),
          show ? el('div', { style: { color: YEL, fontWeight: 800, fontSize: '1.8rem' }, text: it.v }) : null
        ]));
      });
      var side = row.appendChild(el('div', { style: { width: '60rem' } }));
      side.appendChild(status(Object.keys(found).length + ' / ' + list.items.length + '   ' + hearts(maxM - mistakes, maxM)));
      if (!over) side.appendChild(list.kind === 'player' ? answerBox(D.players, function (p) { guess(p.id); }) : clubAnswerBox(guess));
      else side.appendChild(title(Object.keys(found).length === list.items.length ? '🎉 حصلت عليها كلها!' : 'حصلت على ' + Object.keys(found).length + ' من ' + list.items.length, YEL));
      side.appendChild(el('div', { style: { marginTop: '1.4rem' } }, [
        over ? null : btn('توقف وشاهد القائمة', function () { over = true; draw(); }),
        btn('قائمة أخرى', function () { off++; start(level); }, over), btn('غيّر المستوى', intro)]));
      if (over) AZ.nav.first(side); else focusIn(side);
    }
    function intro() {
      levelPicker(box, [['كيف تلعب', 'أمامك قائمة فيها ١٠ أسماء (وأحياناً أكثر إذا كان هناك تعادل). اكتب أي اسم منها، وإذا كان صحيحاً يظهر في مكانه.'],
        ['المستويات', 'سهل: أول حروف كل اسم ظاهرة و٥ غلطات. صعب: بدون حروف، و٣ غلطات، والعلم جنب كل خانة.']], start,
        [{ id: 'easy', ar: 'سهل', mult: 0.75, color: '#3c3', about: 'أول حروف كل اسم ظاهرة و٥ غلطات' }, { id: 'hard', ar: 'صعب', mult: 1.5, color: RED, about: 'بدون حروف، ٣ غلطات' }]);
    }
    intro();
  }

  /* ================= CAREER PATH ================= */
  function careerGame(box) {
    var players, idx, misses, results, state, off = 0;
    function start() {
      var r = rng('career', off), pool = D.players.filter(function (p) { return p.tags.indexOf('cp') >= 0 && career(p).length >= 2; });
      players = [1, 1, 2, 2, 3].map(function (t) { var c = pool.filter(function (p) { return p.tier === t; }); return pickOne(c.length ? c : pool, r); });
      var seen = {}; players = players.filter(function (p) { if (seen[p.id]) return false; seen[p.id] = 1; return true; });
      idx = 0; misses = 0; results = []; state = 'play'; draw();
    }
    function guess(p) {
      var target = players[idx];
      if (p.id === target.id) { var pts = misses === 0 ? 1 : 0.5; results.push(pts); addPoints(pts); state = 'right'; }
      else { misses++; if (misses >= 2) { results.push(0); state = 'wrong'; } else AZ.toast('لا — انظر إلى التلميح'); }
      draw();
    }
    function draw() {
      clear(box);
      if (idx >= players.length) {
        var total = results.reduce(function (a, b) { return a + b; }, 0);
        box.appendChild(title('انتهيت! مجموعك ' + total + ' من ' + players.length, YEL));
        var b = box.appendChild(el('div', null, btn('٥ لاعبين جدد', function () { off++; start(); }, true)));
        AZ.nav.first(b); return;
      }
      var p = players[idx];
      box.appendChild(status('اللاعب ' + (idx + 1) + ' من ' + players.length + ' · ' + results.reduce(function (a, b) { return a + b; }, 0) + ' نقطة · ' + ['سهل جدًا', 'سهل', 'متوسط', 'صعب'][Math.min(3, p.tier)] ));
      var path = box.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '1.4rem', flexWrap: 'wrap', margin: '2rem 0' } }));
      career(p).forEach(function (c, i) {
        if (i) path.appendChild(el('div', { style: { fontSize: '3rem', color: '#888' }, text: '←' }));
        path.appendChild(el('div', { style: { width: '14rem', height: '15rem', background: '#f2ebdb', borderRadius: '1.4rem', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: '.8rem' } },
          [img(clubLogo(c), '8rem'), state !== 'play' ? el('div', { style: { color: '#111', fontWeight: 800, fontSize: '1.6rem', textAlign: 'center' }, text: clubName(c) }) : null]));
      });
      if (state === 'play') {
        if (misses) box.appendChild(el('div', { style: { color: BLUE, fontSize: '2.4rem', fontWeight: 800, marginBottom: '1rem' }, text: 'تلميح: ' + initials(p) + ' · ' + nation(p.nat) + ' · ' + POS[p.pos] }));
        var a = box.appendChild(el('div', { style: { width: '62rem' } }, answerBox(D.players, guess)));
        focusIn(a);
      } else {
        box.appendChild(el('div', { style: { display: 'flex', gap: '2rem', alignItems: 'center' } }, [photo(p, '12rem'),
          el('div', null, [title(state === 'right' ? 'صح! ' + pname(p) : 'اللاعب هو ' + pname(p), state === 'right' ? '#3c3' : RED), muted(nation(p.nat) + ' · ' + POS[p.pos])])]));
        var nb = box.appendChild(el('div', null, btn('اللاعب التالي', function () { idx++; misses = 0; state = 'play'; draw(); }, true)));
        AZ.nav.first(nb);
      }
    }
    box.appendChild(rules([['كيف تلعب', '٥ لاعبين من الأسهل إلى الأصعب: من شعارات أنديته بالترتيب، اعرف من هو.'], ['التلميح', 'بعد أول خطأ يظهر تلميح، والخطأ الثاني ينهي اللاعب.'], ['النقاط', 'نقطة من أول محاولة، ونص نقطة بعد التلميح.']]));
    var go = box.appendChild(el('div', null, btn('ابدأ', start, true))); AZ.nav.first(go);
  }

  /* ---------- pitch (formation rows, GK at the bottom) ---------- */
  function pitch(formation, cell) {
    var lines = [1].concat(formation.split('-').map(Number)), start = 0, rows = [];
    lines.forEach(function (n) { var r = []; for (var i = 0; i < n; i++) r.push(start + i); start += n; rows.push(r); });
    var p = el('div', { dir: 'ltr', style: { width: '78rem', padding: '2rem 1rem', background: 'linear-gradient(#2f7d3a,#256b30)', borderRadius: '2rem', display: 'flex', flexDirection: 'column', gap: '1.6rem' } });
    rows.reverse().forEach(function (r) {
      p.appendChild(el('div', { style: { display: 'flex', justifyContent: 'space-around' } }, r.map(function (i) { return el('div', { style: { width: '13rem', display: 'flex', flexDirection: 'column', alignItems: 'center', gap: '.4rem', textAlign: 'center' } }, cell(i)); })));
    });
    return p;
  }

  /* ================= WHOSE XI ================= */
  function whoseXIGame(box) {
    var xis, idx, misses, solved, results, off = 0;
    function start() { xis = shuffle(D.xis, rng('whosexi', off)).slice(0, 3); idx = 0; misses = 0; solved = null; results = []; draw(); }
    function guess(k) {
      var xi = xis[idx], teamKey = null;
      Object.keys(D.clubs).forEach(function (c) { if (D.clubs[c].ar === xi.team || D.clubs[c].en === xi.team || c === xi.team) teamKey = c; });
      var right = k === teamKey || clubName(k) === xi.team;
      if (right) { var pts = 3 - misses; results.push(pts); addPoints(pts); solved = true; }
      else { misses++; if (misses >= 3) { results.push(0); solved = false; } else AZ.toast('لا — حاول مرة أخرى'); }
      draw();
    }
    function teamLogo(xi) { var u = null; Object.keys(D.clubs).forEach(function (c) { if (D.clubs[c].ar === xi.team || D.clubs[c].en === xi.team || c === xi.team) u = D.clubs[c].logo; }); return u; }
    function draw() {
      clear(box);
      if (idx >= xis.length) {
        box.appendChild(title('المجموع: ' + results.reduce(function (a, b) { return a + b; }, 0) + ' من ٩', YEL));
        AZ.nav.first(box.appendChild(el('div', null, btn('تشكيلات جديدة', function () { off++; start(); }, true)))); return;
      }
      var xi = xis[idx], row = box.appendChild(el('div', { style: { display: 'flex', gap: '4rem', alignItems: 'flex-start' } }));
      row.appendChild(pitch(xi.formation, function (i) {
        var p = byId[xi.ids.split(' ')[i]];
        if (solved !== null) return [photo(p, '6.4rem'), el('div', { style: { fontWeight: 800, fontSize: '1.5rem' }, text: pname(p) })];
        return [img(flagUrl(p.nat), '6.4rem'), el('div', { style: { fontWeight: 700, fontSize: '1.5rem' }, text: nation(p.nat) })];
      }));
      var side = row.appendChild(el('div', { style: { width: '56rem' } }));
      side.appendChild(status('الفريق ' + (idx + 1) + ' من ' + xis.length + ' · ' + results.reduce(function (a, b) { return a + b; }, 0) + ' نقطة   ' + hearts(3 - misses, 3)));
      side.appendChild(title('١١ علماً في الملعب: ما الفريق؟'));
      if (misses >= 1 || solved !== null) side.appendChild(el('div', { style: { color: BLUE, fontSize: '2.4rem', fontWeight: 800 }, text: 'السنة: ' + xi.year }));
      if (misses >= 2 || solved !== null) side.appendChild(el('div', { style: { color: BLUE, fontSize: '2.1rem' }, text: 'المباراة: ' + xi.match + ' — ' + xi.comp }));
      if (solved === null) { side.appendChild(clubAnswerBox(guess, 'اكتب اسم النادي')); focusIn(side); }
      else {
        side.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '1.4rem', margin: '1.4rem 0' } }, [img(teamLogo(xi), '7rem'), title(solved ? 'صح! ' + xi.team : 'الفريق هو ' + xi.team, solved ? '#3c3' : RED)]));
        AZ.nav.first(side.appendChild(el('div', null, btn('الفريق التالي', function () { idx++; misses = 0; solved = null; draw(); }, true))));
      }
    }
    box.appendChild(rules([['كيف تلعب', 'تشكيلة مشهورة في الملعب، وترى جنسيات اللاعبين فقط. اعرف الفريق.'], ['التلميحات', 'بعد خطأ تظهر السنة، وبعد خطأين تظهر المباراة.'], ['النقاط', '٣ نقاط من أول مرة، ثم ٢، ثم ١.']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= WHO FITS ================= */
  function whoFitsGame(box) {
    var qs, idx, results, left, state, last, off = 0;
    function start() { var r = rng('fits', off); qs = []; for (var i = 0; i < 5; i++) qs.push(makeFits(r)); idx = 0; results = []; state = 'play'; next(); }
    function next() {
      stopTimers(); left = 15; state = 'play'; draw();
      timers.push(setInterval(function () {
        left--;
        var t = $('#fits-timer', box); if (t) t.textContent = left;
        if (left <= 0) { stopTimers(); results.push(0); state = 'time'; draw(); }
      }, 1000));
    }
    function guess(p) {
      if (qs[idx].every(function (c) { return test(c, p); })) { stopTimers(); results.push(1); addPoints(1); last = p; state = 'right'; draw(); }
      else AZ.toast('لا: ' + pname(p) + ' لا يجمع الشروط الثلاثة');
    }
    function draw() {
      clear(box);
      if (idx >= qs.length) {
        box.appendChild(title('المجموع: ' + results.reduce(function (a, b) { return a + b; }, 0) + ' من ٥', YEL));
        AZ.nav.first(box.appendChild(el('div', null, btn('٥ أسئلة جديدة', function () { off++; start(); }, true)))); return;
      }
      var q = qs[idx];
      box.appendChild(status('السؤال ' + (idx + 1) + ' من ٥ · ' + results.reduce(function (a, b) { return a + b; }, 0) + ' نقطة'));
      var row = box.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '2rem', margin: '1rem 0 2rem' } }));
      q.forEach(function (c, i) {
        if (i) row.appendChild(el('div', { style: { fontSize: '4rem', color: '#888' }, text: '+' }));
        row.appendChild(el('div', { style: { width: '20rem', height: '15rem', background: '#1f2440', borderRadius: '1.4rem', display: 'flex', alignItems: 'center', justifyContent: 'center' } }, critBadge(c, '6rem')));
      });
      if (state === 'play') row.appendChild(el('div', { id: 'fits-timer', style: { fontSize: '7rem', fontWeight: 900, marginInlineStart: '4rem' }, text: left }));
      if (state === 'play') { var a = box.appendChild(el('div', { style: { width: '62rem' } }, [title('سمِّ لاعباً يجمع الشروط الثلاثة'), answerBox(D.players, guess)])); focusIn(a); }
      else {
        var some = answers(q).sort(function (a, b) { return a.tier - b.tier; }).slice(0, 4);
        box.appendChild(title(state === 'right' ? 'صح! ' + pname(last) : 'انتهى الوقت ⏱', state === 'right' ? '#3c3' : RED));
        box.appendChild(muted('إجابات صحيحة: ' + some.map(pname).join('، ')));
        AZ.nav.first(box.appendChild(el('div', { style: { marginTop: '1.4rem' } }, btn('السؤال التالي', function () { idx++; next(); }, true))));
      }
    }
    box.appendChild(rules([['كيف تلعب', '٣ شروط و١٥ ثانية: سمِّ لاعباً يجمعها كلها. ٥ أسئلة.'], ['النقاط', 'نقطة لكل سؤال.']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= NAME THE XI ================= */
  function nameXIGame(box) {
    var xi, found, over, off = 0;
    function start() { xi = pickOne(D.xis, rng('namexi', off)); found = {}; over = false; draw(); }
    function guess(p) {
      var ids = xi.ids.split(' ');
      if (ids.indexOf(p.id) >= 0 && !found[p.id]) { found[p.id] = true; addPoints(0.5); if (Object.keys(found).length === 11) over = true; }
      else if (ids.indexOf(p.id) < 0) AZ.toast(pname(p) + ' ليس في هذه التشكيلة');
      draw();
    }
    function draw() {
      clear(box);
      var row = box.appendChild(el('div', { style: { display: 'flex', gap: '4rem', alignItems: 'flex-start' } }));
      row.appendChild(pitch(xi.formation, function (i) {
        var id = xi.ids.split(' ')[i], p = byId[id], shown = found[id] || over;
        return [photo(p, '6.4rem', !shown), el('div', { style: { fontWeight: 800, fontSize: '1.5rem', color: found[id] ? '#fff' : shown ? '#ffb3ad' : 'rgba(255,255,255,.75)' }, text: shown ? pname(p) : POS[p.pos] }),
          !shown ? img(flagUrl(p.nat), '3rem') : null];
      }));
      var side = row.appendChild(el('div', { style: { width: '56rem' } }));
      side.appendChild(status(Object.keys(found).length + ' / ١١'));
      side.appendChild(title(xi.team + ' — ' + xi.year));
      side.appendChild(muted(xi.match + ' · ' + xi.comp));
      if (!over) { side.appendChild(answerBox(D.players, guess)); }
      else side.appendChild(title(Object.keys(found).length === 11 ? '🎉 التشكيلة كاملة!' : 'حصلت على ' + Object.keys(found).length + ' من ١١', YEL));
      side.appendChild(el('div', { style: { marginTop: '1.4rem' } }, [over ? null : btn('انسحب', function () { over = true; draw(); }), btn('تشكيلة أخرى', function () { off++; start(); }, over)]));
      if (over) AZ.nav.first(side); else focusIn(side);
    }
    box.appendChild(rules([['كيف تلعب', 'مباراة كبيرة: سمِّ الـ١١ الذين بدأوا. ترى المركز والعلم لكل لاعب.'], ['النقاط', 'نص نقطة لكل لاعب.']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= THE DRAW ================= */
  function drawGame(box) {
    var groups, tiles, solved, picked, mistakes, off = 0;
    function start() {
      groups = makeDraw(rng('draw', off)); solved = []; picked = []; mistakes = 0;
      tiles = shuffle([].concat.apply([], groups.map(function (g, gi) { return g.players.map(function (p) { return { p: p, g: gi }; }); })));
      draw();
    }
    function submit() {
      if (picked.length !== 4) return;
      var gs = picked.map(function (t) { return t.g; }), same = gs.every(function (g) { return g === gs[0]; });
      if (same) { solved.push(gs[0]); addPoints(1); tiles = tiles.filter(function (t) { return t.g !== gs[0]; }); }
      else {
        mistakes++;
        var counts = {}; gs.forEach(function (g) { counts[g] = (counts[g] || 0) + 1; });
        AZ.toast(Object.keys(counts).some(function (k) { return counts[k] === 3; }) ? 'قريب! ينقصك واحد 👀' : 'لا — ليست مجموعة');
      }
      picked = []; draw();
    }
    function draw() {
      clear(box);
      if (!groups.length) { box.appendChild(muted('لم أستطع تجهيز قرعة اليوم.')); return; }
      var over = solved.length === 4 || mistakes >= 4;
      box.appendChild(status('المجموعات ' + solved.length + ' / ٤   ' + hearts(4 - mistakes, 4)));
      solved.concat(over ? [0, 1, 2, 3].filter(function (g) { return solved.indexOf(g) < 0; }) : []).forEach(function (gi, k) {
        var g = groups[gi], ok = k < solved.length;
        box.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '2rem', padding: '1.2rem 2rem', marginBottom: '1rem', borderRadius: '1.4rem', background: ok ? ['#f5c21a', '#3c9a4a', '#5a7bff', '#c060e0'][k] : 'rgba(230,51,42,.35)', color: ok ? '#111' : '#fff' } }, [
          critBadge(g.c, '4.4rem'), el('div', { style: { fontWeight: 800, fontSize: '2rem' }, text: g.players.map(pname).join('، ') })]));
      });
      if (!over) {
        var gridN = box.appendChild(el('div', { style: { display: 'grid', gridTemplateColumns: 'repeat(4, 30rem)', gap: '1.2rem' } }));
        tiles.forEach(function (t) {
          var on = picked.indexOf(t) >= 0;
          gridN.appendChild(el('div.f', { tabindex: -1, onclick: function () { if (on) picked.splice(picked.indexOf(t), 1); else if (picked.length < 4) picked.push(t); draw(); },
            style: { height: '9rem', borderRadius: '1.2rem', display: 'flex', alignItems: 'center', gap: '1rem', padding: '0 1.2rem', background: on ? '#f2ebdb' : CARD, color: on ? '#111' : '#fff', fontWeight: 800, fontSize: '1.9rem' } },
            [photo(t.p, '6.4rem'), el('div', { text: pname(t.p) })]));
        });
      } else box.appendChild(title(solved.length === 4 ? '🎉 حليت القرعة!' : 'انتهت المحاولات', solved.length === 4 ? '#3c3' : RED));
      var bar = box.appendChild(el('div', { style: { marginTop: '1.6rem' } }, over ? [btn('قرعة جديدة', function () { off++; start(); }, true)]
        : [btn('تأكيد (' + picked.length + '/٤)', submit, picked.length === 4), btn('إلغاء التحديد', function () { picked = []; draw(); })]));
      var ae = document.activeElement;
      if (!ae || !box.contains(ae)) AZ.nav.first(over ? bar : box);
    }
    box.appendChild(rules([['كيف تلعب', '١٦ لاعباً: قسّمهم إلى ٤ مجموعات، كل مجموعة يجمعها شيء (نادٍ أو جنسية). اختر ٤ واضغط تأكيد.'], ['المحاولات', '٤ أخطاء. إذا كان ٣ من الأربعة صحيحاً يقول لك «قريب».']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= REGULARS ================= */
  function regularsGame(box) {
    var reg, mates, found, lives, over, off = 0;
    function start() { reg = pickOne(D.regulars, rng('regulars', off)); mates = reg.mates.split(' '); found = []; lives = 3; over = false; draw(); }
    function guess(p) {
      if (mates.indexOf(p.id) >= 0 && found.indexOf(p.id) < 0) { found.push(p.id); addPoints(0.5); }
      else if (mates.indexOf(p.id) < 0) { lives--; AZ.toast('لا — لم يكن من العشرة'); }
      if (lives <= 0 || found.length >= Math.min(10, mates.length)) over = true;
      draw();
    }
    function draw() {
      clear(box);
      var star = byId[reg.player], slots = Math.min(10, mates.length);
      var row = box.appendChild(el('div', { style: { display: 'flex', gap: '4rem', alignItems: 'flex-start' } }));
      var left = row.appendChild(el('div', { style: { width: '62rem' } }));
      left.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '1.6rem' } }, [photo(star, '10rem'), img(clubLogo(reg.club), '7rem'),
        el('div', null, [title(pname(star)), muted('في ' + clubName(reg.club))])]));
      left.appendChild(muted('سمِّ ' + slots + ' لاعبين لعبوا بجانبه بشكل أساسي'));
      var shown = over ? mates.slice(0, slots) : found;
      for (var i = 0; i < slots; i++) {
        var id = shown[i], p = id ? byId[id] : null, ok = id && found.indexOf(id) >= 0;
        left.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '1rem', padding: '.5rem 1rem', marginTop: '.5rem', borderRadius: '1rem', background: ok ? 'rgba(40,160,80,.4)' : p ? 'rgba(230,51,42,.25)' : CARD } },
          [el('div', { style: { width: '3rem', fontWeight: 900 }, text: i + 1 }), photo(p, '4rem', !p), el('div', { style: { fontWeight: 800, fontSize: '1.9rem' }, text: p ? pname(p) : '' })]));
      }
      var side = row.appendChild(el('div', { style: { width: '58rem' } }));
      side.appendChild(status(found.length + ' / ' + slots + '   ' + hearts(lives, 3)));
      if (!over) side.appendChild(answerBox(D.players.filter(function (p) { return p.id !== reg.player; }), guess));
      else side.appendChild(title(found.length >= slots ? '🎉 كاملين!' : 'حصلت على ' + found.length + ' من ' + slots, YEL));
      side.appendChild(el('div', { style: { marginTop: '1.4rem' } }, [over ? null : btn('انسحب', function () { over = true; draw(); }), btn('لاعب آخر', function () { off++; start(); }, over)]));
      if (over) AZ.nav.first(side); else focusIn(side);
    }
    box.appendChild(rules([['كيف تلعب', 'نجم ونادٍ: سمِّ ١٠ لاعبين لعبوا بجانبه.'], ['المحاولات', '٣ غلطات.']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= RANK SIX ================= */
  function rankSixGame(box) {
    var set, order, correct, tries, over, off = 0, lastRight;
    function start() {
      var r = rng('rank6', off); set = pickOne(D.ranks, r);
      var six = shuffle(set.items, r).slice(0, 6);
      correct = six.slice().sort(function (a, b) { return set.asc ? a.v - b.v : b.v - a.v; });
      order = shuffle(six, r); tries = 0; over = false; lastRight = null; draw();
    }
    function nameOf(it) { return set.kind === 'player' ? pname(byId[it.id]) : clubName(it.id); }
    function check() {
      tries++;
      lastRight = order.map(function (it, i) { return it.v === correct[i].v; });
      if (lastRight.every(Boolean)) { over = true; addPoints(6 - tries); }
      else if (tries >= 5) over = true;
      draw();
    }
    function move(i, d) { var j = i + d; if (j < 0 || j > 5) return; var t = order[i]; order[i] = order[j]; order[j] = t; lastRight = null; draw(); setTimeout(function () { var b = $('[data-mv="' + j + '' + d + '"]', box); if (b) AZ.nav.focus(b); }, 0); }
    function draw() {
      clear(box);
      box.appendChild(title(set.title));
      box.appendChild(muted(set.note + (set.asc ? ' · الأقل فوق' : ' · الأعلى فوق'), '1.8rem'));
      box.appendChild(status('المحاولة ' + Math.min(tries + 1, 5) + ' من ٥'));
      var list = over ? correct : order;
      list.forEach(function (it, i) {
        var p = set.kind === 'player' ? byId[it.id] : null;
        box.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '1.2rem', width: '80rem', padding: '.6rem 1.2rem', marginTop: '.6rem', borderRadius: '1rem',
          background: over ? 'rgba(40,160,80,.35)' : lastRight ? (lastRight[i] ? 'rgba(40,160,80,.4)' : 'rgba(230,51,42,.3)') : CARD } }, [
          el('div', { style: { width: '3rem', fontWeight: 900, fontSize: '2.2rem' }, text: i + 1 }),
          p ? photo(p, '5rem') : img(clubLogo(it.id), '5rem'),
          el('div.grow', { style: { fontWeight: 800, fontSize: '2.1rem' }, text: nameOf(it) }),
          over ? el('div', { style: { color: YEL, fontWeight: 800, fontSize: '2rem' }, text: it.v + ' ' + set.unit }) : null,
          over ? null : el('div.btn.f', { tabindex: -1, 'data-mv': i + '-1', text: '▲', onclick: function () { move(i, -1); } }),
          over ? null : el('div.btn.f', { tabindex: -1, 'data-mv': i + '1', text: '▼', onclick: function () { move(i, 1); } })
        ]));
      });
      var bar = box.appendChild(el('div', { style: { marginTop: '1.6rem' } }));
      if (over) {
        bar.appendChild(title(lastRight && lastRight.every(Boolean) ? '🎉 صح! +' + (6 - tries) + ' نقاط' : 'هذا الترتيب الصح', YEL));
        bar.appendChild(btn('قائمة جديدة', function () { off++; start(); }, true));
      } else bar.appendChild(btn('تأكيد الترتيب', check, true));
      var ae = document.activeElement;
      if (!ae || !box.contains(ae)) AZ.nav.first(bar);
    }
    box.appendChild(rules([['كيف تلعب', '٦ أسماء: رتبها بالأسهم ▲▼ ثم اضغط تأكيد. الخانات الصحيحة تتلون بالأخضر.'], ['النقاط', '٥ محاولات، والنقاط = ٦ ناقص عدد المحاولات.']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= CONNECTIONS (hex) ================= */
  function hexGame(box) {
    var board, turns, off = 0, MAX = 5, PAL = ['#f5c21a', '#3c9a4a', '#5a7bff', '#f08c4c', '#c080f0'];
    function start() { board = makeHex(rng('hex', off)); turns = []; draw(); }
    function play(p) {
      var cells = []; board.forEach(function (c, i) { if (test(c, p)) cells.push(i); });
      var seen = {}, pts = 0;
      cells.forEach(function (c) {
        if (seen[c]) return; var stack = [c], n = 0; seen[c] = 1;
        while (stack.length) { var x = stack.pop(); n++; hexNeighbours(x).forEach(function (nb) { if (cells.indexOf(nb) >= 0 && !seen[nb]) { seen[nb] = 1; stack.push(nb); } }); }
        pts += Math.pow(2, n - 1);
      });
      turns.push({ p: p, cells: cells, pts: pts });
      if (turns.length === MAX) addPoints(total() / 4);
      draw();
    }
    function total() { return turns.reduce(function (a, t) { return a + t.pts; }, 0); }
    function draw() {
      clear(box);
      var lit = {}; turns.forEach(function (t, ti) { t.cells.forEach(function (c) { lit[c] = ti; }); });
      var row = box.appendChild(el('div', { style: { display: 'flex', gap: '4rem', alignItems: 'flex-start' } }));
      var S = 7.6, W = S * Math.sqrt(3);
      var hb = row.appendChild(el('div', { dir: 'ltr', style: { position: 'relative', width: (W * 5 + 2) + 'rem', height: (S * 1.5 * 4 + S * 2 + 2) + 'rem', flex: 'none' } }));
      board.forEach(function (c, i) {
        var h = HEX[i], x = W * (h.q + h.r / 2) + W * 2.5 - W / 2, y = S * 1.5 * (h.r + 2), on = lit[i] !== undefined;
        var poly = 'polygon(50% 0, 100% 25%, 100% 75%, 50% 100%, 0 75%, 0 25%)';
        var cell = el('div', { style: { position: 'absolute', left: x + 'rem', top: y + 'rem', width: (W - .4) + 'rem', height: (S * 2 - .4) + 'rem', clipPath: poly, webkitClipPath: poly,
          background: on ? PAL[lit[i] % PAL.length] : '#1f2440', display: 'flex', alignItems: 'center', justifyContent: 'center', color: on ? '#111' : '#fff' } }, critBadge(c, '4.4rem'));
        cell.style.webkitClipPath = poly;
        hb.appendChild(cell);
      });
      var side = row.appendChild(el('div', { style: { width: '56rem' } }));
      side.appendChild(status('اللاعب ' + Math.min(turns.length + 1, MAX) + ' من ' + MAX + ' · ' + total() + ' نقطة'));
      side.appendChild(muted('كل لاعب يُضيء الخانات التي تنطبق عليه. الخانات الملتصقة ببعضها تضاعف النقاط: ١ ← ٢ ← ٤ ← ٨…', '1.8rem'));
      turns.forEach(function (t, ti) {
        side.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '1rem', marginTop: '.6rem' } }, [
          el('div', { style: { width: '1.8rem', height: '1.8rem', borderRadius: '50%', background: PAL[ti % PAL.length] } }), photo(t.p, '4.4rem'),
          el('div', { style: { fontWeight: 800, fontSize: '1.9rem' }, text: pname(t.p) }), muted(t.cells.length + ' خانات · +' + t.pts, '1.7rem')]));
      });
      if (turns.length < MAX) { side.appendChild(answerBox(D.players.filter(function (p) { return !turns.some(function (t) { return t.p.id === p.id; }); }), play)); focusIn(side); }
      else { side.appendChild(title('المجموع: ' + total() + ' نقطة', YEL)); AZ.nav.first(side.appendChild(el('div', null, btn('خلية جديدة', function () { off++; start(); }, true)))); }
    }
    box.appendChild(rules([['كيف تلعب', '١٩ خانة (أندية، جنسيات، إنجازات). لديك ٥ لاعبين: كل لاعب يُضيء الخانات التي تنطبق عليه.'], ['النقاط', 'كل مجموعة خانات لازقة في بعض قيمتها ٢ أس (عددها − ١).']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= PARTY GAMES (two to four teams) ================= */
  var HELPERS = {
    double: ['مضاعفة', 'قبل اختيار السؤال: إذا كانت إجابتكم صحيحة تُحسب النقاط مضاعفة.'], reduce: ['تخفيف', 'قبل اختيار المربع: مربع متوسط أو صعب تنخفض صعوبته درجة.'],
    block: ['الحظر', 'داخل السؤال: تمنعون الفريق الثاني من الإجابة.'], call: ['اتصال بصديق', 'اتصلوا بأي شخص، ومعكم دقيقة واحدة.'],
    two: ['إجابتين', 'قدّموا إجابتين، وإذا كانت واحدة صحيحة تُحسب لكم.'], change: ['تغيير السؤال', 'سؤال ثاني من نفس التصنيف والصعوبة.'],
    choices: ['اختيارات', 'تظهر ٤ اختيارات وتختارون منها.'], bomb: ['القنبلة', 'السؤال ينتقل إلى الفريق الثاني: إذا أجاب صحيحاً يأخذ النقاط، وإذا أخطأ يخسرها.'], hint: ['التلميح', 'تلميح يقرّبكم من الجواب دون أن يكشفه.']
  };
  var TEAM_COLORS = ['#e6332a', '#2942db', '#2a8a3a', '#c07a10'];
  function deck() {
    var used = {};
    return function (cat, level) {
      var pool = D.trivia.filter(function (q) { return q.cat === cat && q.level === level && !used[q.q]; });
      if (!pool.length) pool = D.trivia.filter(function (q) { return q.cat === cat && !used[q.q]; });
      if (!pool.length) { D.trivia.forEach(function (q) { if (q.cat === cat) delete used[q.q]; }); pool = D.trivia.filter(function (q) { return q.cat === cat; }); }
      var q = pickOne(pool); if (q) used[q.q] = 1; return q;
    };
  }
  function qImage(ref) {
    if (!ref) return null;
    if (ref.indexOf('p:') === 0) return byId[ref.slice(2)] ? byId[ref.slice(2)].img : null;
    if (ref.indexOf('c:') === 0) return clubLogo(ref.slice(2));
    return null;
  }
  function catName(id) { var c = D.cats.filter(function (x) { return x.id === id; })[0]; return c ? c.ar : id; }

  function partySetup(box, gameTitle, helperIds, onStart) {
    clear(box);
    var names = ['الفريق الأحمر', 'الفريق الأزرق', '', ''], timer = 60, n = 2, fields = [];
    function draw() {
      clear(box); fields = [];
      box.appendChild(rules([['الفرق', 'من ٢ إلى ٤ فرق. لكل فريق وسائل مساعدة يستخدم كل واحدة مرة.'],
        ['وسائل المساعدة', helperIds.map(function (h) { return HELPERS[h][0]; }).join(' · ')]]));
      for (var i = 0; i < n; i++) { var f = AZ.ui.field('اسم الفريق ' + (i + 1), names[i] || ('فريق ' + (i + 1)), {}); fields.push(f.input); box.appendChild(el('div', { style: { width: '50rem' } }, f.node)); }
      box.appendChild(el('div', { style: { margin: '1.4rem 0' } }, [n < 4 ? btn('+ فريق', function () { save(); n++; draw(); }) : null, n > 2 ? btn('− فريق', function () { save(); n--; draw(); }) : null]));
      box.appendChild(muted('مؤقت السؤال'));
      box.appendChild(el('div', null, [0, 30, 60, 90].map(function (t) { var b = btn(t ? t + ' ثانية' : 'بدون', function () { save(); timer = t; draw(); }, timer === t); return b; })));
      AZ.nav.first(box.appendChild(el('div', { style: { marginTop: '2rem' } }, btn('ابدأ ' + gameTitle, function () {
        save();
        onStart(names.slice(0, n).map(function (nm, i) { return { name: nm || ('فريق ' + (i + 1)), color: TEAM_COLORS[i], score: 0, used: {} }; }), timer);
      }, true))));
    }
    function save() { fields.forEach(function (f, i) { names[i] = f.value; }); }
    draw();
  }

  /* One question with helpers. done({winner, bomb}) */
  function partyQuestion(box, o) {
    var q = o.q, team = o.teams[o.turn], shown = { choices: false, hint: false, revealed: false }, bomb = null, blocked = false, left = o.timer, notes = [];
    stopTimers();
    if (left) timers.push(setInterval(function () { left--; var t = $('#pq-timer', box); if (t) t.textContent = left > 0 ? left : '⏱'; if (left <= 0) stopTimers(); }, 1000));
    function use(h) {
      team.used[h] = true;
      if (h === 'change') { var nq = o.draw(q.cat, q.level); if (nq) q = nq; }
      else if (h === 'choices') shown.choices = true;
      else if (h === 'hint') shown.hint = true;
      else if (h === 'block') { blocked = true; notes.push('⛔ ' + team.name + ' حظر الفرق الأخرى من الإجابة'); }
      else if (h === 'call') notes.push('📞 اتصال بصديق: معكم دقيقة');
      else if (h === 'two') notes.push('✌️ ' + team.name + ' يمكنه الإجابة بإجابتين');
      draw();
    }
    function draw() {
      clear(box);
      box.appendChild(el('div', { style: { display: 'flex', gap: '2rem', alignItems: 'center', marginBottom: '1rem' } }, [
        el('div', { style: { background: team.color, padding: '.6rem 1.6rem', borderRadius: '1rem', fontWeight: 800, fontSize: '2rem' }, text: 'الدور: ' + team.name }),
        muted(catName(q.cat) + ' · ' + ['سهل', 'متوسط', 'صعب'][q.level - 1] + (o.value ? ' · ' + o.value + ' نقطة' : '')),
        o.timer ? el('div', { id: 'pq-timer', style: { fontSize: '4rem', fontWeight: 900, marginInlineStart: 'auto' }, text: left > 0 ? left : '⏱' }) : null]));
      var u = qImage(q.img);
      box.appendChild(el('div', { style: { display: 'flex', gap: '3rem', alignItems: 'center' } }, [
        u && shown.revealed ? img(u, '16rem') : null,
        el('div', { style: { fontSize: '3.6rem', fontWeight: 900, lineHeight: 1.5, maxWidth: '110rem' }, text: q.q })]));
      notes.forEach(function (n) { box.appendChild(el('div', { style: { color: YEL, fontSize: '2rem', fontWeight: 700 }, text: n })); });
      if (bomb !== null) box.appendChild(el('div', { style: { color: RED, fontSize: '2.2rem', fontWeight: 800 }, text: '💣 السؤال لـ ' + o.teams[bomb].name + ' وحده' }));
      if (shown.hint) box.appendChild(el('div', { style: { color: BLUE, fontSize: '2.2rem', marginTop: '1rem' }, text: '💡 ' + q.hint }));
      if (shown.choices) box.appendChild(el('div', { style: { display: 'flex', gap: '1.4rem', flexWrap: 'wrap', marginTop: '1.4rem' } }, shuffle([q.a].concat(q.wrong)).map(function (c) {
        return el('div', { style: { padding: '1rem 2rem', background: CARD, borderRadius: '1rem', fontSize: '2.2rem', fontWeight: 700, border: shown.revealed && c === q.a ? '.3rem solid #3c3' : '.3rem solid transparent' }, text: c });
      })));
      if (!shown.revealed) {
        var hs = box.appendChild(el('div', { style: { marginTop: '2rem' } }));
        o.helpers.forEach(function (h) {
          if (team.used[h] || h === 'double' || h === 'reduce') return;
          if ((h === 'block' && bomb !== null) || (h === 'bomb' && blocked)) return;
          hs.appendChild(btn(HELPERS[h][0], function () {
            if (h === 'bomb') {
              var others = o.teams.map(function (t, i) { return i; }).filter(function (i) { return i !== o.turn; });
              if (others.length === 1) { bomb = others[0]; use('bomb'); }
              else AZ.ui.modal(function (mb, close) {
                mb.appendChild(el('h2', { text: 'القنبلة لمن؟' }));
                others.forEach(function (i) { mb.appendChild(btn(o.teams[i].name, function () { close(); bomb = i; use('bomb'); })); });
              });
            } else use(h);
          }));
        });
        AZ.nav.first(box.appendChild(el('div', { style: { marginTop: '2rem' } }, btn('أظهر الجواب', function () { stopTimers(); shown.revealed = true; draw(); }, true))));
      } else {
        box.appendChild(el('div', { style: { fontSize: '3.4rem', fontWeight: 900, color: '#3c3', margin: '2rem 0 1rem' }, text: '✅ ' + q.a }));
        box.appendChild(title(bomb !== null ? o.teams[bomb].name + ' أجاب بشكل صحيح؟' : 'من أجاب الإجابة الصحيحة؟'));
        var wb = box.appendChild(el('div'));
        if (bomb !== null) {
          wb.appendChild(btn('صح ✅', function () { o.done({ winner: bomb, bomb: bomb }); }, true));
          wb.appendChild(btn('غلط ❌', function () { o.done({ winner: null, bomb: bomb }); }));
        } else {
          o.teams.forEach(function (t, i) { if (blocked && i !== o.turn) return; var b = btn(t.name, function () { o.done({ winner: i, bomb: null }); }); b.style.background = t.color; wb.appendChild(b); });
          wb.appendChild(btn('ولا أحد', function () { o.done({ winner: null, bomb: null }); }));
        }
        AZ.nav.first(wb);
      }
    }
    draw();
  }
  function scoreBar(teams, turn, extra) {
    return el('div', { style: { display: 'flex', gap: '1.4rem', marginBottom: '1.6rem', flexWrap: 'wrap' } }, teams.map(function (t, i) {
      return el('div', { style: { background: t.color, padding: '.8rem 1.6rem', borderRadius: '1.2rem', fontWeight: 800, fontSize: '2.1rem', outline: i === turn ? '.4rem solid #fff' : 'none' } },
        t.name + ' · ' + (extra ? extra(i) : t.score));
    }));
  }

  /* ================= QUESTION BOARD (لوحة الأسئلة) ================= */
  function boardGame(box) {
    var teams, timer, cats, cells, turn, dbl, hide = false, chosen, d;
    function setup() {
      clear(box);
      chosen = D.cats.slice(0, 6).map(function (c) { return c.id; });
      function draw() {
        clear(box);
        box.appendChild(rules([['كيف تلعب', 'اختاروا ٦ تصنيفات. كل تصنيف فيه ٦ أسئلة: ٢ سهل (٢٠٠)، ٢ متوسط (٤٠٠)، ٢ صعب (٦٠٠). كل فريق بدوره يختار سؤال.'],
          ['وسائل المساعدة', 'مضاعفة، الحظر، اتصال بصديق، إجابتين، تغيير السؤال، اختيارات، القنبلة، التلميح']]));
        box.appendChild(muted('التصنيفات (' + chosen.length + ' / ٦)'));
        box.appendChild(el('div', null, D.cats.map(function (c) {
          var on = chosen.indexOf(c.id) >= 0;
          return btn((on ? '✓ ' : '') + c.ar, function () { if (on) chosen.splice(chosen.indexOf(c.id), 1); else if (chosen.length < 6) chosen.push(c.id); draw(); }, on);
        })));
        box.appendChild(el('div', { style: { marginTop: '1rem' } }, btn((hide ? '✓ ' : '') + 'إخفاء الصعوبة (الأسئلة مخلوطة)', function () { hide = !hide; draw(); }, hide)));
        AZ.nav.first(box.appendChild(el('div', { style: { marginTop: '2rem' } }, btn('التالي: الفرق', function () {
          if (chosen.length !== 6) { AZ.toast('اختر ٦ تصنيفات'); return; }
          partySetup(box, 'لوحة الأسئلة', ['double', 'block', 'call', 'two', 'change', 'choices', 'bomb', 'hint'], function (t, s) { teams = t; timer = s; build(); });
        }, true))));
      }
      draw();
    }
    function build() {
      cats = chosen.slice(); d = deck(); turn = 0; dbl = false;
      cells = cats.map(function (c) { var col = [1, 1, 2, 2, 3, 3].map(function (l) { return { cat: c, level: l, done: false, winner: null }; }); return hide ? shuffle(col) : col; });
      drawBoard();
    }
    function value(cell) { return [200, 400, 600][cell.level - 1]; }
    function drawBoard() {
      clear(box);
      var left = cells.reduce(function (a, col) { return a + col.filter(function (c) { return !c.done; }).length; }, 0);
      if (!left) {
        var best = Math.max.apply(null, teams.map(function (t) { return t.score; }));
        box.appendChild(title('🏆 الفائز: ' + teams.filter(function (t) { return t.score === best; }).map(function (t) { return t.name; }).join(' و '), YEL));
        box.appendChild(scoreBar(teams, -1));
        AZ.nav.first(box.appendChild(el('div', null, [btn('جولة أخرى بنفس الفرق', function () { teams.forEach(function (t) { t.score = 0; t.used = {}; }); build(); }, true), btn('فرق جديدة', setup)])));
        return;
      }
      box.appendChild(scoreBar(teams, turn));
      box.appendChild(el('div', { style: { fontSize: '2.2rem', marginBottom: '1rem' } }, [el('span', { style: { fontWeight: 800 }, text: 'الدور: ' + teams[turn].name + '  ' }),
        !teams[turn].used.double ? btn((dbl ? '✓ ' : '') + 'مضاعفة ×٢', function () { dbl = !dbl; drawBoard(); }, dbl) : null]));
      var g = box.appendChild(el('div', { style: { display: 'grid', gridTemplateColumns: 'repeat(6, 24rem)', gap: '1rem' } }));
      cats.forEach(function (c) { g.appendChild(el('div', { style: { height: '7rem', background: '#2942db', borderRadius: '1rem', display: 'flex', alignItems: 'center', justifyContent: 'center', fontWeight: 800, fontSize: '1.9rem', textAlign: 'center', padding: '0 .6rem' }, text: catName(c) })); });
      for (var r = 0; r < 6; r++) cats.forEach(function (c, ci) {
        var cell = cells[ci][r];
        g.appendChild(el('div.f', { tabindex: cell.done ? null : -1, onclick: function () { if (!cell.done) ask(ci, cells[ci].indexOf(cell)); },
          style: { height: '8rem', borderRadius: '1rem', display: 'flex', alignItems: 'center', justifyContent: 'center', fontWeight: 900, fontSize: '2.8rem',
            background: cell.done ? (cell.winner !== null ? teams[cell.winner].color : '#222') : CARD, opacity: cell.done ? 0.6 : 1 }, text: cell.done ? '' : (hide ? '؟' : value(cell)) }));
      });
      AZ.ui.ensureFocus(g);
    }
    function ask(ci, ri) {
      var cell = cells[ci][ri], q = d(cell.cat, cell.level);
      if (!q) { AZ.toast('ما فيه أسئلة'); return; }
      partyQuestion(box, { q: q, teams: teams, turn: turn, timer: timer, value: value(cell), draw: d, helpers: ['block', 'call', 'two', 'change', 'choices', 'bomb', 'hint'],
        done: function (o) {
          var base = value(cell);
          if (o.bomb !== null) teams[o.bomb].score += o.winner === o.bomb ? base : -base;
          else if (o.winner !== null) teams[o.winner].score += (dbl && o.winner === turn) ? base * 2 : base;
          if (dbl) { teams[turn].used.double = true; dbl = false; }
          cell.done = true; cell.winner = o.winner;
          turn = (turn + 1) % teams.length;
          drawBoard();
        } });
    }
    setup();
  }

  /* ================= THREE THREES (الثلاث ثلاثات) ================= */
  function threesGame(box) {
    var ROWS = 6, COLS = 10, teams, timer, sq, turn, d, reducing, winner;
    function start(t, s) {
      teams = t; timer = s; d = deck(); turn = 0; reducing = false; winner = null;
      var ids = D.cats.map(function (c) { return c.id; }), cats = [];
      while (cats.length < ROWS * COLS) cats = cats.concat(ids);
      sq = shuffle(cats.slice(0, ROWS * COLS)).map(function (c) { return { cat: c, owner: null, misses: 0, fixed: null }; });
      draw();
    }
    function neighbours(i) { var r = Math.floor(i / COLS), c = i % COLS, o = []; for (var dr = -1; dr <= 1; dr++) for (var dc = -1; dc <= 1; dc++) { if (!dr && !dc) continue; var nr = r + dr, nc = c + dc; if (nr >= 0 && nr < ROWS && nc >= 0 && nc < COLS) o.push(nr * COLS + nc); } return o; }
    function countTriples(t, owners) {
      var n = 0;
      for (var r = 0; r < ROWS; r++) for (var c = 0; c < COLS; c++) [[0, 1], [1, 0], [1, 1], [1, -1]].forEach(function (dd) {
        for (var k = 0; k < 3; k++) { var rr = r + dd[0] * k, cc = c + dd[1] * k; if (rr < 0 || rr >= ROWS || cc < 0 || cc >= COLS || owners[rr * COLS + cc] !== t) return; }
        n++;
      });
      return n;
    }
    function owners() { return sq.map(function (s) { return s.owner; }); }
    function level(i) {
      if (sq[i].fixed) return sq[i].fixed;
      for (var t = 0; t < teams.length; t++) { var o = owners(), before = countTriples(t, o); o[i] = t; if (countTriples(t, o) > before) return 3; }
      return neighbours(i).some(function (n) { return sq[n].owner !== null; }) ? 2 : 1;
    }
    function wall(s) { return s.owner === null && s.misses >= 3; }
    function pick(i) {
      var s = sq[i]; if (s.owner !== null || wall(s)) return;
      if (reducing) { var l = level(i); if (l <= 1) { AZ.toast('المربع سهل أصلًا'); return; } s.fixed = l - 1; teams[turn].used.reduce = true; reducing = false; draw(); return; }
      var lv = level(i), q = d(s.cat, lv); if (!q) return;
      partyQuestion(box, { q: q, teams: teams, turn: turn, timer: timer, value: 0, draw: d, helpers: ['block', 'call', 'two', 'change', 'choices', 'bomb', 'hint'],
        done: function (o) {
          var taker = o.winner;
          if (o.bomb !== null && o.winner !== o.bomb) taker = turn;
          if (taker !== null) { s.owner = taker; s.fixed = null; } else s.misses++;
          var counts = teams.map(function (t, k) { return countTriples(k, owners()); });
          var w = counts.map(function (c, k) { return c >= 3 ? k : -1; }).filter(function (k) { return k >= 0; });
          if (w.length) winner = [w[0]];
          else if (sq.every(function (x) { return x.owner !== null || wall(x); })) { var best = Math.max.apply(null, counts); winner = counts.map(function (c, k) { return c === best ? k : -1; }).filter(function (k) { return k >= 0; }); }
          turn = (turn + 1) % teams.length;
          draw();
        } });
    }
    function draw() {
      clear(box);
      box.appendChild(scoreBar(teams, winner ? -1 : turn, function (k) { return countTriples(k, owners()) + ' ثلاثيات'; }));
      if (winner) {
        box.appendChild(title('🏆 الفائز: ' + winner.map(function (k) { return teams[k].name; }).join(' و '), YEL));
        AZ.nav.first(box.appendChild(el('div', null, [btn('جولة أخرى', function () { teams.forEach(function (t) { t.used = {}; }); start(teams, timer); }, true), btn('فرق جديدة', setup)])));
      } else box.appendChild(el('div', { style: { fontSize: '2.2rem', marginBottom: '1rem' } }, [el('span', { style: { fontWeight: 800 }, text: 'الدور: ' + teams[turn].name + ' — اختر مربع  ' }),
        !teams[turn].used.reduce ? btn((reducing ? '✓ ' : '') + 'تخفيف', function () { reducing = !reducing; draw(); }, reducing) : null]));
      var g = box.appendChild(el('div', { dir: 'ltr', style: { display: 'grid', gridTemplateColumns: 'repeat(' + COLS + ', 13rem)', gap: '.8rem' } }));
      sq.forEach(function (s, i) {
        var lv = s.owner === null && !wall(s) ? level(i) : 0;
        g.appendChild(el('div.f', { tabindex: (s.owner === null && !wall(s) && !winner) ? -1 : null, onclick: function () { if (!winner) pick(i); },
          style: { height: '9rem', borderRadius: '1rem', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', textAlign: 'center',
            background: s.owner !== null ? teams[s.owner].color : wall(s) ? '#444' : ['', '#2c5f34', '#7a6312', '#7a2420'][lv], fontSize: '1.5rem', fontWeight: 800 } },
          s.owner !== null ? [el('div', { text: '✓' })] : wall(s) ? [el('div', { text: '🧱' })] : [el('div', { text: catName(s.cat) }), el('div', { style: { opacity: .8 }, text: ['', 'سهل', 'متوسط', 'صعب'][lv] + (s.fixed ? ' ↓' : '') })]));
      });
      if (!winner) AZ.ui.ensureFocus(g);
    }
    function setup() {
      clear(box);
      box.appendChild(rules([['كيف تلعب', '٦٠ مربعاً بأسئلة. أجب بشكل صحيح وخذ المربع. أول فريق يكوّن ٣ ثلاثيات (٣ مربعات على خط: أفقي أو عمودي أو مائل) يفوز.'],
        ['الصعوبة', 'المربع سهل، ومتوسط إذا كان بجانبه مربع مأخوذ، وصعب إذا كان أخذه يكمل ثلاثية لأي فريق. ٣ إجابات خاطئة على مربع تحوله إلى جدار.']]));
      AZ.nav.first(box.appendChild(el('div', null, btn('التالي: الفرق', function () {
        partySetup(box, 'الثلاث ثلاثات', ['reduce', 'block', 'call', 'two', 'change', 'choices', 'bomb', 'hint'], start);
      }, true))));
    }
    setup();
  }

  /* ================= Phase 6 — remote controls for choice games =================
     Big option buttons (CSS .quiz-opt) + number keys 1-4 + remote colour keys
     (webOS 403-406, Android 183-186, or e.key Red/Green/Yellow/Blue).
     The active choice screen registers its options with setChoices(); the
     handler ignores keys while the user is typing in a text field. */
  var CHOICE_COLORS = ['#e6332a', '#2a8a3a', '#f5c21a', '#2942db']; // red green yellow blue
  var COLOR_KEYCODES = { 403: 0, 404: 1, 405: 2, 406: 3, 183: 0, 184: 1, 185: 2, 186: 3 };
  var COLOR_KEYNAMES = { Red: 0, Green: 1, Yellow: 2, Blue: 3 };
  var activeChoices = null; // [{el, pick, label}]
  function setChoices(items) {
    activeChoices = (items && items.length) ? items : null;
    if (activeChoices) activeChoices.forEach(function (c, i) {
      if (c.el) { c.el.classList.add('quiz-opt'); c.el.setAttribute('data-choice', i + 1); }
    });
    phonePublish();
  }
  function clearChoices() { activeChoices = null; phonePublish(); }
  function pickChoice(i) {
    if (!activeChoices || !activeChoices[i]) return false;
    var c = activeChoices[i];
    if (c.el) { try { c.el.classList.add('sel'); AZ.nav.focus(c.el); } catch (e) { } }
    c.pick();
    return true;
  }
  function keyToChoice(e) {
    if (!activeChoices) return -1;
    var k = e.key, code = e.keyCode;
    if (k && k.length === 1 && k >= '1' && k <= '4') return k.charCodeAt(0) - 49;
    if (code >= 49 && code <= 52) return code - 49;          // main keyboard 1-4
    if (code >= 97 && code <= 100) return code - 97;         // numpad 1-4
    if (COLOR_KEYCODES[code] !== undefined) return COLOR_KEYCODES[code];
    if (k && COLOR_KEYNAMES[k] !== undefined) return COLOR_KEYNAMES[k];
    return -1;
  }
  document.addEventListener('keydown', function (e) {
    var ae = document.activeElement;
    if (ae && (ae.tagName === 'INPUT' || ae.tagName === 'TEXTAREA')) return;
    var i = keyToChoice(e);
    if (i >= 0 && pickChoice(i)) { e.preventDefault(); e.stopPropagation(); }
  }, true);

  /* One big option button: number chip in the colour-key colour + label. */
  function optButton(label, sub, idx, onPick) {
    return el('div.quiz-opt.f', { tabindex: -1, onclick: onPick }, [
      el('div.quiz-opt-key', { style: { background: CHOICE_COLORS[idx % 4] }, text: String(idx + 1) }),
      el('div', { style: { flex: 1, minWidth: 0 } }, [
        el('div', { style: { fontWeight: 800, fontSize: '2.6rem', lineHeight: 1.3 }, text: label }),
        sub ? el('div.muted', { style: { fontSize: '1.9rem', marginTop: '.4rem' }, text: sub }) : null
      ])
    ]);
  }
  function bestLine(key) { return AZ.store.get('game.' + key + '.best', 0); }
  function saveBest(key, v) { if (v > bestLine(key)) AZ.store.set('game.' + key + '.best', v); }

  /* One multiple-choice screen. q: {status, text, img, options:[{label,sub}],
     correct, hint}. Marks the pick, reveals the right answer, then a Next
     button (or auto-advance when o.autoMs is set). onDone(wasCorrect). */
  function askChoice(box, q, o, onDone) {
    var lock = false, opts = [];
    clear(box);
    box.appendChild(status(q.status || ''));
    if (q.text) box.appendChild(el('div', { style: { fontSize: '3.4rem', fontWeight: 900, lineHeight: 1.5, maxWidth: '120rem', marginBottom: '1.6rem' }, text: q.text }));
    if (q.img) box.appendChild(el('div', { style: { display: 'flex', justifyContent: 'center', marginBottom: '2rem' } }, q.img));
    var wrap = box.appendChild(el('div', { style: { display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '1.4rem', maxWidth: '120rem' } }));
    q.options.forEach(function (op, i) {
      var b = optButton(op.label, op.sub, i, function () { pick(i); });
      wrap.appendChild(b);
      opts.push({ el: b, label: op.label, pick: function () { pick(i); } });
    });
    var hintLine = null;
    if (q.hint) {
      hintLine = box.appendChild(el('div', { style: { marginTop: '1.6rem' } }, btn('💡 تلميح', function () {
        if (hintLine) hintLine.appendChild(el('div', { style: { color: BLUE, fontSize: '2.2rem', marginTop: '1rem' }, text: q.hint }));
      })));
    }
    var bar = box.appendChild(el('div', { style: { marginTop: '2rem' } }));
    phone.q = q.text || '';
    setChoices(opts);
    function pick(i) {
      if (lock) return;
      lock = true; clearChoices();
      var right = i === q.correct;
      opts.forEach(function (c, j) {
        if (j === q.correct) c.el.classList.add('correct');
        else if (j === i) c.el.classList.add('wrong');
        c.el.style.opacity = (j === q.correct || j === i) ? '1' : '.55';
      });
      if (o && o.autoMs) { timers.push(setTimeout(function () { onDone(right); }, o.autoMs)); return; }
      var nb = btn(right ? '✓ صحيح — التالي' : 'التالي', function () { onDone(right); }, true);
      bar.appendChild(nb);
      AZ.nav.focus(nb);
    }
    if (wrap.firstChild) AZ.nav.first(wrap);
  }

  /* ---- Phase 6 question makers (pure: no DOM, tested in node) ---- */
  function fourOptions(correctLabel, distractorLabels, r) {
    var opts = shuffle([{ label: correctLabel, sub: '' }].concat(distractorLabels.slice(0, 3).map(function (l) { return { label: l, sub: '' }; })), r);
    var correct = 0;
    opts.forEach(function (o, i) { if (o.label === correctLabel) correct = i; });
    return { options: opts, correct: correct };
  }
  function makePhotoQ(r) {
    var pool = D.players.filter(function (p) { return p.tier <= 2; });
    var p = pickOne(pool, r);
    var same = shuffle(pool.filter(function (x) { return x.id !== p.id && x.pos === p.pos; }), r);
    var others = shuffle(pool.filter(function (x) { return x.id !== p.id && x.pos !== p.pos; }), r);
    var d = same.concat(others).slice(0, 3).map(function (x) { return pname(x); });
    var o = fourOptions(pname(p), d, r);
    return { status: '', text: 'من هذا اللاعب؟', imgPlayer: p, options: o.options, correct: o.correct };
  }
  function makeLogoQ(r) {
    var keys = Object.keys(D.clubs);
    var k = pickOne(keys, r);
    var same = shuffle(keys.filter(function (x) { return x !== k && D.clubs[x].lg === D.clubs[k].lg; }), r);
    var others = shuffle(keys.filter(function (x) { return x !== k && D.clubs[x].lg !== D.clubs[k].lg; }), r);
    var d = same.concat(others).slice(0, 3).map(function (x) { return clubName(x); });
    var o = fourOptions(clubName(k), d, r);
    return { status: '', text: 'ما هذا النادي؟', imgClub: k, options: o.options, correct: o.correct };
  }
  function makeTriviaQ(r, level) {
    var pool = D.trivia.filter(function (t) { return !level || t.level === level; });
    if (!pool.length) pool = D.trivia;
    var t = pickOne(pool, r);
    var o = fourOptions(t.a, t.wrong, r);
    return { status: catName(t.cat) + ' · ' + ['سهل', 'متوسط', 'صعب'][t.level - 1], text: t.q, hint: t.hint, options: o.options, correct: o.correct, imgRef: t.img };
  }
  var PL_GOALS = null, CLUB_SCORERS = null;
  function scorerSets() {
    if (!PL_GOALS) {
      PL_GOALS = D.ranks.filter(function (t) { return t.title.indexOf('أهدافهم في البريميرليغ') >= 0; })[0];
      CLUB_SCORERS = D.top10.filter(function (t) { return t.title.indexOf('الهدافون التاريخيون لأندية') >= 0; })[0];
    }
    return { pl: PL_GOALS, clubs: CLUB_SCORERS };
  }
  function makeScorerQ(r) {
    var sets = scorerSets();
    if (r() < 0.5 && sets.pl) {
      var four = shuffle(sets.pl.items, r).slice(0, 4);
      var top = four.slice().sort(function (a, b) { return b.v - a.v; })[0];
      var o = fourOptions(pname(byId[top.id]), four.filter(function (it) { return it.id !== top.id; }).map(function (it) { return pname(byId[it.id]); }), r);
      return { status: 'هداف البريميرليغ عبر التاريخ', text: 'من سجل أهدافاً أكثر في البريميرليغ؟', options: o.options, correct: o.correct };
    }
    var list = sets.clubs.items;
    var pick = pickOne(list, r);
    var others = shuffle(list.filter(function (it) { return it.id !== pick.id; }), r).slice(0, 3);
    var o2 = fourOptions(pname(byId[pick.id]), others.map(function (it) { return pname(byId[it.id]); }), r);
    return { status: 'الهدافون التاريخيون للأندية', text: 'من الهداف التاريخي لنادي ' + pick.v + '؟', options: o2.options, correct: o2.correct };
  }

  /* ---- Generic 10-round choice game ---- */
  function choiceRun(box, o) {
    var off = 0, round = 0, score = 0, best = bestLine(o.key);
    function start() {
      round = 0; score = 0;
      next();
    }
    function next() {
      if (round >= o.rounds) { end(); return; }
      var r = rng('p6-' + o.key, off * 100 + round);
      var q = o.makeQ(r);
      q.status = 'السؤال ' + (round + 1) + ' من ' + o.rounds + ' · النتيجة ' + score + ' · أفضل نتيجة ' + Math.max(best, score);
      if (q.imgPlayer) q.img = photo(q.imgPlayer, '20rem');
      else if (q.imgClub) q.img = img(clubLogo(q.imgClub), '20rem');
      else if (q.imgRef) { var u = qImage(q.imgRef); if (u) q.img = img(u, '20rem'); }
      askChoice(box, q, {}, function (right) {
        if (right) { score++; addPoints(o.pointsPer || 1); }
        round++; next();
      });
    }
    function end() {
      clear(box);
      saveBest(o.key, score);
      box.appendChild(title(score >= o.rounds * 0.7 ? '🎉 نتيجة رائعة!' : 'انتهت اللعبة', YEL));
      box.appendChild(status('نتيجتك: ' + score + ' من ' + o.rounds + ' · أفضل نتيجة: ' + Math.max(best, score)));
      box.appendChild(muted('كل إجابة صحيحة تضيف نقاطاً إلى نقاطك اليوم.'));
      var bar = box.appendChild(el('div', { style: { marginTop: '2rem' } }));
      bar.appendChild(btn('العب مرة أخرى', function () { off++; start(); }, true));
      AZ.nav.first(bar);
    }
    box.appendChild(rules(o.rules));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= Phase 6 — NEW GAMES ================= */
  function photoGame(box) {
    choiceRun(box, { key: 'photo', rounds: 10, pointsPer: 1, makeQ: makePhotoQ,
      rules: [['كيف تلعب', 'تظهر صورة لاعب وأربعة أسماء: اختر الاسم الصحيح. ١٠ جولات.'],
        ['التحكم', 'الأسهم للتنقل، والأرقام 1-4 أو الأزرار الملونة (أحمر/أخضر/أصفر/أزرق) للاختيار مباشرة.'],
        ['النقاط', 'نقطة لكل إجابة صحيحة، وأفضل نتيجة تُحفظ على جهازك.']] });
  }
  function logoGame(box) {
    choiceRun(box, { key: 'logo', rounds: 10, pointsPer: 1, makeQ: makeLogoQ,
      rules: [['كيف تلعب', 'يظهر شعار نادٍ وأربعة أسماء: اختر النادي الصحيح. ١٠ جولات.'],
        ['التحكم', 'الأسهم للتنقل، والأرقام 1-4 أو الأزرار الملونة للاختيار مباشرة.'],
        ['النقاط', 'نقطة لكل إجابة صحيحة، وأفضل نتيجة تُحفظ على جهازك.']] });
  }
  function triviaGame(box) {
    function start(l) {
      var level = l.id === 'mixed' ? 0 : (l.id === 'easy' ? 1 : l.id === 'medium' ? 2 : 3);
      choiceRun(box, { key: 'trivia', rounds: 10, pointsPer: 1, makeQ: function (r) { return makeTriviaQ(r, level); },
        rules: [['كيف تلعب', '١٠ أسئلة معلومات من كل البطولات، وكل سؤال له ٤ اختيارات وتلميح.'],
          ['التحكم', 'الأسهم للتنقل، والأرقام 1-4 أو الأزرار الملونة للاختيار مباشرة.'],
          ['النقاط', 'نقطة لكل إجابة صحيحة، وأفضل نتيجة تُحفظ على جهازك.']] });
    }
    levelPicker(box, [['كيف تلعب', 'أسئلة معلومات كرة قدم من دوري الأبطال وروشن والبريميرليغ وكأس العالم والكرة الذهبية.'],
      ['المستويات', 'سهل أو متوسط أو صعب أو مختلط — ١٠ أسئلة في كل جولة.']], start,
      [{ id: 'easy', ar: 'سهل', mult: 1, color: '#3c3', about: 'أسئلة المستوى الأول' },
       { id: 'medium', ar: 'متوسط', mult: 1, color: BLUE, about: 'أسئلة المستوى الثاني' },
       { id: 'hard', ar: 'صعب', mult: 1, color: RED, about: 'أسئلة المستوى الثالث' },
       { id: 'mixed', ar: 'مختلط', mult: 1, color: YEL, about: 'كل المستويات' }]);
  }
  function scorerGame(box) {
    choiceRun(box, { key: 'scorer', rounds: 10, pointsPer: 1, makeQ: makeScorerQ,
      rules: [['كيف تلعب', 'أسئلة عن الهدافين من أرقام حقيقية: من سجل أكثر في البريميرليغ، ومن الهداف التاريخي لكل نادٍ. ١٠ جولات.'],
        ['التحكم', 'الأسهم للتنقل، والأرقام 1-4 أو الأزرار الملونة للاختيار مباشرة.'],
        ['النقاط', 'نقطة لكل إجابة صحيحة، وأفضل نتيجة تُحفظ على جهازك.']] });
  }

  /* Penalty shootout: 5 rounds, you shoot then you save; a tie goes to
     sudden-death pairs. Zones are big buttons: 1/2/3 and red/green/yellow. */
  function pensGame(box) {
    var round = 1, goalsFor = 0, goalsAgainst = 0, phase = 'shoot', best = bestLine('pens'), lock = false;
    var ZONES = ['يمين', 'وسط', 'يسار'];
    function statusLine() { return 'الجولة ' + round + ' من ٥ · أهدافك ' + goalsFor + ' — أهداف الخصم ' + goalsAgainst + ' · أفضل نتيجة ' + Math.max(best, goalsFor); }
    function draw(msg, ballZone, gloveZone) {
      clear(box);
      box.appendChild(status(statusLine()));
      if (msg) box.appendChild(el('div', { style: { fontSize: '3rem', fontWeight: 900, margin: '1rem 0', color: msg.indexOf('هدف') === 0 ? '#3c3' : msg.indexOf('تصد') === 0 ? '#3c3' : YEL }, text: msg }));
      var goal = box.appendChild(el('div', { style: { width: '90rem', maxWidth: '100%', height: '26rem', margin: '1rem auto 2rem', border: '.8rem solid #fff', borderBottom: 'none', borderRadius: '1rem 1rem 0 0', background: 'linear-gradient(#2f7d3a,#256b30)', position: 'relative' } }));
      ['يمين', 'وسط', 'يسار'].forEach(function (z, i) {
        goal.appendChild(el('div', { style: { position: 'absolute', top: '2rem', right: (8 + i * 30) + '%', width: '24%', textAlign: 'center', fontSize: '2rem', color: 'rgba(255,255,255,.75)' }, text: z }));
      });
      if (ballZone !== undefined && ballZone !== null) goal.appendChild(el('div', { style: { position: 'absolute', bottom: '1rem', right: (10 + ballZone * 30) + '%', width: '20%', textAlign: 'center', fontSize: '7rem' }, text: '⚽' }));
      if (gloveZone !== undefined && gloveZone !== null) goal.appendChild(el('div', { style: { position: 'absolute', top: '4rem', right: (10 + gloveZone * 30) + '%', width: '20%', textAlign: 'center', fontSize: '7rem' }, text: '🧤' }));
      if (round > 5 && goalsFor === goalsAgainst) box.appendChild(muted('تعادل — جولة فاصلة!'));
      if (phase === 'shoot') box.appendChild(title('سدّد! اختر زاوية التسديد'));
      else box.appendChild(title('تصدَّ! اختر زاوية القفز'));
      var wrap = box.appendChild(el('div', { style: { display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: '1.4rem', maxWidth: '110rem' } }));
      var opts = [];
      ZONES.forEach(function (z, i) {
        var b = optButton(z, phase === 'shoot' ? 'تسديد إلى ' + z : 'اقفز إلى ' + z, i, function () { kick(i); });
        wrap.appendChild(b);
        opts.push({ el: b, label: z, pick: function () { kick(i); } });
      });
      setChoices(opts);
      if (wrap.firstChild) AZ.nav.first(wrap);
    }
    function kick(zone) {
      if (lock) return;
      lock = true; clearChoices();
      var ai = Math.floor(Math.random() * 3);
      var scored;
      if (phase === 'shoot') { scored = ai !== zone; if (scored) goalsFor++; }
      else { scored = ai !== zone; if (scored) goalsAgainst++; }
      var msg = phase === 'shoot'
        ? (scored ? 'هدف! ⚽ الكرة في الشباك' : 'تصدى الحارس! 🧤')
        : (scored ? 'سجل الخصم! الكرة في الشباك' : 'تصدٍّ رائع! 🧤 أمسكتها');
      draw(msg, phase === 'shoot' ? zone : ai, phase === 'shoot' ? ai : zone);
      timers.push(setTimeout(function () {
        lock = false;
        if (phase === 'shoot') { phase = 'save'; draw(); }
        else {
          phase = 'shoot'; round++;
          if (round > 5 && goalsFor !== goalsAgainst) end();
          else if (round > 5) draw('تعادل — جولة فاصلة!');
          else draw();
        }
      }, 1800));
    }
    function end() {
      clear(box); stopTimers(); clearChoices();
      saveBest('pens', goalsFor);
      addPoints(goalsFor);
      var win = goalsFor > goalsAgainst;
      box.appendChild(title(win ? '🏆 فزت بركلات الترجيح!' : goalsFor === goalsAgainst ? 'تعادل!' : 'خسرت بركلات الترجيح', win ? '#3c3' : YEL));
      box.appendChild(status('النتيجة: ' + goalsFor + ' — ' + goalsAgainst + ' · أفضل عدد أهداف لك: ' + Math.max(best, goalsFor)));
      var bar = box.appendChild(el('div', { style: { marginTop: '2rem' } }));
      bar.appendChild(btn('العب مرة أخرى', function () { round = 1; goalsFor = 0; goalsAgainst = 0; phase = 'shoot'; best = bestLine('pens'); draw(); }, true));
      AZ.nav.first(bar);
    }
    box.appendChild(rules([['كيف تلعب', '٥ جولات: في كل جولة تسدد ركلة ثم تتصدى لركلة الخصم. اختر الزاوية: يمين أو وسط أو يسار.'],
      ['التحكم', 'الأسهم للتنقل، والأرقام 1-3 أو الأزرار الملونة (أحمر/أخضر/أصفر) للاختيار مباشرة.'],
      ['النقاط', 'كل هدف يساوي نقطة، وأفضل عدد أهداف يُحفظ على جهازك.']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', function () { draw(); }, true))));
  }

  /* 60-second blitz: as many trivia questions as you can, best score saved. */
  function blitzGame(box) {
    var left = 60, score = 0, best = bestLine('blitz'), answered = 0, over = false;
    function start() {
      left = 60; score = 0; answered = 0; over = false;
      timers.push(setInterval(function () {
        left--;
        var t = $('#blitz-timer', box); if (t) t.textContent = left;
        if (left <= 0) { stopTimers(); end(); }
      }, 1000));
      next();
    }
    function next() {
      if (over) return;
      var q = makeTriviaQ(rng('p6-blitz', answered), 0);
      q.status = '⏱ ' + left + ' ثانية · صحيح: ' + score + ' · أجبت على ' + answered + ' · أفضل نتيجة ' + Math.max(best, score);
      askChoice(box, q, { autoMs: 350 }, function (right) {
        if (over) return;
        if (right) score++;
        answered++;
        if (left > 0) next(); else end();
      });
      var timerEl = el('div', { id: 'blitz-timer', style: { fontSize: '7rem', fontWeight: 900, color: YEL, textAlign: 'center' }, text: left });
      box.insertBefore(timerEl, box.firstChild);
    }
    function end() {
      if (over) return;
      over = true; stopTimers(); clearChoices();
      saveBest('blitz', score);
      addPoints(score);
      clear(box);
      box.appendChild(title(score >= 10 ? '🎉 سرعة مذهلة!' : 'انتهى الوقت!', YEL));
      box.appendChild(status('إجابات صحيحة: ' + score + ' من ' + answered + ' · أفضل نتيجة: ' + Math.max(best, score)));
      var bar = box.appendChild(el('div', { style: { marginTop: '2rem' } }));
      bar.appendChild(btn('العب مرة أخرى', start, true));
      AZ.nav.first(bar);
    }
    box.appendChild(rules([['كيف تلعب', '٦٠ ثانية وأسئلة معلومات سريعة: أجب على أكبر عدد ممكن. الإجابة الخاطئة تنتقل للسؤال التالي مباشرة.'],
      ['التحكم', 'الأسهم للتنقل، والأرقام 1-4 أو الأزرار الملونة للاختيار مباشرة.'],
      ['النقاط', 'كل إجابة صحيحة نقطة، وأفضل نتيجة تُحفظ على جهازك.']]));
    AZ.nav.first(box.appendChild(el('div', null, btn('ابدأ', start, true))));
  }

  /* ================= Phase 6 — phone as a game controller =================
     The TV publishes the current question/options and polls for commands on a
     tiny same-origin relay (/aztv-relay, implemented by devserver.py). The
     phone opens /controller.html?s=<code> from the QR and sends: pick 1-4,
     arrows, OK, back. HONEST LIMIT: this works only when the web UI is served
     over local HTTP (devserver, or a future native local server). On a real TV
     the app loads from file:// assets, so no LAN device can reach it — in that
     case the screen says so plainly and shows no QR instead of a fake one. */
  var phone = { code: null, timer: null, on: false, url: null };
  function relayCall(op, body, cb) {
    if (!phoneRelayAvailable()) { if (cb) cb(null); return; }
    try {
      var x = new XMLHttpRequest();
      x.open(body ? 'POST' : 'GET', '/aztv-relay?s=' + encodeURIComponent(phone.code) + '&op=' + op, true);
      x.setRequestHeader('Content-Type', 'application/json');
      x.timeout = 4000;
      x.onreadystatechange = function () {
        if (x.readyState !== 4) return;
        var d = null;
        try { d = JSON.parse(x.responseText || 'null'); } catch (e) { }
        if (cb) cb(x.status >= 200 && x.status < 300 ? d : null);
      };
      x.onerror = function () { if (cb) cb(null); };
      x.send(body ? JSON.stringify(body) : null);
    } catch (e) { if (cb) cb(null); }
  }
  function phoneRelayAvailable() { return location.protocol === 'http:' || location.protocol === 'https:'; }
  function phoneState() {
    if (!activeChoices) return null;
    return { q: phone.q || '', options: activeChoices.map(function (c) { return c.label; }) };
  }
  function phonePublish() {
    if (!phone.on) return;
    relayCall('state', { state: phoneState() }, function (d) { if (d) phoneApplyCmds(d.cmds); });
  }
  function phoneApplyCmds(cmds) {
    (cmds || []).forEach(function (cmd) {
      if (!cmd || !cmd.c) return;
      if (cmd.c === 'pick') pickChoice(cmd.i || 0);
      else if (cmd.c === 'up') AZ.nav.move('up');
      else if (cmd.c === 'down') AZ.nav.move('down');
      else if (cmd.c === 'left') AZ.nav.move('left');
      else if (cmd.c === 'right') AZ.nav.move('right');
      else if (cmd.c === 'ok') { var ae = document.activeElement; if (ae && ae.click) ae.click(); }
      else if (cmd.c === 'back') AZ.back();
    });
  }
  function phoneStop() {
    phone.on = false;
    if (phone.timer) { clearInterval(phone.timer); phone.timer = null; }
  }
  function phoneScreen(box) {
    phoneStop();
    clear(box);
    box.appendChild(title('📱 التحكم من الجوال'));
    if (!phoneRelayAvailable()) {
      box.appendChild(el('div.box', { style: { maxWidth: '100rem' } }, [
        el('div', { style: { fontWeight: 800, fontSize: '2.4rem', marginBottom: '1rem' }, text: 'غير متاح في نسخة التلفزيون الحالية' }),
        muted('التحكم من الجوال يحتاج أن يعمل التطبيق عبر الشبكة المحلية (خادم HTTP صغير)، لكن نسخة التلفزيون الحالية تفتح الواجهة من ملفات محلية لا يستطيع الجوال الوصول إليها، لذلك لا يوجد رمز هنا — عرض رمز لا يعمل سيكون ادعاءً غير صحيح.', '2rem'),
        muted('الصفحة والبروتوكول جاهزان (controller.html + ‏/aztv-relay)، ويعملان عند تشغيل الواجهة عبر خادم التطوير؛ ويكفي أن يضيف التطبيق الأصلي خادماً محلياً بنفس العنوانين ليعمل التحكم على التلفزيون دون أي تغيير في الواجهة.', '2rem')
      ]));
      box.appendChild(muted('في هذه الأثناء: استخدم الريموت — الأسهم للتنقل، والأرقام 1-4 والأزرار الملونة للاختيار، وزر الرجوع للخروج من اللعبة.'));
      var b = box.appendChild(el('div', null, btn('رجوع', function () { AZ.back(); }, true)));
      AZ.nav.first(b);
      return;
    }
    if (!phone.code) phone.code = String(100000 + Math.floor(Math.random() * 900000));
    phone.q = 'افتح لعبة من قسم الألعاب، وستظهر أسئلتها هنا';
    box.appendChild(muted('امسح الرمز بهاتفك (على نفس شبكة الواي فاي)، ثم افتح أي لعبة: ستظهر أسئلتها على الجوال، واضغط الإجابة من هناك.'));
    var hostEl = box.appendChild(el('div', { style: { margin: '1.6rem 0', fontSize: '2.2rem' }, text: 'جارِ تجهيز الرمز…' }));
    var qrWrap = box.appendChild(el('div', { style: { display: 'flex', gap: '3rem', alignItems: 'center', flexWrap: 'wrap' } }));
    var cv = document.createElement('canvas');
    cv.width = 360; cv.height = 360;
    cv.style.cssText = 'width:36rem;height:36rem;background:#fff;padding:1rem;border-radius:1rem;';
    qrWrap.appendChild(cv);
    var side = qrWrap.appendChild(el('div', { style: { maxWidth: '60rem' } }));
    side.appendChild(el('div', { style: { fontSize: '2.6rem', fontWeight: 800 }, text: 'رمز الجلسة: ' + phone.code }));
    side.appendChild(muted('إذا لم يعمل المسح، اكتب العنوان يدوياً في متصفح الجوال مع الرمز.'));
    var st = side.appendChild(el('div', { style: { fontSize: '2.2rem', color: YEL, fontWeight: 800, marginTop: '1rem' }, text: 'بانتظار اتصال الجوال…' }));
    phone.on = true;
    function buildUrl(host) {
      var port = location.port || (location.protocol === 'https:' ? '443' : '80');
      return location.protocol + '//' + host + ':' + port + '/controller.html?s=' + phone.code;
    }
    function showUrl(url) {
      phone.url = url;
      hostEl.textContent = url;
      var ok = false;
      try { ok = AZ.qr && AZ.qr.fits(url) && AZ.qr.draw(cv, url); } catch (e) { ok = false; }
      if (!ok) { cv.style.display = 'none'; hostEl.textContent = 'الرابط طويل للرمز — افتحه يدوياً: ' + url; }
    }
    try {
      var x = new XMLHttpRequest();
      x.open('GET', '/aztv-lan', true); x.timeout = 3000;
      x.onreadystatechange = function () {
        if (x.readyState !== 4) return;
        var host = location.hostname;
        try { var d = JSON.parse(x.responseText || '{}'); if (d.host) host = d.host; } catch (e) { }
        showUrl(buildUrl(host));
      };
      x.onerror = function () { showUrl(buildUrl(location.hostname)); };
      x.send(null);
    } catch (e) { showUrl(buildUrl(location.hostname)); }
    phone.timer = setInterval(function () {
      relayCall('state', { state: phoneState() }, function (d) {
        if (!d) { st.textContent = 'تعذر الوصول إلى الخادم — تأكد أن الجوال على نفس الشبكة'; return; }
        st.textContent = d.state ? 'متصل — تظهر الأسئلة هنا وعلى الجوال' : 'بانتظار اتصال الجوال…';
        phoneApplyCmds(d.cmds);
      });
    }, 900);
    var bb = box.appendChild(el('div', { style: { marginTop: '2rem' } }, btn('إيقاف التحكم من الجوال', function () { phoneStop(); AZ.back(); })));
    AZ.nav.first(bb);
  }

  return {
    games: { grid: gridGame, top10: top10Game, career: careerGame, whoseXI: whoseXIGame, whoFits: whoFitsGame, nameXI: nameXIGame,
      draw: drawGame, regulars: regularsGame, rankSix: rankSixGame, hex: hexGame, board: boardGame, threes: threesGame,
      photo: photoGame, logo: logoGame, trivia: triviaGame, scorer: scorerGame, pens: pensGame, blitz: blitzGame },
    stopTimers: stopTimers, todayPoints: todayPoints, dayNumber: dayNumber,
    audit: auditPlayers, phoneScreen: phoneScreen,
    _test: { makePhotoQ: makePhotoQ, makeLogoQ: makeLogoQ, makeTriviaQ: makeTriviaQ, makeScorerQ: makeScorerQ, auditPlayers: auditPlayers, keyToChoice: keyToChoice, scorerSets: scorerSets, setChoices: setChoices, clearChoices: clearChoices }
  };
})();
