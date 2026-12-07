/* Start-up: tabs, clock, platform hooks. */
AZ.version = '1.4.0';

AZ.main = {
  tabs: function () {
    var t = [{ id: 'home', label: 'الرئيسية', make: AZ.screens.home }, { id: 'myspace', label: 'مساحتي', make: AZ.screens.myspace }];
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

  var startTab = 'home';
  try { startTab = sessionStorage.getItem('aztv.tab') || (AZ.store.accounts().length || AZ.store.playlists().length || AZ.store.jellyfin() ? 'home' : 'settings'); } catch (e) { }
  AZ.ui.init(AZ.main.tabs(), startTab);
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
