/* Start-up: tabs, clock, platform hooks. */
AZ.version = '1.4.0';

AZ.main = {
  tabs: function () {
    var t = [{ id: 'home', label: 'الرئيسية', make: AZ.screens.home }, { id: 'dash', label: 'لوحتي', make: AZ.screens.dashboard }, { id: 'myspace', label: 'مساحتي', make: AZ.screens.myspace }];
    if (AZ.store.jellyfin()) t.push({ id: 'library', label: 'المكتبة', make: AZ.screens.library });
    t.push({ id: 'live', label: 'القنوات', make: AZ.screens.channels });
    t.push({ id: 'movies', label: 'أفلام', make: function () { return AZ.screens.vod('movie'); } });
    t.push({ id: 'series', label: 'مسلسلات', make: function () { return AZ.screens.vod('series'); } });
    t.push({ id: 'search', label: 'بحث', make: AZ.screens.search });
    t.push({ id: 'settings', label: 'الإعدادات', make: AZ.screens.settings });
    return t;
  },
  refreshTabs: function () { AZ.ui.setTabs(AZ.main.tabs()); }
};

/* Phase 3: themes are CSS variables on <html data-theme="…">. */
AZ.applyTheme = function () {
  var t = 'az';
  try { t = AZ.store.settings().theme || 'az'; } catch (e) { }
  document.documentElement.setAttribute('data-theme', t);
};

/* Phase 4 — Android home-screen recommendations (TvProvider preview
   channels, published by the native side). Publishes continue-watching
   (up to 6) + favourite channels (up to 4) as one launcher row; the native
   side rebuilds the row on every sync and swallows every failure, so a
   missing permission just means no row. Called on launch and from
   Settings → شاشة Android الرئيسية. */
AZ.syncHomeChannels = function () {
  try {
    if (AZ.platform !== 'android' || !window.AZNative || !AZNative.syncHomeChannels) return;
    var items = [];
    AZ.store.recent().slice(0, 6).forEach(function (e) {
      var o = e.open || {};
      if (o.t === 'jf') items.push({ title: e.title, poster: e.poster || '', id: JSON.stringify({ t: 'jf', id: o.id }), kind: 'vod' });
      else if (o.t === 'x') items.push({ title: e.title, poster: e.poster || '', id: JSON.stringify({ t: 'x', title: e.title, open: o }), kind: 'vod' });
    });
    var favs = AZ.store.favs();
    Object.keys(favs).slice(0, 4).forEach(function (k) {
      var c = favs[k];
      items.push({ title: c.name, poster: c.logo || '', id: JSON.stringify({ t: 'ch', id: c.id }), kind: 'channel' });
    });
    if (items.length) AZNative.syncHomeChannels(JSON.stringify(items.slice(0, 10)));
  } catch (e) { }
};

/* Phase 4 — deep link from a home-screen recommendation: the launcher
   intent carries aztv://play/<json> and the native side hands the JSON here.
   {t:'ch', id} = live channel, {t:'jf', id} = Jellyfin item,
   {t:'x', open, title} = Xtream VOD entry. */
AZ.openChannel = function (ref) {
  try {
    var o = typeof ref === 'string' ? JSON.parse(ref) : ref;
    if (!o || !o.t) return;
    if (o.t === 'ch') {
      AZ.channels.load().then(function (d) {
        var ch = null;
        for (var i = 0; i < d.channels.length; i++) if (d.channels[i].id === o.id) { ch = d.channels[i]; break; }
        if (ch) AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: d.channels, index: d.channels.indexOf(ch) });
        else AZ.toast('القناة غير موجودة في اشتراكك الحالي');
      }).catch(function () { });
    } else if (o.t === 'jf') {
      if (!AZ.store.jellyfin()) { AZ.toast('سيرفر Jellyfin غير مضاف'); return; }
      AZ.jf.item(o.id).then(function (it) {
        playEntry({ key: 'jf:' + it.Id, title: it.Name, sub: '', poster: AZ.jf.image(it.Id, 'Primary', 480), open: { t: 'jf', id: it.Id } }, 0);
      }).catch(function () { AZ.toast('تعذر فتح العنصر من Jellyfin'); });
    } else if (o.t === 'x') {
      playEntry({ key: 'x:' + (o.open && o.open.id), title: o.title || '', sub: '', poster: '', open: o.open }, 0);
    }
  } catch (e) { }
};

/* Phase 3: Ambient Mode — after 90 s idle, a quiet slideshow of your
   posters/backdrops with the clock. Any key or pointer movement stops it. */
AZ.ambient = (function () {
  var timer = null, slideTimer = null, node = null, images = [], idx = 0;
  function collect() {
    var urls = [];
    AZ.store.recent().forEach(function (e) { if (e.poster) urls.push(e.poster); });
    var favs = AZ.store.favs();
    Object.keys(favs).forEach(function (k) { if (favs[k].logo) urls.push(favs[k].logo); });
    return urls.slice(0, 12);
  }
  function show() {
    if (node || AZ.player.isOpen()) return;
    var s = AZ.store.settings();
    if (!s.ambient) return;
    images = collect();
    if (!images.length) return;
    node = el('div#ambient');
    var d = new Date();
    node.appendChild(el('div.ambient-clock', { text: AZ.fmtClock(d) }));
    node.appendChild(el('div.ambient-bg'));
    document.body.appendChild(node);
    idx = 0;
    next();
    slideTimer = setInterval(next, 12000);
  }
  function next() {
    if (!node) return;
    var bg = $('.ambient-bg', node);
    if (bg) bg.style.backgroundImage = cssUrl(images[idx % images.length]);
    idx++;
  }
  function hide() {
    if (slideTimer) { clearInterval(slideTimer); slideTimer = null; }
    if (node) { node.parentNode.removeChild(node); node = null; }
  }
  function arm() {
    clearTimeout(timer);
    timer = setTimeout(show, 90000);
  }
  return {
    arm: arm, hide: hide,
    active: function () { return !!node; }
  };
})();

(function start() {
  AZ.applyTheme();
  AZ.player.init();
  AZ.ambient.arm();
  document.addEventListener('keydown', function () { if (AZ.ambient.active()) AZ.ambient.hide(); AZ.ambient.arm(); });
  document.addEventListener('mouseover', function () { if (!AZ.ambient.active()) AZ.ambient.arm(); });
  function clock() {
    var d = new Date(), m = d.getMinutes();
    $('#clock').textContent = d.getHours() + ':' + (m < 10 ? '0' + m : m);
  }
  clock(); setInterval(clock, 15000);

  var startTab = 'myspace';
  /* 2026-12-08 (توجيه عبدالعزيز بعد تجربة التلفزيون): التطبيق يفتح على
     «مساحتي» ليرى المستخدم معلومات ومنظراً حلواً أمامه، إلا التثبيت الجديد
     تماماً بلا حسابات/قوائم/Jellyfin فيفتح على الإعدادات أولاً ليدخل بياناته
     (تفضيله السابق — بقي كما هو). من لديه حسابات يفتح على «مساحتي». */
  try { startTab = sessionStorage.getItem('aztv.tab') || (AZ.store.accounts().length || AZ.store.playlists().length || AZ.store.jellyfin() ? 'myspace' : 'settings'); } catch (e) { }
  AZ.ui.init(AZ.main.tabs(), startTab);
  /* Phase 4: publish the launcher recommendations row on Android (no-op
     everywhere else — the native bridge only exists there). */
  setTimeout(function () { try { AZ.syncHomeChannels(); } catch (e) { } }, 3000);
  /* Home opens on its hero Play button (the default focus); every other tab
     keeps the tab bar focused, as before. Runs after ui.init's own timeout. */
  setTimeout(function () {
    var hero = startTab === 'home' && $('.hero-play');
    if (hero) AZ.nav.focus(hero);
  }, 0);

  // Clicking with a mouse / magic-remote pointer also moves focus.
  document.addEventListener('mouseover', function (e) {
    var n = e.target.closest ? e.target.closest('.f') : null;
    if (n && n !== document.activeElement) n.focus();
  });

  // Android: problems the native side logged (a crash trace, or a recovered WebView restart) show in Settings → About.
  if (window.AZNative && AZNative.lastProblems) {
    try {
      var p = AZNative.lastProblems();
      if (p) {
        var old = AZ.store.get('problems', '') || '';
        AZ.store.set('problems', (old + p).slice(-6000));
        if (p.indexOf('CRASH') >= 0) setTimeout(function () { AZ.toast('أُغلق التطبيق بشكل مفاجئ آخر مرة — التفاصيل في الإعدادات ← حول التطبيق', 6000); }, 1500);
      }
    } catch (e) { }
  }

  if (AZ.platform === 'webos') {
    document.addEventListener('webOSRelaunch', function () { }, false);
    // Pause the player when the app goes to the background.
    document.addEventListener('visibilitychange', function () { if (document.hidden && AZ.player.isOpen()) AZ.player.close(); });
  }
})();
