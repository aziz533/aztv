/* Server clients: Xtream Codes, M3U playlists and Jellyfin — ported from the Apple TV app. */

function flex(v) { return v === null || v === undefined ? null : String(v); }

AZ.xtream = {
  /* Accepts "host:port", "http://host:port/", or a pasted player_api.php / get.php link. */
  normalize: function (raw) {
    var t = String(raw || '').trim();
    if (!t) return null;
    if (!/^https?:\/\//i.test(t)) t = 'http://' + t;
    var m = t.match(/^(https?:\/\/[^\/?#]+)([^?#]*)/i);
    if (!m) return null;
    var path = m[2].replace(/\/(player_api|get|xmltv)\.php$/i, '').replace(/\/+$/, '');
    return m[1] + path;
  },
  api: function (acc, params) {
    var q = 'username=' + encodeURIComponent(acc.user) + '&password=' + encodeURIComponent(acc.pass);
    Object.keys(params || {}).forEach(function (k) { q += '&' + k + '=' + encodeURIComponent(params[k]); });
    return acc.server + '/player_api.php?' + q;
  },
  get: function (acc, params) { return AZ.json(AZ.xtream.api(acc, params), { timeout: 60000 }); },

  login: function (acc) {
    return AZ.http(AZ.xtream.api(acc, {}), { timeout: 20000 }).then(function (text) {
      var data;
      try { data = JSON.parse(text); } catch (e) { throw { userText: 'السيرفر لم يرد بصيغة Xtream Codes. تأكد من الرابط والمنفذ.' }; }
      if (Array.isArray(data) || !data.user_info || flex(data.user_info.auth) !== '1') throw { userText: 'اسم المستخدم أو كلمة المرور غير صحيحة.' };
      var u = data.user_info;
      var exp = u.exp_date ? new Date(Number(u.exp_date) * 1000) : null;
      if (u.status && String(u.status).toLowerCase() !== 'active') throw { userText: 'الاشتراك غير فعّال.' };
      if (exp && exp < new Date()) throw { userText: 'انتهى الاشتراك بتاريخ ' + exp.toLocaleDateString('ar') + '.' };
      return { expires: exp, maxConnections: u.max_connections };
    });
  },

  streamUrl: function (acc, path, id, ext) {
    return acc.server + '/' + path + '/' + encodeURIComponent(acc.user) + '/' + encodeURIComponent(acc.pass) + '/' + id + '.' + ext;
  },

  liveChannels: function (acc) {
    var fmt = AZ.store.settings().liveFormat === 'm3u8' ? 'm3u8' : 'ts';
    return Promise.all([
      AZ.xtream.get(acc, { action: 'get_live_categories' }).catch(function () { return []; }),
      AZ.xtream.get(acc, { action: 'get_live_streams' })
    ]).then(function (r) {
      var cats = Array.isArray(r[0]) ? r[0] : [], streams = Array.isArray(r[1]) ? r[1] : [];
      var names = {}, order = {};
      cats.forEach(function (c, i) { var id = flex(c.category_id); if (id) { names[id] = c.category_name || 'بدون تصنيف'; order[id] = i; } });
      var list = streams.map(function (s, i) { return { s: s, i: i }; });
      list.sort(function (a, b) {
        var ca = order[flex(a.s.category_id)], cb = order[flex(b.s.category_id)];
        if (ca === undefined) ca = 1e9; if (cb === undefined) cb = 1e9;
        return ca !== cb ? ca - cb : a.i - b.i;
      });
      return {
        groups: cats.map(function (c) { return c.category_name || 'بدون تصنيف'; }),
        channels: list.map(function (x) {
          var s = x.s, id = flex(s.stream_id);
          return {
            id: acc.id + ':' + id, src: acc.id, name: s.name || ('قناة ' + id),
            logo: s.stream_icon || '', group: names[flex(s.category_id)] || 'بدون تصنيف',
            url: AZ.xtream.streamUrl(acc, 'live', id, fmt)
          };
        })
      };
    });
  },

  vodCategories: function (acc, kind) {
    return AZ.xtream.get(acc, { action: kind === 'movie' ? 'get_vod_categories' : 'get_series_categories' }).then(function (raw) {
      return (Array.isArray(raw) ? raw : []).filter(function (c) { return flex(c.category_id); })
        .map(function (c) { return { id: flex(c.category_id), name: c.category_name || 'بدون تصنيف' }; });
    });
  },

  vodItems: function (acc, kind, categoryId) {
    var p = { action: kind === 'movie' ? 'get_vod_streams' : 'get_series' };
    if (categoryId) p.category_id = categoryId;
    return AZ.xtream.get(acc, p).then(function (raw) {
      if (!Array.isArray(raw)) return [];
      return raw.map(function (r) {
        var id = flex(kind === 'movie' ? r.stream_id : r.series_id);
        if (!id) return null;
        var date = r.releaseDate || r.release_date || '';
        var year = flex(r.year) || (date ? String(date).slice(0, 4) : '');
        var rating = parseFloat(r.rating);
        return {
          src: 'x', acc: acc.id, kind: kind, id: id, name: r.name || 'بدون عنوان',
          poster: (kind === 'movie' ? r.stream_icon : r.cover) || '',
          rating: rating > 0 ? rating : null, year: year || '', ext: r.container_extension || 'mp4',
          plot: r.plot || '', added: Number(r.added || r.last_modified || 0)
        };
      }).filter(Boolean);
    });
  },

  movieInfo: function (acc, id) {
    return AZ.xtream.get(acc, { action: 'get_vod_info', vod_id: id }).then(function (raw) {
      var i = (raw && raw.info) || {};
      var bd = Array.isArray(i.backdrop_path) ? i.backdrop_path[0] : i.backdrop_path;
      return { plot: i.plot || i.description || '', genre: i.genre || '', duration: i.duration || '', released: i.releasedate || '',
        backdrop: bd || '', cast: i.cast || i.actors || '', director: i.director || '', ext: raw && raw.movie_data && raw.movie_data.container_extension,
        tmdb: parseInt(i.tmdb_id || i.tmdb, 10) || null };
    }).catch(function () { return {}; });
  },

  seriesInfo: function (acc, id) {
    return AZ.xtream.get(acc, { action: 'get_series_info', series_id: id }).then(function (raw) {
      var i = (raw && raw.info) || {};
      var bd = Array.isArray(i.backdrop_path) ? i.backdrop_path[0] : i.backdrop_path;
      var eps = [];
      var groups = raw && raw.episodes ? raw.episodes : {};
      Object.keys(groups).forEach(function (sk) {
        (groups[sk] || []).forEach(function (e) {
          var eid = flex(e.id); if (!eid) return;
          var info = e.info || {};
          eps.push({ id: eid, season: parseInt(flex(e.season) || sk, 10) || 1, num: parseInt(flex(e.episode_num), 10) || 0,
            title: e.title || 'حلقة', ext: e.container_extension || 'mp4', plot: info.plot || '',
            image: info.movie_image || '', duration: info.duration || '' });
        });
      });
      eps.sort(function (a, b) { return a.season - b.season || a.num - b.num; });
      return { details: { plot: i.plot || '', genre: i.genre || '', released: i.releaseDate || '', backdrop: bd || '', cast: i.cast || '', director: i.director || '',
        tmdb: parseInt(i.tmdb || i.tmdb_id, 10) || null }, episodes: eps };
    });
  }
};

AZ.m3u = {
  parse: function (text, pl) {
    var out = [], name = null, logo = null, group = null;
    function attr(key, line) { var m = line.match(new RegExp(key + '="([^"]*)"')); return m ? m[1] : null; }
    function title(line) {
      var q = false;
      for (var i = 0; i < line.length; i++) {
        var c = line.charAt(i);
        if (c === '"') q = !q; else if (c === ',' && !q) return line.slice(i + 1).trim();
      }
      return null;
    }
    String(text).split(/\r?\n/).forEach(function (raw) {
      var line = raw.trim();
      if (!line) return;
      if (line.indexOf('#EXTINF') === 0) {
        name = title(line) || attr('tvg-name', line); logo = attr('tvg-logo', line); group = attr('group-title', line);
      } else if (line.indexOf('#EXTGRP:') === 0) {
        group = line.slice(8).trim();
      } else if (line.charAt(0) !== '#' && /^[a-z]+:\/\//i.test(line)) {
        out.push({ id: pl.id + ':' + out.length, src: pl.id, name: name || line.split('/').pop(), logo: logo || '', group: group || 'بدون تصنيف', url: line });
        name = logo = group = null;
      }
    });
    return out;
  },
  load: function (pl) {
    return AZ.http(pl.url, { timeout: 90000 }).then(function (t) {
      var ch = AZ.m3u.parse(t, pl), seen = {}, groups = [];
      ch.forEach(function (c) { if (!seen[c.group]) { seen[c.group] = 1; groups.push(c.group); } });
      return { groups: groups, channels: ch };
    });
  }
};

/* All channels from every saved Xtream account and playlist, cached for the session. */
AZ.channels = (function () {
  var cache = null, pending = null;
  return {
    reset: function () { cache = null; pending = null; },
    load: function () {
      if (cache) return Promise.resolve(cache);
      if (pending) return pending;
      var accs = AZ.store.accounts(), pls = AZ.store.playlists();
      var many = accs.length + pls.length > 1;
      var jobs = accs.map(function (a) {
        return AZ.xtream.liveChannels(a).then(function (r) { return { label: a.name || a.server, r: r }; },
          function (e) { return { label: a.name || a.server, err: e }; });
      }).concat(pls.map(function (p) {
        return AZ.m3u.load(p).then(function (r) { return { label: p.name || 'قائمة', r: r }; },
          function (e) { return { label: p.name || 'قائمة', err: e }; });
      }));
      pending = Promise.all(jobs).then(function (parts) {
        var groups = [], channels = [], errors = [], seen = {};
        parts.forEach(function (p) {
          if (p.err) { errors.push(p.label + ': ' + AZ.errorText(p.err)); return; }
          p.r.channels.forEach(function (c) {
            if (many) c.group = p.label + ' • ' + c.group;
            if (!seen[c.group]) { seen[c.group] = 1; groups.push(c.group); }
            channels.push(c);
          });
        });
        cache = { groups: groups, channels: channels, errors: errors };
        pending = null;
        return cache;
      });
      return pending;
    }
  };
})();

/* ---------- EPG (Phase 3) ----------
   Sources, in order: Xtream get_short_epg (per channel, the reliable one),
   then the provider's xmltv.php (whole guide, parsed locally). Everything is
   best-effort: many providers ship no EPG at all, so every call degrades to
   "no guide for this channel" instead of an error screen. */
AZ.epg = (function () {
  var shortCache = {};   // key acc.id:streamId -> {at, items}
  var xmlCache = null;   // {at, byChannel: {id: [programmes]}}

  function parseWhen(v) {
    if (v === null || v === undefined) return null;
    if (v instanceof Date) return isNaN(v.getTime()) ? null : v;   /* xmltv's whenAttr already returns Dates */
    if (typeof v === 'number') return new Date(v * 1000);
    var s = String(v).trim().replace(' ', 'T');
    var d = new Date(s);
    return isNaN(d.getTime()) ? null : d;
  }
  function norm(p) {
    var start = parseWhen(p.start), stop = parseWhen(p.stop || p.end);
    if (!start) return null;
    return { title: p.title || '', desc: p.description || p.desc || '', start: start, stop: stop || new Date(start.getTime() + 3600000) };
  }
  function sortItems(list) {
    return list.filter(Boolean).sort(function (a, b) { return a.start - b.start; });
  }

  /* Xtream get_short_epg returns {epg_listings: [{title, description, start, end, ...}]}. */
  function shortEpg(acc, streamId) {
    var key = acc.id + ':' + streamId, now = Date.now();
    if (shortCache[key] && now - shortCache[key].at < 10 * 60000) return Promise.resolve(shortCache[key].items);
    return AZ.xtream.get(acc, { action: 'get_short_epg', stream_id: streamId }).then(function (raw) {
      var list = (raw && raw.epg_listings) || [];
      var items = sortItems(list.map(norm));
      shortCache[key] = { at: now, items: items };
      return items;
    }).catch(function () { return []; });
  }

  /* Minimal XMLTV parser: DOMParser when present, a small regex fallback for
     old webOS / Node test harnesses. Keeps only programmes from -2h to +24h. */
  function parseXmltv(text) {
    var byChannel = {};
    var now = Date.now(), from = now - 2 * 3600000, to = now + 24 * 3600000;
    function add(ch, p) {
      var n = norm(p); if (!n || n.stop.getTime() < from || n.start.getTime() > to) return;
      (byChannel[ch] = byChannel[ch] || []).push(n);
    }
    function whenAttr(s) {
      var m = String(s || '').match(/^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})/);
      if (!m) return parseWhen(s);
      return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6]));
    }
    try {
      if (typeof DOMParser !== 'undefined') {
        var doc = new DOMParser().parseFromString(text, 'text/xml');
        var progs = doc.getElementsByTagName('programme');
        for (var i = 0; i < progs.length; i++) {
          var pr = progs[i], t = pr.getElementsByTagName('title')[0], d = pr.getElementsByTagName('desc')[0];
          add(pr.getAttribute('channel'), { title: t ? t.textContent : '', desc: d ? d.textContent : '',
            start: whenAttr(pr.getAttribute('start')), stop: whenAttr(pr.getAttribute('stop')) });
        }
      } else throw new Error('no DOMParser');
    } catch (e) {
      var re = /<programme\s+([^>]*)>([\s\S]*?)<\/programme>/g, m2;
      while ((m2 = re.exec(text))) {
        var attrs = m2[1], body = m2[2];
        var ch = (attrs.match(/channel="([^"]*)"/) || [])[1];
        var st = (attrs.match(/start="([^"]*)"/) || [])[1], sp = (attrs.match(/stop="([^"]*)"/) || [])[1];
        var ti = (body.match(/<title[^>]*>([\s\S]*?)<\/title>/) || [])[1] || '';
        var de = (body.match(/<desc[^>]*>([\s\S]*?)<\/desc>/) || [])[1] || '';
        add(ch, { title: ti.replace(/<[^>]+>/g, ''), desc: de.replace(/<[^>]+>/g, ''), start: whenAttr(st), stop: whenAttr(sp) });
      }
    }
    Object.keys(byChannel).forEach(function (k) { byChannel[k] = sortItems(byChannel[k]); });
    return byChannel;
  }

  function xmltv(acc) {
    var now = Date.now();
    if (xmlCache && now - xmlCache.at < 6 * 3600000) return Promise.resolve(xmlCache.byChannel);
    var url = acc.server + '/xmltv.php?username=' + encodeURIComponent(acc.user) + '&password=' + encodeURIComponent(acc.pass);
    return AZ.http(url, { timeout: 60000 }).then(function (text) {
      xmlCache = { at: now, byChannel: parseXmltv(text) };
      return xmlCache.byChannel;
    }).catch(function () { return {}; });
  }

  /* Now + next for one channel. streamId is the numeric Xtream id; the
     channel object carries src = account id and id = "<acc>:<stream>". */
  function nowNext(acc, ch) {
    var streamId = String(ch.id || '').split(':').pop();
    return shortEpg(acc, streamId).then(function (items) {
      if (items.length) return pickNowNext(items);
      return xmltv(acc).then(function (by) {
        var list = by[streamId] || by[ch.id] || [];
        return pickNowNext(list);
      });
    });
  }
  function pickNowNext(items) {
    var now = Date.now(), cur = null, next = null;
    for (var i = 0; i < items.length; i++) {
      if (items[i].start.getTime() <= now && items[i].stop.getTime() > now) cur = items[i];
      else if (items[i].start.getTime() > now && !next) next = items[i];
    }
    return { now: cur, next: next, items: items };
  }

  /* Xtream catch-up: the live URL with ?start=YYYY-MM-DD:HH-MM. Not every
     provider keeps an archive; a provider without one simply plays live (or
     fails), so callers must not promise it. */
  function catchupUrl(acc, ch, when) {
    var d = when instanceof Date ? when : new Date(when);
    function two(n) { return (n < 10 ? '0' : '') + n; }
    var stamp = d.getFullYear() + '-' + two(d.getMonth() + 1) + '-' + two(d.getDate()) + ':' + two(d.getHours()) + '-' + two(d.getMinutes());
    var streamId = String(ch.id || '').split(':').pop();
    var fmt = AZ.store.settings().liveFormat === 'm3u8' ? 'm3u8' : 'ts';
    return AZ.xtream.streamUrl(acc, 'live', streamId, fmt) + '?start=' + stamp;
  }

  return { shortEpg: shortEpg, xmltv: xmltv, nowNext: nowNext, pickNowNext: pickNowNext, catchupUrl: catchupUrl, _parseXmltv: parseXmltv };
})();

/* ---------- Jellyfin ---------- */
AZ.jf = {
  normalize: function (raw) {
    var t = String(raw || '').trim();
    if (!t) return null;
    if (!/^https?:\/\//i.test(t)) t = 'http://' + t;
    return t.replace(/\/+$/, '').replace(/\/web(\/index\.html)?(#.*)?$/i, '');
  },
  auth: function (token) {
    var h = 'MediaBrowser Client="AZ TV", Device="TV", DeviceId="' + AZ.store.deviceId() + '", Version="1.0.0"';
    if (token) h += ', Token="' + token + '"';
    return h;
  },
  login: function (server, user, pass) {
    return AZ.json(server + '/Users/AuthenticateByName', {
      method: 'POST', timeout: 20000,
      headers: { 'Content-Type': 'application/json', 'X-Emby-Authorization': AZ.jf.auth(null) },
      body: JSON.stringify({ Username: user, Pw: pass })
    }).then(function (r) {
      return AZ.json(server + '/System/Info/Public').catch(function () { return {}; }).then(function (info) {
        return { server: server, userId: r.User.Id, token: r.AccessToken, user: user, name: info.ServerName || 'Jellyfin' };
      });
    });
  },
  get: function (path, q) {
    var s = AZ.store.jellyfin();
    if (!s) return Promise.reject({ userText: 'لم تتم إضافة سيرفر Jellyfin.' });
    var qs = Object.keys(q || {}).map(function (k) { return k + '=' + encodeURIComponent(q[k]); }).join('&');
    return AZ.json(s.server + path + (qs ? '?' + qs : ''), { headers: { 'X-Emby-Authorization': AZ.jf.auth(s.token) } });
  },
  post: function (path, body) {
    var s = AZ.store.jellyfin();
    if (!s) return Promise.resolve();
    return AZ.http(s.server + path, { method: 'POST', body: JSON.stringify(body),
      headers: { 'Content-Type': 'application/json', 'X-Emby-Authorization': AZ.jf.auth(s.token) } }).catch(function () { });
  },
  fields: 'Overview,ProductionYear,CommunityRating,PremiereDate,Genres,ProviderIds',
  views: function () {
    var s = AZ.store.jellyfin();
    return AZ.jf.get('/Users/' + s.userId + '/Views').then(function (r) { return (r.Items || []).filter(function (v) { return ['music', 'books', 'photos', 'playlists', 'livetv'].indexOf(v.CollectionType) < 0; }); });
  },
  items: function (view, start, limit) {
    var s = AZ.store.jellyfin();
    var types = view.CollectionType === 'movies' ? 'Movie' : view.CollectionType === 'tvshows' ? 'Series' : 'Movie,Series,Video';
    return AZ.jf.get('/Users/' + s.userId + '/Items', { ParentId: view.Id, Recursive: 'true', IncludeItemTypes: types,
      SortBy: 'DateCreated,SortName', SortOrder: 'Descending', StartIndex: start, Limit: limit, Fields: AZ.jf.fields, ImageTypeLimit: 1 });
  },
  resume: function () {
    var s = AZ.store.jellyfin();
    return AZ.jf.get('/Users/' + s.userId + '/Items/Resume', { Limit: 20, MediaTypes: 'Video', Fields: AZ.jf.fields }).then(function (r) { return r.Items || []; });
  },
  latest: function (view) {
    var s = AZ.store.jellyfin();
    return AZ.jf.get('/Users/' + s.userId + '/Items/Latest', { ParentId: view.Id, Limit: 20, Fields: AZ.jf.fields });
  },
  item: function (id) { var s = AZ.store.jellyfin(); return AZ.jf.get('/Users/' + s.userId + '/Items/' + id, { Fields: AZ.jf.fields + ',MediaSources' }); },

  /* ---------- Phase 4: real intro/credits segments + hero trailers ----------
     Chapters come from the full Jellyfin item (BaseItemDto.Chapters); the
     Intro Skipper plugin, when installed on the server, exposes exact intro
     timestamps at /Episode/<id>/IntroTimestamps and wins over chapters.
     Both are best-effort: a server without chapters or the plugin returns
     no segments, and the player keeps its documented fixed-time fallback.
     Local trailers are files stored next to the movie on the server
     (movie-trailer.mp4) — the only trailer source that plays directly in a
     WebView. TMDb/YouTube trailers are links, not playable files, so they
     are never used here. */
  _segmentsFromChapters: function (list) {
    var introEnd = null, creditsStart = null;
    for (var i = 0; i < list.length; i++) {
      var n = list[i].name || '';
      if (!introEnd && /intro|opening|مقدمة|افتتاحية|شارة البداية/i.test(n)) {
        introEnd = (i + 1 < list.length) ? list[i + 1].start : null;
      }
      if (!creditsStart && /credit|outro|ending|نهاية|ختام|شارة النهاية/i.test(n)) creditsStart = list[i].start;
    }
    return { introEnd: introEnd, creditsStart: creditsStart, source: introEnd || creditsStart ? 'chapters' : 'none' };
  },
  _chaptersCache: {},
  chapters: function (id) {
    var cache = AZ.jf._chaptersCache;
    if (cache[id]) return Promise.resolve(cache[id]);
    var introP = AZ.jf.get('/Episode/' + id + '/IntroTimestamps', {}).then(function (r) {
      return r && typeof r.IntroEnd === 'number' ? { introEnd: r.IntroEnd } : null;
    }).catch(function () { return null; });
    var chP = AZ.jf.item(id).then(function (it) {
      var list = (it && it.Chapters) || [];
      return list.map(function (c) {
        return { name: c.Name || '', start: (c.StartPositionTicks || 0) / 1e7 };
      }).filter(function (c) { return c.start >= 0; }).sort(function (a, b) { return a.start - b.start; });
    }).catch(function () { return []; });
    return Promise.all([introP, chP]).then(function (r) {
      var segs = AZ.jf._segmentsFromChapters(r[1]);
      if (r[0] && r[0].introEnd) { segs.introEnd = r[0].introEnd; segs.source = 'intro-skipper'; }
      cache[id] = segs;
      return segs;
    });
  },
  localTrailers: function (itemId) {
    var s = AZ.store.jellyfin();
    if (!s) return Promise.resolve([]);
    return AZ.jf.get('/Users/' + s.userId + '/Items/' + itemId + '/LocalTrailers')
      .then(function (r) { return r.Items || []; }).catch(function () { return []; });
  },
  seasons: function (id) { var s = AZ.store.jellyfin(); return AZ.jf.get('/Shows/' + id + '/Seasons', { userId: s.userId }).then(function (r) { return r.Items || []; }); },
  episodes: function (id, seasonId) {
    var s = AZ.store.jellyfin();
    return AZ.jf.get('/Shows/' + id + '/Episodes', { userId: s.userId, seasonId: seasonId, Fields: 'Overview' }).then(function (r) { return r.Items || []; });
  },
  search: function (term) {
    var s = AZ.store.jellyfin();
    /* Phase 9 — MediaSources is requested so the search screen can show a
       real quality badge (Width/Height of the video stream, via
       qualityLabel). Same field AZ.jf.item already requests; search stays
       capped at 40 items. */
    return AZ.jf.get('/Users/' + s.userId + '/Items', { searchTerm: term, Recursive: 'true', IncludeItemTypes: 'Movie,Series', Limit: 40, Fields: AZ.jf.fields + ',MediaSources' }).then(function (r) { return r.Items || []; });
  },
  image: function (id, type, h) {
    var s = AZ.store.jellyfin();
    return s.server + '/Items/' + id + '/Images/' + (type || 'Primary') + '?maxHeight=' + (h || 480) + '&quality=85';
  },
  streamUrl: function (id, sourceId, audioIndex) {
    var s = AZ.store.jellyfin();
    return s.server + '/Videos/' + id + '/stream?static=true&api_key=' + encodeURIComponent(s.token)
      + (sourceId ? '&MediaSourceId=' + encodeURIComponent(sourceId) : '')
      + (audioIndex !== null && audioIndex !== undefined ? '&AudioStreamIndex=' + audioIndex : '');
  },
  /* Phase 5 — the transcode fallback: when the original file will not play
     on this TV, Jellyfin re-encodes it to H.264/AAC HLS. It keeps the
     picture watchable, but a transcode always loses Dolby Atmos and the
     original codecs — the badge says "محوّل" when this URL is playing.
     Caps follow the picture-quality setting. */
  transcodeUrl: function (id, sourceId, audioIndex) {
    var s = AZ.store.jellyfin(), q = AZ.store.settings().pictureQuality || 'best';
    var caps = q === 'data' ? { w: 1280, br: 3000000 } : q === 'balanced' ? { w: 1920, br: 8000000 } : { w: 3840, br: 40000000 };
    return s.server + '/Videos/' + id + '/master.m3u8?api_key=' + encodeURIComponent(s.token)
      + (sourceId ? '&MediaSourceId=' + encodeURIComponent(sourceId) : '')
      + '&VideoCodec=h264&AudioCodec=aac&MaxWidth=' + caps.w + '&VideoBitrate=' + caps.br + '&AudioBitrate=256000'
      + (audioIndex !== null && audioIndex !== undefined ? '&AudioStreamIndex=' + audioIndex : '');
  },
  /* Phase 5 — best audio track, from the server's own stream list: an
     Atmos track wins outright; then the highest bitrate; among tracks within
     15% of that bitrate, Arabic wins. Atmos is read from the stream profile
     (ffprobe reports "Dolby Digital Plus + Dolby Atmos" for E-AC-3 JOC);
     the native player re-checks the real format and its badge is the
     final word — on Android, E-AC-3 JOC is Atmos for certain. */
  bestAudioStream: function (streams) {
    var aud = (streams || []).filter(function (st) { return st.Type === 'Audio'; });
    if (!aud.length) return null;
    function atmos(st) { return st.Codec === 'eac3' && /atmos/i.test(st.Profile || ''); }
    function ar(st) { return (st.Language || '').toLowerCase().indexOf('ar') === 0; }
    var maxBr = 0;
    aud.forEach(function (st) { maxBr = Math.max(maxBr, st.BitRate || 0); });
    var floor = maxBr * 0.85;
    var best = null, bestScore = -1;
    aud.forEach(function (st) {
      var br = st.BitRate || 0;
      if (br < floor && !atmos(st)) return;
      var score = br + (atmos(st) ? 10000000 : 0) + (ar(st) ? 50000 : 0) + ((st.Channels || 0) * 1000);
      if (score > bestScore) { bestScore = score; best = st; }
    });
    return best;
  },
  /* Phase 5 — what the server says this file is (codecs, size, frame rate,
     HDR range, Atmos, bitrate). Real data from MediaSources/MediaStreams,
     not the title. The web badge combines it with the <video> element's
     actual width/height; the native badge uses the ExoPlayer Format. */
  streamSummary: function (source) {
    if (!source) return null;
    var streams = source.MediaStreams || [], v = null, sum = { direct: true, atmos: false };
    streams.forEach(function (st) { if (st.Type === 'Video' && !v) v = st; });
    if (v) {
      sum.vCodec = (v.Codec || '').toLowerCase();
      sum.width = v.Width || 0; sum.height = v.Height || 0;
      sum.bitRate = v.BitRate || source.Bitrate || 0;
      sum.frameRate = v.AverageFrameRate || v.RealFrameRate || 0;
      sum.range = v.VideoRange || '';
    }
    var a = AZ.jf.bestAudioStream(streams);
    if (a) sum.audio = { index: a.Index, codec: (a.Codec || '').toLowerCase(), language: a.Language || '', bitRate: a.BitRate || 0, channels: a.Channels || 0, atmos: (a.Codec === 'eac3' && /atmos/i.test(a.Profile || '')) };
    if (sum.audio) sum.atmos = sum.audio.atmos;
    return sum;
  },
  /* Phase 9 — quality badge for a Jellyfin search hit, from the real
     video stream (MediaSources/MediaStreams Width/Height), not the title.
     Returns {label, h} of the best stream, or null when the server sent
     no stream data — then no badge is shown at all. Xtream VOD items
     carry no resolution anywhere in the API, so they never get a badge. */
  qualityLabel: function (item) {
    var best = null;
    ((item && item.MediaSources) || []).forEach(function (s) {
      (s.MediaStreams || []).forEach(function (st) {
        if (st.Type !== 'Video' || !st.Height) return;
        if (!best || st.Height > best.h) best = { h: st.Height, range: st.VideoRange || '' };
      });
    });
    if (!best) return null;
    var label = best.h >= 2100 ? '4K' : best.h >= 1400 ? '1440p' : best.h >= 1000 ? '1080p' : best.h >= 650 ? '720p' : best.h + 'p';
    if (/HDR|Dolby ?Vision/i.test(best.range)) label += ' HDR';
    return { label: label, h: best.h };
  },
  reportStopped: function (id, seconds) {
    return AZ.jf.post('/Sessions/Playing/Stopped', { ItemId: id, PositionTicks: Math.floor(seconds * 1e7) });
  },
  reportStart: function (id, seconds) {
    return AZ.jf.post('/Sessions/Playing', { ItemId: id, PositionTicks: Math.floor(seconds * 1e7), CanSeek: true, PlayMethod: 'DirectStream' });
  }
};
