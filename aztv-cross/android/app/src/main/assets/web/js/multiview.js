/* Multiview — its own system, separate from Dual Audio.
   =====================================================================
   WHAT IT IS
   A grid of 2–4 live channels playing at the same time, each in its own
   tile with its own picture. The sound comes from ONE tile only: the
   focused tile (marked with the «الصوت» badge); every other tile is
   muted. The viewer picks the layout, picks a channel per tile, swaps
   two tiles, or closes one tile — all from the grid's own options panel.
   Nothing here mentions, shares, or reuses Dual Audio: no second-audio
   element, no offset/sync, no saved combos, no DualActivity.

   WHAT WORKS, AND WHERE — read this before promising more:
   - webOS / desktop browser (the web player): up to 4 simultaneous
     <video> streams in the grid. The safe count is capped by
     AZ.player.safeMvCount() (webOS and weak boxes: 2) and by the
     provider's max_connections (a 1-connection subscription cannot play
     two of its channels at once) — both caps live in player.js.
   - Android TV: a NATIVE grid. AZ.player.multi() hands the capped
     channels + layout to AZNative.openMultiview (MultiviewActivity,
     Java side) instead of this web grid, because the WebView <video>
     element cannot play MPEG-TS live streams. The layout + channels
     are still saved in AZ.store ('mvLast') first, so they are restored
     when the web grid is opened later. DualActivity is a TWO-channel
     Dual Audio screen (picture of one channel + sound of another),
     not a channel grid — it is never opened from here.
   - NOT tested on a real TV: verified with node --check only.

   REMOTE KEYS (grid open, panel closed)
   - Arrows: move the focused tile (sound follows it). OK: options panel
     (or the channel picker when the focused tile is empty). Back: exit.
   - While swapping (started from the panel): arrows pick the second
     tile, OK swaps, Back cancels.
   - Inside the panel / picker: Up/Down move, Left/Right adjust,
     OK confirms, Back closes.

   PERSISTENCE
   The last layout + channels are saved in AZ.store ('mvLast') on every
   change and restored when the grid is opened without a fresh pick
   (e.g. the Green key while watching). Only channel identity is stored
   (id/url/name/group/src) — no passwords, no stream tokens.
   ===================================================================== */
AZ.multiview = (function () {
  var LAYOUTS = [
    { id: '2h', name: 'قناتان جنباً إلى جنب', slots: 2, cols: 2 },
    { id: '2v', name: 'قناتان فوق بعض', slots: 2, cols: 1 },
    { id: '3', name: '3 قنوات', slots: 3, cols: 2 },
    { id: '4', name: '4 قنوات (شبكة)', slots: 4, cols: 2 }
  ];
  var STORE_KEY = 'mvLast';
  var st = null;   /* {layout, channels, focus, audio, tiles, panelOpen, panelRow,
                      panelNode, picker, pickNode, swapPick, warned, onClose} */

  function layoutById(id) {
    for (var i = 0; i < LAYOUTS.length; i++) if (LAYOUTS[i].id === id) return LAYOUTS[i];
    return null;
  }
  function layoutForCount(n) {
    if (n >= 4) return layoutById('4');
    if (n === 3) return layoutById('3');
    return layoutById('2h');
  }
  function pick(c) { return { id: c.id || '', url: c.url, name: c.name, group: c.group || '', src: c.src || '' }; }
  function vids() { return [$('#video'), $('#video2'), $('#video3'), $('#video4')]; }
  function playEl(node) {
    try { var p = node.play(); if (p && p.catch) p.catch(function () { }); } catch (e) { }
  }
  function filled() { return st.channels.filter(function (c) { return !!c; }); }
  function firstFilled() {
    for (var i = 0; i < st.channels.length; i++) if (st.channels[i]) return i;
    return 0;
  }

  /* ---------- persistence ---------- */
  function lastSaved() {
    var s = AZ.store.get(STORE_KEY, null);
    if (!s || !s.channels || !s.channels.length) return null;
    var chans = s.channels.filter(function (c) { return c && c.url && c.name; }).map(pick);
    if (chans.length < 2) return null;
    var L = layoutById(s.layout) || layoutForCount(chans.length);
    return { layout: L.id, channels: chans };
  }
  function save() {
    if (!st) return;
    AZ.store.set(STORE_KEY, { layout: st.layout.id, channels: filled().map(pick), at: Date.now() });
  }
  /* Write 'mvLast' in exactly the save() shape ({layout, channels, at}).
     Used by the native side (MainActivity, on return from the native
     MultiviewActivity) to record the last grid without opening the
     web grid; player.js writes the same shape before calling the
     bridge. `layout` may be an id string ('2h'/'2v'/'3'/'4') or a
     layout object with an .id. */
  function saveLast(obj) {
    if (!obj || !obj.channels || !obj.channels.length) return;
    var chans = obj.channels.filter(function (c) { return c && c.url && c.name; }).map(pick);
    if (!chans.length) return;
    var L = layoutById(typeof obj.layout === 'string' ? obj.layout : (obj.layout && obj.layout.id)) || layoutForCount(chans.length);
    AZ.store.set(STORE_KEY, { layout: L.id, channels: chans, at: Date.now() });
  }

  /* ---------- video plumbing ---------- */
  function parkVideos() {
    var pl = $('#player');
    vids().forEach(function (v) {
      try { v.pause(); v.removeAttribute('src'); v.load(); } catch (e) { }
      v.muted = true;
      v.onerror = null; v.onplaying = null;
      /* Put the <video> elements back under #player before the grid is
         cleared — clearing would detach them from the document entirely. */
      if (pl && v.parentNode !== pl) pl.appendChild(v);
    });
  }
  function makeTile(i, vs) {
    var ch = st.channels[i];
    var tile = el('div.mv-tile' + (i === st.focus ? '.on' : ''));
    if (!ch) {
      tile.classList.add('mv-empty');
      tile.appendChild(el('div.mv-empty-txt', { text: '＋ اختر قناة' }));
      return { ch: null, video: null, tile: tile, err: null };
    }
    var v = vs[i];
    v.muted = i !== st.audio;
    v.src = ch.url; v.load();
    playEl(v);
    tile.appendChild(el('div.mv-label', { text: ch.name }));
    if (i === st.audio) tile.appendChild(el('div.mv-audio', { text: '🔊 الصوت' }));
    tile.appendChild(v);
    var t = { ch: ch, video: v, tile: tile, err: null };
    /* A failed tile says so on the tile (and once as a toast) instead of
       staying black: usually the provider's connection limit or an
       unsupported format, not a bug in the grid. Property assignment (not
       addEventListener) so repeated sessions don't pile up listeners on
       the four reused <video> elements. */
    v.onerror = function () {
      if (t.err) return;
      t.err = el('div.mv-err', { text: 'تعذر تشغيل هذه القناة' });
      tile.appendChild(t.err);
      if (!st || st.warned) return;
      st.warned = true;
      AZ.toast('تعذّر تشغيل قناة — قد يكون حد اتصالات الاشتراك أو صيغة غير مدعومة', 5000);
    };
    v.onplaying = function () { if (t.err) { t.err.parentNode.removeChild(t.err); t.err = null; } };
    return t;
  }
  function buildGrid() {
    var grid = $('#mv-grid');
    parkVideos();
    clear(grid);
    grid.className = 'mv-' + st.layout.id;
    var vs = vids();
    st.tiles = st.channels.map(function (ch, i) { return makeTile(i, vs); });
    st.tiles.forEach(function (t) { grid.appendChild(t.tile); });
    grid.appendChild(st.panelNode);
    grid.classList.remove('hidden');
  }
  /* The panel and picker nodes live inside #mv-grid so they sit above the
     tiles; buildGrid() re-appends the panel node after clearing. */
  function applyFocus() {
    if (!st) return;
    st.tiles.forEach(function (t, j) {
      if (t.video) t.video.muted = j !== st.audio;
      if (!t.tile) return;
      t.tile.classList.toggle('on', j === st.focus);
      var b = $('.mv-audio', t.tile);
      if (j === st.audio && t.ch && !b) t.tile.appendChild(el('div.mv-audio', { text: '🔊 الصوت' }));
      if (j !== st.audio && b) t.tile.removeChild(b);
    });
  }
  function setFocus(i) {
    if (!st) return;
    var n = st.tiles.length;
    st.focus = Math.max(0, Math.min(n - 1, i));
    /* The sound follows the focused tile — but an empty tile has no
       sound, so the audio stays on the last filled tile. */
    if (st.channels[st.focus]) st.audio = st.focus;
    applyFocus();
  }

  /* ---------- layout / channels ---------- */
  function setLayout(id) {
    var L = layoutById(id);
    if (!L || !st || L.id === st.layout.id) return;
    var chans = filled().slice(0, L.slots);
    if (filled().length > L.slots) AZ.toast('التخطيط الجديد يعرض ' + L.slots + ' شاشات — تم الاحتفاظ بأول ' + L.slots + ' قنوات', 4000);
    while (chans.length < L.slots) chans.push(null);
    st.layout = L; st.channels = chans;
    st.focus = Math.min(st.focus, L.slots - 1);
    if (!st.channels[st.focus]) st.focus = firstFilled();
    if (!st.channels[st.audio]) st.audio = firstFilled();
    buildGrid();
    save();
    if (st.panelOpen) renderPanel();
  }
  function cycleLayout(dir) {
    var idx = 0;
    for (var i = 0; i < LAYOUTS.length; i++) if (LAYOUTS[i].id === st.layout.id) idx = i;
    setLayout(LAYOUTS[(idx + dir + LAYOUTS.length) % LAYOUTS.length].id);
  }
  function cycleAudio(dir) {
    var idxs = [];
    st.channels.forEach(function (c, i) { if (c) idxs.push(i); });
    if (idxs.length < 2) return;
    var at = idxs.indexOf(st.audio);
    var next = idxs[(at + dir + idxs.length) % idxs.length];
    setFocus(next);
    if (st.panelOpen) renderPanel();
  }
  function setChannel(slot, ch) {
    var old = st.tiles[slot];
    if (old && old.video) {
      try { old.video.pause(); old.video.removeAttribute('src'); old.video.load(); } catch (e) { }
      old.video.onerror = null; old.video.onplaying = null;
    }
    st.channels[slot] = pick(ch);
    var nt = makeTile(slot, vids());
    var grid = $('#mv-grid');
    grid.replaceChild(nt.tile, old.tile);
    st.tiles[slot] = nt;
    if (!st.channels[st.audio]) st.audio = slot;
    applyFocus();
    save();
  }
  function swapTiles(a, b) {
    if (a === b || !st) return;
    var grid = $('#mv-grid');
    var nodeA = st.tiles[a].tile, nodeB = st.tiles[b].tile;
    /* Swap the two tile nodes in the grid (and the matching entries), so
       both streams keep playing — no video element is reloaded. */
    var aNext = nodeA.nextSibling, bNext = nodeB.nextSibling;
    if (aNext === nodeB) grid.insertBefore(nodeB, nodeA);
    else if (bNext === nodeA) grid.insertBefore(nodeA, nodeB);
    else { grid.insertBefore(nodeA, bNext); grid.insertBefore(nodeB, aNext); }
    var tc = st.channels[a]; st.channels[a] = st.channels[b]; st.channels[b] = tc;
    var tt = st.tiles[a]; st.tiles[a] = st.tiles[b]; st.tiles[b] = tt;
    if (st.channels[st.focus]) st.audio = st.focus;
    applyFocus();
    save();
    AZ.toast('تم تبديل الشاشتين');
  }
  /* Close one tile and redistribute the layout to what is left: 4→3, 3→2.
     With two tiles left, one channel remains — leave the grid and watch it
     fullscreen instead of a one-tile "grid". */
  function closeTile(i) {
    if (!st || !st.channels[i]) return;
    var remaining = filled().filter(function (c) { return c.url !== st.channels[i].url; });
    if (!remaining.length) { stop(); return; }
    if (remaining.length === 1) {
      var keep = remaining[0];
      stop();
      AZ.player.play({ url: keep.url, title: keep.name, sub: keep.group, live: true, list: [keep], index: 0 });
      return;
    }
    st.channels.splice(i, 1);
    st.layout = layoutForCount(remaining.length);
    while (st.channels.length < st.layout.slots) st.channels.push(null);
    st.focus = Math.min(st.focus, st.channels.length - 1);
    if (!st.channels[st.focus]) st.focus = firstFilled();
    if (!st.channels[st.audio]) st.audio = firstFilled();
    buildGrid();
    save();
  }
  function openFullscreen(i) {
    var ch = st.channels[i];
    if (!ch) return;
    var list = filled();
    var idx = list.indexOf(ch);
    stop();
    AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: list, index: idx < 0 ? 0 : idx });
  }

  /* ---------- options panel (own panel, no Dual Audio in it) ---------- */
  function panelRows() {
    var rows = [];
    rows.push({ id: 'layout', label: 'التخطيط', value: st.layout.name, adj: function (dir) { cycleLayout(dir); } });
    var ach = st.channels[st.audio];
    rows.push({ id: 'audio', label: 'الصوت من', value: ach ? ach.name : '—', adj: function (dir) { cycleAudio(dir); } });
    st.channels.forEach(function (ch, i) {
      rows.push({
        id: 'ch' + i, label: 'قناة الشاشة ' + (i + 1), value: ch ? ch.name : '— اختر قناة —',
        act: function () { openPicker(i); }
      });
    });
    rows.push({ id: 'swap', label: '⇄ تبديل موضع شاشتين', value: '', act: function () { startSwap(); } });
    var fch = st.channels[st.focus];
    if (fch) {
      rows.push({ id: 'closeTile', label: '✕ إغلاق هذه الشاشة', value: fch.name, act: function () { closePanel(); closeTile(st.focus); } });
      rows.push({ id: 'full', label: '⛶ ملء الشاشة', value: fch.name, act: function () { openFullscreen(st.focus); } });
    }
    rows.push({ id: 'exit', label: '⏹ إغلاق العرض المتعدد', value: '', act: function () { stop(); } });
    return rows;
  }
  function renderPanel() {
    var box = st.panelNode;
    if (!box) return;
    var rows = panelRows();
    /* The row count follows the layout (one row per tile), so clamp the
       selection after a layout change shrinks the panel. */
    st.panelRow = Math.max(0, Math.min(st.panelRow, rows.length - 1));
    clear(box);
    box.appendChild(el('h3', { text: '▦ شاشة متعددة' }));
    rows.forEach(function (r, i) {
      box.appendChild(el('div.mv-row' + (i === st.panelRow ? '.sel' : ''), null, [
        el('span', { text: r.label }), el('span.v', { text: r.value })
      ]));
    });
    box.appendChild(el('div.mv-foot', { text: '▲ ▼ تنقل  •  ◀ ▶ تعديل  •  OK تنفيذ  •  رجوع إغلاق' }));
  }
  function openPanel() {
    if (!st) return;
    st.panelOpen = true; st.panelRow = 0;
    renderPanel();
    st.panelNode.classList.remove('hidden');
  }
  function closePanel() {
    if (!st) return;
    st.panelOpen = false;
    st.panelNode.classList.add('hidden');
  }
  function panelKey(code) {
    var K = AZ.keys, rows = panelRows();
    if (AZ.isKey(code, K.BACK)) { closePanel(); return true; }
    if (code === K.UP) { st.panelRow = (st.panelRow + rows.length - 1) % rows.length; renderPanel(); return true; }
    if (code === K.DOWN) { st.panelRow = (st.panelRow + 1) % rows.length; renderPanel(); return true; }
    if (code === K.LEFT || code === K.RIGHT) {
      var r = rows[st.panelRow];
      if (r.adj) { r.adj(code === K.RIGHT ? 1 : -1); renderPanel(); }
      return true;
    }
    if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
      var r2 = rows[st.panelRow];
      if (r2.act) r2.act();
      if (st && st.panelOpen) renderPanel();
      return true;
    }
    return true;
  }

  /* ---------- swap mode ---------- */
  function startSwap() {
    if (!st || filled().length < 2) return;
    st.swapPick = st.focus;
    closePanel();
    var t = st.tiles[st.swapPick];
    if (t && t.tile) t.tile.classList.add('mv-swap');
    AZ.toast('اختر الشاشة الثانية بالأسهم ثم اضغط OK للتبديل — رجوع للإلغاء', 5000);
  }
  function endSwap() {
    if (!st) return;
    if (st.swapPick !== null) {
      var t = st.tiles[st.swapPick];
      if (t && t.tile) t.tile.classList.remove('mv-swap');
    }
    st.swapPick = null;
  }

  /* ---------- channel picker (one tile at a time) ---------- */
  function loadChannels(done) {
    if (AZ.channels && AZ.channels.load) {
      AZ.channels.load().then(function (d) { done(d.channels || []); }).catch(function () { done([]); });
    } else done([]);
  }
  function renderPicker() {
    var box = st.pickNode, p = st.picker;
    if (!box || !p) return;
    clear(box);
    box.appendChild(el('h3', { text: 'اختر قناة للشاشة ' + (p.slot + 1) }));
    if (!p.loaded) { box.appendChild(el('div.mv-pick-row', { text: 'جارِ تحميل القنوات…' })); return; }
    if (!p.items.length) {
      box.appendChild(el('div.muted', { text: 'لا توجد قناة أخرى متاحة — أضف اشتراك قنوات من الإعدادات.' }));
    }
    p.items.forEach(function (ch, i) {
      box.appendChild(el('div.mv-pick-row' + (i === p.sel ? '.sel' : ''), null, [
        el('span', { text: ch.name }),
        el('span.g', { text: ch.group || '' })
      ]));
    });
    box.appendChild(el('div.mv-foot', { text: '▲ ▼ اختيار  •  OK تأكيد  •  رجوع إلغاء' }));
  }
  function openPicker(slot) {
    if (!st) return;
    closePanel();
    st.picker = { slot: slot, items: [], sel: 0, loaded: false };
    st.pickNode.classList.remove('hidden');
    renderPicker();
    loadChannels(function (chs) {
      if (!st || !st.picker || st.picker.slot !== slot) return;
      var used = {};
      st.channels.forEach(function (c, j) { if (c && j !== slot) used[c.url] = true; });
      st.picker.items = (chs || []).filter(function (c) { return c.url && !used[c.url]; }).slice(0, 60);
      st.picker.sel = 0;
      st.picker.loaded = true;
      renderPicker();
    });
  }
  function closePicker() {
    if (!st) return;
    st.picker = null;
    st.pickNode.classList.add('hidden');
  }
  function pickerKey(code) {
    var K = AZ.keys, p = st.picker;
    if (!p) return true;
    if (AZ.isKey(code, K.BACK)) { closePicker(); return true; }
    if (!p.loaded) return true;
    if (code === K.UP) { p.sel = (p.sel + p.items.length - 1) % Math.max(1, p.items.length); renderPicker(); return true; }
    if (code === K.DOWN) { p.sel = (p.sel + 1) % Math.max(1, p.items.length); renderPicker(); return true; }
    if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
      var ch = p.items[p.sel];
      if (!ch) return true;
      var slot = p.slot;
      closePicker();
      setChannel(slot, ch);
      AZ.toast('الشاشة ' + (slot + 1) + ': ' + ch.name, 3000);
      return true;
    }
    return true;
  }

  /* ---------- grid keys ---------- */
  function mvKey(code) {
    var K = AZ.keys;
    if (!st) return true;
    if (st.picker) return pickerKey(code);
    if (st.panelOpen) return panelKey(code);
    if (AZ.isKey(code, K.BACK)) {
      if (st.swapPick !== null) { endSwap(); AZ.toast('أُلغي التبديل'); return true; }
      stop();
      return true;
    }
    var cols = st.layout.cols, f = st.focus, n = st.tiles.length;
    if (st.swapPick !== null) {
      if (code === K.LEFT) setFocus(f - 1);
      else if (code === K.RIGHT) setFocus(f + 1);
      else if (code === K.UP) setFocus(f - cols);
      else if (code === K.DOWN) setFocus(f + cols);
      else if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
        var a = st.swapPick;
        endSwap();
        if (f !== a) swapTiles(a, f);
      }
      return true;
    }
    if (code === K.LEFT) setFocus(f - 1);
    else if (code === K.RIGHT) setFocus(f + 1);
    else if (code === K.UP) setFocus(f - cols);
    else if (code === K.DOWN) setFocus(f + cols);
    else if (code === K.ENTER || AZ.isKey(code, K.PLAYPAUSE)) {
      if (!st.channels[st.focus]) openPicker(st.focus);
      else openPanel();
    }
    return true;
  }

  /* ---------- lifecycle ---------- */
  function start(channels, opts) {
    opts = opts || {};
    if (st) stop();
    var chans = (channels || []).filter(function (c) { return c && c.url; }).map(pick);
    if (opts.seed) {
      var seed = pick(opts.seed);
      chans = chans.filter(function (c) { return c.url !== seed.url; });
      chans.unshift(seed);
    }
    var L = layoutById(opts.layout) || layoutForCount(Math.max(chans.length, 2));
    chans = chans.slice(0, L.slots);
    while (chans.length < L.slots) chans.push(null);
    if (!chans.some(function (c) { return !!c; })) return false;
    var panelNode = el('div', { id: 'mv-panel' });
    panelNode.classList.add('hidden');
    var pickNode = el('div', { id: 'mv-pick' });
    pickNode.classList.add('hidden');
    st = {
      layout: L, channels: chans, focus: 0, audio: 0, tiles: [],
      panelOpen: false, panelRow: 0, panelNode: panelNode,
      picker: null, pickNode: pickNode, swapPick: null, warned: false,
      onClose: opts.onClose || null
    };
    st.focus = firstFilled();
    st.audio = st.focus;
    var player = $('#player');
    player.appendChild(panelNode);
    player.appendChild(pickNode);
    var msg = $('#pl-msg');
    if (msg) { msg.textContent = ''; msg.classList.add('hidden'); }
    showEl('#pl-spin', false);
    showEl('#pl-osd', false);
    player.classList.remove('hidden');
    buildGrid();
    save();
    AZ.onKey = mvKey;
    AZ.toast('الأسهم للتنقل بين الشاشات  •  OK للخيارات  •  رجوع للخروج', 5000);
    return true;
  }
  function showEl(sel, on) {
    var n = $(sel);
    if (n) n.classList.toggle('hidden', !on);
  }
  function stop() {
    if (!st) return;
    parkVideos();
    var grid = $('#mv-grid');
    clear(grid);
    grid.classList.add('hidden');
    if (st.panelNode && st.panelNode.parentNode) st.panelNode.parentNode.removeChild(st.panelNode);
    if (st.pickNode && st.pickNode.parentNode) st.pickNode.parentNode.removeChild(st.pickNode);
    var done = st.onClose;
    st = null;
    if (done) done();
  }

  return {
    start: start,
    stop: stop,
    lastSaved: lastSaved,
    saveLast: saveLast,
    isOpen: function () { return !!st; }
  };
})();
