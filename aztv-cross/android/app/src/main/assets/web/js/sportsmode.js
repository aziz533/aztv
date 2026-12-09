/* «وضع الرياضة» (Sports Mode) — 2026-12-09.
   شاشة مخصصة للمشجع وقت المباراة، تُفتح من الرئيسية ومن «مساحتي»
   (AZ.ui.push — ليست تبويباً، فتبويبات التطبيق وترتيبها ومنطق الفتح
   بقيت كما هي). طبقة عرض وربط فوق ما هو موجود، لا نسخة مكررة:
   - المباريات والجداول: نفس مصدر «مساحتي» تماماً (AZ.sports.matches /
     AZ.sports.table — ESPN للدوري الإنجليزي وروشن ودوري أبطال أوروبا)،
     ونفس بطاقة المباراة (matchCard) ونفس فتح القناة (playMatch) من myspace.js.
   - القناة الناقلة + الصوت الثنائي: الضغط على مباراة يفتح نافذة playMatch
     نفسها («▶ مشاهدة» و«🔊 إضافة صوت من قناة أخرى» → pickSound →
     AZ.player.dual من المرحلة 7) — لا منطق تشغيل جديد هنا.
   - قنوات الرياضة: من اشتراك المستخدم نفسه (AZ.channels.load)، تُكتشف
     بالكلمات المفتاحية في اسم المجموعة/القناة (انظر SPORT_KEYS)، وبرنامجها
     الحالي/التالي من EPG (AZ.epg.nowNext) حيث يوفّره المزود.
   - عدّاد موعد الفانتازي: انتقل هنا من «مساحتي» في إعادة ترتيب 2026-12-09
     (كل شيء رياضي في هذا الوضع؛ «مساحتي» بقيت عامة + ألعاب فقط).
   بيانات حقيقية فقط: لا نتائج ولا مواعيد مخترعة. الدوريات بلا مصدر حي
   (روشن ودوري الأبطال مثلاً بلا قوائم قنوات بريطانية) تعرض جدول مواعيدها
   فقط مع حالة فارغة صريحة حيث لا توجد بيانات مباشرة. */
AZ.screens.sports = function () {
  var root, timer = null;
  var liveHolder, liveTitle, schedHolder, chanHolder, tableHolder, fanHolder, noteEl;

  /* كلمات تكشف قناة/مجموعة رياضية في اشتراك المستخدم. أسماء المجموعات
     تختلف من مزود لآخر، فالكشف تقريبي بالضرورة: قناة رياضة باسم غير
     معتاد قد لا تظهر، وقناة غير رياضية تحمل كلمة «sport» في اسمها قد
     تظهر — والقسم يذكر المجموعات التي اعتمد عليها ليكون ذلك واضحاً. */
  var SPORT_KEYS = ['sport', 'سبورت', 'bein', 'ssc', 'thamanya', 'ثمانية', 'alkass', 'الكاس',
    'الرياضية', 'رياضة', 'ابوظبي', 'أبوظبي', 'on time', 'أون تايم', 'دبي الرياضية', 'shahid sport'];
  function isSportsChannel(ch) {
    var hay = AZ.sports.normalize((ch.group || '') + ' ' + (ch.name || ''));
    for (var i = 0; i < SPORT_KEYS.length; i++) if (hay.indexOf(SPORT_KEYS[i]) >= 0) return true;
    return false;
  }

  function dayLabel(d) {
    var now = new Date();
    var word = d.toDateString() === now.toDateString() ? 'اليوم'
      : new Date(now.getTime() + 86400000).toDateString() === d.toDateString() ? 'غداً'
      : new Date(now.getTime() - 86400000).toDateString() === d.toDateString() ? 'أمس' : '';
    var date = d.toLocaleDateString('ar', { weekday: 'long', day: 'numeric', month: 'long' });
    return word ? word + ' — ' + date : date;
  }

  function matchNode(m) {
    var n = matchCard(m, function () { playMatch(m); });
    n.setAttribute('data-match', m.id);
    return n;
  }

  /* ---- المباريات: مباشر + جدول مجمّع بالأيام ---- */
  function renderMatches(all, failed) {
    clear(liveHolder); clear(schedHolder);
    var live = all.filter(function (m) { return m.state === 'live'; });
    if (failed) {
      liveHolder.appendChild(el('div.muted', { style: { fontSize: '2.2rem' }, text: 'تعذّر تحميل بيانات المباريات — تحقق من الاتصال ثم اضغط «↻ تحديث النتائج».' }));
    } else if (!live.length) {
      liveHolder.appendChild(el('div.muted', { style: { fontSize: '2.2rem' }, text: 'لا توجد مباريات مباشرة الآن — القادمة في الجدول أدناه.' }));
    } else {
      var lrow = liveHolder.appendChild(el('div.row.sx'));
      live.forEach(function (m) { lrow.appendChild(matchNode(m)); });
      if (liveTitle) liveTitle.textContent = 'مباريات مباشرة 🔴 (' + live.length + ')';
    }
    if (failed) {
      schedHolder.appendChild(el('div.muted', { style: { fontSize: '2.2rem' }, text: 'الجدول غير متاح الآن — أعد المحاولة بعد قليل.' }));
      return;
    }
    if (!all.length) {
      schedHolder.appendChild(el('div.muted', { style: { fontSize: '2.2rem' }, text: 'لا توجد مباريات هذا الأسبوع في الدوريات المتاحة (الإنجليزي وروشن ودوري الأبطال).' }));
      return;
    }
    /* Group by day, earliest first; inside a day: live, then scheduled by
       time, then finished (today's results sit at the end of today's group). */
    var order = { live: 0, scheduled: 1, postponed: 2, finished: 3 };
    var days = {}, keys = [];
    all.forEach(function (m) {
      var k = m.date.toDateString();
      if (!days[k]) { days[k] = []; keys.push(k); }
      days[k].push(m);
    });
    keys.sort(function (a, b) { return new Date(a) - new Date(b); });
    keys.forEach(function (k) {
      var list = days[k].sort(function (a, b) { return order[a.state] - order[b.state] || a.date - b.date; });
      schedHolder.appendChild(el('div.grid-title', { text: dayLabel(list[0].date) }));
      var row = schedHolder.appendChild(el('div.row.sx'));
      list.forEach(function (m) { row.appendChild(matchNode(m)); });
    });
  }

  function loadMatches() {
    return Promise.all(AZ.sports.LEAGUES.map(function (l) { return AZ.sports.matches(l).catch(function () { return null; }); }))
      .then(function (r) {
        var failed = r.every(function (x) { return x === null; });
        var all = [];
        r.forEach(function (x) { if (x) all = all.concat(x); });
        var order = { live: 0, scheduled: 1, postponed: 2, finished: 3 };
        all.sort(function (a, b) { return order[a.state] - order[b.state] || (a.state === 'finished' ? b.date - a.date : a.date - b.date); });
        if (document.contains(root)) renderMatches(all, failed);
      });
  }

  /* ---- قنوات الرياضة من الاشتراك + Now/Next من EPG ---- */
  function renderSportsChannels(list, groups) {
    clear(chanHolder);
    if (!hasIptv()) {
      chanHolder.appendChild(el('div.muted', { style: { fontSize: '2.2rem' }, text: 'أضف اشتراك قنوات من الإعدادات لتظهر قنوات الرياضة هنا.' }));
      chanHolder.appendChild(el('div.btn.primary.f', { tabindex: -1, text: 'فتح الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } }));
      return;
    }
    if (!list.length) {
      chanHolder.appendChild(el('div.muted', { style: { fontSize: '2.2rem' },
        text: 'لم أجد قنوات رياضة في اشتراكك (البحث بالاسم/المجموعة: beIN، SSC، ثمانية، الكاس…). إن كانت قنواتك الرياضية بأسماء أخرى فستظهر في شاشة «القنوات».' }));
      return;
    }
    chanHolder.appendChild(el('div.muted', { style: { fontSize: '1.9rem', marginBottom: '1rem' },
      text: 'من مجموعات: ' + groups.join('، ') + ' — اضغط أي قناة لمشاهدتها مباشرة.' }));
    var row = chanHolder.appendChild(el('div.row.sx'));
    var lines = [];
    list.forEach(function (ch, i) {
      var wrap = el('div', { style: { width: '24rem', flex: 'none' } });
      wrap.appendChild(AZ.ui.channelTile(ch, function () {
        AZ.player.play({ url: ch.url, title: ch.name, sub: ch.group, live: true, list: list, index: i });
      }));
      var line = wrap.appendChild(el('div.sp-now', { text: 'جارِ تحميل البرنامج…' }));
      lines.push(line);
      row.appendChild(wrap);
    });
    enrichEpg(list, lines);
  }

  /* EPG in batches of 4 (same rhythm as the guide screen): a channel whose
     provider ships no guide keeps the honest "no guide" line. */
  function enrichEpg(list, lines) {
    var i = 0;
    function batch() {
      if (!document.contains(root)) return;
      var chunk = list.slice(i, i + 4), base = i; i += 4;
      if (!chunk.length) return;
      Promise.all(chunk.map(function (ch) {
        var acc = ch.src ? accountById(ch.src) : null;
        if (!acc || !AZ.epg) return Promise.resolve(null);
        return AZ.epg.nowNext(acc, ch).catch(function () { return null; });
      })).then(function (rs) {
        if (!document.contains(root)) return;
        rs.forEach(function (r, j) {
          var line = lines[base + j];
          if (!line) return;
          if (!r || (!r.now && !r.next)) { line.textContent = 'لا يوجد دليل لهذه القناة'; return; }
          var parts = [];
          if (r.now) parts.push('الآن: ' + r.now.title);
          if (r.next) parts.push('التالي: ' + r.next.title + ' ' + AZ.fmtClock(r.next.start));
          line.textContent = parts.join('  •  ');
        });
        batch();
      });
    }
    batch();
  }

  function loadSportsChannels() {
    AZ.channels.load().then(function (d) {
      if (!document.contains(root)) return;
      var list = (d.channels || []).filter(isSportsChannel).slice(0, 12);
      var seen = {}, groups = [];
      list.forEach(function (c) { if (c.group && !seen[c.group]) { seen[c.group] = 1; groups.push(c.group); } });
      renderSportsChannels(list, groups);
    }).catch(function () {
      if (document.contains(root)) renderSportsChannels([], []);
    });
  }

  /* ---- الجداول ---- */
  function loadTables() {
    AZ.sports.LEAGUES.forEach(function (l) {
      var holder = tableHolder.appendChild(el('div', { style: { flex: 'none' } }));
      AZ.sports.table(l).then(function (rows) {
        if (rows.length && document.contains(root)) holder.appendChild(tableCard(l, rows));
      }).catch(function () { });
    });
  }

  /* ---- عدّاد موعد الفانتازي (نُقل هنا من «مساحتي»، 2026-12-09) ---- */
  function loadDeadline() {
    if (!AZ.space || !AZ.space.deadline) return;
    AZ.sports.fantasy().then(function (f) {
      if (document.contains(root)) fanHolder.appendChild(AZ.space.deadline(f));
    }).catch(function () { });
  }

  /* Refresh in place (manual button + 60 s timer): keep the user's focus
     on the same match when it is still there. Skipped while a modal or
     the player is open, so a refresh never steals the screen mid-action. */
  function refreshScores() {
    if (!root || !document.contains(root)) return;
    if ($('#layer') && $('#layer').firstChild) return;
    if (AZ.player && AZ.player.isOpen()) return;
    var ae = document.activeElement;
    var key = ae && ae.getAttribute ? ae.getAttribute('data-match') : null;
    loadMatches().then(function () {
      if (key && document.contains(root)) {
        var back = root.querySelector('[data-match="' + key.replace(/"/g, '') + '"]');
        if (back) AZ.nav.focus(back);
      }
    });
  }

  function build() {
    clear(root);
    var scroll = root.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
    scroll.appendChild(el('h1', { text: '⚽ وضع الرياضة' }));
    scroll.appendChild(el('div.muted', { style: { fontSize: '2.1rem', marginTop: '-1rem', marginBottom: '1rem' },
      text: 'مباريات مباشرة وجدول وقنوات رياضة — اضغط أي مباراة لفتح قناتها الناقلة، أو لمشاهدتها بتعليق قناة أخرى (الصوت الثنائي).' }));
    scroll.appendChild(el('div.btn.f', { tabindex: -1, text: '↻ تحديث النتائج', onclick: function () { refreshScores(); AZ.toast('جارِ تحديث النتائج…'); } }));

    liveTitle = scroll.appendChild(el('h2', { text: 'مباريات مباشرة 🔴' }));
    liveHolder = scroll.appendChild(el('div'));
    liveHolder.appendChild(AZ.ui.loading('جارِ تحميل المباريات…'));

    scroll.appendChild(el('h2', { text: 'جدول المباريات' }));
    schedHolder = scroll.appendChild(el('div'));
    schedHolder.appendChild(AZ.ui.loading('جارِ تحميل الجدول…'));

    scroll.appendChild(el('h2', { text: 'قنوات الرياضة' }));
    chanHolder = scroll.appendChild(el('div'));
    chanHolder.appendChild(AZ.ui.loading('جارِ تحميل القنوات…'));

    scroll.appendChild(el('h2', { text: 'ترتيب الدوري' }));
    tableHolder = scroll.appendChild(el('div.row.sx', { style: { alignItems: 'flex-start' } }));

    fanHolder = scroll.appendChild(el('div'));

    noteEl = scroll.appendChild(el('div.muted', { style: { fontSize: '1.9rem', marginTop: '1rem' },
      text: 'المصادر: نتائج وجداول الدوري الإنجليزي ودوري روشن ودوري أبطال أوروبا من ESPN (مباشرة من الإنترنت، بلا اشتراك)؛ القناة الناقلة البريطانية من قوائم live-footballontv.com للدوري الإنجليزي فقط — ولكل بطولة تُعرض أيضاً قنواتها الأوروبية المعروفة (Sky وTNT وCanal+ وDAZN وغيرها) إن وُجدت في اشتراكك، والأعلى جودة 4K أولاً؛ قنوات الرياضة وبرامجها من اشتراكك ودليل مزودك، فإن لم يوفّر مزودك دليلاً ظهر «لا يوجد دليل».' }));

    loadMatches();
    loadSportsChannels();
    loadTables();
    loadDeadline();
  }

  return {
    render: function (n) {
      root = n;
      build();
      timer = setInterval(refreshScores, 60000);
    },
    destroy: function () { if (timer) { clearInterval(timer); timer = null; } }
  };
};
