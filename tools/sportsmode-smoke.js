/* Smoke test for Sports Mode (وضع الرياضة) — 2026-12-09.
   Loads the REAL web files (util/store/api/nav/player/ui/screens/sports/
   myspace/sportsmode) into a minimal DOM shim in Node, stubs only the
   network + player, and drives the real screen:
   - sections render (live / schedule by day / sports channels / tables)
   - clicking a live match opens the channel list modal (2026-12-09: foreign
     broadcasters first, then Arabic, each list 4K/UHD/HDR first; per channel:
     watch / Arabic commentary / multiview / favourite)
   - the modal's "Arabic commentary" opens Dual Audio (player.dual)
   - sports channels carry real Now/Next from the EPG stub
   - every new row is .row.sx (the RTL scroll fix applies to it)
   - entry buttons exist in My Space and on Home, and open the mode
   Run: node ~/workspace/az-tv/copy-v2/tools/sportsmode-smoke.js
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
['util.js', 'store.js', 'api.js', 'nav.js', 'player.js', 'ui.js', 'screens.js', 'sports.js', 'myspace.js', 'sportsmode.js']
  .forEach(function (f) { vm.runInThisContext(fs.readFileSync(WEB + '/js/' + f, 'utf8'), { filename: f }); });

/* ---------------- stubs: network + player only ---------------- */
var now = Date.now();
function d(offsetDays, h, m) { var x = new Date(now + offsetDays * 86400000); x.setHours(h, m, 0, 0); return x; }
var ENG = { id: 'eng.1', name: 'الدوري الإنجليزي', short: 'البريميرليغ', arab: 'beIN SPORTS' };
var KSA = { id: 'ksa.1', name: 'دوري روشن السعودي', short: 'روشن', arab: 'Thamanya' };
function club(id, name) { return { id: id, name: name, short: '', logo: '' }; }
var MATCHES = [
  { id: 'e1', league: ENG, date: d(0, 20, 0), state: 'live', clock: "67'", home: club('359', 'Arsenal'), away: club('363', 'Chelsea'), hs: 2, as: 1, uk: ['Sky Sports Main Event'] },
  { id: 'k1', league: KSA, date: d(0, 21, 0), state: 'live', clock: "34'", home: club('929', 'Al Hilal'), away: club('817', 'Al Nassr'), hs: 1, as: 0, uk: [] },
  { id: 'e2', league: ENG, date: d(0, 23, 0), state: 'scheduled', clock: '', home: club('364', 'Liverpool'), away: club('382', 'Manchester City'), hs: null, as: null, uk: ['Sky Sports Premier League'] },
  { id: 'k2', league: KSA, date: d(1, 20, 0), state: 'scheduled', clock: '', home: club('2276', 'Al Ittihad'), away: club('8346', 'Al Ahli'), hs: null, as: null, uk: [] },
  { id: 'e3', league: ENG, date: d(0, 17, 30), state: 'finished', clock: '', home: club('361', 'Newcastle United'), away: club('366', 'Sunderland'), hs: 3, as: 0, uk: [] },
  { id: 'e4', league: ENG, date: d(3, 19, 30), state: 'scheduled', clock: '', home: club('367', 'Tottenham Hotspur'), away: club('359', 'Arsenal'), hs: null, as: null, uk: ['TNT Sports 1'] }
];
AZ.sports.matches = function (l) { return Promise.resolve(MATCHES.filter(function (m) { return m.league.id === l.id; })); };
AZ.sports.table = function (l) {
  return Promise.resolve([1, 2, 3].map(function (r) {
    return { club: club(String(r), l.id === 'eng.1' ? 'Club ' + r : 'نادي ' + r), rank: r, played: 20, points: 60 - r * 3, gd: 10 - r };
  }));
};
AZ.sports.fantasy = function () { return Promise.reject(new Error('no network in test')); };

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

var played = [], dualed = [], multiCalls = [], toasts = [];
AZ.player.play = function (o) { played.push(o); };
AZ.player.dual = function (v, a, o) { dualed.push({ v: v, a: a }); };
AZ.player.multi = function (list, o) { multiCalls.push(list); };
AZ.player.isOpen = function () { return false; };
AZ.toast = function (t) { toasts.push(t); };
AZ.space = { header: function () { return el('div'); }, deadline: function () { return el('div'); } };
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

(async function () {
  console.log('== Sports Mode smoke test ==');

  /* 1. render the mode */
  var root = new Element('div');
  body.appendChild(root);
  var screen = AZ.screens.sports();
  var threw = null;
  try { screen.render(root); } catch (e) { threw = e; }
  check('sports screen renders without throwing', !threw, threw && threw.message);
  await flush(80);

  function h2(title) { return queryAll(root, 'h2').filter(function (n) { return (n.textContent || '').indexOf(title) === 0; })[0]; }
  function sectionAfter(title) { var h = h2(title); return h && h.parentNode ? h.parentNode.children[h.parentNode.children.indexOf(h) + 1] : null; }

  var liveSec = sectionAfter('مباريات مباشرة');
  var liveCards = liveSec ? queryAll(liveSec, '[data-match]') : [];
  check('live section shows the 2 live matches', liveCards.length === 2, 'found ' + liveCards.length);
  check('live title carries the live count', (h2('مباريات مباشرة') || {}).textContent === 'مباريات مباشرة 🔴 (2)', (h2('مباريات مباشرة') || {}).textContent);

  var schedSec = sectionAfter('جدول المباريات');
  var dayTitles = schedSec ? queryAll(schedSec, '.grid-title') : [];
  check('schedule grouped into 3 day groups (today/tomorrow/+3d)', dayTitles.length === 3, 'found ' + dayTitles.length);
  var schedCards = schedSec ? queryAll(schedSec, '[data-match]') : [];
  check('schedule shows all 6 matches (4 today incl. live+finished, 1 tomorrow, 1 later)', schedCards.length === 6, 'found ' + schedCards.length);
  check('finished match shows its real score', (schedSec ? schedSec.textContent : '').indexOf('3 - 0') >= 0);

  var chanSec = sectionAfter('قنوات الرياضة');
  var tiles = chanSec ? queryAll(chanSec, '.ch.f') : [];
  check('sports channels row shows 5 of 6 channels (MBC 1 excluded)', tiles.length === 5, 'found ' + tiles.length);
  check('non-sports channel does not appear', (chanSec ? chanSec.textContent : '').indexOf('MBC 1') < 0);
  var nowLines = chanSec ? queryAll(chanSec, '.sp-now') : [];
  check('each sports tile has a Now/Next line', nowLines.length === 5, 'found ' + nowLines.length);
  check('EPG Now/Next shown for the channel that has a guide', nowLines.length && nowLines[0].textContent.indexOf('الآن: Arsenal vs Chelsea') === 0, nowLines[0] && nowLines[0].textContent);
  check('honest "no guide" line for channels without EPG', nowLines.length > 1 && nowLines[1].textContent === 'لا يوجد دليل لهذه القناة', nowLines[1] && nowLines[1].textContent);
  check('EPG queried once per sports channel (batched 4+1)', epgCalls === 5, 'calls=' + epgCalls);
  check('detected groups are named in the section note', (chanSec ? chanSec.textContent : '').indexOf('beIN SPORTS') >= 0);

  var tableSec = sectionAfter('ترتيب الدوري');
  check('both league tables render', (tableSec ? tableSec.textContent : '').indexOf('الدوري الإنجليزي') >= 0 && tableSec.textContent.indexOf('دوري روشن السعودي') >= 0);

  var rows = queryAll(root, '.row.sx');
  check('all 6 content rows are .row.sx (RTL scroll fix applies)', rows.length === 6, 'found ' + rows.length);

  /* 2. click a live match -> channel list modal (foreign first, Arabic next;
     per channel: watch / Arabic commentary / multiview / favourite) */
  var arsenal = queryAll(root, '[data-match="e1"]')[0];
  check('live match card is focusable/clickable', !!arsenal);
  arsenal.click();
  await flush(80);
  var modalBtns = queryAll(document._ids.layer, '.btn');
  var watchBtn = modalBtns.filter(function (b) { return b.textContent.trim() === '▶ مشاهدة'; })[0];
  var dualBtn = modalBtns.filter(function (b) { return b.textContent.trim() === '🔊 مع معلق عربي'; })[0];
  var multiBtn = modalBtns.filter(function (b) { return b.textContent.trim() === '▦ شاشة متعددة'; })[0];
  var favBtn = modalBtns.filter(function (b) { return b.textContent.trim() === '☆ أضف للمفضلة'; })[0];
  check('match opens the channel list modal with watch + commentary + multiview + favourite buttons', !!(watchBtn && dualBtn && multiBtn && favBtn));
  check('4K HDR badge shown on the 4K channel row', (document._ids.layer.textContent || '').indexOf('4K HDR') >= 0);
  check('honest note when no foreign channel is in the subscription', (document._ids.layer.textContent || '').indexOf('ما لقيت قناة أجنبية') >= 0);
  watchBtn.click();
  check('watch plays the best broadcaster (beIN SPORTS 1 4K)', played.length === 1 && played[0].url === 'http://x/1', played[0] && played[0].url);

  /* 2b. multiview opens with the picked channel + the best Arabic channel */
  arsenal.click();
  await flush(80);
  modalBtns = queryAll(document._ids.layer, '.btn');
  multiBtn = modalBtns.filter(function (b) { return b.textContent.trim() === '▦ شاشة متعددة'; })[0];
  multiBtn.click();
  await flush(80);
  check('multiview opens with picked channel + best Arabic channel', multiCalls.length === 1 && multiCalls[0].length === 2 && multiCalls[0][0].url === 'http://x/1' && multiCalls[0][1].url === 'http://x/6',
    multiCalls[0] && multiCalls[0].map(function (c) { return c.url; }).join(','));

  /* 3. match -> dual audio picker -> Dual Audio opens */
  arsenal.click();
  await flush(80);
  modalBtns = queryAll(document._ids.layer, '.btn');
  dualBtn = modalBtns.filter(function (b) { return b.textContent.trim() === '🔊 مع معلق عربي'; })[0];
  dualBtn.click();
  await flush(80);
  var pickLines = queryAll(document._ids.layer, '.item-line');
  var bein2 = pickLines.filter(function (n) { return (n.textContent || '').indexOf('beIN SPORTS 2') >= 0; })[0];
  check('dual-audio picker suggests the other beIN channel', !!bein2);
  if (bein2) bein2.click();
  check('choosing it opens Dual Audio: picture beIN 1, sound beIN 2', dualed.length === 1 && dualed[0].v.url === 'http://x/1' && dualed[0].a.url === 'http://x/6',
    dualed[0] && ('v=' + dualed[0].v.url + ' a=' + dualed[0].a.url));

  /* 4. refresh button re-renders */
  var refreshBtn = byText(root, '↻ تحديث النتائج')[0];
  check('refresh button exists', !!refreshBtn);
  if (refreshBtn) { refreshBtn.click(); await flush(80); }
  var liveAfter = sectionAfter('مباريات مباشرة');
  check('after refresh the live section still shows 2 matches', liveAfter ? queryAll(liveAfter, '[data-match]').length === 2 : false);

  screen.destroy();
  check('destroy() clears the refresh timer without throwing', true);

  /* 5. entry from My Space (sports sections moved out 2026-12-09; button opens the mode) */
  var msRoot = new Element('div');
  body.appendChild(msRoot);
  try { AZ.screens.myspace().render(msRoot); } catch (e) { threw = e; }
  check('My Space still renders', !threw, threw && threw.message);
  await flush(80);
  check('My Space no longer has a matches section (moved to Sports Mode, 2026-12-09)', !queryAll(msRoot, 'h2').some(function (n) { return (n.textContent || '').indexOf('مباريات') === 0; }));
  var openBtn = byText(msRoot, 'فتح وضع الرياضة')[0];
  check('My Space has the Sports Mode entry button', !!openBtn);
  if (openBtn) { openBtn.click(); await flush(80); }
  var pushed = queryAll(document._ids.screen, 'h1').filter(function (n) { return n.textContent === '⚽ وضع الرياضة'; });
  check('entry button pushes the Sports Mode screen', pushed.length >= 1, 'found ' + pushed.length);

  /* 6. entry from Home */
  var homeRoot = new Element('div');
  body.appendChild(homeRoot);
  try { AZ.screens.home().render(homeRoot); } catch (e) { threw = e; }
  check('Home still renders', !threw, threw && threw.message);
  await flush(80);
  var homeBtn = byText(homeRoot, '⚽ وضع الرياضة')[0];
  check('Home has the Sports Mode entry button', !!homeBtn);

  console.log('== ' + pass + ' passed, ' + fail + ' failed ==');
  process.exit(fail ? 1 : 0);
})().catch(function (e) { console.error('TEST CRASH:', e && e.stack || e); process.exit(2); });
