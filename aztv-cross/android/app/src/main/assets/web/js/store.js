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
      /* Phase 4: silent hero trailer from Jellyfin local trailers (on by
         default; plays only when the hero item actually has one). */
      if (s.heroTrailer === undefined) s.heroTrailer = true;
      /* Phase 5 — the player: frame-rate matching (Android TV only; a web
         page has no API for it), picture quality (really caps the track the
         player picks), audio passthrough (bitstreams Dolby Atmos / Digital
         to the receiver over HDMI where the TV supports it). */
      if (!s.frameRate) s.frameRate = 'auto';
      if (!s.pictureQuality) s.pictureQuality = 'best';
      if (s.audioPassthrough === undefined) s.audioPassthrough = true;
      return s;
    },
    saveSettings: function (s) { write('settings', s); },

    /* ---------- Profiles (Phase 3, hardened in Phase 4) ----------
       The default profile ("العائلة", id '') keeps the legacy keys 'favs' /
       'progress', so existing viewers lose nothing. Every other profile gets
       its own namespaced keys ('favs.<id>', 'progress.<id>'), so favourites
       and continue-watching stay separate per person. Settings stay shared.
       Phase 4: the PIN is stored as a salted SHA-256 hash
       ('sha256:<salt>:<hex>'), never as plain text; after 5 wrong tries the
       profile locks for 60 seconds. A legacy plain-text PIN is verified once
       and then silently migrated to a hash. */
    hashPin: function (pin) {
      var d = String(pin || '').replace(/\D/g, '').slice(0, 4);
      if (!d) return '';
      var salt = AZ.uid().slice(0, 8);
      return 'sha256:' + salt + ':' + AZ.sha256(salt + ':' + d);
    },
    checkPin: function (p, input) {
      var stored = p && p.pin ? String(p.pin) : '';
      if (!stored) return true;
      var d = String(input || '').replace(/\D/g, '').slice(0, 4);
      if (!d) return false;
      if (stored.indexOf('sha256:') === 0) {
        var parts = stored.split(':');
        return parts.length === 3 && AZ.sha256(parts[1] + ':' + d) === parts[2];
      }
      if (d === stored) {
        var list = read('profiles', []);
        for (var i = 0; i < list.length; i++) {
          if (list[i].id === p.id) { list[i].pin = this.hashPin(d); break; }
        }
        write('profiles', list);
        return true;
      }
      return false;
    },
    pinLockUntil: function (id) { return read('pinLock.' + id, 0) || 0; },
    notePinFail: function (id) {
      var n = (read('pinFails.' + id, 0) || 0) + 1;
      write('pinFails.' + id, n);
      if (n >= 5) { write('pinLock.' + id, Date.now() + 60000); write('pinFails.' + id, 0); }
      return n;
    },
    clearPinFails: function (id) { write('pinFails.' + id, 0); write('pinLock.' + id, 0); },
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
      var p = { id: 'pf' + AZ.uid(), name: String(name || '').trim() || 'ملف جديد', pin: this.hashPin(pin), color: AZ.palettes[list.length % AZ.palettes.length][0] };
      list.push(p); write('profiles', list);
      return p;
    },
    removeProfile: function (id) {
      if (!id) return;
      write('profiles', read('profiles', []).filter(function (p) { return p.id !== id; }));
      try { localStorage.removeItem(PREFIX + 'favs.' + id); } catch (e) { }
      try { localStorage.removeItem(PREFIX + 'progress.' + id); } catch (e) { }
      try { localStorage.removeItem(PREFIX + 'pinFails.' + id); } catch (e) { }
      try { localStorage.removeItem(PREFIX + 'pinLock.' + id); } catch (e) { }
      delete mem['favs.' + id]; delete mem['progress.' + id];
      delete mem['pinFails.' + id]; delete mem['pinLock.' + id];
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

    /* آخر القنوات المشغّلة (2026-12-08 — صف «آخر القنوات اللي شفتها» في
       شاشة القنوات، وسجل المشاهدة في «لوحتي»): القنوات المباشرة لا تدخل
       سجل التقدّم أبداً (saveProgress يتجاهل live)، فهذا سجل مستقل —
       بيانات حقيقية فقط، يُسجَّل عند التشغيل من AZ.player.play. لكل ملف
       سجله الخاص مثل المفضلة و«متابعة المشاهدة». آخر 10 قنوات فقط. */
    recentChannels: function () { return read(this._pkey('recentChannels'), []); },
    recordChannel: function (ch) {
      if (!ch || !ch.url) return;
      var k = this._pkey('recentChannels'), list = read(k, []);
      var id = ch.id || ch.url;
      list = list.filter(function (c) { return (c.id || c.url) !== id; });
      list.unshift({ id: ch.id || '', name: ch.name || '', logo: ch.logo || '', group: ch.group || '', url: ch.url, src: ch.src || '', at: Date.now() });
      write(k, list.slice(0, 10));
    },

    /* Home rows layout (Phase 3): [{id, title, visible}] or null = defaults.
       Row ids: 'continue', 'favs', 'jf', 'group:<group name>'. */
    homeLayout: function () { return read('homeLayout', null); },
    saveHomeLayout: function (list) { write('homeLayout', list); },

    /* Cache-first home: last Jellyfin resume list, so the home opens instantly
       and refreshes from the network in the background. */
    jfResumeCache: function () { return read('jfResumeCache', null); },
    saveJfResumeCache: function (c) { write('jfResumeCache', c); },

    /* Dual Audio combos (Phase 7): saved picture+sound pairs so the viewer
       can replay a favourite mix in one tap. [{id, name,
       video:{id,url,name,group,src}, audio:{...}, at}] — newest first, max 20.
       Only the channel identity is stored (no passwords, no stream tokens). */
    dualCombos: function () { return read('dualCombos', []); },
    saveDualCombos: function (list) { write('dualCombos', list); },
    addDualCombo: function (video, audio) {
      var pick = function (c) { return { id: c.id || '', url: c.url, name: c.name, group: c.group || '', src: c.src || '' }; };
      var list = read('dualCombos', []);
      for (var i = 0; i < list.length; i++) {
        if (list[i].video.url === video.url && list[i].audio.url === audio.url) return list[i];
      }
      var c = { id: 'dc' + AZ.uid(), name: video.name + ' + ' + audio.name, video: pick(video), audio: pick(audio), at: Date.now() };
      list.unshift(c);
      list = list.slice(0, 20);
      write('dualCombos', list);
      return c;
    },
    removeDualCombo: function (id) {
      write('dualCombos', read('dualCombos', []).filter(function (c) { return c.id !== id; }));
    },

    deviceId: function () {
      var id = read('deviceId', null);
      if (!id) { id = 'aztv-' + AZ.uid(); write('deviceId', id); }
      return id;
    }
  };
})();
