/* «لوحتي» — My TV Dashboard: one calm glance screen that gathers only
   real data the viewer already has. Nothing here is invented:
   - متابعة المشاهدة: the local store (AZ.store.recent), same entries as
     the home row, with the real progress bar and resume-from-position.
   - يُعرض الآن: favourite channels first (then the first channels of the
     subscription), each with the current programme from the real EPG
     (AZ.epg.nowNext — Xtream get_short_epg, then xmltv.php). A channel
     with no guide data shows "لا يوجد دليل" and no programme name is
     invented for it; M3U playlists have no EPG source in this code, so
     their channels always show that honest note.
   - مباريات اليوم: today's matches only, from AZ.sports.matches (the same
     ESPN data «مساحتي» shows), live first, then by kick-off time.
   - قادم قريباً: Trakt calendar (/calendars/my/shows) with real
     first_aired dates — today / tomorrow / this week. Needs a linked
     Trakt account; otherwise an explicit empty state with a link to
     Settings. There is no Board/Calendar in aztv-cross (that lives in the
     Apple TV app), so the calendar call is new here — see trakt.js.
   - مفضلتي: the stored favourite channels (store.favs).
   - أضف اشتراكك: a prominent card, only when the viewer has no accounts,
     playlists or Jellyfin server — it opens Settings.
   Design: Phase 8 identity (one red accent, --t-fast/--t-std motion,
   the same unified cards and generous spacing as the Android redesign).
   No new dependencies, no player/games/smoothness changes. */
AZ.screens.dashboard = function () {
  var root;

  function dayLabel(d) {
    var now = new Date();
    if (d.toDateString() === now.toDateString()) return 'اليوم';
    if (d.toDateString() === new Date(now.getTime() + 86400000).toDateString()) return 'غداً';
    return d.toLocaleDateString('ar', { weekday: 'long' });
  }

  function sectionNote(parent, title, text) {
    parent.appendChild(el('h2', { text: title }));
    parent.appendChild(el('div.dash-note', { text: text }));
  }

  /* ---------- 1. Continue watching (local store, real progress) ---------- */
  function continueSection(scroll) {
    var recent = AZ.store.recent().slice(0, 10);
    if (!recent.length) {
      sectionNote(scroll, 'متابعة المشاهدة', 'لا يوجد ما تتابع مشاهدته بعد — ما تشاهده من أفلام ومسلسلات سيظهر هنا مع موضع الاستئناف.');
      return;
    }
    var nodes = recent.map(function (e) {
      return AZ.ui.poster({ name: e.title + (e.sub ? ' — ' + e.sub : ''), poster: e.poster, progress: e.dur ? e.pos / e.dur : 0 },
        function () { playEntry(e, false, build); });
    });
    var r = AZ.ui.row('متابعة المشاهدة', nodes);
    if (r) scroll.appendChild(r);
  }

  /* ---------- 2. Favourites (stored channels) ---------- */
  function favsSection(scroll) {
    var favs = AZ.store.favs(), list = Object.keys(favs).map(function (k) { return favs[k]; });
    if (!list.length) {
      sectionNote(scroll, 'مفضلتي', 'لا توجد قنوات مفضلة بعد — من شاشة القنوات اضغط «تعديل المفضلة» ثم اختر قنواتك.');
      return;
    }
    var nodes = list.map(function (ch, i) {
      return AZ.ui.channelTile(ch, function () {
        AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: list, index: i });
      });
    });
    var r = AZ.ui.row('مفضلتي', nodes);
    if (r) scroll.appendChild(r);
  }

  /* ---------- 3. Now showing (live channels + real EPG) ---------- */
  function nowCard(ch, list) {
    var pal = AZ.paletteFor(ch.name);
    var logo;
    if (ch.logo) {
      logo = el('img.dash-now-logo', { src: ch.logo, alt: '' });
      logo.onerror = function () { logo.style.display = 'none'; };
    } else {
      logo = el('div.dash-now-ph', { style: { background: pal[0], color: pal[1] }, text: AZ.initials(ch.name) });
    }
    var prog = el('div.dash-now-prog', { text: 'جارِ تحميل الدليل…' });
    var time = el('div.dash-now-time');
    var bar = el('div.dash-prog', { style: { display: 'none' } }, el('i', { style: { width: '0%' } }));
    var card = el('div.dash-now f', { tabindex: -1, onclick: function () {
      AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: list, index: list.indexOf(ch) });
    } }, [
      logo,
      el('div.dash-now-body', null, [
        el('div.dash-now-ch', { text: ch.name }),
        prog, time, bar
      ])
    ]);
    card._prog = prog; card._time = time; card._bar = bar;
    return card;
  }
  function loadNow(ch, card) {
    var acc = accountById(ch.src);
    if (!acc || !AZ.epg) { card._prog.textContent = 'لا يوجد دليل لهذه القناة'; return; }
    AZ.epg.nowNext(acc, ch).then(function (r) {
      if (!document.contains(card)) return;
      if (r.now) {
        card._prog.textContent = r.now.title;
        card._time.textContent = AZ.fmtClock(r.now.start) + ' – ' + AZ.fmtClock(r.now.stop) + (r.next ? '  •  التالي: ' + r.next.title : '');
        var span = r.now.stop.getTime() - r.now.start.getTime();
        var pct = span > 0 ? Math.max(0, Math.min(100, (Date.now() - r.now.start.getTime()) / span * 100)) : 0;
        card._bar.style.display = '';
        $('.dash-prog i', card).style.width = pct.toFixed(0) + '%';
      } else if (r.next) {
        card._prog.textContent = 'التالي: ' + r.next.title;
        card._time.textContent = AZ.fmtClock(r.next.start);
      } else {
        card._prog.textContent = 'لا يوجد دليل لهذه القناة';
      }
    }).catch(function () {
      if (document.contains(card)) card._prog.textContent = 'لا يوجد دليل لهذه القناة';
    });
  }
  function loadNowBatch(picks, i) {
    if (i >= picks.length || !root || !document.contains(root)) return;
    var batch = picks.slice(i, i + 4);
    batch.forEach(function (x) { loadNow(x.ch, x.card); });
    /* The next batch starts after a short pause so the provider is not
       hit with all requests at once (same rhythm as the EPG screen). */
    setTimeout(function () { loadNowBatch(picks, i + 4); }, 400);
  }
  function nowSection(scroll) {
    var sec = scroll.appendChild(el('div'));
    sec.appendChild(el('h2', { text: 'يُعرض الآن' }));
    if (!hasIptv()) {
      sec.appendChild(el('div.dash-note', { text: 'أضف اشتراك قنوات لترى ما يُعرض الآن على قنواتك هنا.' }));
      return;
    }
    var row = sec.appendChild(el('div.row.sx'));
    row.appendChild(AZ.ui.loading('جارِ تحميل القنوات…'));
    AZ.channels.load().then(function (d) {
      if (!document.contains(row)) return;
      clear(row);
      var favs = AZ.store.favs(), picks = [];
      Object.keys(favs).forEach(function (k) {
        if (picks.length >= 4) return;
        for (var i = 0; i < d.channels.length; i++) {
          if (d.channels[i].id === k) { picks.push(d.channels[i]); break; }
        }
      });
      d.channels.forEach(function (c) {
        if (picks.length >= 8) return;
        if (picks.indexOf(c) < 0) picks.push(c);
      });
      if (!picks.length) {
        row.appendChild(el('div.dash-note', { text: 'لا توجد قنوات في اشتراكك.' }));
        return;
      }
      var jobs = picks.map(function (ch) {
        var card = nowCard(ch, d.channels);
        row.appendChild(card);
        return { ch: ch, card: card };
      });
      loadNowBatch(jobs, 0);
    }).catch(function (e) {
      if (document.contains(row)) { clear(row); row.appendChild(el('div.dash-note', { text: AZ.errorText(e) })); }
    });
  }

  /* ---------- 4. Today's matches (from the same sports data as «مساحتي») ---------- */
  function matchesSection(scroll) {
    var sec = scroll.appendChild(el('div'));
    sec.appendChild(el('h2', { text: 'مباريات اليوم' }));
    var row = sec.appendChild(el('div.row.sx'));
    row.appendChild(AZ.ui.loading());
    Promise.all(AZ.sports.LEAGUES.map(function (l) { return AZ.sports.matches(l).catch(function () { return []; }); })).then(function (r) {
      if (!document.contains(row)) return;
      var all = r[0].concat(r[1]);
      var today = new Date().toDateString();
      var todays = all.filter(function (m) { return m.date.toDateString() === today || m.state === 'live'; });
      var order = { live: 0, scheduled: 1, postponed: 2, finished: 3 };
      todays.sort(function (a, b) { return order[a.state] - order[b.state] || a.date - b.date; });
      clear(row);
      if (!todays.length) {
        row.appendChild(el('div.dash-note', { text: 'لا توجد مباريات اليوم.' }));
        return;
      }
      todays.forEach(function (m) { row.appendChild(matchCard(m, function () { playMatch(m); })); });
    }).catch(function () {
      if (document.contains(row)) { clear(row); row.appendChild(el('div.dash-note', { text: 'تعذر تحميل المباريات — تحقق من الإنترنت.' })); }
    });
  }

  /* ---------- 5. Coming soon (Trakt calendar, real first_aired) ---------- */
  function comingSection(scroll) {
    var sec = scroll.appendChild(el('div'));
    sec.appendChild(el('h2', { text: 'قادم قريباً' }));
    if (!AZ.trakt || !AZ.trakt.linked()) {
      sec.appendChild(el('div.dash-note', { text: 'اربط حساب Trakt من الإعدادات لترى حلقاتك وأفلامك القادمة هنا — اليوم وغداً وهذا الأسبوع.' }));
      sec.appendChild(el('div.btn.f', { tabindex: -1, text: 'ربط Trakt من الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } }));
      return;
    }
    var row = sec.appendChild(el('div.row.sx'));
    row.appendChild(AZ.ui.loading());
    AZ.trakt.calendar(7).then(function (items) {
      if (!document.contains(row)) return;
      clear(row);
      var list = (items || []).filter(function (x) { return x && x.first_aired && x.episode && x.show; });
      if (!list.length) {
        row.appendChild(el('div.dash-note', { text: 'لا توجد حلقات قادمة هذا الأسبوع في قائمتك.' }));
        return;
      }
      list.slice(0, 14).forEach(function (x) {
        var d = new Date(x.first_aired);
        var pal = AZ.paletteFor(x.show.title);
        row.appendChild(el('div.dash-coming f', { tabindex: -1 }, [
          el('div.dash-coming-img', { style: { background: pal[0], color: pal[1] }, text: x.show.title }),
          el('div.dash-coming-body', null, [
            el('div.dash-coming-ep', { text: 'S' + x.episode.season + 'E' + x.episode.number + (x.episode.title ? ' — ' + x.episode.title : '') }),
            el('div.dash-coming-when', { text: dayLabel(d) + '  •  ' + AZ.fmtClock(d) })
          ])
        ]));
      });
    }).catch(function (e) {
      if (document.contains(row)) { clear(row); row.appendChild(el('div.dash-note', { text: AZ.errorText(e) })); }
    });
  }

  function build() {
    clear(root);
    var scroll = root.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
    var now = new Date(), h = now.getHours();
    var greet = h < 12 ? 'صباح الخير' : 'مساء الخير';
    scroll.appendChild(el('div.dash-head', null, [
      el('div', null, [
        el('h1', { style: { margin: 0 }, text: greet + '، ' + AZ.store.activeProfileName() }),
        el('div.muted', { style: { fontSize: '2.2rem', marginTop: '.8rem' }, text: now.toLocaleDateString('ar', { weekday: 'long', day: 'numeric', month: 'long' }) })
      ]),
      el('div.btn.f', { tabindex: -1, text: '⚙ الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } })
    ]));

    /* Add-subscription card — only for viewers with no accounts at all,
       same prominent card as in «مساحتي». */
    if (!AZ.store.accounts().length && !AZ.store.playlists().length && !AZ.store.jellyfin()) {
      var addBox = scroll.appendChild(el('div.box', { style: { border: '2px solid var(--accent)' } }));
      addBox.appendChild(el('div', { style: { fontWeight: 900, fontSize: '2.8rem' }, text: '📺 أضف اشتراكك أو سيرفرك' }));
      addBox.appendChild(el('p.muted', { style: { fontSize: '2rem' }, text: 'أضف اشتراك IPTV (Xtream أو M3U) أو سيرفر Jellyfin من الإعدادات لتشاهد قنواتك وأفلامك هنا.' }));
      addBox.appendChild(el('div.btn.primary.f', { tabindex: -1, text: 'فتح الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } }));
    }

    continueSection(scroll);
    nowSection(scroll);
    matchesSection(scroll);
    comingSection(scroll);
    favsSection(scroll);
  }

  return {
    render: function (n) { root = n; build(); },
    onResume: function () { build(); }
  };
};
