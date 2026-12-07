/* Everything the viewer saves lives on their own TV (localStorage). The app ships empty: no accounts, no keys. */
AZ.store = (function () {
  var PREFIX = 'aztv.';
  var mem = {};
  function read(key, fallback) {
    if (key in mem) return mem[key];
    var v = fallback;
    try {
      var raw = localStorage.getItem(PREFIX + key);
      if (raw !== null) v = JSON.parse(raw);
    } catch (e) { /* storage blocked: keep in memory only */ }
    mem[key] = v;
    return v;
  }
  function write(key, value) {
    mem[key] = value;
    try { localStorage.setItem(PREFIX + key, JSON.stringify(value)); } catch (e) { }
  }
  return {
    get: read,
    set: write,

    /* Xtream Codes accounts: [{id, name, server, user, pass}] */
    accounts: function () { return read('accounts', []); },
    saveAccounts: function (list) { write('accounts', list); },
    /* M3U playlists: [{id, name, url}] */
    playlists: function () { return read('playlists', []); },
    savePlaylists: function (list) { write('playlists', list); },
    /* Jellyfin: {server, userId, token, user, name} or null */
    jellyfin: function () { return read('jellyfin', null); },
    saveJellyfin: function (j) { write('jellyfin', j); },

    settings: function () {
      var s = read('settings', {});
      if (!s.liveFormat) s.liveFormat = AZ.platform === 'android' ? 'ts' : 'm3u8';
      if (!s.player) s.player = 'internal';
      if (!s.vodAccount) s.vodAccount = '';
      /* Hero Page (home): cinematic backdrop on/off, dim 35/55/75, show/hide the plot. */
      if (s.heroBg === undefined) s.heroBg = true;
      if (s.heroDim === undefined || s.heroDim === null) s.heroDim = 55;
      if (s.heroDesc === undefined) s.heroDesc = true;
      /* Phase 3: theme (az/calm/gold/emerald), ambient slideshow, hero style
         (focus/fixed/carousel), hero motion (Ken Burns), skip-intro shortcut. */
      if (!s.theme) s.theme = 'az';
      if (s.ambient === undefined) s.ambient = true;
      if (!s.heroStyle) s.heroStyle = 'focus';
      if (s.heroMotion === undefined) s.heroMotion = true;
      if (s.skipIntro === undefined) s.skipIntro = true;
      return s;
    },
    saveSettings: function (s) { write('settings', s); },

    /* ---------- Profiles (Phase 3) ----------
       The default profile ("العائلة", id '') keeps the legacy keys 'favs' /
       'progress', so existing viewers lose nothing. Every other profile gets
       its own namespaced keys ('favs.<id>', 'progress.<id>'), so favourites
       and continue-watching stay separate per person. Settings stay shared. */
    profiles: function () { return read('profiles', []); },
    saveProfiles: function (list) { write('profiles', list); },
    activeProfile: function () { return read('activeProfile', '') || ''; },
    setActiveProfile: function (id) { write('activeProfile', id || ''); },
    activeProfileName: function () {
      var id = this.activeProfile();
      if (!id) return 'العائلة';
      var list = this.profiles();
      for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i].name;
      return 'العائلة';
    },
    _pkey: function (base) {
      var id = read('activeProfile', '') || '';
      return id ? base + '.' + id : base;
    },
    addProfile: function (name, pin) {
      var list = read('profiles', []);
      var p = { id: 'pf' + AZ.uid(), name: String(name || '').trim() || 'ملف جديد', pin: String(pin || '').replace(/\D/g, '').slice(0, 4) || '', color: AZ.palettes[list.length % AZ.palettes.length][0] };
      list.push(p); write('profiles', list);
      return p;
    },
    removeProfile: function (id) {
      if (!id) return;
      write('profiles', read('profiles', []).filter(function (p) { return p.id !== id; }));
      try { localStorage.removeItem(PREFIX + 'favs.' + id); } catch (e) { }
      try { localStorage.removeItem(PREFIX + 'progress.' + id); } catch (e) { }
      delete mem['favs.' + id]; delete mem['progress.' + id];
      if (read('activeProfile', '') === id) write('activeProfile', '');
    },

    /* Favourite channels: {channelId: channel} — per active profile. */
    favs: function () { return read(this._pkey('favs'), {}); },
    toggleFav: function (ch) {
      var k = this._pkey('favs'), f = read(k, {});
      if (f[ch.id]) delete f[ch.id]; else f[ch.id] = { id: ch.id, name: ch.name, logo: ch.logo, group: ch.group, url: ch.url, src: ch.src };
      write(k, f);
      return !!f[ch.id];
    },
    isFav: function (id) { return !!read(this._pkey('favs'), {})[id]; },

    /* Continue watching: {key: {key, pos, dur, at, title, sub, poster, open}} — per profile. */
    progress: function () { return read(this._pkey('progress'), {}); },
    progressFor: function (key) { return read(this._pkey('progress'), {})[key] || null; },
    saveProgress: function (entry) {
      var k = this._pkey('progress'), p = read(k, {});
      if (!entry.dur || entry.pos < 30 || entry.pos > entry.dur * 0.94) delete p[entry.key];
      else { entry.at = Date.now(); p[entry.key] = entry; }
      // keep the 60 most recent
      var keys = Object.keys(p).sort(function (a, b) { return p[b].at - p[a].at; });
      keys.slice(60).forEach(function (kk) { delete p[kk]; });
      write(k, p);
    },
    recent: function () {
      var p = read(this._pkey('progress'), {});
      return Object.keys(p).map(function (k) { return p[k]; }).sort(function (a, b) { return b.at - a.at; });
    },

    /* Home rows layout (Phase 3): [{id, title, visible}] or null = defaults.
       Row ids: 'continue', 'favs', 'jf', 'group:<group name>'. */
    homeLayout: function () { return read('homeLayout', null); },
    saveHomeLayout: function (list) { write('homeLayout', list); },

    /* Cache-first home: last Jellyfin resume list, so the home opens instantly
       and refreshes from the network in the background. */
    jfResumeCache: function () { return read('jfResumeCache', null); },
    saveJfResumeCache: function (c) { write('jfResumeCache', c); },

    deviceId: function () {
      var id = read('deviceId', null);
      if (!id) { id = 'aztv-' + AZ.uid(); write('deviceId', id); }
      return id;
    }
  };
})();
