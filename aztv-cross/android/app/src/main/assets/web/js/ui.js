/* Tabs, a back stack of screens, and the building blocks (cards, channel tiles, grids, modals). */
AZ.ui = (function () {
  var tabs = [];          // [{id, label, make: function () -> screen}]
  var active = -1;
  var stack = [];         // [{screen, node, lastFocus}]
  var tabTimer = null;

  /* Tab order (Phase 8 sidebar/topbar tidy-up): live channels sit right
     after Home — they are what the app is opened for — then My Space,
     the Jellyfin library (only when a server is linked), VOD, search and
     settings last. main.js still defines the tabs; this only reorders the
     list it hands us, so main.js stays untouched. Unknown ids keep their
     relative order at the end. */
  var TAB_ORDER = ['home', 'dash', 'live', 'myspace', 'library', 'movies', 'series', 'search', 'settings'];
  var TAB_ICONS = { home: '🏠', dash: '📋', live: '📺', myspace: '⭐', library: '📚', movies: '🎬', series: '🎞️', search: '🔍', settings: '⚙️' };
  function orderTabs(list) {
    return list.slice().sort(function (a, b) {
      var ia = TAB_ORDER.indexOf(a.id), ib = TAB_ORDER.indexOf(b.id);
      if (ia < 0) ia = 99; if (ib < 0) ib = 99;
      return ia - ib;
    });
  }

  function host() { return $('#screen'); }

  function mount(screen) {
    var node = el('div.screen-node', { style: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0 } });
    host().appendChild(node);
    var entry = { screen: screen, node: node, lastFocus: null };
    stack.push(entry);
    screen.render(node, entry);
    return entry;
  }

  function top() { return stack[stack.length - 1]; }

  function renderTabs() {
    var bar = clear($('#tabs'));
    tabs.forEach(function (t, i) {
      var kids = [];
      if (TAB_ICONS[t.id]) kids.push(el('span.tic', { text: TAB_ICONS[t.id] }));
      kids.push(el('span.tlab', { text: t.label }));
      var b = el('div.tab.f' + (i === active ? '.on' : ''), { tabindex: -1, 'data-tab': i,
        onclick: function () { if (i !== active) setTab(i); AZ.nav.first(top() && top().node); } }, kids);
      b.addEventListener('azfocus', function () {
        clearTimeout(tabTimer);
        if (i !== active) tabTimer = setTimeout(function () { if (document.activeElement === b) setTab(i); }, 380);
      });
      bar.appendChild(b);
    });
    var tb = $('#topbar'); tb.setAttribute('data-region', 'top');
  }

  function setTab(i) {
    stack.forEach(function (e) { if (e.screen.destroy) e.screen.destroy(); host().removeChild(e.node); });
    stack = [];
    active = i;
    $all('.tab').forEach(function (b, j) { b.classList.toggle('on', j === i); });
    AZ.nav.forget('content');
    mount(tabs[i].make());
    try { sessionStorage.setItem('aztv.tab', tabs[i].id); } catch (e) { }
  }

  function push(screen) {
    var prev = top();
    if (prev) { prev.lastFocus = document.activeElement; prev.node.style.display = 'none'; }
    var entry = mount(screen);
    if (!entry.screen.keepFocus) AZ.nav.first(entry.node);
    return entry;
  }

  function pop() {
    if (stack.length < 2) return false;
    var e = stack.pop();
    if (e.screen.destroy) e.screen.destroy();
    host().removeChild(e.node);
    var t = top();
    t.node.style.display = '';
    if (t.screen.onResume) t.screen.onResume();
    AZ.nav.restore(t.lastFocus, t.node);
    return true;
  }

  function exitApp() {
    if (AZ.platform === 'android') { window.AZNative.exit(); return; }
    if (AZ.platform === 'webos') {
      try { if (window.webOS && webOS.platformBack) { webOS.platformBack(); return; } } catch (e) { }
      try { window.PalmSystem && PalmSystem.platformBack(); } catch (e) { }
      return;
    }
  }

  return {
    init: function (list, startId) {
      tabs = orderTabs(list);
      var start = 0;
      list.forEach(function (t, i) { if (t.id === startId) start = i; });
      active = start;
      renderTabs();
      setTab(start);
      setTimeout(function () { AZ.nav.focus($('.tab.on')); }, 0);
    },
    setTabs: function (list) {
      var id = tabs[active] ? tabs[active].id : null;
      tabs = orderTabs(list);
      var idx = 0; list.forEach(function (t, i) { if (t.id === id) idx = i; });
      active = idx;
      renderTabs();
    },
    goTab: function (id) { tabs.forEach(function (t, i) { if (t.id === id) { setTab(i); renderTabs(); AZ.nav.focus($('.tab.on')); } }); },
    reloadTab: function () { setTab(active); },
    push: push,
    /* After a screen finishes loading: focus its first item when nothing useful has focus. */
    ensureFocus: function (node) {
      var ae = document.activeElement;
      if (ae && ae.classList && ae.classList.contains('f') && document.body.contains(ae) && ae.offsetParent !== null) return;
      AZ.nav.first(node);
    },
    pop: pop,
    back: function () {
      if (pop()) return true;
      var ae = document.activeElement;
      if (!ae || !ae.classList.contains('tab')) { AZ.nav.focus($('.tab.on')); return true; }
      exitApp();
      return true;
    },

    /* ---------- building blocks ---------- */

    loading: function (text) { return el('div.loading', { text: text || 'جارِ التحميل…' }); },
    empty: function (text) { return el('div.empty', { text: text }); },

    poster: function (item, onclick) {
      var pal = AZ.paletteFor(item.name);
      var img = el('div.img');
      if (item.poster) img.style.backgroundImage = cssUrl(item.poster);
      else img.appendChild(el('div.ph', { style: { background: pal[0], color: pal[1] }, text: item.name }));
      var kids = [img, el('div.t', { text: item.name })];
      if (item.rating) kids.push(el('div.badge', { text: '★ ' + Number(item.rating).toFixed(1) }));
      if (item.progress) kids.push(el('div.prog', null, el('i', { style: { width: Math.round(item.progress * 100) + '%' } })));
      /* Phase 9 — real quality badge (top-right, opposite the rating) and
         the source line under the title. Both are optional and shown only
         when the caller has real data for them. */
      if (item.quality) kids.push(el('div.qbadge', { text: item.quality }));
      if (item.source) kids.push(el('div.src', { text: item.source }));
      var c = el('div.card.f' + (item.wide ? '.wide' : '') + (item.source ? '.has-src' : ''), { tabindex: -1, onclick: onclick }, kids);
      if (item.poster) {   // fall back to the coloured placeholder when the image fails
        var probe = new Image();
        probe.onerror = function () { img.style.backgroundImage = ''; img.appendChild(el('div.ph', { style: { background: pal[0], color: pal[1] }, text: item.name })); };
        probe.src = item.poster;
      }
      return c;
    },

    /* opts.playing: the channel launched last from the channels screen —
       marked with the muted .playing badge (CSS), never a red frame.
       opts.source (Phase 9): quiet source label (subscription / playlist
       name) in the top corner — only the search screen passes it. */
    channelTile: function (ch, onclick, opts) {
      var pal = AZ.paletteFor(ch.name);
      var logo;
      if (ch.logo) {
        logo = el('img', { src: ch.logo, alt: '' });
        logo.onerror = function () { logo.parentNode && logo.parentNode.replaceChild(el('div.logo-ph', { style: { background: pal[0], color: pal[1] }, text: AZ.initials(ch.name) }), logo); };
      } else logo = el('div.logo-ph', { style: { background: pal[0], color: pal[1] }, text: AZ.initials(ch.name) });
      var kids = [logo, el('div.n', { text: ch.name, title: ch.name })];
      if (opts && opts.source) kids.push(el('div.src', { text: opts.source }));
      if (AZ.store.isFav(ch.id)) kids.push(el('div.star', { text: '★' }));
      return el('div.ch.f' + ((opts && opts.playing) ? '.playing' : ''), { tabindex: -1, onclick: onclick }, kids);
    },

    /* Group card (2026-12-08): a channel group as a big card — the same
       size and shape as a search-result channel tile (.ch, 24×16rem):
       round logo area with the group's initials on its palette colour and
       the name underneath, plus a small channel count. Used by the
       channels screen's groups grid. */
    groupCard: function (name, count, onclick, opts) {
      var pal = AZ.paletteFor(name);
      var icon = (opts && opts.icon) || AZ.initials(name);
      return el('div.ch.f.gcard' + ((opts && opts.on) ? '.on' : ''), { tabindex: -1, 'data-id': (opts && opts.id) || '', onclick: onclick },
        [el('div.logo-ph', { style: { background: pal[0], color: pal[1] }, text: icon }),
          el('div.n', { text: name, title: name }),
          el('div.gcount', { text: String(count || 0) })]);
    },

    /* Renders items into gridNode in batches; more are added as focus nears the end.
       Returns {ensure(i)}: render up to (and including) item i, so a caller can
       focus a saved item that sits beyond the first batch (e.g. the last-played
       channel when the channels screen is rebuilt). */
    grid: function (gridNode, items, make, batch) {
      batch = batch || 60;
      var shown = 0;
      function more() {
        var end = Math.min(items.length, shown + batch);
        var frag = document.createDocumentFragment();
        for (var i = shown; i < end; i++) {
          var n = make(items[i], i);
          n.setAttribute('data-i', i);
          frag.appendChild(n);
        }
        gridNode.appendChild(frag);
        shown = end;
      }
      more();
      gridNode.addEventListener('azfocus', function (e) {
        var i = Number(e.target.getAttribute('data-i'));
        if (i >= shown - 16 && shown < items.length) more();
      });
      return { ensure: function (i) { while (shown <= i && shown < items.length) more(); } };
    },

    row: function (title, nodes) {
      if (!nodes.length) return null;
      return el('div', null, [el('h2', { text: title }), el('div.row.sx', null, nodes)]);
    },

    modal: function (build) {
      var layer = $('#layer');
      var prevFocus = document.activeElement;
      var box = el('div.modal.sy');
      clear(layer).appendChild(box);
      function close() {
        AZ.backHandlers.pop();
        clear(layer);
        AZ.nav.restore(prevFocus, top() && top().node);
      }
      AZ.backHandlers.push(close);
      build(box, close);
      AZ.nav.first(box);
      return close;
    },

    confirm: function (text, yesLabel, onYes) {
      AZ.ui.modal(function (box, close) {
        box.appendChild(el('h2', { text: text }));
        box.appendChild(el('div', null, [
          el('div.btn.primary.f', { tabindex: -1, text: yesLabel, onclick: function () { close(); onYes(); } }),
          el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
        ]));
      });
    },

    /* Text field with label. Enter on the field opens the TV keyboard; Down leaves it. */
    field: function (label, value, opts) {
      opts = opts || {};
      var input = el('input.f', { type: opts.password ? 'password' : 'text', value: value || '', placeholder: opts.placeholder || '',
        dir: opts.ltr ? 'ltr' : null, autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false' });
      input.setAttribute('enterkeyhint', opts.onEnter ? 'search' : 'next');
      // TV keyboards take over the arrow keys, so the keyboard's Enter/Next key moves on to the next field.
      input.addEventListener('keydown', function (e) {
        if (e.keyCode !== 13) return;
        e.preventDefault();
        if (opts.onEnter) { input.blur(); opts.onEnter(input.value); AZ.nav.focus(input); return; }
        var box = input.closest('.modal') || input.closest('.screen-node') || document.body;
        var all = $all('.f', box);
        var next = all[all.indexOf(input) + 1];
        if (next) { if (next.tagName !== 'INPUT') input.blur(); AZ.nav.focus(next); }
      });
      return { node: el('div', null, [el('div.field-label', { text: label }), input]), input: input };
    }
  };
})();
