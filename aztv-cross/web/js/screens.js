/* The app's screens. Each screen is {render(node), destroy?, onResume?}. */
AZ.screens = {};

function noSetup(text) {
  return el('div.empty', null, [
    el('div', { text: text }),
    el('div', { style: { marginTop: '3rem' } }, el('div.btn.primary.f', { tabindex: -1, text: 'فتح الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } }))
  ]);
}

function hasIptv() { return AZ.store.accounts().length + AZ.store.playlists().length > 0; }

function accountById(id) {
  var list = AZ.store.accounts();
  for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i];
  return null;
}

/* Plays whatever a "continue watching" entry points at. */
function playEntry(entry, fromStart, onClose) {
  var o = entry.open || {};
  var url = null, jfId = null;
  if (o.t === 'x') {
    var acc = accountById(o.acc);
    if (!acc) { AZ.toast('الاشتراك الخاص بهذا العنصر لم يعد موجوداً'); return; }
    url = AZ.xtream.streamUrl(acc, o.path, o.id, o.ext || 'mp4');
  } else if (o.t === 'jf') {
    if (!AZ.store.jellyfin()) { AZ.toast('سيرفر Jellyfin غير مضاف'); return; }
    url = AZ.jf.streamUrl(o.id, o.source); jfId = o.id;
  }
  if (!url) return;
  var subs = o.t === 'jf' ? AZ.subs.forJellyfin({ Id: o.id, Name: entry.title }) : AZ.subs.lookup(entry.title, o.id, url);
  AZ.player.play({ url: url, title: entry.title, sub: entry.sub, startAt: fromStart ? 0 : entry.pos, subs: subs,
    progress: { key: entry.key, title: entry.title, sub: entry.sub, poster: entry.poster, open: o }, jfId: jfId, onClose: onClose });
}

function resumeButtons(entry, onPlay) {
  var nodes = [];
  if (entry && entry.pos > 30) {
    nodes.push(el('div.btn.primary.f', { tabindex: -1, text: '▶ استئناف من ' + AZ.fmtTime(entry.pos), onclick: function () { onPlay(entry.pos); } }));
    nodes.push(el('div.btn.f', { tabindex: -1, text: 'من البداية', onclick: function () { onPlay(0); } }));
  } else {
    nodes.push(el('div.btn.primary.f', { tabindex: -1, text: '▶ تشغيل', onclick: function () { onPlay(0); } }));
  }
  return nodes;
}

/* ---------------- Hero Page (home) ---------------- */
/* One normalised hero model, whatever its source:
   {title, sub, plot, image, palette, progress (0..1|null), pos, dur, live, play(fromStart)}.
   The backdrop is the item's poster/backdrop when one exists; a live channel has no
   full-bleed artwork, so it keeps its palette colour instead of a stretched logo. */
function heroFromRecent(e, onClose) {
  return {
    title: e.title, sub: e.sub || '', plot: '', image: e.poster || '', palette: AZ.paletteFor(e.title),
    progress: e.dur ? e.pos / e.dur : 0, pos: e.pos || 0, dur: e.dur || 0, live: false,
    jfId: e.open && e.open.t === 'jf' ? e.open.id : null,
    play: function (fromStart) { playEntry(e, fromStart, onClose); }
  };
}
function heroFromJellyfin(it, onClose) {
  var ud = it.UserData || {};
  var name = it.Type === 'Episode' ? (it.SeriesName || it.Name) : it.Name;
  var sub = it.Type === 'Episode' ? ('م' + (it.ParentIndexNumber || '') + ' ح' + (it.IndexNumber || '') + ' — ' + it.Name) : '';
  var pos = ud.PlaybackPositionTicks ? ud.PlaybackPositionTicks / 1e7 : 0;
  var prog = ud.PlayedPercentage ? ud.PlayedPercentage / 100 : 0;
  var dur = it.RunTimeTicks ? it.RunTimeTicks / 1e7 : (prog > 0 ? pos / prog : 0);
  var backdropId = it.Type === 'Episode' && it.SeriesId ? it.SeriesId : it.Id;
  var entry = { key: 'jf:' + it.Id, title: name, sub: sub, poster: AZ.jf.image(backdropId, 'Backdrop', 1080),
    pos: pos, dur: dur, open: { t: 'jf', id: it.Id } };
  return {
    title: name, sub: sub, plot: it.Overview || '', image: AZ.jf.image(backdropId, 'Backdrop', 1080),
    palette: AZ.paletteFor(name), progress: prog, pos: pos, dur: dur, live: false,
    jfId: it.Id,
    play: function (fromStart) { playEntry(entry, fromStart, onClose); }
  };
}
function heroFromChannel(ch, list, i) {
  return {
    title: ch.name, sub: (ch.group || '') + '  •  بث مباشر', plot: '', image: '', palette: AZ.paletteFor(ch.name),
    progress: null, pos: 0, dur: 0, live: true, ch: ch,
    play: function () { AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: list, index: i }); }
  };
}

/* ---------------- Home rows layout (Phase 3) ----------------
   Rows the viewer can reorder / rename / hide in the rows editor:
   'continue' (local continue-watching), 'favs', 'jf' (Jellyfin resume),
   'group:<name>' (one row per channel group). Saved in store.homeLayout. */
function homeDefaultLayout(groups) {
  var rows = [
    { id: 'continue', title: 'متابعة المشاهدة', visible: true },
    { id: 'favs', title: 'القنوات المفضلة', visible: true },
    { id: 'jf', title: 'متابعة Jellyfin', visible: true }
  ];
  (groups || []).slice(0, 3).forEach(function (g) { rows.push({ id: 'group:' + g, title: 'قنوات: ' + g, visible: true }); });
  return rows;
}
function homeMergedLayout(groups) {
  var saved = AZ.store.homeLayout();
  var defs = homeDefaultLayout(groups);
  if (!saved) return defs;
  var out = saved.filter(function (r) {
    return defs.some(function (d) { return d.id === r.id; }) || r.id.indexOf('group:') === 0;
  });
  defs.forEach(function (d) { if (!out.some(function (r) { return r.id === d.id; })) out.push(d); });
  return out;
}

/* Rows editor: reorder / rename / hide rows, add a channel-group row. */
AZ.screens.homeRows = function () {
  var root, groups = [];
  function saveAndRebuild(rows) { AZ.store.saveHomeLayout(rows); build(); }
  function build() {
    clear(root);
    var scroll = root.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
    scroll.appendChild(el('h1', { text: 'تخصيص صفوف الرئيسية' }));
    scroll.appendChild(el('p.muted', { style: { fontSize: '2rem', marginTop: '-1rem' }, text: 'رتّب الصفوف وأعد تسميتها وأخفِ ما لا تريده. صف «متابعة المشاهدة» يبقى أولاً إن كان ظاهراً.' }));
    var rows = homeMergedLayout(groups);
    rows.forEach(function (row, idx) {
      var lineEl = el('div.item-line.f', { tabindex: -1 }, [
        el('div.grow', null, [
          el('div', { text: (row.visible ? '' : '🙈 ') + row.title }),
          el('div.muted', { style: { fontSize: '1.9rem' }, text: row.id === 'jf' ? 'من سيرفر Jellyfin' : row.id.indexOf('group:') === 0 ? 'قنوات من اشتراكك' : 'صف مدمج' })
        ]),
        el('div.btn.f', { tabindex: -1, text: '↑', onclick: function () {
          if (idx > 0) { var t = rows[idx - 1]; rows[idx - 1] = row; rows[idx] = t; saveAndRebuild(rows); }
        } }),
        el('div.btn.f', { tabindex: -1, text: '↓', onclick: function () {
          if (idx < rows.length - 1) { var t = rows[idx + 1]; rows[idx + 1] = row; rows[idx] = t; saveAndRebuild(rows); }
        } }),
        el('div.btn.f', { tabindex: -1, text: row.visible ? 'إخفاء' : 'إظهار', onclick: function () { row.visible = !row.visible; saveAndRebuild(rows); } }),
        el('div.btn.f', { tabindex: -1, text: 'تسمية', onclick: function () {
          AZ.ui.modal(function (box, close) {
            box.appendChild(el('h2', { text: 'اسم الصف' }));
            var f = AZ.ui.field('الاسم الجديد', row.title);
            box.appendChild(f.node);
            box.appendChild(el('div', null, [
              el('div.btn.primary.f', { tabindex: -1, text: 'حفظ', onclick: function () {
                var v = f.input.value.trim(); if (v) row.title = v; close(); saveAndRebuild(rows);
              } }),
              el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
            ]));
          });
        } })
      ]);
      if (row.id.indexOf('group:') === 0) {
        lineEl.appendChild(el('div.btn.f', { tabindex: -1, text: 'حذف', onclick: function () {
          saveAndRebuild(rows.filter(function (r) { return r.id !== row.id; }));
        } }));
      }
      scroll.appendChild(lineEl);
    });
    scroll.appendChild(el('div.btn.primary.f', { tabindex: -1, text: '+ إضافة صف قنوات', onclick: function () {
      AZ.ui.modal(function (box, close) {
        box.appendChild(el('h2', { text: 'اختر مجموعة قنوات' }));
        if (!groups.length) box.appendChild(el('p.muted', { text: 'لا توجد مجموعات بعد — أضف اشتراك قنوات أولاً.' }));
        groups.forEach(function (g) {
          box.appendChild(el('div.item-line.f', { tabindex: -1, text: g, onclick: function () {
            var rows2 = homeMergedLayout(groups);
            if (!rows2.some(function (r) { return r.id === 'group:' + g; })) rows2.push({ id: 'group:' + g, title: 'قنوات: ' + g, visible: true });
            close(); saveAndRebuild(rows2);
          } }));
        });
        box.appendChild(el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close }));
      });
    } }));
    scroll.appendChild(el('div.btn.f', { tabindex: -1, text: '↩ إعادة التعيين للافتراضي', onclick: function () {
      AZ.store.saveHomeLayout(null); build(); AZ.toast('تمت إعادة تعيين الصفوف');
    } }));
  }
  return {
    render: function (n) {
      root = n;
      n.appendChild(AZ.ui.loading('جارِ تحميل المجموعات…'));
      AZ.channels.load().then(function (d) { groups = d.groups || []; build(); })
        .catch(function () { groups = []; build(); });
    }
  };
};

/* ---------------- Home ---------------- */
AZ.screens.home = function () {
  var root, heroNode = null, heroImage = '', heroPalette = null, focusTimer = null;
  var heroTimer = null, heroCands = [], heroIdx = 0, heroHost = null;
  var trailerTimer = null, trailerFor = null;
  /* Phase 4 — silent hero trailer from Jellyfin local trailers (a trailer
     file stored next to the movie on the server). Starts muted, 2.5 s after
     the hero appears, only while this hero is still showing and nothing is
     playing. No trailer on the server → the Ken Burns photo stays. */
  function stopTrailer() {
    if (trailerTimer) { clearTimeout(trailerTimer); trailerTimer = null; }
    trailerFor = null;
    if (heroNode) {
      var v = $('.hero-trailer', heroNode);
      if (v) {
        try { v.pause(); } catch (e) { }
        v.removeAttribute('src'); v.classList.remove('on');
        v.onerror = null;
      }
      heroNode.classList.remove('trailer-on');
    }
  }
  function maybeTrailer(hero) {
    stopTrailer();
    var s = AZ.store.settings();
    if (!s.heroTrailer || !hero.jfId || !AZ.jf || !AZ.jf.localTrailers) return;
    if (window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    trailerFor = hero.jfId;
    AZ.jf.localTrailers(hero.jfId).then(function (list) {
      if (!list || !list.length || trailerFor !== hero.jfId || !heroNode || !document.contains(heroNode)) return;
      var v = $('.hero-trailer', heroNode);
      if (!v) return;
      trailerTimer = setTimeout(function () {
        if (trailerFor !== hero.jfId || !heroNode || !document.contains(heroNode) || AZ.player.isOpen()) return;
        v.src = AZ.jf.streamUrl(list[0].Id);
        v.onerror = function () { v.classList.remove('on'); if (heroNode) heroNode.classList.remove('trailer-on'); };
        v.load();
        var p = v.play();
        if (p && p.catch) p.catch(function () { });
        v.classList.add('on');
        heroNode.classList.add('trailer-on');
      }, 2500);
    }).catch(function () { });
  }
  /* Live hero: append "الآن: X • التالي: Y" from the EPG when the provider
     has one; silently does nothing when it does not. */
  function enrichLiveHero(content, hero) {
    var acc = hero.ch && hero.ch.src ? accountById(hero.ch.src) : null;
    if (!acc || !AZ.epg) return;
    AZ.epg.nowNext(acc, hero.ch).then(function (r) {
      if (!r.now && !r.next) return;
      var meta = $('.hero-meta', content);
      if (!meta || !document.contains(content)) return;
      var parts = [];
      if (r.now) parts.push('الآن: ' + r.now.title);
      if (r.next) parts.push('التالي: ' + r.next.title + ' ' + AZ.fmtClock(r.next.start));
      meta.textContent = (hero.sub ? hero.sub + '  •  ' : '') + parts.join('  •  ');
    }).catch(function () { });
  }
  /* Rotate the hero between the first candidates (carousel mode only). */
  function rotateHero() {
    if (!heroHost || heroCands.length < 2 || !document.contains(heroHost)) return;
    heroIdx = (heroIdx + 1) % heroCands.length;
    var wasHeroFocus = heroNode && heroNode.contains(document.activeElement);
    heroHost.innerHTML = '';
    heroNode = renderHero(heroCands[heroIdx]);
    heroHost.appendChild(heroNode);
    heroImage = heroCands[heroIdx].image; heroPalette = heroCands[heroIdx].palette;
    maybeTrailer(heroCands[heroIdx]);
    if (wasHeroFocus) { var pb = $('.hero-play', heroNode); if (pb) AZ.nav.focus(pb); }
  }
  /* Swap the hero backdrop (image loads first, so there is never a black frame;
     the palette placeholder stays visible until it arrives). */
  function setHeroBackdrop(url) {
    if (!heroNode || !document.contains(heroNode)) return;
    if (!AZ.store.settings().heroBg) return;
    var bg = $('.hero-bg', heroNode);
    if (!bg) return;
    if (!url) { bg.style.backgroundImage = ''; return; }
    var probe = new Image();
    probe.onload = function () { if (document.contains(heroNode)) bg.style.backgroundImage = cssUrl(url); };
    probe.src = url;
  }
  function heroImageFor(node) {
    if (!node || !node.classList || !node.classList.contains('card')) return null;
    var img = $('.img', node);
    if (!img || !img.style.backgroundImage) return null;
    var m = /url\("?(.*?)"?\)/.exec(img.style.backgroundImage);
    return m ? m[1] : null;
  }
  function renderHero(hero) {
    var s = AZ.store.settings();
    var node = el('section.hero' + (s.heroBg ? '' : '.no-bg') + (s.heroMotion ? '.kb' : ''));
    node.style.setProperty('--hero-dim', (s.heroDim / 100).toFixed(2));
    var bg = el('div.hero-bg.ph');
    bg.style.backgroundColor = hero.palette[0];
    node.appendChild(bg);
    /* Phase 4: muted trailer layer (Jellyfin local trailers only). It sits
       above the photo and fades in when a trailer starts; the photo stays
       as the fallback underneath. */
    node.appendChild(el('video.hero-trailer', { muted: true, loop: true, playsinline: true, preload: 'none' }));
    node.appendChild(el('div.scrim-dim'));
    node.appendChild(el('div.scrim-side'));
    node.appendChild(el('div.scrim-bottom'));
    var content = el('div.hero-content');
    if (hero.live) content.appendChild(el('div.hero-badge', null, [el('span.dot'), 'مباشر الآن']));
    else if (hero.progress) content.appendChild(el('div.hero-badge.resume', { text: 'متابعة المشاهدة' }));
    content.appendChild(el('h1.hero-title', { text: hero.title }));
    if (hero.sub) content.appendChild(el('div.hero-meta', { text: hero.sub }));
    if (s.heroDesc && hero.plot) content.appendChild(el('p.hero-plot', { text: hero.plot }));
    var actions = el('div.hero-actions');
    var playBtn;
    if (hero.live) {
      playBtn = el('div.btn.primary.f.hero-play', { tabindex: -1, text: '▶ مشاهدة الآن', onclick: function () { hero.play(0); } });
      actions.appendChild(playBtn);
    } else if (hero.pos > 30) {
      playBtn = el('div.btn.primary.f.hero-play', { tabindex: -1, text: '▶ استئناف من ' + AZ.fmtTime(hero.pos), onclick: function () { hero.play(hero.pos); } });
      actions.appendChild(playBtn);
      actions.appendChild(el('div.btn.f', { tabindex: -1, text: 'من البداية', onclick: function () { hero.play(0); } }));
    } else {
      playBtn = el('div.btn.primary.f.hero-play', { tabindex: -1, text: '▶ تشغيل', onclick: function () { hero.play(0); } });
      actions.appendChild(playBtn);
    }
    content.appendChild(actions);
    if (!hero.live && hero.progress) {
      var pct = Math.round(hero.progress * 100);
      var rem = hero.dur ? hero.dur - hero.pos : 0;
      content.appendChild(el('div.hero-prog', null, [
        el('div.bar', null, el('i', { style: { width: pct + '%' } })),
        el('div.lbl', { text: 'شاهدت ' + pct + '٪' + (rem > 0 ? '  •  متبقٍ ' + AZ.fmtTime(rem) : '') })
      ]));
    }
    node.appendChild(content);
    if (s.heroBg && hero.image) setHeroBackdrop(hero.image);
    if (hero.live) enrichLiveHero(content, hero);
    return node;
  }
  function build(focusHero) {
    stopTrailer();
    heroNode = null; heroImage = ''; heroPalette = null; heroCands = []; heroIdx = 0;
    clearTimeout(focusTimer);
    if (heroTimer) { clearInterval(heroTimer); heroTimer = null; }
    var scroll = clear(root).appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
    var any = false;
    heroHost = el('div');
    scroll.appendChild(heroHost);
    /* Rows editor entry (Phase 3) + Sports Mode entry (2026-12-09): the
       mode opens as a pushed screen (AZ.ui.push), not a tab — the tabs,
       their order and the start-tab logic stay untouched. */
    scroll.appendChild(el('div', { style: { textAlign: 'left', margin: '0 .6rem 1rem' } }, [
      el('div.btn.f', { tabindex: -1, text: '⚙ تخصيص صفوف الرئيسية', onclick: function () { AZ.ui.push(AZ.screens.homeRows()); } }),
      el('div.btn.primary.f', { tabindex: -1, text: '⚽ وضع الرياضة', onclick: function () { AZ.ui.push(AZ.screens.sports()); } })
    ]));

    var recent = AZ.store.recent().slice(0, 20);
    var favs = AZ.store.favs(), favList = Object.keys(favs).map(function (k) { return favs[k]; });
    var s = AZ.store.settings();
    heroCands = recent.slice(0, 5).map(function (e) { return heroFromRecent(e, build); });
    if (!heroCands.length && favList.length) heroCands = [heroFromChannel(favList[0], favList, 0)];
    var hero = heroCands.length ? heroCands[0] : null;
    if (hero) {
      heroNode = renderHero(hero);
      heroHost.appendChild(heroNode);
      heroImage = hero.image; heroPalette = hero.palette;
      maybeTrailer(hero);
      any = true;
      /* The Play button is the default focus when the home screen is first
         rendered. onResume (pop) and the player's onClose deliberately pass
         no flag, so they keep the restored focus instead of stealing it. */
      if (focusHero) {
        var pb = $('.hero-play', heroNode);
        if (pb) setTimeout(function () { if (document.contains(pb)) AZ.nav.focus(pb); }, 0);
      }
      /* Carousel mode: rotate the hero every 10 s (stops when the screen
         is rebuilt or left). Fixed mode keeps the first hero; focus mode
         keeps it too and only swaps the backdrop with focus (below). */
      if (s.heroStyle === 'carousel' && heroCands.length > 1) {
        heroTimer = setInterval(rotateHero, 10000);
      }
    }

    /* Focusing a poster below swaps the hero backdrop (debounced, like the
       Apple TV app); focusing the hero itself restores its own backdrop.
       Fixed mode keeps one hero, so the backdrop never follows focus. */
    scroll.addEventListener('azfocus', function (e) {
      if (!heroNode) return;
      var t = e.target;
      if (t.closest && t.closest('.hero')) { setHeroBackdrop(heroImage); return; }
      if (AZ.store.settings().heroStyle === 'fixed') return;
      clearTimeout(focusTimer);
      focusTimer = setTimeout(function () {
        if (!document.contains(scroll)) return;
        var url = heroImageFor(t);
        if (url) setHeroBackdrop(url);
      }, 220);
    });

    var layout = homeMergedLayout([]);
    function rowById(id, title) {
      if (id === 'continue') {
        var cont = recent.map(function (e) {
          return AZ.ui.poster({ name: e.title + (e.sub ? ' — ' + e.sub : ''), poster: e.poster, progress: e.dur ? e.pos / e.dur : 0 },
            function () { playEntry(e, false, build); });
        });
        return AZ.ui.row(title, cont);
      }
      if (id === 'favs') {
        var favNodes = favList.map(function (ch, i) { return AZ.ui.channelTile(ch, function () { AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: favList, index: i }); }); });
        return AZ.ui.row(title, favNodes);
      }
      return null;
    }
    layout.forEach(function (row) {
      if (!row.visible || row.id === 'jf' || row.id.indexOf('group:') === 0) return;
      var r = rowById(row.id, row.title);
      if (r) { scroll.appendChild(r); any = true; }
    });

    /* Channel-group rows (from the layout) arrive with the channel list. */
    var groupHolder = el('div');
    scroll.appendChild(groupHolder);
    var groupRows = layout.filter(function (r) { return r.visible && r.id.indexOf('group:') === 0; });
    if (groupRows.length) {
      AZ.channels.load().then(function (d) {
        if (!document.contains(groupHolder)) return;
        groupRows.forEach(function (row) {
          var gname = row.id.slice(6);
          var list = d.channels.filter(function (c) { return c.group === gname; }).slice(0, 30);
          var nodes = list.map(function (ch, i) { return AZ.ui.channelTile(ch, function () { AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: list, index: i }); }); });
          var r = AZ.ui.row(row.title, nodes);
          if (r) groupHolder.appendChild(r);
        });
      }).catch(function () { });
    }

    if (AZ.store.jellyfin()) {
      var holder = el('div');
      scroll.appendChild(holder);
      var jfRow = layout.filter(function (r) { return r.id === 'jf'; })[0];
      var jfVisible = !jfRow || jfRow.visible;
      function renderJfRow(items) {
        clear(holder);
        if (!jfVisible) return;
        var r = AZ.ui.row('متابعة من ' + (AZ.store.jellyfin().name || 'Jellyfin'), items.map(function (it) { return jfCard(it, true); }));
        if (r) holder.appendChild(r);
      }
      /* Cache-first: show the last resume list instantly, then refresh. */
      var cached = AZ.store.jfResumeCache();
      if (cached && cached.items && cached.items.length && Date.now() - cached.at < 6 * 3600000) {
        try { renderJfRow(cached.items); } catch (e) { }
      }
      AZ.jf.resume().then(function (items) {
        var ids = (items || []).map(function (it) { return it.Id; }).join(',');
        var oldIds = cached && cached.items ? cached.items.map(function (it) { return it.Id; }).join(',') : '';
        AZ.store.saveJfResumeCache({ at: Date.now(), items: items || [] });
        if (ids !== oldIds) renderJfRow(items || []);
        /* No local "continue" item: promote the first Jellyfin resume item to
           hero (without stealing focus — the user may already be browsing). */
        if (!heroNode && items && items.length) {
          var h = heroFromJellyfin(items[0], build);
          heroCands = [h];
          heroNode = renderHero(h);
          heroHost.appendChild(heroNode);
          heroImage = h.image; heroPalette = h.palette;
          maybeTrailer(h);
        }
      }).catch(function () { });
      any = true;
    }

    if (!any) {
      scroll.appendChild(el('h1', { text: 'أهلاً بك في AZ TV' }));
      if (!hasIptv()) scroll.appendChild(noSetup('ابدأ بإضافة اشتراك IPTV (Xtream Codes أو رابط M3U) أو سيرفر Jellyfin من الإعدادات.'));
      else scroll.appendChild(el('div.empty', { text: 'اختر القنوات أو الأفلام من الأعلى. ما تشاهده وقنواتك المفضلة ستظهر هنا.' }));
    }
  }
  return {
    render: function (n) { root = n; build(true); },
    onResume: function () { build(false); },
    destroy: function () { stopTrailer(); if (heroTimer) { clearInterval(heroTimer); heroTimer = null; } clearTimeout(focusTimer); }
  };
};

/* ---------------- EPG guide (Phase 3; redesigned Phase 8) ----------------
   Now/Next per channel from Xtream get_short_epg, falling back to the
   provider's xmltv.php. Loads in batches of 4 channels; a channel with no
   guide simply shows "لا يوجد دليل". Search reads titles AND descriptions.
   Redesign: one calm horizontal group row (one red active pill), one row
   per channel showing only NOW and NEXT — big type, generous spacing, red
   used only for the "الآن" tag and its progress bar. No fake data: every
   programme shown comes from the real EPG, and when a whole group has
   none, an explicit empty state says so instead of a silent blank. */
AZ.screens.epg = function () {
  var root, data, loaded = {};   // channel id -> {now, next, items}
  var searchTerm = '', currentGroup = '__all', loadDone = false;
  function playProg(ch, prog) {
    var acc = accountById(ch.src);
    if (!acc) { AZ.toast('الاشتراك الخاص بهذا البرنامج غير موجود'); return; }
    var now = Date.now();
    if (prog && prog.start.getTime() <= now && prog.stop.getTime() > now) {
      AZ.player.play({ url: ch.url, title: ch.name, sub: prog.title, live: true, list: [ch], index: 0 });
    } else if (prog && prog.stop.getTime() <= now) {
      /* Catch-up: play the archive from the programme's start (Xtream
         ?start= convention). Providers without an archive play live instead. */
      AZ.toast('جارِ تشغيل البرنامج من البداية… (إن كان مزودك يحتفظ بالأرشيف)');
      AZ.player.play({ url: AZ.epg.catchupUrl(acc, ch, prog.start), title: ch.name, sub: prog.title + ' — من البداية',
        live: false, startAt: 0, progress: null });
    } else if (prog) {
      AZ.toast('يبدأ ' + prog.title + ' في ' + AZ.fmtClock(prog.start));
    }
  }
  function progCard(ch, prog, isNow) {
    var now = Date.now();
    var time = AZ.fmtClock(prog.start) + ' – ' + AZ.fmtClock(prog.stop);
    var kids = [
      el('div.epg-tag' + (isNow ? '.now' : '.next'), { text: isNow ? '● الآن' : 'التالي' }),
      el('div.epg-time', { text: time }),
      el('div.epg-title', { text: prog.title || 'برنامج' })
    ];
    if (prog.desc) kids.push(el('div.epg-desc', { text: prog.desc }));
    if (isNow) {
      /* Elapsed fraction of the live programme — real times from the EPG. */
      var span = prog.stop.getTime() - prog.start.getTime();
      var pct = span > 0 ? Math.max(0, Math.min(100, (now - prog.start.getTime()) / span * 100)) : 0;
      kids.push(el('div.epg-progress', [el('i', { style: { width: pct.toFixed(0) + '%' } })]));
    }
    return el('div.epg-prog f' + (isNow ? '.now' : '.next'), { tabindex: -1, 'data-epg': 'p:' + ch.id + ':' + prog.start.getTime(), onclick: function () { playProg(ch, prog); } }, kids);
  }
  function channelRow(ch) {
    var row = el('div.epg-row');
    var cell = el('div.epg-ch f', { tabindex: -1, 'data-epg': 'ch:' + ch.id, onclick: function () {
      AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: [ch], index: 0 });
    } });
    if (ch.logo) {
      var img = el('img.epg-ch-logo', { src: ch.logo, alt: '' });
      img.addEventListener('error', function () { img.style.display = 'none'; });
      cell.appendChild(img);
    }
    cell.appendChild(el('div.epg-ch-name', { text: ch.name }));
    if (ch.group) cell.appendChild(el('div.epg-ch-group', { text: ch.group }));
    row.appendChild(cell);
    var body = row.appendChild(el('div.epg-body'));
    var g = loaded[ch.id];
    if (!g) { body.appendChild(el('div.epg-note', { text: 'جارِ تحميل الدليل…' })); return row; }
    if (!g.items.length) { body.appendChild(el('div.epg-note', { text: 'لا يوجد دليل لهذه القناة' })); return row; }
    var now = Date.now(), term = searchTerm, cards = [];
    if (term) {
      /* Searching: show the matching programmes (up to 3), each tagged
         الآن / التالي by its real times. */
      g.items.filter(function (p) {
        return (p.title + ' ' + (p.desc || '')).toLowerCase().indexOf(term) >= 0;
      }).slice(0, 3).forEach(function (p) {
        cards.push(progCard(ch, p, p.start.getTime() <= now && p.stop.getTime() > now));
      });
      if (!cards.length) { body.appendChild(el('div.epg-note', { text: 'لا توجد برامج تطابق البحث' })); return row; }
    } else {
      /* Calm default: only NOW and NEXT — no wall of four small cards. */
      var cur = null, nxt = null;
      g.items.forEach(function (p) {
        if (p.start.getTime() <= now && p.stop.getTime() > now) cur = p;
        else if (p.start.getTime() > now && !nxt) nxt = p;
      });
      if (cur) cards.push(progCard(ch, cur, true));
      if (nxt) cards.push(progCard(ch, nxt, false));
      if (!cards.length) { body.appendChild(el('div.epg-note', { text: 'لا يوجد برنامج الآن' })); return row; }
    }
    cards.forEach(function (c) { body.appendChild(c); });
    return row;
  }
  function renderList() {
    var wrap = $('.epg-list', root);
    if (!wrap) return;
    /* Keep the user's focus across background batch reloads. */
    var ae = document.activeElement;
    var focusKey = ae && ae.getAttribute ? ae.getAttribute('data-epg') : null;
    clear(wrap);
    var list = currentGroup === '__all' ? data.channels : data.channels.filter(function (c) { return c.group === currentGroup; });
    var shown = list.slice(0, 24);
    /* Explicit empty state: the whole group really has no guide data.
       loadDone is only set once every batch finished, so this never
       flashes while loading — and never while searching. */
    if (loadDone && !searchTerm && shown.length) {
      var anyGuide = shown.some(function (ch) { var g = loaded[ch.id]; return g && g.items.length; });
      if (!anyGuide) wrap.appendChild(el('div.epg-empty', [
        el('div.epg-empty-t', { text: 'لا توجد بيانات دليل لهذه القنوات' }),
        el('div.epg-empty-s', { text: 'قد لا يوفّر مزوّدك دليل برامج لهذه المجموعة — جرّب مجموعة أخرى.' })
      ]));
    }
    shown.forEach(function (ch) { wrap.appendChild(channelRow(ch)); });
    if (!shown.length) wrap.appendChild(AZ.ui.empty('لا توجد قنوات في هذه المجموعة.'));
    if (list.length > shown.length) wrap.appendChild(el('div.muted', { style: { fontSize: '2rem', padding: '2rem' }, text: 'يُعرض أول 24 قناة من ' + list.length + ' — استخدم البحث لتضييق النتائج.' }));
    if (focusKey) {
      var back = wrap.querySelector('[data-epg="' + focusKey.replace(/"/g, '') + '"]');
      if (back) AZ.nav.focus(back);
    }
  }
  function loadBatch(channels, i) {
    if (i >= channels.length) {
      if (document.contains(root)) { loadDone = true; renderList(); }
      return;
    }
    if (!document.contains(root)) return;
    var batch = channels.slice(i, i + 4);
    Promise.all(batch.map(function (ch) {
      var acc = accountById(ch.src);
      if (!acc) return Promise.resolve({ ch: ch, r: { now: null, next: null, items: [] } });
      return AZ.epg.nowNext(acc, ch).then(function (r) { return { ch: ch, r: r }; })
        .catch(function () { return { ch: ch, r: { now: null, next: null, items: [] } }; });
    })).then(function (results) {
      if (!document.contains(root)) return;
      results.forEach(function (x) { loaded[x.ch.id] = x.r; });
      renderList();
      loadBatch(channels, i + 4);
    });
  }
  function build(refocusChip) {
    clear(root);
    loadDone = false;
    var scroll = root.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
    scroll.appendChild(el('h1', { text: 'دليل البرامج' }));
    var f = AZ.ui.field('ابحث في عناوين البرامج وأوصافها', '', { placeholder: 'اكتب كلمة…', onEnter: function (v) { searchTerm = v.trim().toLowerCase(); renderList(); } });
    f.input.addEventListener('input', function () {
      clearTimeout(f._t);
      f._t = setTimeout(function () { searchTerm = f.input.value.trim().toLowerCase(); renderList(); }, 600);
    });
    scroll.appendChild(f.node);
    /* One calm horizontal row of groups — a single scrollable line, never
       a wrapping wall of pills. Only the active pill is red; the rest are
       quiet outlines with a small channel count. */
    var counts = {};
    data.channels.forEach(function (c) { counts[c.group] = (counts[c.group] || 0) + 1; });
    var cats = scroll.appendChild(el('div.epg-groups'));
    [{ id: '__all', name: 'كل القنوات', count: data.channels.length }].concat(data.groups.map(function (g) { return { id: g, name: g, count: counts[g] || 0 }; })).forEach(function (c) {
      var chip = el('div.epg-chip f' + (currentGroup === c.id ? '.on' : ''), { tabindex: -1, onclick: function () {
        currentGroup = c.id; build(true);
      } }, [el('span', { text: c.name }), el('span.epg-chip-n', { text: String(c.count) })]);
      cats.appendChild(chip);
    });
    scroll.appendChild(el('div.epg-list'));
    renderList();
    var list = currentGroup === '__all' ? data.channels : data.channels.filter(function (c) { return c.group === currentGroup; });
    loadBatch(list.slice(0, 24), 0);
    if (refocusChip) { var on = cats.querySelector('.epg-chip.on'); if (on) AZ.nav.focus(on); }
  }
  return {
    render: function (n) {
      root = n;
      if (!hasIptv()) { n.appendChild(noSetup('دليل البرامج يحتاج اشتراك قنوات.')); return; }
      n.appendChild(AZ.ui.loading('جارِ تحميل القنوات…'));
      AZ.channels.load().then(function (d) { data = d; build(); })
        .catch(function (e) { clear(root).appendChild(AZ.ui.empty(AZ.errorText(e))); });
    }
  };
};

/* ---------------- Live channels ---------------- */
AZ.screens.channels = function () {
  var root, data, current = null, favMode = false, catTimer, dualPick = null, dualMode = false, lastPlayed = null;
  var mvMode = false, mvSel = [];   /* Phase 3 multiview: up to 4 picked channels; Phase 4: capped by safeMvCount() */
  function mvMax() { return (AZ.player.safeMvCount ? AZ.player.safeMvCount().max : 4); }
  function mvLabel() {
    var b = $('.mv-btn', root);
    if (b) b.textContent = mvMode ? ('✕ إلغاء العرض المتعدد' + (mvSel.length ? ' (' + mvSel.length + '/' + mvMax() + ')' : '')) : '▦ عرض متعدد';
    var s = $('.mv-start', root);
    if (s) s.style.display = mvMode && mvSel.length >= 2 ? '' : 'none';
  }
  function catList() {
    var favs = AZ.store.favs(), n = Object.keys(favs).length;
    var cats = [];
    if (n) cats.push({ id: '__fav', name: '★ المفضلة', count: n });
    cats.push({ id: '__all', name: 'كل القنوات', count: data.channels.length });
    var counts = {};
    data.channels.forEach(function (c) { counts[c.group] = (counts[c.group] || 0) + 1; });
    data.groups.forEach(function (g) { if (counts[g]) cats.push({ id: g, name: g, count: counts[g] }); });
    return cats;
  }
  function channelsFor(id) {
    if (id === '__fav') { var f = AZ.store.favs(); return Object.keys(f).map(function (k) { return f[k]; }); }
    if (id === '__all') return data.channels;
    return data.channels.filter(function (c) { return c.group === id; });
  }
  /* صف «آخر القنوات اللي شفتها»: آخر 10 قنوات شُغّلت فعلاً (من
     AZ.store.recentChannels). التشغيل منه يحدّث lastChannel أيضاً لتعود
     الشاشة لنفس القناة بعد إعادة البناء، مثل بطاقات الشبكة. */
  function recentRow() {
    var box = el('div');
    box.appendChild(el('div.grid-title', { text: 'آخر القنوات اللي شفتها' }));
    var rec = AZ.store.recentChannels();
    if (!rec.length) {
      box.appendChild(el('div.empty', { text: 'لم تشاهد أي قناة بعد — القنوات التي تشغّلها ستظهر هنا.' }));
      return box;
    }
    var row = box.appendChild(el('div.row.sx'));
    rec.forEach(function (ch, i) {
      row.appendChild(AZ.ui.channelTile(ch, function () {
        AZ.store.set('lastChannel', { group: ch.group || (current && current.id) || '__all', id: ch.id });
        AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: rec, index: i });
      }));
    });
    return box;
  }
  function showGrid(cat) {
    current = cat;
    var wrap = clear($('.grid-wrap', root));
    wrap.scrollTop = 0;
    $all('.gcard', root).forEach(function (n) { n.classList.toggle('on', n.getAttribute('data-id') === cat.id); });
    /* 2026-12-08 — صف «آخر القنوات اللي شفتها» أعلى الشبكة: بيانات حقيقية
       فقط من AZ.store.recentChannels (يُسجَّل عند كل تشغيل قناة في
       player.play)؛ وحالة فارغة صريحة عند غياب السجل — لا بيانات وهمية. */
    wrap.appendChild(recentRow());
    var list = channelsFor(cat.id);
    wrap.appendChild(el('div.grid-title', { text: cat.name + (favMode ? '  —  اضغط على قناة لإضافتها أو إزالتها من المفضلة' : '') }));
    if (!list.length) { wrap.appendChild(AZ.ui.empty('لا توجد قنوات هنا.')); return null; }
    var grid = wrap.appendChild(el('div.grid'));
    return AZ.ui.grid(grid, list, function (ch, i) {
      return AZ.ui.channelTile(ch, function () {
        if (mvMode) {
          var at = mvSel.indexOf(ch);
          if (at >= 0) { mvSel.splice(at, 1); this.classList.remove('mv-sel'); }
          else if (mvSel.length >= mvMax()) { AZ.toast('هذا الجهاز يعرض ' + mvMax() + ' قنوات معاً بأمان'); return; }
          else { mvSel.push(ch); this.classList.add('mv-sel'); }
          mvLabel();
          return;
        }
        if (dualMode) {
          if (!dualPick) { dualPick = ch; this.classList.add('dual-pick'); AZ.toast('🖼 الصورة: ' + ch.name + ' — الآن اختر قناة الصوت', 5000); return; }
          if (dualPick.id === ch.id) { AZ.toast('اختر قناة مختلفة للصوت'); return; }
          var pic = dualPick; dualPick = null; dualMode = false;
          $all('.ch.dual-pick', root).forEach(function (n) { n.classList.remove('dual-pick'); });
          var b = $('.dual-btn', root); if (b) b.textContent = '🔀 وضع القناتين';
          AZ.player.dual(pic, ch, {});
          return;
        }
        if (favMode) {
          var on = AZ.store.toggleFav(ch);
          AZ.toast(on ? 'أضيفت إلى المفضلة ★' : 'أزيلت من المفضلة');
          var tile = this, star = $('.star', tile);
          if (on && !star) tile.appendChild(el('div.star', { text: '★' })); else if (!on && star) tile.removeChild(star);
          return;
        }
        /* Last-played marker: the tile keeps a small muted "▶ تُشغَّل" badge
           (CSS .playing) so it is never confused with the red focus ring.
           Also remember {group, id} so a rebuilt channels screen reopens
           the same group and focuses the same channel (see build()). */
        lastPlayed = ch.id;
        $all('.ch.playing', root).forEach(function (n) { n.classList.remove('playing'); });
        this.classList.add('playing');
        AZ.store.set('lastChannel', { group: current.id, id: ch.id });
        AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: list, index: i });
      }, { playing: lastPlayed === ch.id });
    });
  }
  function build() {
    clear(root);
    var split = root.appendChild(el('div.split'));
    var cats = split.appendChild(el('div.cats.sy.groups', { 'data-region': 'cats' }));
    split.appendChild(el('div.grid-wrap.sy', { 'data-region': 'content' }));
    /* Sidebar sections: tools first, then the groups — the old sidebar mixed
       six action rows and the group list with identical styling, which is
       what made the left column look messy. */
    cats.appendChild(el('div.cats-h', { text: 'أدوات' }));
    cats.appendChild(el('div.cat.f.act', { tabindex: -1, text: favMode ? '✓ إنهاء تعديل المفضلة' : '☆ تعديل المفضلة', onclick: function () {
      favMode = !favMode; this.textContent = favMode ? '✓ إنهاء تعديل المفضلة' : '☆ تعديل المفضلة'; if (current) showGrid(current);
    } }));
    cats.appendChild(el('div.cat.f.act.dual-btn', { tabindex: -1, text: dualMode ? '✕ إلغاء وضع القناتين' : '🔀 وضع القناتين', onclick: function () {
      dualMode = !dualMode; dualPick = null;
      $all('.ch.dual-pick', root).forEach(function (n) { n.classList.remove('dual-pick'); });
      this.textContent = dualMode ? '✕ إلغاء وضع القناتين' : '🔀 وضع القناتين';
      if (dualMode) AZ.toast('اختر قناة الصورة أولاً، ثم قناة الصوت', 5000);
    } }));
    /* Phase 7 — saved Dual Audio combos: replay a favourite picture+sound
       pair in one tap, or delete it. (On Android the pair opens in the
       native DualActivity; the web panel/picker are web-player only.) */
    cats.appendChild(el('div.cat.f.act', { tabindex: -1, text: '🔊 تركيبات الصوت المحفوظة', onclick: function () { showDualCombos(); } }));
    function showDualCombos() {
      var list = AZ.store.dualCombos();
      AZ.ui.modal(function (box, close) {
        box.appendChild(el('h2', { text: '🔊 تركيبات الصوت المحفوظة' }));
        if (!list.length) {
          box.appendChild(el('p.muted', { text: 'لا توجد تركيبات محفوظة بعد — أثناء تشغيل قناتين اضغط الزر الأصفر ثم «حفظ هذه التركيبة».' }));
          return;
        }
        list.forEach(function (c) {
          box.appendChild(el('div.item-line.f', { tabindex: -1, onclick: function () { close(); AZ.player.dual(c.video, c.audio, {}); } }, [
            el('span', { text: '▶ ' + c.name }),
            el('span.muted', { style: { marginInlineStart: '1.2rem', fontSize: '1.6rem' }, text: '🖼 ' + c.video.name + '  •  🔊 ' + c.audio.name })
          ]));
          box.appendChild(el('div.btn.f', { tabindex: -1, text: '🗑 حذف «' + c.name + '»', onclick: function () { AZ.store.removeDualCombo(c.id); close(); showDualCombos(); } }));
        });
      });
    }
    cats.appendChild(el('div.cat.f.act.mv-btn', { tabindex: -1, text: '▦ عرض متعدد', onclick: function () {
      mvMode = !mvMode;
      if (!mvMode) { mvSel = []; $all('.ch.mv-sel', root).forEach(function (n) { n.classList.remove('mv-sel'); }); }
      if (mvMode) AZ.toast('اختر حتى ' + mvMax() + ' قنوات، ثم اضغط «ابدأ العرض المتعدد»', 5000);
      mvLabel();
    } }));
    cats.appendChild(el('div.cat.f.act.mv-start', { tabindex: -1, text: '▶ ابدأ العرض المتعدد', onclick: function () {
      if (mvSel.length < 2) { AZ.toast('اختر قناتين على الأقل'); return; }
      var sel = mvSel.slice();
      mvMode = false; mvSel = []; mvLabel();
      AZ.player.multi(sel);
    } }));
    cats.appendChild(el('div.cat.f.act', { tabindex: -1, text: '📺 دليل البرامج', onclick: function () { AZ.ui.push(AZ.screens.epg()); } }));
    /* 2026-12-08 — المجموعات شبكة بطاقات كبيرة بدل الشريط الرفيع: نفس حجم
       وشكل بطاقات نتائج البحث في قسم «القنوات» (بطاقة .ch من
       AZ.ui.groupCard: شعار دائري واسم تحته وعدد القنوات). أدوات الشريط
       تبقى صفوفاً كما هي؛ وشبكة المجموعات فقط هي التي تغيّرت. منطق التنقل
       لم يُمس: النزول يمشي في المجموعات، ويسار يدخل الشبكة، والتحويم
       420ms يحمّل شبكة المجموعة تلقائياً. */
    cats.appendChild(el('div.cats-h', { text: 'المجموعات' }));
    var list = catList();
    var ggrid = cats.appendChild(el('div.groups-grid'));
    list.forEach(function (c) {
      var n = AZ.ui.groupCard(c.name, c.count, function () { showGrid(c); AZ.nav.first($('.grid-wrap', root)); },
        { id: c.id, icon: c.id === '__fav' ? '★' : (c.id === '__all' ? '▦' : null) });
      n.addEventListener('azfocus', function () { clearTimeout(catTimer); if (!current || current.id !== c.id) catTimer = setTimeout(function () { if (document.activeElement === n) showGrid(c); }, 420); });
      ggrid.appendChild(n);
    });
    if (data.errors.length) cats.appendChild(el('div.muted', { style: { fontSize: '1.9rem', padding: '1rem 2rem' }, text: data.errors.join('\n') }));
    var start = current || list[0];
    for (var i = 0; i < list.length; i++) if (current && list[i].id === current.id) start = list[i];
    /* Return to the last-played channel: on a fresh build (a new screen
       instance — tab switch, resume), reopen the group the channel was
       played from instead of the first group. The saved state survives
       until another channel is played. A rebuild inside the same instance
       (current set, e.g. favourites refresh) keeps its group. */
    var saved = !current && AZ.store.get('lastChannel');
    if (saved && saved.group) {
      for (var j = 0; j < list.length; j++) if (list[j].id === saved.group) { start = list[j]; break; }
    }
    var gridApi = showGrid(start);
    mvLabel();
    AZ.nav.remember('cats', $('.gcard[data-id="' + String(start.id).replace(/"/g, '\\"') + '"]', root));
    /* Focus the saved channel's tile (rendering extra batches first when
       it sits beyond the first 60). When the channel is gone (subscription
       changed) fall back to the group's first tile; when the group is gone
       the start above already fell back to the first group. */
    if (saved && saved.group === start.id && gridApi) {
      var savedList = channelsFor(start.id), idx = -1;
      for (var k = 0; k < savedList.length; k++) if (savedList[k].id === saved.id) { idx = k; break; }
      if (idx >= 0) {
        gridApi.ensure(idx);
        var tile = $('.ch[data-i="' + idx + '"]', root);
        if (tile) AZ.nav.focus(tile);
      } else {
        var firstTile = $('.ch', root);
        if (firstTile) AZ.nav.focus(firstTile);
      }
    }
  }
  return {
    render: function (n) {
      root = n;
      if (!hasIptv()) { n.appendChild(noSetup('لم تتم إضافة أي اشتراك قنوات بعد.')); return; }
      n.appendChild(AZ.ui.loading('جارِ تحميل القنوات…'));
      AZ.channels.load().then(function (d) {
        data = d;
        if (!d.channels.length) { clear(root).appendChild(AZ.ui.empty(d.errors.length ? d.errors.join('\n') : 'لا توجد قنوات في الاشتراك.')); return; }
        build();
      }).catch(function (e) { clear(root).appendChild(AZ.ui.empty(AZ.errorText(e))); });
    },
    onResume: function () { if (data && current && current.id === '__fav') build(); }
  };
};

/* ---------------- Xtream movies / series ---------------- */
AZ.screens.vod = function (kind) {
  var root, acc, cats, current, catTimer, token = 0;
  function showCat(cat) {
    current = cat;
    var my = ++token;
    $all('.cat', root).forEach(function (n) { n.classList.toggle('on', n.getAttribute('data-id') === cat.id); });
    var wrap = clear($('.grid-wrap', root));
    wrap.scrollTop = 0;
    wrap.appendChild(el('div.grid-title', { text: cat.name }));
    wrap.appendChild(AZ.ui.loading());
    AZ.xtream.vodItems(acc, kind, cat.id).then(function (items) {
      if (my !== token) return;
      wrap.removeChild(wrap.lastChild);
      if (!items.length) { wrap.appendChild(AZ.ui.empty('لا يوجد محتوى في هذا التصنيف.')); return; }
      var grid = wrap.appendChild(el('div.grid'));
      AZ.ui.grid(grid, items, function (it) {
        var p = kind === 'movie' ? AZ.store.progressFor('x:' + acc.id + ':movie:' + it.id) : null;
        return AZ.ui.poster({ name: it.name, poster: it.poster, rating: it.rating, progress: p && p.dur ? p.pos / p.dur : 0 },
          function () { AZ.ui.push(kind === 'movie' ? AZ.screens.xMovie(acc, it) : AZ.screens.xSeries(acc, it)); });
      }, 48);
    }).catch(function (e) { if (my === token) { wrap.removeChild(wrap.lastChild); wrap.appendChild(AZ.ui.empty(AZ.errorText(e))); } });
  }
  function build() {
    clear(root);
    var split = root.appendChild(el('div.split'));
    var side = split.appendChild(el('div.cats.sy', { 'data-region': 'cats' }));
    split.appendChild(el('div.grid-wrap.sy', { 'data-region': 'content' }));
    var accounts = AZ.store.accounts();
    if (accounts.length > 1) {
      side.appendChild(el('div.cat.f', { tabindex: -1, text: '⇄ ' + (acc.name || acc.server), onclick: function () {
        var i = accounts.map(function (a) { return a.id; }).indexOf(acc.id);
        var next = accounts[(i + 1) % accounts.length];
        var s = AZ.store.settings(); s.vodAccount = next.id; AZ.store.saveSettings(s);
        load();
      } }));
    }
    if (!cats.length) { $('.grid-wrap', root).appendChild(AZ.ui.empty('لا توجد تصنيفات.')); return; }
    cats.forEach(function (c) {
      var n = el('div.cat.f', { tabindex: -1, 'data-id': c.id, text: c.name, onclick: function () { if (!current || current.id !== c.id) showCat(c); setTimeout(function () { AZ.nav.first($('.grid-wrap', root)); }, 50); } });
      n.addEventListener('azfocus', function () { clearTimeout(catTimer); if (!current || current.id !== c.id) catTimer = setTimeout(function () { if (document.activeElement === n) showCat(c); }, 450); });
      side.appendChild(n);
    });
    showCat(cats[0]);
  }
  function load() {
    var accounts = AZ.store.accounts();
    var want = AZ.store.settings().vodAccount;
    acc = accounts.filter(function (a) { return a.id === want; })[0] || accounts[0];
    clear(root).appendChild(AZ.ui.loading());
    AZ.xtream.vodCategories(acc, kind).then(function (c) { cats = c; current = null; build(); })
      .catch(function (e) { clear(root).appendChild(AZ.ui.empty(AZ.errorText(e))); });
  }
  return {
    render: function (n) {
      root = n;
      if (!AZ.store.accounts().length) { n.appendChild(noSetup('الأفلام والمسلسلات تحتاج اشتراك Xtream Codes. أضفه من الإعدادات.')); return; }
      load();
    }
  };
};

function detailsShell(root, info) {
  var d = root.appendChild(el('div.details'));
  var bd = d.appendChild(el('div.backdrop'));
  if (info.backdrop || info.poster) bd.style.backgroundImage = cssUrl(info.backdrop || info.poster);
  var inner = d.appendChild(el('div.inner.sy', { 'data-region': 'content' }));
  var poster = el('div.poster');
  if (info.poster) poster.style.backgroundImage = cssUrl(info.poster);
  var meta = el('div.det-meta', null, [el('h1', { text: info.title }), el('div.meta', { text: info.meta || '' })]);
  var buttons = el('div.chips.btns');
  meta.appendChild(buttons);
  meta.appendChild(el('p.plot', { text: info.plot || '' }));
  if (info.extra) meta.appendChild(el('p.muted', { style: { fontSize: '2rem' }, text: info.extra }));
  inner.appendChild(el('div.det-head', null, [poster, meta]));
  return { inner: inner, buttons: buttons, bd: bd, meta: meta, poster: poster };
}

/* ---------------- Xtream movie details ---------------- */
AZ.screens.xMovie = function (acc, it) {
  var root, shell, ext = it.ext, tmdb = null;
  var key = 'x:' + acc.id + ':movie:' + it.id;
  function buttons() {
    clear(shell.buttons);
    resumeButtons(AZ.store.progressFor(key), function (from) {
      AZ.player.play({ url: AZ.xtream.streamUrl(acc, 'movie', it.id, ext || 'mp4'), title: it.name, startAt: from,
        trakt: tmdb ? { movie: { ids: { tmdb: tmdb } } } : null, subs: AZ.subs.lookup(it.name, it.id, AZ.xtream.streamUrl(acc, 'movie', it.id, ext || 'mp4')),
        progress: { key: key, title: it.name, sub: '', poster: it.poster, open: { t: 'x', acc: acc.id, path: 'movie', id: it.id, ext: ext } },
        onClose: buttons });
    }).forEach(function (b) { shell.buttons.appendChild(b); });
  }
  return {
    render: function (n) {
      root = n;
      shell = detailsShell(n, { title: it.name, poster: it.poster, plot: it.plot, meta: [it.year, it.rating ? '★ ' + it.rating.toFixed(1) : ''].filter(Boolean).join('  •  ') });
      buttons();
      AZ.xtream.movieInfo(acc, it.id).then(function (info) {
        if (info.ext) ext = info.ext;
        if (info.tmdb) tmdb = info.tmdb;
        if (info.backdrop) shell.bd.style.backgroundImage = cssUrl(info.backdrop);
        $('.meta', shell.meta).textContent = [it.year || (info.released || '').slice(0, 4), info.genre, info.duration, it.rating ? '★ ' + it.rating.toFixed(1) : ''].filter(Boolean).join('  •  ');
        if (info.plot) $('.plot', shell.meta).textContent = info.plot;
        var extra = [info.director ? 'إخراج: ' + info.director : '', info.cast ? 'بطولة: ' + info.cast : ''].filter(Boolean).join('\n');
        if (extra) shell.meta.appendChild(el('p.muted', { style: { fontSize: '2rem', whiteSpace: 'pre-line' }, text: extra }));
      });
    }
  };
};

/* Season chips + episode list, shared by Xtream and Jellyfin series. */
function seasonsBlock(container, seasons, loadEpisodes, playEpisode, progressKey) {
  var chips = container.appendChild(el('div.chips'));
  var list = container.appendChild(el('div'));
  var token = 0;
  function show(s, chip) {
    $all('.chip', chips).forEach(function (c) { c.classList.toggle('on', c === chip); });
    var my = ++token;
    clear(list).appendChild(AZ.ui.loading());
    loadEpisodes(s).then(function (eps) {
      if (my !== token) return;
      clear(list);
      if (!eps.length) { list.appendChild(AZ.ui.empty('لا توجد حلقات.')); return; }
      eps.forEach(function (e) {
        var p = AZ.store.progressFor(progressKey(e));
        var th = el('div.th');
        if (e.image) th.style.backgroundImage = cssUrl(e.image);
        if (p && p.dur) th.appendChild(el('div.prog', null, el('i', { style: { width: Math.round(p.pos / p.dur * 100) + '%' } })));
        list.appendChild(el('div.ep.f', { tabindex: -1, onclick: function () { playEpisode(e, eps, p); } }, [th,
          el('div.tx', null, [el('div.a', { text: (e.num ? e.num + '. ' : '') + e.title }), el('div.b', { text: [e.duration, e.plot].filter(Boolean).join(' — ') })])]));
      });
    }).catch(function (err) { if (my === token) clear(list).appendChild(AZ.ui.empty(AZ.errorText(err))); });
  }
  seasons.forEach(function (s, i) {
    var chip = el('div.chip.f', { tabindex: -1, text: s.name, onclick: function () { show(s, chip); } });
    chip.addEventListener('azfocus', function () { if (!chip.classList.contains('on')) show(s, chip); });
    chips.appendChild(chip);
    if (i === 0) show(s, chip);
  });
  return { refresh: function () { var on = $('.chip.on', chips); if (on) on.click(); } };
}

/* ---------------- Xtream series details ---------------- */
AZ.screens.xSeries = function (acc, it) {
  var block;
  return {
    render: function (n) {
      var shell = detailsShell(n, { title: it.name, poster: it.poster, plot: it.plot, meta: [it.year, it.rating ? '★ ' + it.rating.toFixed(1) : ''].filter(Boolean).join('  •  ') });
      var body = shell.inner.appendChild(el('div'));
      body.appendChild(AZ.ui.loading());
      AZ.xtream.seriesInfo(acc, it.id).then(function (r) {
        clear(body);
        if (r.details.backdrop) shell.bd.style.backgroundImage = cssUrl(r.details.backdrop);
        if (r.details.plot) $('.plot', shell.meta).textContent = r.details.plot;
        if (r.details.genre) $('.meta', shell.meta).textContent = [it.year, r.details.genre, it.rating ? '★ ' + it.rating.toFixed(1) : ''].filter(Boolean).join('  •  ');
        if (!r.episodes.length) { body.appendChild(AZ.ui.empty('لا توجد حلقات.')); return; }
        var seasonNums = [];
        r.episodes.forEach(function (e) { if (seasonNums.indexOf(e.season) < 0) seasonNums.push(e.season); });
        var key = function (e) { return 'x:' + acc.id + ':series:' + e.id; };
        // "continue" button: the most recently watched episode of this series
        var last = null;
        r.episodes.forEach(function (e) { var p = AZ.store.progressFor(key(e)); if (p && (!last || p.at > last.p.at)) last = { e: e, p: p }; });
        function play(e, from) {
          var sub = 'م' + e.season + ' • ح' + e.num + ' — ' + e.title;
          AZ.player.play({ url: AZ.xtream.streamUrl(acc, 'series', e.id, e.ext), title: it.name, sub: sub, startAt: from,
            trakt: r.details.tmdb ? { show: { ids: { tmdb: r.details.tmdb } }, episode: { season: e.season, number: e.num } } : null,
            subs: AZ.subs.lookup(it.name + ' S' + (e.season < 10 ? '0' : '') + e.season + 'E' + (e.num < 10 ? '0' : '') + e.num, e.id, AZ.xtream.streamUrl(acc, 'series', e.id, e.ext)),
            progress: { key: key(e), title: it.name, sub: 'م' + e.season + ' ح' + e.num, poster: it.poster, open: { t: 'x', acc: acc.id, path: 'series', id: e.id, ext: e.ext } },
            onClose: function () { block.refresh(); } });
        }
        if (last) shell.buttons.appendChild(el('div.btn.primary.f', { tabindex: -1, text: '▶ متابعة م' + last.e.season + ' ح' + last.e.num, onclick: function () { play(last.e, last.p.pos); } }));
        block = seasonsBlock(body, seasonNums.map(function (s) { return { name: 'الموسم ' + s, n: s }; }),
          function (s) { return Promise.resolve(r.episodes.filter(function (e) { return e.season === s.n; })); },
          function (e, all, p) { play(e, p ? p.pos : 0); }, key);
        AZ.ui.ensureFocus(n);
      }).catch(function (e) { clear(body).appendChild(AZ.ui.empty(AZ.errorText(e))); });
    }
  };
};

/* ---------------- Jellyfin ---------------- */
function jfCard(it, wide) {
  var ud = it.UserData || {};
  var prog = ud.PlayedPercentage ? ud.PlayedPercentage / 100 : 0;
  var name = it.Type === 'Episode' ? (it.SeriesName || it.Name) : it.Name;
  var imgId = it.Type === 'Episode' && wide && it.SeriesId ? it.Id : it.Id;
  var poster = wide ? AZ.jf.image(imgId, it.Type === 'Episode' ? 'Primary' : 'Backdrop', 360) : AZ.jf.image(it.Id, 'Primary', 480);
  if (wide && it.Type !== 'Episode' && !(it.BackdropImageTags && it.BackdropImageTags.length)) poster = AZ.jf.image(it.Id, 'Primary', 360);
  return AZ.ui.poster({ name: name, poster: poster, rating: it.CommunityRating, progress: prog, wide: wide }, function () { AZ.ui.push(AZ.screens.jfItem(it)); });
}

AZ.screens.library = function () {
  return {
    render: function (n) {
      if (!AZ.store.jellyfin()) { n.appendChild(noSetup('أضف سيرفر Jellyfin من الإعدادات لعرض مكتبتك هنا.')); return; }
      var scroll = n.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
      scroll.appendChild(AZ.ui.loading());
      Promise.all([AZ.jf.views(), AZ.jf.resume().catch(function () { return []; })]).then(function (r) {
        clear(scroll);
        var views = r[0], resume = r[1];
        var rr = AZ.ui.row('متابعة المشاهدة', resume.map(function (it) { return jfCard(it, true); }));
        if (rr) scroll.appendChild(rr);
        views.forEach(function (v) {
          var holder = scroll.appendChild(el('div'));
          AZ.jf.latest(v).then(function (items) {
            var nodes = (items || []).map(function (it) { return jfCard(it, false); });
            nodes.push(el('div.card.f', { tabindex: -1, onclick: function () { AZ.ui.push(AZ.screens.jfView(v)); } },
              el('div.img', null, el('div.ph', { style: { background: '#e6332a', color: '#f2ebdb' }, text: 'عرض الكل ←' }))));
            holder.appendChild(AZ.ui.row(v.Name, nodes));
          }).catch(function () { });
        });
        if (!views.length) scroll.appendChild(AZ.ui.empty('لا توجد مكتبات فيديو على السيرفر.'));
      }).catch(function (e) { clear(scroll).appendChild(AZ.ui.empty(AZ.errorText(e))); });
    }
  };
};

AZ.screens.jfView = function (view) {
  return {
    render: function (n) {
      var wrap = n.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
      wrap.appendChild(el('h1', { text: view.Name }));
      var grid = wrap.appendChild(el('div.grid'));
      var start = 0, total = Infinity, busy = false;
      function more() {
        if (busy || start >= total) return;
        busy = true;
        AZ.jf.items(view, start, 120).then(function (r) {
          total = r.TotalRecordCount || 0;
          (r.Items || []).forEach(function (it) { var c = jfCard(it, false); c.setAttribute('data-i', start++); grid.appendChild(c); });
          busy = false;
          if (!total) wrap.appendChild(AZ.ui.empty('هذه المكتبة فارغة.'));
        }).catch(function (e) { busy = false; wrap.appendChild(AZ.ui.empty(AZ.errorText(e))); });
      }
      grid.addEventListener('azfocus', function (e) { if (Number(e.target.getAttribute('data-i')) > start - 20) more(); });
      more();
    }
  };
};

AZ.screens.jfItem = function (base) {
  var shell, block, item, seriesIds = null;
  function ids(p) {
    var o = {}; p = p || {};
    if (p.Imdb) o.imdb = p.Imdb;
    if (p.Tmdb) o.tmdb = parseInt(p.Tmdb, 10);
    return o.imdb || o.tmdb ? o : null;
  }
  function traktFor(it) {
    if (it.Type === 'Episode') {
      var s = ids(seriesIds);
      return s && it.ParentIndexNumber && it.IndexNumber ? { show: { ids: s }, episode: { season: it.ParentIndexNumber, number: it.IndexNumber } } : null;
    }
    var m = ids(it.ProviderIds);
    return m ? { movie: { ids: m } } : null;
  }
  function playItem(it, from, title, sub) {
    /* Phase 5 — play the original file untouched (direct), with the best
       audio track already chosen (Atmos first, then quality, then Arabic)
       via AudioStreamIndex, and the transcode stream as the fallback when
       the TV cannot play the original. The badge reports which one is
       actually playing. */
    var src = it.MediaSources && it.MediaSources[0] ? it.MediaSources[0] : null;
    var sum = src ? AZ.jf.streamSummary(src) : null;
    var audioIdx = sum && sum.audio ? sum.audio.index : null;
    var key = 'jf:' + it.Id;
    AZ.player.play({ url: AZ.jf.streamUrl(it.Id, src && src.Id, audioIdx), title: title, sub: sub, startAt: from, jfId: it.Id, trakt: traktFor(it),
      jfDirect: true, jfStreams: sum,
      alternates: src ? [AZ.jf.transcodeUrl(it.Id, src.Id, audioIdx)] : [],
      subs: AZ.subs ? AZ.subs.forJellyfin(it) : null,
      progress: { key: key, title: title, sub: sub, poster: AZ.jf.image(base.Type === 'Episode' ? (base.SeriesId || base.Id) : base.Id, 'Primary', 480), open: { t: 'jf', id: it.Id, source: src && src.Id } },
      onClose: function () { if (block) block.refresh(); else movieButtons(); } });
  }
  function startPos(it) {
    var local = AZ.store.progressFor('jf:' + it.Id);
    var ticks = it.UserData && it.UserData.PlaybackPositionTicks ? it.UserData.PlaybackPositionTicks / 1e7 : 0;
    return Math.max(local ? local.pos : 0, ticks);
  }
  function movieButtons() {
    clear(shell.buttons);
    var pos = startPos(item);
    resumeButtons(pos > 30 ? { pos: pos } : null, function (from) {
      var sub = item.Type === 'Episode' ? (item.SeriesName ? 'م' + (item.ParentIndexNumber || '') + ' ح' + (item.IndexNumber || '') + ' — ' + item.Name : '') : '';
      playItem(item, from, item.Type === 'Episode' ? (item.SeriesName || item.Name) : item.Name, sub);
    }).forEach(function (b) { shell.buttons.appendChild(b); });
  }
  return {
    render: function (n) {
      shell = detailsShell(n, { title: base.Type === 'Episode' ? (base.SeriesName || base.Name) : base.Name, poster: AZ.jf.image(base.Id, 'Primary', 600),
        backdrop: AZ.jf.image(base.Type === 'Episode' && base.SeriesId ? base.SeriesId : base.Id, 'Backdrop', 1080), plot: base.Overview || '' });
      AZ.jf.item(base.Id).then(function (it) {
        item = it;
        if (it.Type === 'Series') seriesIds = it.ProviderIds;
        else if (it.Type === 'Episode' && it.SeriesId) AZ.jf.item(it.SeriesId).then(function (sr) { seriesIds = sr.ProviderIds; }).catch(function () { });
        var meta = [it.ProductionYear, (it.Genres || []).slice(0, 3).join('، '), it.RunTimeTicks ? Math.round(it.RunTimeTicks / 6e8) + ' دقيقة' : '', it.CommunityRating ? '★ ' + Number(it.CommunityRating).toFixed(1) : ''];
        $('.meta', shell.meta).textContent = meta.filter(Boolean).join('  •  ');
        if (it.Overview) $('.plot', shell.meta).textContent = it.Overview;
        if (it.Type !== 'Series') { movieButtons(); AZ.nav.first(shell.buttons); return; }
        var body = shell.inner.appendChild(el('div'));
        AZ.jf.seasons(it.Id).then(function (seasons) {
          if (!seasons.length) { body.appendChild(AZ.ui.empty('لا توجد مواسم.')); return; }
          block = seasonsBlock(body, seasons.map(function (s) { return { name: s.Name, id: s.Id }; }),
            function (s) {
              return AZ.jf.episodes(it.Id, s.id).then(function (eps) {
                return eps.map(function (e) {
                  return { id: e.Id, raw: e, num: e.IndexNumber || 0, title: e.Name, plot: e.Overview || '', image: AZ.jf.image(e.Id, 'Primary', 270),
                    duration: e.RunTimeTicks ? Math.round(e.RunTimeTicks / 6e8) + ' د' : '' };
                });
              });
            },
            function (e) {
              AZ.jf.item(e.id).then(function (full) {
                playItem(full, startPos(full), it.Name, 'م' + (full.ParentIndexNumber || '') + ' ح' + (full.IndexNumber || '') + ' — ' + full.Name);
              }).catch(function (err) { AZ.toast(AZ.errorText(err)); });
            },
            function (e) { return 'jf:' + e.id; });
          setTimeout(function () { AZ.nav.first(body); }, 50);
        });
      }).catch(function (e) { shell.inner.appendChild(AZ.ui.empty(AZ.errorText(e))); });
    }
  };
};

/* ---------------- Search ---------------- */
/* Phase 9 — unified smart search: one search across channels, Jellyfin and
   Xtream VOD, plus the EPG programmes.
   1. Every result card shows its source (subscription / playlist /
      Jellyfin name) and a real quality badge when the data exists:
      Jellyfin MediaStreams Width/Height via AZ.jf.qualityLabel; Xtream
      VOD carries no resolution anywhere in its API, so it gets no badge
      rather than an invented one. Channel tiles show the subscription
      name; channel clicks are unchanged.
   2. «البرامج» searches programme titles + descriptions in the guide
      (same data and batching as the guide screen: AZ.epg.nowNext, 4
      channels at a time, first 40 Xtream channels with an account).
      A channel with no guide simply yields no matches. Clicking plays
      the channel live when the programme is on now, from the start
      through the existing Catch-up path when it already ended, or says
      when it starts when it is still ahead. The row appends when its
      scan finishes, so it never delays the other rows.
   3. One title in Jellyfin and Xtream VOD is one card (AZ.normTitle +
      AZ.mergeSearchEntries: same normalised title + kind, years agree
      or one side has none). The card shows «متوفر في: …» and the best
      available quality; clicking opens the source picker (AZ.ui.modal)
      when there are several sources, otherwise straight to the details
      screen. Rows stay «أفلام» / «مسلسلات»; the old per-account rows
      are gone — the source now lives on each card.
   Kept as-is: 800ms debounce, 2-character minimum, AZ.ui.row remote
   navigation (nav.js clampScrollLeft untouched). */
AZ.screens.search = function () {
  var vodCache = {};
  function allVod(acc, kind) {
    var k = acc.id + kind;
    if (!vodCache[k]) vodCache[k] = AZ.xtream.vodItems(acc, kind, null).catch(function () { return []; });
    return vodCache[k];
  }
  /* Source label for a channel / VOD account / playlist, from the saved
     subscription or playlist — the same name the user sees in Settings. */
  function sourceLabels() {
    var map = {};
    AZ.store.accounts().forEach(function (a) { map[a.id] = a.name || a.server; });
    AZ.store.playlists().forEach(function (p) { map[p.id] = p.name || 'قائمة'; });
    return map;
  }
  /* Same play rules as the guide screen (AZ.screens.epg playProg):
     now -> live, ended -> Catch-up from the start, ahead -> toast. */
  function playProg(ch, prog) {
    var acc = accountById(ch.src);
    if (!acc) { AZ.toast('الاشتراك الخاص بهذا البرنامج غير موجود'); return; }
    var now = Date.now();
    if (prog.start.getTime() <= now && prog.stop.getTime() > now) {
      AZ.player.play({ url: ch.url, title: ch.name, sub: prog.title, live: true, list: [ch], index: 0 });
    } else if (prog.stop.getTime() <= now) {
      AZ.toast('جارِ تشغيل البرنامج من البداية… (إن كان مزودك يحتفظ بالأرشيف)');
      AZ.player.play({ url: AZ.epg.catchupUrl(acc, ch, prog.start), title: ch.name, sub: prog.title + ' — من البداية',
        live: false, startAt: 0, progress: null });
    } else {
      AZ.toast('يبدأ ' + prog.title + ' في ' + AZ.fmtClock(prog.start));
    }
  }
  function progResultCard(ch, prog) {
    var now = Date.now();
    var isNow = prog.start.getTime() <= now && prog.stop.getTime() > now;
    var isPast = prog.stop.getTime() <= now;
    var kids = [
      el('div.epg-tag' + (isNow ? '.now' : '.next'), { text: isNow ? '● الآن' : (isPast ? 'من البداية' : 'قادم') }),
      el('div.epg-time', { text: AZ.fmtClock(prog.start) + ' – ' + AZ.fmtClock(prog.stop) }),
      el('div.epg-title', { text: prog.title || 'برنامج' }),
      el('div.prog-ch', { text: ch.name })
    ];
    if (prog.desc) kids.push(el('div.epg-desc', { text: prog.desc }));
    if (isNow) {
      var span = prog.stop.getTime() - prog.start.getTime();
      var pct = span > 0 ? Math.max(0, Math.min(100, (now - prog.start.getTime()) / span * 100)) : 0;
      kids.push(el('div.epg-progress', [el('i', { style: { width: pct.toFixed(0) + '%' } })]));
    }
    return el('div.prog-card.f', { tabindex: -1, onclick: function () { playProg(ch, prog); } }, kids);
  }
  /* One merged title: one source opens straight away, several open the
     source picker (the modal/list pattern from Settings). */
  function openMerged(entry) {
    if (entry.sources.length === 1) { entry.sources[0].open(); return; }
    AZ.ui.modal(function (box, close) {
      box.appendChild(el('h2', { text: 'اختر المصدر' }));
      box.appendChild(el('p.muted', { style: { fontSize: '2rem', marginTop: '-1rem' }, text: entry.title + (entry.year ? ' (' + entry.year + ')' : '') }));
      entry.sources.forEach(function (s) {
        box.appendChild(el('div.item-line.f', { tabindex: -1, onclick: function () { close(); s.open(); } },
          [el('div.grow', null, [el('div', { text: s.label }), s.quality ? el('div.muted', { style: { fontSize: '1.9rem' }, text: s.quality }) : null])]));
      });
      box.appendChild(el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close }));
    });
  }
  function mergedCard(entry) {
    var best = null;
    entry.sources.forEach(function (s) { if (s.qualityH && (!best || s.qualityH > best.qualityH)) best = s; });
    var labels = entry.sources.map(function (s) { return s.label; });
    var srcText = entry.sources.length > 1 ? 'متوفر في: ' + labels.join('، ') : labels[0];
    return AZ.ui.poster({ name: entry.title, poster: entry.poster, rating: entry.rating, source: srcText, quality: best ? best.quality : null },
      function () { openMerged(entry); });
  }
  return {
    render: function (n) {
      var scroll = n.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
      var results = el('div');
      var timer, token = 0;
      function run(term) {
        term = term.trim().toLowerCase();
        var my = ++token;
        clear(results);
        if (term.length < 2) return;
        var loadingNode = results.appendChild(AZ.ui.loading('جارِ البحث…'));
        var labels = sourceLabels();
        var jfName = AZ.store.jellyfin() ? (AZ.store.jellyfin().name || 'Jellyfin') : 'Jellyfin';
        var mainDone = false, epgDone = false, epgFound = null, pendingNote = null;

        function settleEpg() {
          if (epgFound && epgFound.length) {
            if (pendingNote) { pendingNote.parentNode.removeChild(pendingNote); pendingNote = null; }
            results.appendChild(AZ.ui.row('البرامج', epgFound.map(function (x) { return progResultCard(x.ch, x.prog); })));
          } else if (pendingNote) {
            pendingNote.parentNode.removeChild(pendingNote); pendingNote = null;
            if (!results.firstChild) results.appendChild(AZ.ui.empty('لا توجد نتائج لـ «' + term + '».'));
          }
        }

        /* --- «البرامج»: scan the guide in the background, same data and
           batching as the guide screen (4 channels at a time, first 40
           Xtream channels). Appends when done, never blocks the rest. */
        function searchEpg() {
          if (!hasIptv()) { epgDone = true; epgFound = []; if (mainDone) settleEpg(); return; }
          AZ.channels.load().then(function (d) {
            var chans = d.channels.filter(function (c) { return accountById(c.src); }).slice(0, 40);
            var found = [], i = 0;
            function batch() {
              if (my !== token || !document.contains(results)) return;
              if (i >= chans.length) return finish();
              var slice = chans.slice(i, i + 4); i += 4;
              Promise.all(slice.map(function (ch) {
                return AZ.epg.nowNext(accountById(ch.src), ch)
                  .then(function (r) { return { ch: ch, items: r.items || [] }; })
                  .catch(function () { return { ch: ch, items: [] }; });
              })).then(function (rs) {
                rs.forEach(function (x) {
                  x.items.forEach(function (p) {
                    if ((p.title + ' ' + (p.desc || '')).toLowerCase().indexOf(term) >= 0) found.push({ ch: x.ch, prog: p });
                  });
                });
                batch();
              });
            }
            function finish() {
              if (my !== token || !document.contains(results)) return;
              epgDone = true;
              found.sort(function (a, b) { return a.prog.start - b.prog.start; });
              epgFound = found.slice(0, 20);
              if (mainDone) settleEpg();
            }
            batch();
          }).catch(function () { epgDone = true; epgFound = []; if (mainDone) settleEpg(); });
        }
        searchEpg();

        /* --- main rows: channels, then merged movies/series --- */
        var chanP = hasIptv() ? AZ.channels.load().then(function (d) {
          var hits = d.channels.filter(function (c) { return c.name.toLowerCase().indexOf(term) >= 0; }).slice(0, 40);
          return AZ.ui.row('قنوات', hits.map(function (ch, i) {
            return AZ.ui.channelTile(ch, function () { AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: hits, index: i }); }, { source: labels[ch.src] || '' });
          }));
        }).catch(function () { return null; }) : Promise.resolve(null);

        var vodJobs = [];
        AZ.store.accounts().forEach(function (acc) {
          ['movie', 'series'].forEach(function (kind) {
            vodJobs.push(allVod(acc, kind).then(function (items) {
              return items.filter(function (it) { return it.name.toLowerCase().indexOf(term) >= 0; }).slice(0, 40)
                .map(function (it) {
                  return { title: it.name, year: it.year || '', kind: kind, poster: it.poster, rating: it.rating,
                    source: { key: 'x:' + acc.id + ':' + kind + ':' + it.id, label: labels[acc.id] || acc.server, quality: null, qualityH: 0,
                      open: function () { AZ.ui.push(kind === 'movie' ? AZ.screens.xMovie(acc, it) : AZ.screens.xSeries(acc, it)); } } };
                });
            }));
          });
        });
        var jfJob = AZ.store.jellyfin() ? AZ.jf.search(term).then(function (items) {
          return (items || []).map(function (it) {
            var q = AZ.jf.qualityLabel ? AZ.jf.qualityLabel(it) : null;
            var kind = it.Type === 'Series' ? 'series' : 'movie';
            return { title: it.Type === 'Episode' ? (it.SeriesName || it.Name) : it.Name, year: it.ProductionYear ? String(it.ProductionYear) : '', kind: kind,
              poster: AZ.jf.image(it.Id, 'Primary', 480), rating: it.CommunityRating || null,
              source: { key: 'jf:' + it.Id, label: jfName, quality: q ? q.label : null, qualityH: q ? q.h : 0,
                open: function () { AZ.ui.push(AZ.screens.jfItem(it)); } } };
          });
        }).catch(function () { return []; }) : Promise.resolve([]);

        Promise.all([chanP, Promise.all(vodJobs), jfJob]).then(function (r) {
          if (my !== token) return;
          if (loadingNode.parentNode) loadingNode.parentNode.removeChild(loadingNode);
          mainDone = true;
          if (r[0]) results.appendChild(r[0]);
          var entries = [];
          r[2].forEach(function (e) { entries.push(e); });   /* Jellyfin first: cleaner titles/posters win the merged card */
          r[1].forEach(function (list) { list.forEach(function (e) { entries.push(e); }); });
          var merged = AZ.mergeSearchEntries(entries);
          var movies = merged.filter(function (g) { return g.kind === 'movie'; });
          var series = merged.filter(function (g) { return g.kind === 'series'; });
          if (movies.length) results.appendChild(AZ.ui.row('أفلام', movies.map(mergedCard)));
          if (series.length) results.appendChild(AZ.ui.row('مسلسلات', series.map(mergedCard)));
          if (epgFound !== null) settleEpg();
          else if (!results.firstChild) {
            if (epgDone) results.appendChild(AZ.ui.empty('لا توجد نتائج لـ «' + term + '».'));
            else pendingNote = results.appendChild(el('div.muted', { style: { fontSize: '2rem', padding: '2rem' }, text: 'لا توجد نتائج بعد — جارٍ البحث في البرامج…' }));
          }
        });
      }
      var f = AZ.ui.field('ابحث عن قناة أو فيلم أو مسلسل أو برنامج', '', { placeholder: 'اكتب اسماً…', onEnter: function (v) { clearTimeout(timer); run(v); } });
      f.input.addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(function () { run(f.input.value); }, 800); });
      scroll.appendChild(f.node);
      scroll.appendChild(results);
      if (!hasIptv() && !AZ.store.jellyfin()) results.appendChild(noSetup('أضف اشتراكاً أولاً حتى تبحث فيه.'));
    }
  };
};

/* ---------------- Settings ---------------- */
AZ.screens.settings = function () {
  var root;
  function section(title, kids) { return el('div.box', null, [el('h2', { style: { marginTop: 0 }, text: title })].concat(kids)); }
  function line(text, sub, onclick) {
    return el('div.item-line.f', { tabindex: -1, onclick: onclick }, [el('div.grow', null, [el('div', { text: text }), sub ? el('div.muted', { style: { fontSize: '1.9rem' }, text: sub }) : null])]);
  }
  function changed() { AZ.channels.reset(); AZ.main.refreshTabs(); build(); }

  function addAccount() {
    AZ.ui.modal(function (box, close) {
      box.appendChild(el('h2', { text: 'إضافة اشتراك Xtream Codes' }));
      var name = AZ.ui.field('اسم الاشتراك (اختياري)', '');
      var server = AZ.ui.field('رابط السيرفر، مثل http://example.com:8080', '', { ltr: true });
      var user = AZ.ui.field('اسم المستخدم', '', { ltr: true });
      var pass = AZ.ui.field('كلمة المرور', '', { ltr: true, password: true });
      var status = el('div.muted', { style: { margin: '1rem 0 2rem', whiteSpace: 'pre-line' } });
      [name, server, user, pass].forEach(function (f) { box.appendChild(f.node); });
      box.appendChild(status);
      box.appendChild(el('div', null, [
        el('div.btn.primary.f', { tabindex: -1, text: 'تحقق وحفظ', onclick: function () {
          var s = AZ.xtream.normalize(server.input.value);
          if (!s) { status.textContent = 'رابط السيرفر غير صحيح. مثال: http://example.com:8080'; return; }
          var acc = { id: 'x' + AZ.uid(), name: name.input.value.trim(), server: s, user: user.input.value.trim(), pass: pass.input.value };
          status.textContent = 'جارِ التحقق…';
          AZ.xtream.login(acc).then(function (info) {
            if (!acc.name) acc.name = s.replace(/^https?:\/\//, '');
            /* Phase 4: keep the provider's connection limit — multiview
               never starts more simultaneous streams than it allows. */
            var mc = Number(info.maxConnections);
            acc.maxConnections = mc > 0 ? mc : null;
            var list = AZ.store.accounts(); list.push(acc); AZ.store.saveAccounts(list);
            AZ.toast('تمت إضافة الاشتراك' + (info.expires ? ' — ينتهي ' + info.expires.toLocaleDateString('ar') : ''), 4000);
            close(); changed();
          }).catch(function (e) { status.textContent = AZ.errorText(e); });
        } }),
        el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
      ]));
    });
  }

  function addPlaylist() {
    AZ.ui.modal(function (box, close) {
      box.appendChild(el('h2', { text: 'إضافة قائمة M3U' }));
      var name = AZ.ui.field('اسم القائمة', '');
      var url = AZ.ui.field('رابط M3U', '', { ltr: true });
      var status = el('div.muted', { style: { margin: '1rem 0 2rem' } });
      box.appendChild(name.node); box.appendChild(url.node); box.appendChild(status);
      box.appendChild(el('div', null, [
        el('div.btn.primary.f', { tabindex: -1, text: 'تحقق وحفظ', onclick: function () {
          var u = url.input.value.trim();
          if (!/^https?:\/\//i.test(u)) { status.textContent = 'الرابط يجب أن يبدأ بـ http:// أو https://'; return; }
          var pl = { id: 'p' + AZ.uid(), name: name.input.value.trim() || 'قائمة', url: u };
          status.textContent = 'جارِ تحميل القائمة…';
          AZ.m3u.load(pl).then(function (r) {
            if (!r.channels.length) { status.textContent = 'القائمة لا تحتوي على قنوات.'; return; }
            var list = AZ.store.playlists(); list.push(pl); AZ.store.savePlaylists(list);
            AZ.toast('تمت إضافة ' + r.channels.length + ' قناة'); close(); changed();
          }).catch(function (e) { status.textContent = AZ.errorText(e); });
        } }),
        el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
      ]));
    });
  }

  function addJellyfin() {
    AZ.ui.modal(function (box, close) {
      box.appendChild(el('h2', { text: 'تسجيل الدخول إلى Jellyfin' }));
      var server = AZ.ui.field('عنوان السيرفر، مثل 192.168.1.10:8096', '', { ltr: true });
      var user = AZ.ui.field('اسم المستخدم', '', { ltr: true });
      var pass = AZ.ui.field('كلمة المرور', '', { ltr: true, password: true });
      var status = el('div.muted', { style: { margin: '1rem 0 2rem' } });
      [server, user, pass].forEach(function (f) { box.appendChild(f.node); });
      box.appendChild(status);
      box.appendChild(el('div', null, [
        el('div.btn.primary.f', { tabindex: -1, text: 'دخول', onclick: function () {
          var s = AZ.jf.normalize(server.input.value);
          if (!s) { status.textContent = 'أدخل عنوان السيرفر.'; return; }
          status.textContent = 'جارِ الدخول…';
          AZ.jf.login(s, user.input.value.trim(), pass.input.value).then(function (j) {
            AZ.store.saveJellyfin(j); AZ.toast('تم الاتصال بـ ' + j.name); close(); changed();
          }).catch(function (e) { status.textContent = AZ.errorText(e); });
        } }),
        el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
      ]));
    });
  }

  function build() {
    // keep focus on the same spot after the page redraws
    var focusIdx = $all('.f', root).indexOf(document.activeElement);
    if (focusIdx >= 0) setTimeout(function () { var all = $all('.f', root); AZ.nav.focus(all[Math.min(focusIdx, all.length - 1)]); }, 0);
    clear(root);
    var scroll = root.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
    var accs = AZ.store.accounts();
    scroll.appendChild(section('اشتراكات IPTV (Xtream Codes)', accs.map(function (a) {
      return line(a.name || a.server, a.server + '  •  ' + a.user + '  —  اضغط للحذف', function () {
        AZ.ui.confirm('حذف الاشتراك «' + (a.name || a.server) + '»؟', 'حذف', function () {
          AZ.store.saveAccounts(AZ.store.accounts().filter(function (x) { return x.id !== a.id; })); changed();
        });
      });
    }).concat([el('div.btn.primary.f', { tabindex: -1, text: '+ إضافة اشتراك', onclick: addAccount })])));

    var pls = AZ.store.playlists();
    scroll.appendChild(section('قوائم M3U', pls.map(function (p) {
      return line(p.name, p.url.slice(0, 80) + '  —  اضغط للحذف', function () {
        AZ.ui.confirm('حذف القائمة «' + p.name + '»؟', 'حذف', function () {
          AZ.store.savePlaylists(AZ.store.playlists().filter(function (x) { return x.id !== p.id; })); changed();
        });
      });
    }).concat([el('div.btn.f', { tabindex: -1, text: '+ إضافة قائمة M3U', onclick: addPlaylist })])));

    var jf = AZ.store.jellyfin();
    scroll.appendChild(section('سيرفر Jellyfin', jf ? [
      line(jf.name + ' — ' + jf.user, jf.server + '  —  اضغط لتسجيل الخروج', function () {
        AZ.ui.confirm('تسجيل الخروج من ' + jf.name + '؟', 'خروج', function () { AZ.store.saveJellyfin(null); changed(); });
      })] : [el('div.btn.f', { tabindex: -1, text: '+ إضافة سيرفر Jellyfin', onclick: addJellyfin })]));

    /* 2026-12-09 — «مساحتي»: الاسم والمدينة (خيار مفتوح لأي مستخدم).
       يُحفظان في AZ.store لكل ملف شخصي (AZ.space.name/setPlace مع
       مفاتيح space.name.<profile> / space.place.<profile>)، ويظهران أعلى
       «مساحتي»، ويتغيّر الطقس ومواقيت الصلاة حسب المدينة. المدينة
       تُفسَّر عبر Geocoding في Open-Meteo (بلا مفتاح)؛ وزر «اختيار من
       قائمة» يفتح المحرر الكامل (مدن السعودية + بحث عن أي مدينة). */
    if (AZ.space) {
      var spName = AZ.ui.field('اسمك (يظهر أعلى «مساحتي»)', AZ.space.name(), {});
      spName.input.addEventListener('change', function () { AZ.space.setName(spName.input.value.trim()); AZ.toast('تم حفظ الاسم'); });
      spName.input.addEventListener('blur', function () { AZ.space.setName(spName.input.value.trim()); });
      var spCity = AZ.ui.field('مدينتك (للطقس ومواقيت الصلاة)', AZ.space.place().name, {});
      var cityStatus = el('div.muted', { style: { fontSize: '1.9rem', marginTop: '.6rem' }, text: 'اكتب اسم المدينة ثم انتقل للحقل التالي — تُفسَّر تلقائياً عبر Geocoding.' });
      var saveCity = function () {
        var q = spCity.input.value.trim();
        if (!q) return;
        cityStatus.textContent = 'جارِ البحث عن المدينة…';
        AZ.space.search(q).then(function (list) {
          if (!list.length) { cityStatus.textContent = 'لم أجد مدينة بهذا الاسم — جرّب اسماً آخر أو اختر من القائمة.'; return; }
          var p = list[0];
          if (p.cc === 'SA') p.off = 10800;
          AZ.space.setPlace(p);
          spCity.input.value = p.name;
          cityStatus.textContent = 'المدينة الحالية: ' + p.name + (p.country ? ' · ' + p.country : '');
          AZ.toast('تم حفظ المدينة: ' + p.name);
        }).catch(function () { cityStatus.textContent = 'تعذّر البحث عن المدينة — تحقق من الاتصال.'; });
      };
      spCity.input.addEventListener('change', saveCity);
      spCity.input.addEventListener('blur', saveCity);
      scroll.appendChild(section('مساحتي — الاسم والمدينة', [
        spName.node, spCity.node, cityStatus,
        line('اختيار المدينة من قائمة', 'مدن السعودية + بحث عن أي مدينة في العالم', function () { AZ.space.editor(build); })
      ]));
    }

    var s = AZ.store.settings();
    /* Phase 8 — progressive disclosure: the essentials stay visible in
       «التشغيل» and «المظهر والخلفية»; developer, diagnostic and rarely
       used options go into the collapsed «خيارات متقدمة» section below
       (open/closed state saved in settings.showAdvanced). */
    var opts = [];
    var adv = [];
    adv.push(line('صيغة البث المباشر: ' + (s.liveFormat === 'm3u8' ? 'HLS (m3u8)' : 'MPEG-TS (ts)'), 'جرّب الصيغة الأخرى إذا لم تعمل القنوات', function () {
      s.liveFormat = s.liveFormat === 'm3u8' ? 'ts' : 'm3u8'; AZ.store.saveSettings(s); AZ.channels.reset(); build();
    }));
    if (AZ.platform === 'android') adv.push(line('المشغل: ' + (s.player === 'external' ? 'مشغل خارجي (VLC / MX Player)' : 'المشغل المدمج'), 'اضغط للتبديل', function () {
      s.player = s.player === 'external' ? 'internal' : 'external'; AZ.store.saveSettings(s); build();
    }));
    /* Phase 5 — the player: quality settings that really do something. */
    var qNames = { best: 'الأفضل (بلا حد)', balanced: 'متوازنة (1080p)', data: 'توفير بيانات (720p)' };
    var qOrder = ['best', 'balanced', 'data'];
    opts.push(line('جودة الصورة: ' + (qNames[s.pictureQuality] || qNames.best), 'تؤثر فعلاً في المسار الذي يختاره المشغل — الأفضل يختار أعلى جودة متاحة، وتوفير البيانات يحدها بـ 720p', function () {
      var i = qOrder.indexOf(s.pictureQuality);
      s.pictureQuality = qOrder[(i + 1) % qOrder.length]; AZ.store.saveSettings(s); build();
    }));
    adv.push(line('مطابقة معدل الإطارات: ' + (s.frameRate === 'off' ? 'مطفأة' : 'تلقائي'), 'يغيّر التلفزيون تردده لمطابقة الفيديو (24/25/50/60) بدل تحويله — Android TV فقط؛ صفحة الويب لا تملك هذه الإمكانية', function () {
      s.frameRate = s.frameRate === 'off' ? 'auto' : 'off'; AZ.store.saveSettings(s); build();
    }));
    if (AZ.platform === 'android') adv.push(line('تمرير الصوت: ' + (s.audioPassthrough === false ? 'مطفأ' : 'مفعّل'), 'يمرر Dolby Atmos و Dolby Digital إلى جهاز الصوت عبر HDMI — يحتاج تلفزيوناً وجهاز صوت يدعمانه، وإلا يفك المشغل الصوت بنفسه', function () {
      s.audioPassthrough = s.audioPassthrough === false; AZ.store.saveSettings(s); build();
    }));
    opts.push(line('الترجمة العربية: ' + (s.subs === 'off' ? 'مطفأة' : 'تعمل تلقائياً'), 'تبحث في Jellyfin ومجلد الترجمات وبجانب ملف الفيديو', function () {
      s.subs = s.subs === 'off' ? 'on' : 'off'; AZ.store.saveSettings(s); build();
    }));
    var folder = AZ.ui.field('مجلد الترجمات على سيرفرك (اختياري)، مثل http://192.168.1.10/subs', s.subFolder || '', { ltr: true });
    folder.input.addEventListener('change', function () { s.subFolder = folder.input.value.trim(); AZ.store.saveSettings(s); AZ.toast('تم حفظ مجلد الترجمات'); });
    folder.input.addEventListener('blur', function () { if ((s.subFolder || '') !== folder.input.value.trim()) { s.subFolder = folder.input.value.trim(); AZ.store.saveSettings(s); } });
    adv.push(folder.node);
    adv.push(line('مسح سجل المشاهدة', 'يحذف قائمة «متابعة المشاهدة» من هذه الشاشة', function () {
      AZ.ui.confirm('مسح سجل المشاهدة؟', 'مسح', function () { AZ.store.set('progress', {}); AZ.toast('تم المسح'); });
    }));
    scroll.appendChild(section('التشغيل', opts));
    var dims = [35, 55, 75];
    var dimLabel = { 35: 'خفيفة', 55: 'متوسطة', 75: 'قوية' };
    var appearance = [
      line('الخلفية السينمائية: ' + (s.heroBg ? 'مفعّلة' : 'مطفأة'), 'صورة كبيرة خلف عنوان الرئيسية — إيقافها يترك تدرجاً داكناً ثابتاً', function () {
        s.heroBg = !s.heroBg; AZ.store.saveSettings(s); build();
      }),
      line('شدة التعتيم: ' + (dimLabel[s.heroDim] || 'متوسطة'), 'كلما زاد التعتيم كان النص العربي أوضح على الصورة', function () {
        var i = dims.indexOf(s.heroDim);
        s.heroDim = dims[(i + 1) % dims.length]; AZ.store.saveSettings(s); build();
      }),
      line('وصف Hero: ' + (s.heroDesc ? 'يظهر' : 'مخفي'), 'سطرا الوصف تحت العنوان في الرئيسية', function () {
        s.heroDesc = !s.heroDesc; AZ.store.saveSettings(s); build();
      })
    ];
    /* Phase 3 — radical redesign: themes, hero style, motion, ambient. */
    var themeNames = { az: 'الأحمر (الافتراضي)', calm: 'هادئ', gold: 'ذهبي', emerald: 'زمردي' };
    var themeOrder = ['az', 'calm', 'gold', 'emerald'];
    appearance.push(line('الثيم: ' + (themeNames[s.theme] || themeNames.az), 'ألوان التطبيق كاملة — الأحمر هوية AZ TV الأصلية', function () {
      var i = themeOrder.indexOf(s.theme);
      s.theme = themeOrder[(i + 1) % themeOrder.length];
      AZ.store.saveSettings(s); AZ.applyTheme(); build();
    }));
    var heroStyles = { focus: 'يتبع التركيز', fixed: 'ثابت', carousel: 'دوّار' };
    var heroStyleOrder = ['focus', 'fixed', 'carousel'];
    appearance.push(line('نمط Hero: ' + (heroStyles[s.heroStyle] || heroStyles.focus), 'يتبع التركيز: الخلفية تتبدل مع البطاقة • ثابت: عنوان واحد • دوّار: يتبدل كل 10 ثوانٍ', function () {
      var i = heroStyleOrder.indexOf(s.heroStyle);
      s.heroStyle = heroStyleOrder[(i + 1) % heroStyleOrder.length];
      AZ.store.saveSettings(s); build();
    }));
    adv.push(line('حركة الخلفية: ' + (s.heroMotion ? 'مفعّلة' : 'مطفأة'), 'تقريب بطيء (Ken Burns) على صورة Hero — أطفئها إن أزعجتك الحركة', function () {
      s.heroMotion = !s.heroMotion; AZ.store.saveSettings(s); build();
    }));
    adv.push(line('تريلر Hero: ' + (s.heroTrailer ? 'مفعّل' : 'مطفأ'), 'تريلر صامت بعد ثانيتين — فقط للعناوين التي لها تريلر محلي على سيرفر Jellyfin، وإلا تبقى صورة Ken Burns', function () {
      s.heroTrailer = !s.heroTrailer; AZ.store.saveSettings(s); build();
    }));
    adv.push(line('الوضع المحيطي: ' + (s.ambient ? 'مفعّل' : 'مطفأ'), 'بعد 90 ثانية بلا استخدام، يعرض التلفزيون شرائح هادئة من بوستراتك مع الساعة — أي زر يوقفه', function () {
      s.ambient = !s.ambient; AZ.store.saveSettings(s); build();
    }));
    appearance.push(line('تخطي المقدمة: ' + (s.skipIntro ? 'مفعّل' : 'مطفأ'), 'أثناء المشاهدة: الزر الأخضر يتخطى المقدمة (من فصول Jellyfin إن وُجدت، وإلا قفزة 1:25)، والأصفر يتخطى النهاية', function () {
      s.skipIntro = !s.skipIntro; AZ.store.saveSettings(s); build();
    }));
    scroll.appendChild(section('المظهر والخلفية', appearance));
    var advOpen = !!s.showAdvanced;
    var advKids = [line(advOpen ? 'إخفاء الخيارات المتقدمة ▲' : 'عرض الخيارات المتقدمة ▼', 'خيارات المطوّر والتشخيص والخيارات النادرة — صيغة البث، المشغل الخارجي، مطابقة الإطارات، تمرير الصوت، مجلد الترجمات، حركة الخلفية والتريلر والوضع المحيطي', function () {
      s.showAdvanced = !s.showAdvanced; AZ.store.saveSettings(s); build();
    })];
    if (advOpen) advKids = advKids.concat(adv);
    scroll.appendChild(section('خيارات متقدمة', advKids));
    /* Phase 3 — share setup as a code (Strand-style Share Setup, text-based).
       Phase 4: the same code is also drawn as a QR (pure-JS encoder in
       qr.js, no library). A QR holds at most 271 bytes, so a full setup code
       often does not fit — then the QR carries the accounts-only code and
       says so; the full text code is always shown below it. The code
       contains your server passwords — never share it. */
    function exportCode(minimal) {
      var data = minimal
        ? { accounts: AZ.store.accounts(), playlists: AZ.store.playlists(), jellyfin: AZ.store.jellyfin() }
        : { accounts: AZ.store.accounts(), playlists: AZ.store.playlists(), jellyfin: AZ.store.jellyfin(), settings: AZ.store.settings() };
      try { return btoa(unescape(encodeURIComponent(JSON.stringify(data)))); } catch (e) { return ''; }
    }
    function importCode(code) {
      var data = JSON.parse(decodeURIComponent(escape(atob(String(code || '').trim()))));
      if (data.accounts) AZ.store.saveAccounts(data.accounts);
      if (data.playlists) AZ.store.savePlaylists(data.playlists);
      if (data.jellyfin !== undefined) AZ.store.saveJellyfin(data.jellyfin);
      if (data.settings) AZ.store.saveSettings(data.settings);
    }
    scroll.appendChild(section('مشاركة الإعداد', [
      line('تصدير الإعداد برمز', 'ينسخ حساباتك وقوائمك وإعداداتك في رمز واحد تكتبه على جهاز آخر', function () {
        var code = exportCode();
        AZ.ui.modal(function (box, close) {
          box.appendChild(el('h2', { text: 'رمز الإعداد' }));
          box.appendChild(el('p.muted', { style: { fontSize: '1.9rem', color: '#e6332a' }, text: '⚠ الرمز فيه كلمات مرور سيرفراتك — لا ترسله لأحد، واستخدمه على أجهزتك فقط.' }));
          /* QR of the code (Phase 4): full code when it fits, otherwise the
             accounts-only code; if even that is too long, text only. */
          var qrText = null, qrNote = '';
          if (AZ.qr && AZ.qr.fits(code)) { qrText = code; qrNote = 'امسح الرمز بهاتفك لنسخ الإعداد كاملاً'; }
          else {
            var mini = exportCode(true);
            if (AZ.qr && AZ.qr.fits(mini)) { qrText = mini; qrNote = 'الرمز يحمل الحسابات فقط (الإعداد الكامل أطول من سعة QR) — امسحه لنسخ الحسابات'; }
          }
          if (qrText) {
            var cv = document.createElement('canvas');
            cv.width = 360; cv.height = 360;
            cv.style.cssText = 'width:36rem;height:36rem;background:#fff;padding:1rem;border-radius:1rem;display:block;margin:0 auto 1rem;';
            if (AZ.qr.draw(cv, qrText)) {
              box.appendChild(cv);
              box.appendChild(el('div.muted', { style: { fontSize: '1.9rem', textAlign: 'center', marginBottom: '1.6rem' }, text: qrNote }));
            }
          } else {
            box.appendChild(el('div.muted', { style: { fontSize: '1.9rem', marginBottom: '1.6rem' }, text: 'الرمز طويل جداً لعرضه كـ QR — انسخ النص أدناه.' }));
          }
          box.appendChild(el('pre', { dir: 'ltr', style: { whiteSpace: 'pre-wrap', wordBreak: 'break-all', fontSize: '1.7rem', lineHeight: 1.4, background: 'rgba(0,0,0,.4)', padding: '1.6rem', borderRadius: '1rem', maxHeight: '40rem', overflow: 'hidden' }, text: code }));
          box.appendChild(el('div.btn.f', { tabindex: -1, text: 'إغلاق', onclick: close }));
        });
      }),
      line('استيراد إعداد برمز', 'الصق رمزاً صدّرته من جهاز آخر ليُنسخ إعداده إلى هنا', function () {
        AZ.ui.modal(function (box, close) {
          box.appendChild(el('h2', { text: 'استيراد الإعداد' }));
          var f = AZ.ui.field('الصق الرمز هنا', '', { ltr: true });
          box.appendChild(f.node);
          var status = el('div.muted', { style: { margin: '1rem 0' } });
          box.appendChild(status);
          box.appendChild(el('div', null, [
            el('div.btn.primary.f', { tabindex: -1, text: 'استيراد', onclick: function () {
              try {
                importCode(f.input.value);
                AZ.applyTheme(); close(); changed();
                AZ.toast('تم استيراد الإعداد');
              } catch (e) { status.textContent = 'الرمز غير صحيح.'; }
            } }),
            el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
          ]));
        });
      })
    ]));
    scroll.appendChild(section('دليل البرامج', [
      line('فتح دليل البرامج', 'الآن والتالي لكل قناة، مع بحث في العناوين والأوصاف', function () { AZ.ui.push(AZ.screens.epg()); })
    ]));
    /* Phase 4 — Android home-screen recommendations (TvProvider preview
       channels). Android only: webOS and browsers have no launcher row. */
    if (AZ.platform === 'android') {
      scroll.appendChild(section('شاشة Android الرئيسية', [
        line('مزامنة التوصيات الآن', 'ينشر «متابعة المشاهدة» والمفضلة كصف على شاشة Android الرئيسية — يحتاج إذن WRITE_EPG_DATA', function () {
          if (AZ.syncHomeChannels) AZ.syncHomeChannels();
          AZ.toast('تمت المزامنة — قد تحتاج الشاشة الرئيسية بعض الوقت لإظهار الصف', 5000);
        })
      ]));
    }
    scroll.appendChild(section('Trakt', AZ.trakt.settingsBox(build)));
    var about = [el('p.muted', { style: { margin: 0, fontSize: '2.1rem' },
      text: 'AZ TV ' + AZ.version + ' — مشغل فقط، لا يحتوي على أي قنوات أو محتوى. حساباتك تُحفظ على هذه الشاشة فقط ولا تُرسل لأي جهة.' })];
    var problems = AZ.store.get('problems', '');
    if (problems) {
      about.push(el('pre', { dir: 'ltr', style: { whiteSpace: 'pre-wrap', fontSize: '1.5rem', lineHeight: 1.35, margin: '1.6rem 0 0', maxHeight: '36rem', overflow: 'hidden',
        background: 'rgba(0,0,0,.35)', padding: '1.2rem 1.6rem', borderRadius: '1rem', textAlign: 'left' }, text: problems.slice(-1800) }));
      about.push(line('مسح سجل الأعطال', 'صوّر النص أعلاه وأرسله للمطوّر إذا تكرر الإغلاق المفاجئ', function () { AZ.store.set('problems', ''); build(); AZ.toast('تم مسح السجل'); }));
    }
    scroll.appendChild(section('حول التطبيق', about));
  }
  return { render: function (n) { root = n; build(); } };
};
