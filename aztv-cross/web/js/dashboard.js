/* «لوحتي» — My TV Dashboard: أفلام ومسلسلات فقط (2026-12-08).
   - متابعة المشاهدة: the local store (AZ.store.recent), same entries as
     the home row, with the real progress bar and resume-from-position.
   - سجل المشاهدة: channels actually played (AZ.store.recentChannels) +
     movies/series from the local store (Jellyfin or Xtream VOD entries).
   - حسابي في Trakt: the viewer's own stats, «شاهدت مؤخرًا» history and
     watchlist (AZ.trakt.section) — moved here from «مساحتي».
   - قادم قريباً: a small tidy calendar (Strand model — «القادم» as a
     built-in shelf, Stremio's episode calendar): 7 day columns, each with
     its date and the episodes airing that day, from real Trakt
     first_aired dates (AZ.trakt.calendar(7)). One red accent, only for
     today; generous spacing; calm above all.
   Everything here is real data; every section has an explicit empty state
   when its account/data is missing. Sports (today's matches) live in
   «مساحتي» now. Live channels («يُعرض الآن») were restored here
   2026-12-09 at the viewer's request — favourite channels first, the
   real current programme from the EPG, an honest "no guide" note when
   there is none. This dashboard is otherwise for movies and series.
   Design: Phase 8 identity (one red accent, --t-fast/--t-std motion,
   the same unified cards and generous spacing as the Android redesign). */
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

  /* ---------- 2. Now showing (live channels + real EPG) ----------
     Restored 2026-12-09 at the viewer's request (removed in the
     2026-12-08 restructure; "مباريات اليوم" stays removed — sports
     live in «مساحتي»). Favourites first (up to 4), then the first
     channels of the subscription (up to 8 total). Each card shows the
     real current programme from AZ.epg.nowNext (Xtream get_short_epg,
     then xmltv.php) with its time range and a real progress bar; a
     channel with no guide shows "لا يوجد دليل لهذه القناة" and no
     programme name is ever invented. EPG loads in batches of 4 so the
     provider is not hit with all requests at once. */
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

  /* ---------- 3. Watch history (channels + movies/series, real data) ----------
     Channels: AZ.store.recentChannels — live channels actually played
     (progress never records live). Movies/series: AZ.store.recent()
     entries whose open.t is 'jf' or 'x' (Jellyfin or Xtream VOD). This is
     the *history* view (what was watched); «متابعة المشاهدة» above stays
     the resume view (position + progress bar), so the two rows read
     differently even though the VOD entries share a source. */
  function historySection(scroll) {
    scroll.appendChild(el('h2', { text: 'سجل المشاهدة' }));
    var chans = AZ.store.recentChannels();
    if (!chans.length) {
      scroll.appendChild(el('div.dash-note', { text: 'لم تشاهد أي قناة بعد — القنوات التي تشغّلها ستظهر هنا.' }));
    } else {
      var nodes = chans.map(function (ch, i) {
        return AZ.ui.channelTile(ch, function () {
          AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: chans, index: i });
        });
      });
      var r = AZ.ui.row('قنوات شاهدتها', nodes);
      if (r) scroll.appendChild(r);
    }
    var vod = AZ.store.recent().filter(function (e) { return e.open && (e.open.t === 'jf' || e.open.t === 'x'); });
    if (!vod.length) {
      scroll.appendChild(el('div.dash-note', { text: 'لا يوجد سجل أفلام أو مسلسلات بعد — ما تشاهده من سيرفر Jellyfin أو اشتراكك سيظهر هنا.' }));
    } else {
      var nodes2 = vod.slice(0, 10).map(function (e) {
        return AZ.ui.poster({ name: e.title + (e.sub ? ' — ' + e.sub : ''), poster: e.poster },
          function () { playEntry(e, false, build); });
      });
      var r2 = AZ.ui.row('أفلام ومسلسلات شاهدتها', nodes2);
      if (r2) scroll.appendChild(r2);
    }
  }

  /* ---------- 4. Trakt (moved here from «مساحتي», 2026-12-08) ----------
     The viewer's own Trakt stats, «شاهدت مؤخرًا» history and watchlist
     (AZ.trakt.section) — real account data only. Unlinked: an explicit
     empty state with a link to Settings. */
  function traktSection(scroll) {
    if (!AZ.trakt || !AZ.trakt.linked()) {
      sectionNote(scroll, 'حسابي في Trakt', 'اربط حساب Trakt من الإعدادات لترى إحصاءاتك وسجل مشاهدتك وقائمة المشاهدة هنا.');
      scroll.appendChild(el('div.btn.f', { tabindex: -1, text: 'ربط Trakt من الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } }));
      return;
    }
    scroll.appendChild(AZ.trakt.section());
  }

  /* ---------- 5. Coming soon — a small tidy calendar (Strand model) ----------
     Strand keeps «القادم» as a built-in shelf and Stremio shows episode air
     dates as a calendar; the research note says to turn «قادم قريباً» into
     a visible calendar. Same real data as before — Trakt
     /calendars/my/shows via AZ.trakt.calendar(7), first_aired dates only,
     never invented — grouped by day into 7 calm day columns (today → +6
     days) in one horizontal strip. One red accent, only for today;
     generous spacing; a day with no episodes says so quietly instead of
     disappearing, so the week always reads as a full calendar. Calm,
     beautiful and luxurious matter more here than the number of items. */
  function calDayCard(d, isToday, eps) {
    var kids = [
      el('div.dash-cal-day', { text: dayLabel(d) }),
      el('div.dash-cal-date', { text: String(d.getDate()) }),
      el('div.dash-cal-month', { text: d.toLocaleDateString('ar', { month: 'long' }) })
    ];
    if (!eps.length) {
      kids.push(el('div.dash-cal-none', { text: 'لا حلقات' }));
    } else {
      eps.slice(0, 3).forEach(function (x) {
        kids.push(el('div.dash-cal-ep', null, [
          el('div.dash-cal-show', { text: x.show.title }),
          el('div.dash-cal-when', { text: 'S' + x.episode.season + 'E' + x.episode.number + (x.episode.title ? ' — ' + x.episode.title : '') + '  •  ' + AZ.fmtClock(new Date(x.first_aired)) })
        ]));
      });
      if (eps.length > 3) kids.push(el('div.dash-cal-more', { text: '+' + (eps.length - 3) + ' حلقات أخرى' }));
    }
    return el('div.dash-cal f' + (isToday ? '.today' : ''), { tabindex: -1 }, kids);
  }
  function comingSection(scroll) {
    var sec = scroll.appendChild(el('div'));
    sec.appendChild(el('h2', { text: 'قادم قريباً' }));
    if (!AZ.trakt || !AZ.trakt.linked()) {
      sec.appendChild(el('div.dash-note', { text: 'اربط حساب Trakt من الإعدادات لترى تقويم حلقاتك القادمة هنا — كل يوم بتاريخه وحلقاته.' }));
      sec.appendChild(el('div.btn.f', { tabindex: -1, text: 'ربط Trakt من الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } }));
      return;
    }
    var row = sec.appendChild(el('div.row.sx'));
    row.appendChild(AZ.ui.loading());
    AZ.trakt.calendar(7).then(function (items) {
      if (!document.contains(row)) return;
      clear(row);
      var byDay = {};
      (items || []).forEach(function (x) {
        if (!x || !x.first_aired || !x.episode || !x.show) return;
        var key = new Date(x.first_aired).toDateString();
        (byDay[key] = byDay[key] || []).push(x);
      });
      var now = new Date(); now.setHours(0, 0, 0, 0);
      for (var i = 0; i < 7; i++) {
        var d = new Date(now.getTime() + i * 86400000);
        var eps = (byDay[d.toDateString()] || []).sort(function (a, b) { return new Date(a.first_aired) - new Date(b.first_aired); });
        row.appendChild(calDayCard(d, i === 0, eps));
      }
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
    historySection(scroll);
    traktSection(scroll);
    comingSection(scroll);
  }

  return {
    render: function (n) { root = n; build(); },
    onResume: function () { build(); }
  };
};
