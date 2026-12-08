/* Trakt.tv: device sign-in, automatic scrobbling and the "مساحتي" stats — ported from the Apple TV app.
   Each viewer creates their own free Trakt API app and enters its Client ID; nothing is built in. */
AZ.trakt = (function () {
  function cfg() { return AZ.store.get('trakt', {}) || {}; }
  function save(c) { AZ.store.set('trakt', c); }

  function request(path, method, body, auth) {
    var c = cfg();
    if (!c.clientId) return Promise.reject({ userText: 'أدخل Client ID الخاص بتطبيق Trakt أولاً.' });
    var go = function () {
      var h = { 'Content-Type': 'application/json', 'trakt-api-version': '2', 'trakt-api-key': c.clientId };
      if (auth) { if (!cfg().token) return Promise.reject({ userText: 'حساب Trakt غير مربوط.' }); h.Authorization = 'Bearer ' + cfg().token.access; }
      return AZ.http('https://api.trakt.tv' + path, { method: method || 'GET', headers: h, body: body ? JSON.stringify(body) : null, timeout: 20000 })
        .then(function (t) { try { return t ? JSON.parse(t) : null; } catch (e) { return null; } });
    };
    return auth ? refreshIfNeeded().then(go) : go();
  }

  function refreshIfNeeded() {
    var c = cfg();
    if (!c.token || c.token.expiresAt > Date.now() + 86400000) return Promise.resolve();
    var body = { refresh_token: c.token.refresh, client_id: c.clientId, redirect_uri: 'urn:ietf:wg:oauth:2.0:oob', grant_type: 'refresh_token' };
    if (c.secret) body.client_secret = c.secret;
    return AZ.json('https://api.trakt.tv/oauth/token', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
      .then(function (t) { var n = cfg(); n.token = { access: t.access_token, refresh: t.refresh_token, expiresAt: Date.now() + t.expires_in * 1000 }; save(n); })
      .catch(function () { });
  }

  /* Shows the code to enter at trakt.tv/activate and waits for approval. */
  function link(onDone) {
    var c = cfg(), timer = null, stopped = false;
    AZ.ui.modal(function (box, close) {
      box.appendChild(el('h2', { text: 'ربط حساب Trakt' }));
      var body = box.appendChild(el('div', { style: { fontSize: '2.4rem', lineHeight: 1.6 } }, AZ.ui.loading('جارِ طلب الرمز…')));
      var cancel = el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: function () { stopped = true; clearTimeout(timer); close(); } });
      box.appendChild(el('div', { style: { marginTop: '2rem' } }, cancel));
      AZ.nav.focus(cancel);
      request('/oauth/device/code', 'POST', { client_id: c.clientId }).then(function (code) {
        clear(body);
        body.appendChild(el('div', { text: 'من جوالك أو الكمبيوتر افتح:' }));
        body.appendChild(el('div', { dir: 'ltr', style: { fontSize: '3.4rem', fontWeight: 900, color: '#f2ebdb', margin: '1rem 0' }, text: code.verification_url }));
        body.appendChild(el('div', { text: 'واكتب هذا الرمز:' }));
        body.appendChild(el('div', { dir: 'ltr', style: { fontSize: '6rem', fontWeight: 900, letterSpacing: '.6rem', margin: '1rem 0' }, text: code.user_code }));
        var status = body.appendChild(el('div.muted', { text: 'بانتظار الموافقة…' }));
        var deadline = Date.now() + code.expires_in * 1000;
        function poll() {
          if (stopped) return;
          if (Date.now() > deadline) { status.textContent = 'انتهت صلاحية الرمز، حاول مرة أخرى.'; return; }
          var b = { code: code.device_code, client_id: c.clientId };
          if (c.secret) b.client_secret = c.secret;
          request('/oauth/device/token', 'POST', b).then(function (t) {
            if (!t || !t.access_token) { timer = setTimeout(poll, code.interval * 1000); return; }
            var n = cfg(); n.token = { access: t.access_token, refresh: t.refresh_token, expiresAt: Date.now() + t.expires_in * 1000 }; save(n);
            return request('/users/settings', 'GET', null, true).then(function (s) {
              var m = cfg(); m.user = s && s.user ? (s.user.name || s.user.username) : ''; save(m);
            }).catch(function () { }).then(function () { if (!stopped) { stopped = true; close(); AZ.toast('تم ربط Trakt ✓'); if (onDone) onDone(); } });
          }, function () { timer = setTimeout(poll, code.interval * 1000); });   // 400 = still pending
        }
        timer = setTimeout(poll, code.interval * 1000);
      }).catch(function (e) { clear(body).appendChild(el('div', { text: AZ.errorText(e) })); });
    });
  }

  /* ids: {movie:{ids:{tmdb|imdb}}} or {show:{ids:{tmdb|imdb}}, episode:{season, number}} */
  function scrobble(action, ids, progress) {
    if (!ids || !cfg().token) return;
    var body = { progress: Math.max(0, Math.min(100, progress || 0)) };
    if (ids.movie) body.movie = ids.movie;
    else if (ids.show && ids.episode) { body.show = ids.show; body.episode = ids.episode; }
    else return;
    request('/scrobble/' + action, 'POST', body, true).catch(function () { });
  }

  function textCard(title, note, kind) {
    var pal = AZ.paletteFor(title);
    return el('div.card.f', { tabindex: -1, style: { width: '26rem' } }, [
      el('div', { style: { height: '14rem', background: pal[0], color: pal[1], display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '1.6rem', textAlign: 'center', fontWeight: 900, fontSize: '2.6rem', lineHeight: 1.15 }, text: title }),
      el('div.t', { text: (kind === 'show' ? '📺 ' : '🎬 ') + (note || '') })
    ]);
  }

  function section() {
    var c = cfg();
    var wrap = el('div');
    wrap.appendChild(el('h2', { text: 'حسابي في Trakt' + (c.user ? ' · ' + c.user : '') }));
    var stats = wrap.appendChild(el('div.row.sx'));
    var hist = wrap.appendChild(el('div'));
    var wl = wrap.appendChild(el('div'));
    request('/users/me/stats', 'GET', null, true).then(function (s) {
      var hours = Math.round(((s.movies && s.movies.minutes) || 0) / 60 + ((s.episodes && s.episodes.minutes) || 0) / 60);
      [['أفلام شاهدتها', s.movies && s.movies.watched, '#e6332a', '#f2ebdb'], ['مسلسلات تابعتها', s.shows && s.shows.watched, '#33302f', '#f2ebdb'],
        ['حلقات', s.episodes && s.episodes.watched, '#f2ebdb', '#0f0f12'], ['ساعات مشاهدة', hours, '#f2ebdb', '#0f0f12']].forEach(function (x) {
        stats.appendChild(el('div.card.f', { tabindex: -1, style: { width: '26rem', padding: '2.2rem', background: x[2], color: x[3] } }, [
          el('div', { style: { fontSize: '6rem', fontWeight: 900 }, text: x[1] || 0 }), el('div', { style: { fontSize: '2rem' }, text: x[0] })]));
      });
    }).catch(function () { });
    request('/sync/history?limit=30', 'GET', null, true).then(function (rows) {
      var nodes = (rows || []).map(function (r) {
        var when = r.watched_at ? new Date(r.watched_at).toLocaleDateString('ar', { day: 'numeric', month: 'short' }) : '';
        if (r.movie) return textCard(r.movie.title, when, 'movie');
        if (r.show && r.episode) return textCard(r.show.title, 'S' + r.episode.season + 'E' + r.episode.number + ' · ' + when, 'show');
        return null;
      }).filter(Boolean);
      var row = AZ.ui.row('شاهدت مؤخرًا', nodes); if (row) hist.appendChild(row);
    }).catch(function () { });
    Promise.all([request('/sync/watchlist/movies', 'GET', null, true), request('/sync/watchlist/shows', 'GET', null, true)]).then(function (r) {
      var nodes = (r[0] || []).map(function (x) { return x.movie && textCard(x.movie.title, x.movie.year, 'movie'); })
        .concat((r[1] || []).map(function (x) { return x.show && textCard(x.show.title, x.show.year, 'show'); })).filter(Boolean);
      var row = AZ.ui.row('قائمة المشاهدة', nodes); if (row) wl.appendChild(row);
    }).catch(function () { });
    return wrap;
  }

  /* Settings box */
  function settingsBox(rebuild) {
    var c = cfg(), kids = [];
    if (c.token) {
      kids.push(el('div.item-line.f', { tabindex: -1, onclick: function () {
        AZ.ui.confirm('فك ربط حساب Trakt؟', 'فك الربط', function () { var n = cfg(); delete n.token; delete n.user; save(n); rebuild(); });
      } }, [el('div.grow', null, [el('div', { text: 'مربوط' + (c.user ? ': ' + c.user : '') + ' ✓' }), el('div.muted', { style: { fontSize: '1.9rem' }, text: 'ما تشاهده يُسجَّل في Trakt تلقائياً — اضغط لفك الربط' })])]));
    } else {
      var id = AZ.ui.field('Client ID (من trakt.tv/oauth/applications)', c.clientId || '', { ltr: true });
      var sec = AZ.ui.field('Client Secret (اختياري — التطبيقات الجديدة بدونه)', c.secret || '', { ltr: true, password: true });
      kids.push(el('p.muted', { style: { fontSize: '1.9rem', margin: '0 0 1.6rem' }, text: 'أنشئ تطبيقاً مجانياً في Trakt (Redirect URI: urn:ietf:wg:oauth:2.0:oob) وانسخ الـ Client ID هنا.' }));
      kids.push(id.node, sec.node);
      kids.push(el('div.btn.primary.f', { tabindex: -1, text: 'ربط الحساب', onclick: function () {
        var n = cfg(); n.clientId = id.input.value.trim(); n.secret = sec.input.value.trim(); save(n);
        if (!n.clientId) { AZ.toast('أدخل Client ID'); return; }
        link(rebuild);
      } }));
    }
    return kids;
  }

  /* Calendar (dashboard «لوحتي»): episodes airing from today, from the
     viewer's own Trakt list — real first_aired dates from
     /calendars/my/shows/{start}/{days}, never invented. Requires a linked
     account; the dashboard shows an explicit empty state otherwise. */
  function calendar(days) {
    var d = new Date();
    function two(n) { return (n < 10 ? '0' : '') + n; }
    var start = d.getFullYear() + '-' + two(d.getMonth() + 1) + '-' + two(d.getDate());
    return request('/calendars/my/shows/' + start + '/' + (days || 7), 'GET', null, true);
  }

  return { linked: function () { return !!cfg().token; }, scrobble: scrobble, section: section, settingsBox: settingsBox, request: request, calendar: calendar };
})();
