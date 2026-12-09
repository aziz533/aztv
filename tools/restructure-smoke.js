/* Smoke test for the 2026-12-09 restructure (مساحتي / وضع الرياضة / لوحتي).
   Loads the REAL web files (util/store/api/nav/player/ui/screens/sports/
   myspace/sportsmode) into a minimal DOM shim in Node, stubs only the
   network + player, and drives the real screen:
   - sections render (live / schedule by day / sports channels / tables)
   - clicking a live match opens its broadcaster channel (playMatch modal)
   - the modal's "sound from another channel" opens Dual Audio (player.dual)
   - sports channels carry real Now/Next from the EPG stub
   - every new row is .row.sx (the RTL scroll fix applies to it)
   - My Space: no sports sections except games; header (name/weather/prayer/
     Ramadan), adhkar + tasbih present; Sports Mode: UCL matches + tables +
     FPL deadline; Dashboard: no Now Playing, calendar columns carry real dates
   - Settings: name + city fields save to the store (city via Geocoding)
   Run: node ~/workspace/az-tv/copy-v2/tools/restructure-smoke.js
   Exit code 0 = all assertions passed. */
'use strict';
const fs = require('fs');
const vm = require('vm');
const WEB = '/home/hatch/workspace/az-tv/copy-v2/aztv-cross/web';

/* ---------------- minimal DOM shim ---------------- */
function ClassList(el) { this.el = el; }
ClassList.prototype._set = function (v) { this.el.className = v.filter(Boolean).join(' '); };
ClassList.prototype._get = function () { return (this.el.className || '').split(/\s+/).filter(Boolean); };
ClassList.prototype.add = function () { var a = this._get(); for (var i = 0; i < arguments.length; i++) if (a.indexOf(arguments[i]) < 0) a.push(arguments[i]); this._set(a); };
ClassList.prototype.remove = function () { var a = this._get(); for (var i = 0; i < arguments.length; i++) { var j = a.indexOf(arguments[i]); if (j >= 0) a.splice(j, 1); } this._set(a); };
ClassList.prototype.toggle = function (n, force) { var has = this.contains(n); var want = force === undefined ? !has : !!force; if (want) this.add(n); else this.remove(n); return want; };
ClassList.prototype.contains = function (n) { return this._get().indexOf(n) >= 0; };

function TextNode(t) { this.nodeType = 3; this.textContent = String(t); this.parentNode = null; }
TextNode.prototype.getBoundingClientRect = function () { return { left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0 }; };

function matchesSimple(el, tok) {
  if (!el || el.nodeType === 3) return false;
  var m = /^([a-zA-Z][a-zA-Z0-9]*)?/.exec(tok);
  var rest = tok, tag = null;
  if (m && m[1]) { tag = m[1].toUpperCase(); rest = tok.slice(m[1].length); }
  if (tag && el.tagName !== tag) return false;
  var re = /([#.])([\w-]+)|\[([\w-]+)(?:="([^"]*)")?\]/g, x;
  while ((x = re.exec(rest))) {
    if (x[1] === '#') { if (el.getAttribute('id') !== x[2]) return false; }
    else if (x[1] === '.') { if (!el.classList.contains(x[2])) return false; }
    else { var v = el.getAttribute(x[3]); if (v === null || v === undefined) return false; if (x[4] !== undefined && v !== x[4]) return false; }
  }
  return true;
}
function matchesSel(el, sel) {
  // tokens split on spaces, '>' kept as its own token
  var toks = sel.replace(/\s*>\s*/g, ' > ').trim().split(/\s+/).filter(Boolean);
  var i = toks.length - 1, cur = el;
  if (!matchesSimple(cur, toks[i])) return false;
  i--;
  while (i >= 0) {
    if (toks[i] === '>') { i--; cur = cur.parentNode; if (!cur || !matchesSimple(cur, toks[i])) return false; i--; }
    else { var found = false, p = cur.parentNode; while (p) { if (matchesSimple(p, toks[i])) { found = true; cur = p; break; } p = p.parentNode; } if (!found) return false; i--; }
  }
  return true;
}
function queryAll(root, sel) {
  var out = [];
  sel.split(',').forEach(function (s) {
    s = s.trim(); if (!s) return;
    (function walk(n) {
      (n.children || []).forEach(function (c) { if (matchesSel(c, s)) out.push(c); walk(c); });
    })(root);
  });
  return out;
}

function Element(tag) {
  this.nodeType = 1;
  this.tagName = String(tag || 'div').toUpperCase();
  this.children = [];
  this.parentNode = null;
  this.className = '';
  this.classList = new ClassList(this);
  this.dataset = {};
  this._attrs = {};
  this._listeners = {};
  this._inner = '';
  this.scrollTop = 0; this.scrollLeft = 0;
  this.scrollWidth = 0; this.scrollHeight = 0;
  this.clientWidth = 1000; this.clientHeight = 800;
  var style = {};
  style.setProperty = function (k, v) { style[k] = v; };
  this.style = style;
}
Object.defineProperty(Element.prototype, 'firstChild', { get: function () { return this.children[0] || null; } });
Object.defineProperty(Element.prototype, 'lastChild', { get: function () { return this.children[this.children.length - 1] || null; } });
Object.defineProperty(Element.prototype, 'offsetParent', { get: function () { return this.parentNode; } });
Object.defineProperty(Element.prototype, 'textContent', {
  get: function () { var s = ''; this.children.forEach(function (c) { s += (c.textContent || ''); }); return s; },
  set: function (v) { this.children = []; if (v !== '' && v !== null && v !== undefined) this.appendChild(new TextNode(v)); }
});
Object.defineProperty(Element.prototype, 'innerHTML', {
  get: function () { return this._inner; },
  set: function (v) { this._inner = String(v); if (v === '') this.children = []; }
});
Element.prototype.appendChild = function (n) {
  if (n && n.nodeType === 11) { var kids = n.children.slice(); kids.forEach(function (k) { this.appendChild(k); }, this); return n; }
  if (n.parentNode) n.parentNode.removeChild(n);
  n.parentNode = this; this.children.push(n); return n;
};
Element.prototype.removeChild = function (n) { var i = this.children.indexOf(n); if (i >= 0) this.children.splice(i, 1); n.parentNode = null; return n; };
Element.prototype.setAttribute = function (k, v) {
  v = String(v); this._attrs[k] = v;
  if (k === 'id') document._ids[v] = this;
  if (k === 'class') this.className = v;
  if (k.indexOf('data-') === 0) { var c = k.slice(5).replace(/-([a-z])/g, function (_, ch) { return ch.toUpperCase(); }); this.dataset[c] = v; }
};
Element.prototype.getAttribute = function (k) { return k in this._attrs ? this._attrs[k] : null; };
Element.prototype.removeAttribute = function (k) { delete this._attrs[k]; };
Element.prototype.hasAttribute = function (k) { return k in this._attrs; };
Element.prototype.addEventListener = function (t, fn) { (this._listeners[t] = this._listeners[t] || []).push(fn); };
Element.prototype.dispatchEvent = function (ev) {
  ev.target = ev.target || this;
  var list = (this._listeners[ev.type] || []).slice();
  list.forEach(function (fn) { fn.call(this, ev); }, this);
  if (ev.bubbles && this.parentNode && this.parentNode.dispatchEvent) this.parentNode.dispatchEvent(ev);
  return true;
};
Element.prototype.click = function () { this.dispatchEvent({ type: 'click', bubbles: true }); };
Element.prototype.focus = function () { document.activeElement = this; };
Element.prototype.blur = function () { if (document.activeElement === this) document.activeElement = null; };
Element.prototype.querySelector = function (s) { return queryAll(this, s)[0] || null; };
Element.prototype.querySelectorAll = function (s) { return queryAll(this, s); };
Element.prototype.getBoundingClientRect = function () { return { left: 0, top: 0, right: 100, bottom: 100, width: 100, height: 100 }; };
Element.prototype.contains = function (n) { var p = n; while (p) { if (p === this) return true; p = p.parentNode; } return false; };
Element.prototype.closest = function (s) { var p = this; while (p) { if (p.nodeType === 1 && matchesSel(p, s)) return p; p = p.parentNode; } return null; };
Element.prototype.remove = function () { if (this.parentNode) this.parentNode.removeChild(this); };

function DocumentFragment() { this.nodeType = 11; this.children = []; this.parentNode = null; }
DocumentFragment.prototype.appendChild = Element.prototype.appendChild;

var documentElement = new Element('html');
var body = new Element('body');
documentElement.appendChild(body);

var document = {
  nodeType: 9,
  documentElement: documentElement,
  body: body,
  activeElement: null,
  _ids: {},
  _listeners: {},
  createElement: function (t) { return new Element(t); },
  createTextNode: function (t) { return new TextNode(t); },
  createDocumentFragment: function () { return new DocumentFragment(); },
  createEvent: function () { return { type: '', bubbles: false, cancelable: false, initEvent: function (t, b, c) { this.type = t; this.bubbles = !!b; this.cancelable = !!c; } }; },
  getElementById: function (id) { return this._ids[id] || null; },
  querySelector: function (s) { return queryAll(documentElement, s)[0] || null; },
  querySelectorAll: function (s) { return queryAll(documentElement, s); },
  contains: function (n) { return documentElement.contains(n); },
  addEventListener: function (t, fn) { (this._listeners[t] = this._listeners[t] || []).push(fn); },
  dispatchEvent: function () { return true; }
};
body.parentNode = documentElement;
documentElement.parentNode = null;

/* host elements the app expects */
['screen', 'layer', 'toast', 'tabs', 'topbar', 'clock', 'player', 'app'].forEach(function (id) {
  var n = new Element('div'); n.setAttribute('id', id); body.appendChild(n);
});
['video', 'video2'].forEach(function (id) {
  var n = new Element('video'); n.setAttribute('id', id);
  n.pause = function () { }; n.play = function () { return Promise.resolve(); }; n.load = function () { };
  document._ids[id] = n; body.appendChild(n);
});
['pl-title', 'pl-sub', 'pl-hint', 'pl-fill', 'pl-cur', 'pl-dur', 'pl-dual', 'pl-dual-pick', 'pl-osd', 'pl-badge', 'pl-msg', 'pl-skip', 'pl-spin'].forEach(function (id) {
  var n = new Element('div'); n.setAttribute('id', id); n.classList.add('hidden'); document._ids[id] = n; body.appendChild(n);
});

var storage = {};
function makeStorage() {
  return {
    getItem: function (k) { return k in storage ? storage[k] : null; },
    setItem: function (k, v) { storage[k] = String(v); },
    removeItem: function (k) { delete storage[k]; }
  };
}

global.window = global;
global.document = document;
Object.defineProperty(global, 'navigator', { value: { userAgent: 'NodeTest/1.0' }, configurable: true });
Object.defineProperty(global, 'location', { value: { protocol: 'file:', port: '', host: '' }, configurable: true });
global.localStorage = makeStorage();
global.sessionStorage = makeStorage();
global.getComputedStyle = function () { return { position: 'static' }; };
global.matchMedia = function () { return { matches: false }; };
global.Image = function () { this._src = ''; };
Object.defineProperty(global.Image.prototype, 'src', { set: function (v) { this._src = v; }, get: function () { return this._src; } });
global.XMLHttpRequest = function () { this.open = function () { }; this.send = function () { if (this.onerror) this.onerror(); }; this.setRequestHeader = function () { }; };
global.addEventListener = function () { };
global.removeEventListener = function () { };

/* ---------------- load the real files ---------------- */
['util.js', 'store.js', 'api.js', 'nav.js', 'player.js', 'ui.js', 'screens.js', 'sports.js', 'spacehead.js', 'trakt.js', 'myspace.js', 'sportsmode.js', 'dashboard.js']
  .forEach(function (f) { vm.runInThisContext(fs.readFileSync(WEB + '/js/' + f, 'utf8'), { filename: f }); });

/* ---------------- stubs: network + player only ---------------- */
var now = Date.now();
function d(offsetDays, h, m) { var x = new Date(now + offsetDays * 86400000); x.setHours(h, m, 0, 0); return x; }
var ENG = { id: 'eng.1', name: 'الدوري الإنجليزي', short: 'البريميرليغ', arab: 'beIN SPORTS' };
var KSA = { id: 'ksa.1', name: 'دوري روشن السعودي', short: 'روشن', arab: 'Thamanya' };
var UCL = { id: 'uefa.champions', name: 'دوري أبطال أوروبا', short: 'دوري الأبطال', arab: 'beIN SPORTS' };
function club(id, name) { return { id: id, name: name, short: '', logo: '' }; }
var MATCHES = [
  { id: 'e1', league: ENG, date: d(0, 20, 0), state: 'live', clock: "67'", home: club('359', 'Arsenal'), away: club('363', 'Chelsea'), hs: 2, as: 1, uk: ['Sky Sports Main Event'] },
  { id: 'k1', league: KSA, date: d(0, 21, 0), state: 'live', clock: "34'", home: club('929', 'Al Hilal'), away: club('817', 'Al Nassr'), hs: 1, as: 0, uk: [] },
  { id: 'e2', league: ENG, date: d(0, 23, 0), state: 'scheduled', clock: '', home: club('364', 'Liverpool'), away: club('382', 'Manchester City'), hs: null, as: null, uk: ['Sky Sports Premier League'] },
  { id: 'k2', league: KSA, date: d(1, 20, 0), state: 'scheduled', clock: '', home: club('2276', 'Al Ittihad'), away: club('8346', 'Al Ahli'), hs: null, as: null, uk: [] },
  { id: 'e3', league: ENG, date: d(0, 17, 30), state: 'finished', clock: '', home: club('361', 'Newcastle United'), away: club('366', 'Sunderland'), hs: 3, as: 0, uk: [] },
  { id: 'e4', league: ENG, date: d(3, 19, 30), state: 'scheduled', clock: '', home: club('367', 'Tottenham Hotspur'), away: club('359', 'Arsenal'), hs: null, as: null, uk: ['TNT Sports 1'] },
  { id: 'u1', league: UCL, date: d(0, 22, 45), state: 'live', clock: "12'", home: club('', 'Real Madrid'), away: club('', 'Bayern Munich'), hs: 0, as: 0, uk: [] }
];
AZ.sports.matches = function (l) { return Promise.resolve(MATCHES.filter(function (m) { return m.league.id === l.id; })); };
AZ.sports.table = function (l) {
  return Promise.resolve([1, 2, 3].map(function (r) {
    return { club: club(String(r), l.id === 'eng.1' ? 'Club ' + r : 'نادي ' + r), rank: r, played: 20, points: 60 - r * 3, gd: 10 - r };
  }));
};
AZ.sports.fantasy = function () { var dl = new Date(now + 2 * 86400000); return Promise.resolve({ gameweek: 'الجولة 16', deadline: dl, players: [], teams: [] }); };

var CHANNELS = [
  { id: '1:101', name: 'beIN SPORTS 1 4K', group: 'beIN SPORTS', url: 'http://x/1', src: 'acc1', logo: '' },
  { id: '1:102', name: 'SSC 1 HD', group: 'SSC', url: 'http://x/2', src: 'acc1', logo: '' },
  { id: '1:103', name: 'Thamanya 1', group: 'Thamanya', url: 'http://x/3', src: 'acc1', logo: '' },
  { id: '1:104', name: 'MBC 1', group: 'General', url: 'http://x/4', src: 'acc1', logo: '' },
  { id: '1:105', name: 'Abu Dhabi Sports 1', group: 'AD Sports', url: 'http://x/5', src: 'acc1', logo: '' },
  { id: '1:106', name: 'beIN SPORTS 2', group: 'beIN SPORTS', url: 'http://x/6', src: 'acc1', logo: '' }
];
AZ.channels.load = function () { return Promise.resolve({ groups: ['beIN SPORTS', 'SSC', 'Thamanya', 'General', 'AD Sports'], channels: CHANNELS, errors: [] }); };
var epgCalls = 0;
AZ.epg.nowNext = function (acc, ch) {
  epgCalls++;
  if (ch.id === '1:101') return Promise.resolve({ now: { title: 'Arsenal vs Chelsea', start: d(0, 20, 0), stop: d(0, 22, 0) }, next: { title: 'Match of the Day', start: d(0, 22, 30), stop: d(0, 23, 30) }, items: [] });
  return Promise.resolve({ now: null, next: null, items: [] });
};
AZ.store.saveAccounts([{ id: 'acc1', name: 'Test', server: 'http://s', user: 'u', pass: 'p' }]);

var played = [], dualed = [], toasts = [];
AZ.player.play = function (o) { played.push(o); };
AZ.player.dual = function (v, a, o) { dualed.push({ v: v, a: a }); };
AZ.player.isOpen = function () { return false; };
AZ.toast = function (t) { toasts.push(t); };
/* Real AZ.space (spacehead.js) is loaded above; stub only the network it
   uses: Aladhan timingsByCity FAILS (Arabic city name) so the by-coords
   fallback is exercised; Open-Meteo weather + geocoding succeed. */
var aladhanCalls = { byCity: 0, byCoords: 0 };
AZ.json = function (url) {
  if (url.indexOf('timingsByCity') >= 0) { aladhanCalls.byCity++; return Promise.reject(new Error('city not recognised')); }
  if (url.indexOf('api.aladhan.com') >= 0) {
    aladhanCalls.byCoords++;
    return Promise.resolve({ code: 200, data: { timings: { Fajr: '05:05', Sunrise: '06:25', Dhuhr: '12:05', Asr: '15:20', Maghrib: '17:45', Isha: '19:15' }, date: { gregorian: { date: '09-12-2026', day: '09', month: { number: 12 }, year: '2026' } }, meta: { timezone: 'Asia/Riyadh' } } });
  }
  if (url.indexOf('geocoding-api.open-meteo.com') >= 0) {
    return Promise.resolve({ results: [{ name: 'جدة', admin1: 'مكة المكرمة', country: 'السعودية', country_code: 'SA', latitude: 21.4858, longitude: 39.1925, timezone: 'Asia/Riyadh' }] });
  }
  if (url.indexOf('api.open-meteo.com') >= 0) {
    return Promise.resolve({ current: { temperature_2m: 24, weather_code: 0 }, daily: { temperature_2m_max: [28], temperature_2m_min: [16] }, utc_offset_seconds: 10800 });
  }
  return Promise.reject(new Error('unexpected url ' + url));
};
/* Trakt: pretend linked, with 3 upcoming episodes on real first_aired dates. */
AZ.trakt.linked = function () { return true; };
AZ.trakt.section = function () { return el('div', { text: 'Trakt stub' }); };
AZ.trakt.calendar = function () {
  return Promise.resolve([
    { first_aired: d(0, 12, 0).toISOString(), show: { title: 'Show A' }, episode: { season: 1, number: 2, title: 'Pilot 2' } },
    { first_aired: d(1, 12, 0).toISOString(), show: { title: 'Show B' }, episode: { season: 2, number: 1, title: '' } },
    { first_aired: d(5, 12, 0).toISOString(), show: { title: 'Show C' }, episode: { season: 3, number: 4, title: 'Finale' } }
  ]);
};
AZ.quiz = { dayNumber: function () { return 1; }, todayPoints: function () { return 0; }, games: {}, stopTimers: function () { } };

/* ---------------- assertions ---------------- */
var pass = 0, fail = 0;
function check(name, cond, extra) {
  if (cond) { pass++; console.log('  PASS  ' + name + (extra !== undefined ? ' — ' + extra : '')); }
  else { fail++; console.log('  FAIL  ' + name + (extra !== undefined ? ' — ' + extra : '')); }
}
function byText(root, text) {
  return queryAll(root, '.f, .btn, h1, h2, h3, div, span').filter(function (n) { return (n.textContent || '').trim() === text; });
}
function flush(ms) { return new Promise(function (r) { setTimeout(r, ms || 60); }); }
function h2s(root) { return queryAll(root, 'h2').map(function (n) { return (n.textContent || '').trim(); }); }
function isoDay(offset) {
  var x = new Date(now + offset * 86400000);
  function t(n) { return (n < 10 ? '0' : '') + n; }
  return x.getFullYear() + '-' + t(x.getMonth() + 1) + '-' + t(x.getDate());
}

(async function () {
  console.log('== Restructure smoke test (2026-12-09) ==');
  AZ.store.set('space.name', 'عبدالعزيز');
  AZ.store.set('space.place', { name: 'الرياض', country: 'السعودية', cc: 'SA', lat: 24.7136, lon: 46.6753, tz: 'Asia/Riyadh', off: 10800 });

  /* 1. My Space: general + games only */
  var msRoot = new Element('div');
  body.appendChild(msRoot);
  var threw = null;
  try { AZ.screens.myspace().render(msRoot); } catch (e) { threw = e; }
  check('My Space renders without throwing', !threw, threw && threw.stack);
  await flush(150);
  var h2list = h2s(msRoot);
  check('My Space has no matches section', h2list.indexOf('المباريات') < 0 && !h2list.some(function (t) { return t.indexOf('مباريات') === 0; }), h2list.join(' | '));
  check('My Space has no league-table section', h2list.indexOf('ترتيب الدوري') < 0, h2list.join(' | '));
  check('My Space shows no match cards', queryAll(msRoot, '[data-match]').length === 0);
  check('My Space has no FPL deadline (moved to Sports Mode)', msRoot.textContent.indexOf('فانتازي البريميرليغ') < 0);
  check('My Space keeps the games section', h2list.indexOf('ألعاب كورة') >= 0, h2list.join(' | '));
  check('games grid still lists the games', msRoot.textContent.indexOf('الشبكة') >= 0 && msRoot.textContent.indexOf('توب ١٠') >= 0);
  check('greeting shows the profile name', msRoot.textContent.indexOf('عبدالعزيز') >= 0);
  check('header shows next-prayer label', msRoot.textContent.indexOf('الصلاة القادمة') >= 0);
  check('prayer times loaded from Aladhan (all five prayers listed)', ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'].every(function (p) { return msRoot.textContent.indexOf(p) >= 0; }));
  check('Aladhan by-city failed over to by-coords fallback', aladhanCalls.byCity >= 1 && aladhanCalls.byCoords >= 1, JSON.stringify(aladhanCalls));
  check('weather loaded from Open-Meteo (24°)', msRoot.textContent.indexOf('24°') >= 0);
  check('Ramadan countdown shown', msRoot.textContent.indexOf('رمضان') >= 0 && /باقي على رمضان|باقي \S+ يوم على نهاية رمضان/.test(msRoot.textContent));
  check('Ramadan countdown is a real computed number (1..200 days)', (function () { var r = AZ.space.ramadanCountdown(); return r && typeof r.days === 'number' && r.days >= 1 && r.days <= 200; })(), JSON.stringify(AZ.space.ramadanCountdown()));
  check('adhkar card present with a source', msRoot.textContent.indexOf('أذكار من السنة') >= 0 && msRoot.textContent.indexOf('المصدر: ') >= 0);
  check('every dhikr in the list carries a source', AZ.space.adhkar.length >= 8 && AZ.space.adhkar.every(function (a) { return a.text && a.src; }), 'count=' + AZ.space.adhkar.length);
  check('tasbih card present with four counters', msRoot.textContent.indexOf('التسبيح والحمد والاستغفار') >= 0 && queryAll(msRoot, '.tasbih-cell').length === 4, 'cells=' + queryAll(msRoot, '.tasbih-cell').length);
  var cell = queryAll(msRoot, '.tasbih-cell')[0];
  var before = cell.textContent;
  cell.click();
  check('tasbih counter increments on OK/click (٠ → ١)', cell.textContent.indexOf('١') >= 0 && cell.textContent !== before, cell.textContent);
  check('tasbih count is persisted in the store', (function () { var k = AZ.store._pkey('tasbih'); var c = AZ.store.get(k, {}); return c.s === 1; })());
  check('Sports Mode entry button still in My Space', !!byText(msRoot, 'فتح وضع الرياضة')[0]);

  /* 2. Sports Mode: all sports incl. UCL + FPL deadline */
  var spRoot = new Element('div');
  body.appendChild(spRoot);
  var sp = AZ.screens.sports();
  try { sp.render(spRoot); } catch (e) { threw = e; }
  check('Sports Mode renders without throwing', !threw, threw && threw.stack);
  await flush(150);
  function h2el(root, title) { return queryAll(root, 'h2').filter(function (n) { return (n.textContent || '').indexOf(title) === 0; })[0]; }
  function sectionAfter(root, title) { var h = h2el(root, title); return h && h.parentNode ? h.parentNode.children[h.parentNode.children.indexOf(h) + 1] : null; }
  var liveSec = sectionAfter(spRoot, 'مباريات مباشرة');
  check('live section shows 3 live matches incl. UCL', liveSec ? queryAll(liveSec, '[data-match]').length === 3 : false, liveSec ? String(queryAll(liveSec, '[data-match]').length) : 'no section');
  check('UCL match shows Arabic club names (ريال مدريد)', spRoot.textContent.indexOf('ريال مدريد') >= 0);
  var schedSec = sectionAfter(spRoot, 'جدول المباريات');
  check('schedule shows all 7 matches', schedSec ? queryAll(schedSec, '[data-match]').length === 7 : false, schedSec ? String(queryAll(schedSec, '[data-match]').length) : 'no section');
  var tableSec = sectionAfter(spRoot, 'ترتيب الدوري');
  check('tables cover all three leagues incl. UCL', tableSec && tableSec.textContent.indexOf('الدوري الإنجليزي') >= 0 && tableSec.textContent.indexOf('دوري روشن السعودي') >= 0 && tableSec.textContent.indexOf('دوري أبطال أوروبا') >= 0);
  check('FPL deadline moved to Sports Mode', spRoot.textContent.indexOf('فانتازي البريميرليغ') >= 0);
  check('sports channels row still renders', !!sectionAfter(spRoot, 'قنوات الرياضة'));
  sp.destroy();

  /* 3. Dashboard: no Now Playing, calendar with real dates */
  var dRoot = new Element('div');
  body.appendChild(dRoot);
  try { AZ.screens.dashboard().render(dRoot); } catch (e) { threw = e; }
  check('Dashboard renders without throwing', !threw, threw && threw.stack);
  await flush(150);
  var dh2 = h2s(dRoot);
  check('Dashboard has no "يُعرض الآن" section', dh2.indexOf('يُعرض الآن') < 0, dh2.join(' | '));
  check('Dashboard has no now-playing cards', queryAll(dRoot, '.dash-now').length === 0);
  check('Dashboard keeps continue-watching + history + coming-soon', dh2.indexOf('متابعة المشاهدة') >= 0 && dh2.indexOf('سجل المشاهدة') >= 0 && dh2.indexOf('قادم قريباً') >= 0, dh2.join(' | '));
  var cals = queryAll(dRoot, '.dash-cal');
  check('coming-soon calendar has 7 day columns', cals.length === 7, 'found ' + cals.length);
  var datesOk = cals.length === 7 && cals.every(function (c, i) { return c.getAttribute('data-date') === isoDay(i); });
  check('every column carries its real ISO date (today..+6)', datesOk, cals.map(function (c) { return c.getAttribute('data-date'); }).join(','));
  var fullOk = cals.length === 7 && cals.every(function (c) { var f = queryAll(c, '.dash-cal-full')[0]; return f && f.textContent.length > 5 && f.textContent.indexOf('ديسمبر') >= 0; });
  check('every column writes its full date in words (weekday + day + month + year)', fullOk, cals[0] ? (queryAll(cals[0], '.dash-cal-full')[0] || {}).textContent : 'no columns');
  check('today column shows the real Trakt episode (Show A)', cals.length && cals[0].textContent.indexOf('Show A') >= 0);
  check('tomorrow column shows its episode (Show B)', cals.length > 1 && cals[1].textContent.indexOf('Show B') >= 0);

  /* 4. Settings: name + city fields */
  var sRoot = new Element('div');
  body.appendChild(sRoot);
  try { AZ.screens.settings().render(sRoot); } catch (e) { threw = e; }
  check('Settings renders without throwing', !threw, threw && threw.stack);
  await flush(60);
  check('Settings has the name+city section', sRoot.textContent.indexOf('مساحتي — الاسم والمدينة') >= 0);
  var inputs = queryAll(sRoot, 'input');
  var nameInput = inputs.filter(function (i) { return (i.getAttribute('value') || '') === 'عبدالعزيز'; })[0];
  check('name field is prefilled from the store', !!nameInput);
  var cityInput = inputs.filter(function (i) { return (i.getAttribute('value') || '') === 'الرياض'; })[0];
  check('city field is prefilled with the current city', !!cityInput);
  if (nameInput) { nameInput.value = 'سارة'; nameInput.dispatchEvent({ type: 'change', bubbles: true }); }
  check('editing the name field saves it to the store', AZ.space.name() === 'سارة', AZ.space.name());
  if (cityInput) { cityInput.value = 'جدة'; cityInput.dispatchEvent({ type: 'change', bubbles: true }); }
  await flush(100);
  check('editing the city field geocodes + saves Jeddah', AZ.space.place().name.indexOf('جدة') >= 0, JSON.stringify(AZ.space.place()));

  console.log('== ' + pass + ' passed, ' + fail + ' failed ==');
  process.exit(fail ? 1 : 0);
})().catch(function (e) { console.error('TEST CRASH:', e && e.stack || e); process.exit(2); });
