/* "مساحتي": صفحة عامة هادئة + ألعاب كرة القدم فقط (2026-12-09).
   كل شيء رياضي (المباريات والجداول والدوريات وعدّاد الفانتازي) انتقل
   إلى «وضع الرياضة» (sportsmode.js)؛ سجل Trakt ومفضلاته وسجل المشاهدة
   في «لوحتي» (dashboard.js). يبقى هنا: ترويسة AZ.space.header (الاسم
   والطقس والصلاة القادمة ومواقيت الصلاة وتاريخ اليوم وعدّاد رمضان)،
   بطاقة الأذكار والتسبيح، تبديل الملفات (بنية تحتية: لكل ملف مفضلته
   و«متابعة المشاهدة» الخاصة به)، وبطاقة إضافة الاشتراك/السيرفر،
   وبطاقة الدخول إلى «وضع الرياضة»، وألعاب كرة القدم وحدها من المحتوى
   الرياضي. بطاقات المباريات/الجداول وفتح القناة (matchCard/tableCard/
   playMatch/pickSound) بقيت في هذا الملف لأن «وضع الرياضة» يستعملها —
   هي دوال مشتركة، لا أقسام معروضة هنا. */
function fmtMatchTime(d) {
  var now = new Date(), day = d.toDateString() === now.toDateString() ? 'اليوم'
    : new Date(now.getTime() + 86400000).toDateString() === d.toDateString() ? 'غدًا'
    : new Date(now.getTime() - 86400000).toDateString() === d.toDateString() ? 'أمس'
    : d.toLocaleDateString('ar', { weekday: 'long' });
  var h = d.getHours(), m = d.getMinutes();
  return day + ' ' + h + ':' + (m < 10 ? '0' : '') + m;
}

function logoImg(url, size) {
  var i = el('img', { src: url || '', alt: '', style: { width: size, height: size, objectFit: 'contain' } });
  i.onerror = function () { i.style.visibility = 'hidden'; };
  return i;
}

function matchCard(m, onclick) {
  var status;
  if (m.state === 'live') status = el('div', { style: { color: '#e6332a', fontWeight: 900 }, text: '● مباشر ' + (m.clock || '') });
  else if (m.state === 'finished') status = el('div.muted', { text: 'انتهت' });
  else if (m.state === 'postponed') status = el('div.muted', { text: 'مؤجلة' });
  else status = el('div.muted', { text: fmtMatchTime(m.date) });
  function side(c) { return el('div', { style: { width: '13rem', textAlign: 'center' } }, [el('div', { style: { display: 'flex', justifyContent: 'center' } }, logoImg(c.logo, '7rem')), el('div', { style: { fontSize: '2rem', fontWeight: 700, marginTop: '.8rem' }, text: AZ.sports.arabicClub(c) })]); }
  var mid = m.hs !== null && m.hs !== undefined ? el('div', { dir: 'ltr', style: { fontSize: '4.4rem', fontWeight: 900 }, text: m.hs + ' - ' + m.as })
    : el('div.muted', { style: { fontSize: '3rem', fontWeight: 900 }, text: 'VS' });
  var ch = AZ.sports.foreignLabel(m);
  return el('div.card.f', { tabindex: -1, onclick: onclick, style: { width: '42rem', padding: '2rem', background: '#211f1f' } }, [
    el('div', { style: { display: 'flex', justifyContent: 'space-between', fontSize: '1.9rem', marginBottom: '1.4rem' } }, [status, el('div.muted', { text: m.league.short })]),
    el('div', { style: { display: 'flex', alignItems: 'center', justifyContent: 'space-between' } }, [side(m.home), mid, side(m.away)]),
    el('div.muted', { style: { fontSize: '1.7rem', marginTop: '1.4rem', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' },
      text: (ch ? '🌍 ' + ch + '  •  ' : '') + 'عربيًا: ' + m.league.arab })
  ]);
}

/* 2026-12-09: a match opens the list of every channel in your subscription
   that carries it — the foreign (European) broadcasters first, then the
   Arabic ones, each list 4K/UHD/HDR first. Each channel: watch, picture +
   Arabic commentary (two-channel screen), multiview, add to favourites. */
function playMatch(m) {
  if (!hasIptv()) { AZ.toast('أضف اشتراك القنوات أولاً من الإعدادات'); return; }
  AZ.toast('جارِ البحث عن القنوات…');
  AZ.channels.load().then(function (d) {
    var opts = AZ.sports.matchOptions(m, d.channels || []);
    if (!opts.foreign.length && !opts.arabic.length) {
      AZ.toast('ما لقيت ' + (AZ.sports.foreignNames(m)[0] || m.league.arab) + ' ولا ' + m.league.arab + ' في قنواتك', 4000); return;
    }
    var title = AZ.sports.arabicClub(m.home) + ' × ' + AZ.sports.arabicClub(m.away);
    AZ.ui.modal(function (box, close) {
      box.appendChild(el('h2', { text: title }));
      box.appendChild(el('p.muted', { style: { fontSize: '1.8rem', marginTop: 0 }, text: m.league.name + ' · القنوات اللي تنقل المباراة في اشتراكك — الأعلى جودة أولاً' }));
      function row(ch) {
        var fav = el('div.btn.f', { tabindex: -1, text: AZ.store.isFav(ch.id) ? '★ في المفضلة' : '☆ أضف للمفضلة', onclick: function () {
          var on = AZ.store.toggleFav(ch);
          fav.textContent = on ? '★ في المفضلة' : '☆ أضف للمفضلة';
          AZ.toast(on ? 'أضيفت إلى المفضلة ★' : 'أزيلت من المفضلة');
        } });
        var kids = [];
        if (AZ.sports.quality(ch) === 0) kids.push(el('span', { style: { background: '#e50914', color: '#fff', borderRadius: '1rem', padding: '.2rem 1rem', fontSize: '1.4rem', fontWeight: 900, marginInlineEnd: '1rem' }, text: '4K HDR' }));
        kids.push(el('span.grow', { style: { fontSize: '2rem', fontWeight: 700 }, text: ch.name }));
        return el('div', { style: { display: 'flex', alignItems: 'center', flexWrap: 'wrap', gap: '.6rem', padding: '.8rem 1.2rem', marginBottom: '.6rem', background: 'rgba(255,255,255,.05)', borderRadius: '1.2rem' } }, [
          el('div', { style: { display: 'flex', alignItems: 'center', flex: '1 1 26rem', minWidth: 0 } }, kids),
          el('div.btn.primary.f', { tabindex: -1, text: '▶ مشاهدة', onclick: function () {
            close();
            AZ.player.play({ url: ch.url, title: title, sub: ch.name, live: true, list: [ch], index: 0 });
          } }),
          el('div.btn.f', { tabindex: -1, text: '🔊 مع معلق عربي', onclick: function () {
            close();
            setTimeout(function () { pickSound(ch, m, d.channels); }, 0);
          } }),
          el('div.btn.f', { tabindex: -1, text: '▦ شاشة متعددة', onclick: function () {
            close();
            /* The picked channel plus the match's best Arabic channel; more
               screens are added from the multiview panel as before. */
            var list = [ch], ar = opts.arabic.filter(function (c) { return c.url !== ch.url; })[0];
            if (ar) list.push(ar);
            setTimeout(function () { AZ.player.multi(list, {}); }, 0);
          } }),
          fav
        ]);
      }
      if (opts.foreign.length) {
        box.appendChild(el('h3', { text: '🌍 القنوات الأجنبية' }));
        opts.foreign.forEach(function (c) { box.appendChild(row(c)); });
      } else {
        box.appendChild(el('p.muted', { style: { fontSize: '1.7rem' }, text: 'ما لقيت قناة أجنبية للمباراة في اشتراكك (' + AZ.sports.foreignNames(m).slice(0, 4).join('، ') + ')' }));
      }
      if (opts.arabic.length) {
        box.appendChild(el('h3', { text: 'القنوات العربية — ' + m.league.arab }));
        opts.arabic.forEach(function (c) { box.appendChild(row(c)); });
      }
      box.appendChild(el('div', { style: { marginTop: '1.4rem' } }, [el('div.btn.f', { tabindex: -1, text: 'إغلاق', onclick: close })]));
    });
  });
}

/* Sound from another channel (e.g. Arabic commentary): the match's Arabic channel first, then search.
   Opens the two-channel screen, which lines the two up by itself. */
function pickSound(picture, m, channels) {
  var norm = function (s) { return AZ.sports.normalize(String(s || '').replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/[\u0654\u0655\u064b-\u0652]/g, '')).replace(/[^a-z0-9\u0600-\u06ff ]/g, ' ').replace(/\s+/g, ' ').trim(); };
  var target = norm(m.league.arab || '');
  var suggested = target ? channels.filter(function (c) { return c.url !== picture.url && norm(c.name).indexOf(target) >= 0; }).slice(0, 12) : [];
  AZ.ui.modal(function (box, close) {
    box.appendChild(el('h2', { text: 'صوت من أي قناة؟' }));
    box.appendChild(el('p.muted', { style: { fontSize: '1.8rem', marginTop: 0 }, text: 'الصورة: ' + picture.name + ' — بعد الاختيار اضغط «مزامنة تلقائية» لمطابقة القناتين' }));
    var f = AZ.ui.field('ابحث عن قناة الصوت', '', {});
    box.appendChild(f.node);
    var list = box.appendChild(el('div'));
    function choose(c) {
      close();
      AZ.player.dual(picture, c, {});
    }
    function draw(items, empty) {
      clear(list);
      if (!items.length) { list.appendChild(el('p.muted', { text: empty })); return; }
      items.forEach(function (c) {
        list.appendChild(el('div.item-line.f', { tabindex: -1, onclick: function () { choose(c); } }, [
          el('span', { text: c.name }), el('span.muted', { style: { marginInlineStart: '1.2rem', fontSize: '1.6rem' }, text: c.group || '' })
        ]));
      });
    }
    draw(suggested, 'اكتب اسم القناة في البحث، مثل beIN');
    var timer;
    f.input.addEventListener('input', function () {
      clearTimeout(timer);
      timer = setTimeout(function () {
        var q = norm(f.input.value);
        if (!q) { draw(suggested, 'اكتب اسم القناة في البحث'); return; }
        var hits = [];
        for (var i = 0; i < channels.length && hits.length < 40; i++) {
          if (channels[i].url !== picture.url && norm(channels[i].name).indexOf(q) >= 0) hits.push(channels[i]);
        }
        draw(hits, 'لا توجد قناة بهذا الاسم');
      }, 250);
    });
  });
}

function tableCard(league, rows) {
  var box = el('div.box', { style: { width: '62rem', flex: 'none' } }, [el('h2', { style: { marginTop: 0 }, text: league.name })]);
  rows.slice(0, 20).forEach(function (r) {
    box.appendChild(el('div.item-line.f', { tabindex: -1, style: { padding: '.7rem 1.4rem', marginBottom: '.3rem' } }, [
      el('div', { style: { width: '3.4rem', fontWeight: 800 }, text: r.rank }),
      logoImg(r.club.logo, '3.4rem'),
      el('div.grow', { text: AZ.sports.arabicClub(r.club) }),
      el('div.muted', { style: { width: '4rem', textAlign: 'center' }, text: r.played }),
      el('div', { dir: 'ltr', style: { width: '5rem', textAlign: 'center' }, text: (r.gd > 0 ? '+' : '') + r.gd }),
      el('div', { style: { width: '5rem', textAlign: 'center', fontWeight: 900 }, text: r.points })
    ]));
  });
  return box;
}

AZ.screens.myspace = function () {
  var root, fantasyData = null;
  function build() {
    clear(root);
    var scroll = root.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
    scroll.appendChild(AZ.space.header());
    /* 2026-12-09 — دخول «وضع الرياضة»: مباريات مباشرة وجدول وقنوات رياضة
       في شاشة مخصصة (sportsmode.js)؛ أقسام «مساحتي» نفسها تبقى كما هي. */
    var spBox = scroll.appendChild(el('div.box', { style: { display: 'flex', alignItems: 'center', gap: '2rem', flexWrap: 'wrap' } }));
    spBox.appendChild(el('div.grow', null, [
      el('div', { style: { fontWeight: 900, fontSize: '2.8rem' }, text: '⚽ وضع الرياضة' }),
      el('div.muted', { style: { fontSize: '1.9rem', marginTop: '.6rem' }, text: 'مباريات مباشرة وجدول وقنوات رياضة — واضغط أي مباراة لفتح قناتها أو لمشاهدتها بتعليق قناة أخرى.' })
    ]));
    spBox.appendChild(el('div.btn.primary.f', { tabindex: -1, text: 'فتح وضع الرياضة', onclick: function () { AZ.ui.push(AZ.screens.sports()); } }));
    /* Profiles (Phase 3): each person gets their own favourites + continue
       watching; an optional 4-digit PIN guards switching. Settings stay shared. */
    (function profilesRow() {
      var active = AZ.store.activeProfile();
      var box = scroll.appendChild(el('div.box', { style: { display: 'flex', alignItems: 'center', gap: '2rem', flexWrap: 'wrap' } }));
      box.appendChild(el('div', { style: { fontWeight: 900, fontSize: '2.8rem' }, text: '👤 الملف: ' + AZ.store.activeProfileName() }));
      box.appendChild(el('div.btn.f', { tabindex: -1, text: 'تبديل الملف', onclick: function () {
        AZ.ui.modal(function (m, close) {
          m.appendChild(el('h2', { text: 'اختر ملفاً' }));
          function pick(p) {
            if (p.pin) {
              clear(m);
              m.appendChild(el('h2', { text: 'أدخل PIN ملف «' + p.name + '»' }));
              var f = AZ.ui.field('رمز PIN (4 أرقام)', '', { password: true, ltr: true });
              m.appendChild(f.node);
              var err = m.appendChild(el('div.muted', { style: { color: '#e6332a' } }));
              m.appendChild(el('div', null, [
                el('div.btn.primary.f', { tabindex: -1, text: 'دخول', onclick: function () {
                  /* Phase 4: hashed PIN + 60 s lock after 5 wrong tries. */
                  var lockUntil = AZ.store.pinLockUntil(p.id);
                  if (lockUntil > Date.now()) {
                    err.textContent = 'مقفل مؤقتاً بعد محاولات كثيرة — حاول بعد ' + Math.ceil((lockUntil - Date.now()) / 1000) + ' ثانية';
                    return;
                  }
                  if (AZ.store.checkPin(p, f.input.value.trim())) { AZ.store.clearPinFails(p.id); close(); doSwitch(p); }
                  else {
                    var n = AZ.store.notePinFail(p.id);
                    err.textContent = n >= 5 ? 'محاولات كثيرة — الملف مقفل لمدة دقيقة' : 'رمز غير صحيح';
                  }
                } }),
                el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
              ]));
              AZ.nav.focus(f.input);
              return;
            }
            close(); doSwitch(p);
          }
          function doSwitch(p) {
            AZ.store.setActiveProfile(p.id);
            AZ.toast('الملف النشط: ' + p.name);
            build();
          }
          var all = [{ id: '', name: 'العائلة', pin: '', color: '#e6332a' }].concat(AZ.store.profiles());
          all.forEach(function (p) {
            m.appendChild(el('div.item-line.f', { tabindex: -1, onclick: function () { pick(p); } }, [
              el('div', { style: { width: '3.4rem', height: '3.4rem', borderRadius: '50%', background: p.color || '#e6332a', flex: 'none' } }),
              el('div.grow', { text: p.name + (p.id === active ? ' ✓' : '') + (p.pin ? '  🔒' : '') })
            ]));
          });
          m.appendChild(el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close }));
        });
      } }));
      box.appendChild(el('div.btn.f', { tabindex: -1, text: '+ ملف جديد', onclick: function () {
        AZ.ui.modal(function (m, close) {
          m.appendChild(el('h2', { text: 'ملف جديد' }));
          var name = AZ.ui.field('اسم الملف، مثل سارة', '');
          var pin = AZ.ui.field('رمز PIN اختياري (4 أرقام)', '', { ltr: true });
          m.appendChild(name.node); m.appendChild(pin.node);
          m.appendChild(el('p.muted', { style: { fontSize: '1.9rem' }, text: 'لكل ملف مفضلته و«متابعة المشاهدة» الخاصة به. الإعدادات والحسابات مشتركة بين كل الملفات.' }));
          m.appendChild(el('div', null, [
            el('div.btn.primary.f', { tabindex: -1, text: 'إنشاء والتبديل إليه', onclick: function () {
              var p = AZ.store.addProfile(name.input.value, pin.input.value);
              close();
              AZ.store.setActiveProfile(p.id);
              AZ.toast('الملف النشط: ' + p.name);
              build();
            } }),
            el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })
          ]));
        });
      } }));
      if (active) {
        box.appendChild(el('div.btn.f', { tabindex: -1, text: 'حذف هذا الملف', onclick: function () {
          AZ.ui.confirm('حذف ملف «' + AZ.store.activeProfileName() + '»؟ (تُحذف مفضلته وسجل مشاهدته)', 'حذف', function () {
            AZ.store.removeProfile(active);
            AZ.toast('تم الحذف — الملف النشط: العائلة');
            build();
          });
        } }));
      }
    })();

    /* 2026-12-08: بطاقة بارزة لإضافة الاشتراك/السيرفر لمن ليس لديه حسابات —
       التطبيق يفتح على «مساحتي» حتى بلا سيرفر، فلا يضيع طريق إدخال البيانات. */
    if (!AZ.store.accounts().length && !AZ.store.playlists().length && !AZ.store.jellyfin()) {
      var addBox = scroll.appendChild(el('div.box', { style: { border: '2px solid #e6332a' } }));
      addBox.appendChild(el('div', { style: { fontWeight: 900, fontSize: '2.8rem' }, text: '📺 أضف اشتراكك أو سيرفرك' }));
      addBox.appendChild(el('p.muted', { style: { fontSize: '2rem' }, text: 'أضف اشتراك IPTV (Xtream أو M3U) أو سيرفر Jellyfin من الإعدادات لتشاهد قنواتك وأفلامك هنا.' }));
      addBox.appendChild(el('div.btn.primary.f', { tabindex: -1, text: 'فتح الإعدادات', onclick: function () { AZ.ui.goTab('settings'); } }));
    }

    /* ألعاب كرة القدم — وحدها من المحتوى الرياضي في «مساحتي» (2026-12-09:
       المباريات والجداول انتقلت إلى «وضع الرياضة»). */
    scroll.appendChild(el('h2', { text: 'ألعاب كورة' }));
    scroll.appendChild(el('div.muted', { style: { fontSize: '1.9rem', marginTop: '-1rem', marginBottom: '1rem' }, text: 'لغز رقم ' + AZ.quiz.dayNumber() + ' · دوري الأبطال، روشن، والبريميرليغ · نقاطك اليوم: ' + AZ.quiz.todayPoints() }));
    var grid = scroll.appendChild(el('div', { style: { display: 'flex', flexWrap: 'wrap', gap: '2rem' } }));
    AZ.games.list.forEach(function (g) {
      grid.appendChild(el('div.card.f', { tabindex: -1, style: { width: '38rem', padding: '2.2rem', background: g.party ? '#3a2a1a' : '#1f2440' }, onclick: function () {
        if (g.fantasy && !fantasyData) { AZ.toast('جارِ تحميل بيانات الفانتازي…'); return; }
        AZ.ui.push(AZ.games.screen(g.id, fantasyData));
      } }, [
        el('div', { style: { display: 'flex', justifyContent: 'space-between', alignItems: 'baseline' } }, [
          el('div', { style: { fontWeight: 900, fontSize: '2.8rem' }, text: g.ar }),
          el('div', { dir: 'ltr', style: { fontWeight: 900, fontSize: '1.7rem', color: '#f2ebdb' }, text: g.title })]),
        el('div.muted', { style: { fontSize: '1.7rem', marginTop: '.8rem', minHeight: '7.5rem', lineHeight: 1.45 }, text: g.about }),
        el('div', { style: { fontSize: '1.5rem', marginTop: '.6rem', color: '#f2ebdb' }, text: g.phone ? '📱 تحكم من الجوال' : g.party ? '👥 للعب جماعي' : '⏱ ' + g.min + ' دقائق' })
      ]));
    });

    /* بيانات الفانتازي للألعاب فقط (hl/badge/scout) — بلا عرض هنا؛ عدّاد
       موعد الفانتازي انتقل مع بقية الرياضة إلى «وضع الرياضة». */
    AZ.sports.fantasy().then(function (f) { fantasyData = f; }).catch(function () { });

    /* أذكار وتسبيح (2026-12-09): بطاقة ذكر تتبدل بهدوء كل 20 ثانية،
       وعدّادات تسبيح/حمد/تكبير/استغفار تُحفظ لكل ملف. */
    if (AZ.space.dhikrCard) scroll.appendChild(AZ.space.dhikrCard());
    if (AZ.space.tasbihCard) scroll.appendChild(AZ.space.tasbihCard());

    scroll.appendChild(el('div.muted', { style: { fontSize: '1.8rem', marginTop: '1rem' },
      text: 'اترك الصفحة مفتوحة وسيظهر الوضع المحيطي بعد 90 ثانية من الخمول — شرائح هادئة من بوستراتك مع الساعة، وأي زر يوقفه.' }));
  }
  return {
    render: function (n) { root = n; build(); },
    destroy: function () { }
  };
};

/* ---------------- Football games ---------------- */
AZ.games = (function () {
  var list = [
    { id: 'grid', title: 'THE GRID', ar: 'الشبكة', min: 5, about: 'اكتب اسم لاعب يجمع الذي فوقه والذي بجانبه. ٣ مستويات.' },
    { id: 'top10', title: 'TOP 10', ar: 'توب ١٠', min: 3, about: 'سمِّ اللاعبين الذين في القائمة. أي اسم صحيح يظهر في مكانه.' },
    { id: 'career', title: 'CAREER PATH', ar: 'مسيرة لاعب', min: 3, about: '٥ لاعبين من الأسهل إلى الأصعب: من شعارات أنديته بالترتيب، اعرف من هو.' },
    { id: 'whoseXI', title: 'WHOSE XI?', ar: 'تشكيلة من؟', min: 2, about: '١١ علم في الملعب: اعرف الفريق من جنسيات تشكيلته.' },
    { id: 'whoFits', title: 'WHO FITS', ar: 'من يجمعهم؟', min: 2, about: '٣ شروط و١٥ ثانية: سمِّ لاعباً يجمعها. ٥ أسئلة.' },
    { id: 'nameXI', title: 'NAME THE XI', ar: 'سمّ الـXI', min: 5, about: 'مباراة كبيرة: سمِّ الـ١١ الذين بدأوا.' },
    { id: 'draw', title: 'THE DRAW', ar: 'القرعة', min: 4, about: '١٦ لاعباً: قسّمهم إلى ٤ مجموعات، كل ٤ يجمعهم شيء. ٤ أخطاء.' },
    { id: 'regulars', title: 'REGULARS', ar: 'العشرة', min: 4, about: 'سمِّ ١٠ لاعبين لعبوا بجانب اللاعب النجم.' },
    { id: 'rankSix', title: 'RANK SIX', ar: 'رتّب الستة', min: 3, about: 'رتّب ٦ حسب رقم في ٥ محاولات.' },
    { id: 'hex', title: 'CONNECTIONS', ar: 'الخلية', min: 4, about: 'لاعب يُضيء أكثر خانات ملتصقة ببعضها، والنقاط تتضاعف.' },
    { id: 'photo', title: 'GUESS THE PLAYER', ar: 'خمّن اللاعب', min: 3, about: 'صورة لاعب وأربعة أسماء: اختر الاسم الصحيح. ١٠ جولات وأفضل نتيجة محفوظة.' },
    { id: 'logo', title: 'GUESS THE CLUB', ar: 'خمّن النادي', min: 3, about: 'شعار نادٍ وأربعة أسماء: اختر النادي الصحيح. ١٠ جولات وأفضل نتيجة محفوظة.' },
    { id: 'trivia', title: 'FOOTBALL QUIZ', ar: 'أسئلة كرة القدم', min: 3, about: '١٠ أسئلة معلومات من كل البطولات، مع تلميح ونقاط وأفضل نتيجة.' },
    { id: 'scorer', title: 'TOP SCORER', ar: 'هداف الدوري', min: 2, about: 'من سجل أكثر؟ ومن الهداف التاريخي لناديك؟ أسئلة من أرقام حقيقية.' },
    { id: 'pens', title: 'PENALTY SHOOTOUT', ar: 'ركلات الترجيح', min: 2, about: 'سدد ٥ ركلات وتصدَّ لخمس: اختر الزاوية بالريموت أو بالأرقام.' },
    { id: 'blitz', title: '60-SECOND BLITZ', ar: 'تحدٍّ ضد الوقت', min: 2, about: '٦٠ ثانية وأسئلة سريعة: كم إجابة صحيحة تستطيع جمعها؟' },
    { id: 'phone', title: 'PHONE CONTROL', ar: 'التحكم من الجوال', phone: true, about: 'امسح الرمز بهاتفك واستخدمه كوحدة تحكم للألعاب (عبر الشبكة المحلية).' },
    { id: 'board', title: 'QUESTION BOARD', ar: 'لوحة الأسئلة', party: true, about: 'فريقان أو أكثر: ٦ تصنيفات × ٦ أسئلة، ووسائل مساعدة للعب الجماعي.' },
    { id: 'threes', title: 'THREE THREES', ar: 'الثلاث ثلاثات', party: true, about: '٦٠ مربعاً: الإجابة الصحيحة تعطيك مربعاً، وأول فريق يكمل ٣ ثلاثيات يفوز.' },
    { id: 'hl', title: 'HIGHER OR LOWER', ar: 'أكثر ولا أقل', min: 2, fantasy: true, about: 'هل نقاط فانتازي اللاعب التالي أكثر أم أقل؟ أول خطأ وتنتهي اللعبة.' },
    { id: 'badge', title: 'GUESS THE BADGE', ar: 'خمّن الشعار', min: 2, fantasy: true, about: 'جزء مكبّر من شعار نادي: اعرف النادي. ٥ شعارات.' },
    { id: 'scout', title: 'SCOUT', ar: 'الكشّاف', min: 4, fantasy: true, about: 'لاعب سري في البريميرليغ و٨ محاولات: كل اسم يوضح لك إن كان قريباً أم بعيداً.' }
  ];
  function rand(a) { return a[Math.floor(Math.random() * a.length)]; }
  function shuffle(a) { a = a.slice(); for (var i = a.length - 1; i > 0; i--) { var j = Math.floor(Math.random() * (i + 1)); var t = a[i]; a[i] = a[j]; a[j] = t; } return a; }
  function norm(s) { return AZ.sports.normalize(s).replace(/-/g, ' ').replace(/'/g, '').trim(); }

  /* Text field + matching player names (English), like the Apple TV PlayerPicker. */
  function picker(players, prompt, onPick) {
    var wrap = el('div');
    var results = el('div');
    var f = AZ.ui.field(prompt, '', { ltr: true, onEnter: function () { var first = $('.item-line', results); if (first) AZ.nav.focus(first); } });
    function update() {
      clear(results);
      var q = norm(f.input.value);
      if (q.length < 2) return;
      var hits = players.filter(function (p) { var w = norm(p.web), u = norm(p.full); return w.indexOf(q) === 0 || u.indexOf(q) === 0 || u.indexOf(' ' + q) >= 0 || w.indexOf(q) >= 0; })
        .sort(function (a, b) { return b.points - a.points; }).slice(0, 6);
      if (!hits.length) results.appendChild(el('div.muted', { style: { fontSize: '1.9rem' }, text: 'لم أجد لاعباً بهذا الاسم — اكتب الاسم بالإنجليزي' }));
      hits.forEach(function (p) {
        results.appendChild(el('div.item-line.f', { tabindex: -1, onclick: function () { f.input.value = ''; clear(results); onPick(p); } }, [
          logoImg(p.photo, '4.4rem'), el('div.grow', { dir: 'ltr', style: { textAlign: 'right' }, text: p.web }), el('div.muted', { text: p.team.arabic })]));
      });
    }
    f.input.addEventListener('input', update);
    wrap.appendChild(f.node); wrap.appendChild(results);
    return wrap;
  }

  var CRIT = [
    ['حارس مرمى', function (p) { return p.pos === 1; }], ['مدافع', function (p) { return p.pos === 2; }],
    ['لاعب وسط', function (p) { return p.pos === 3; }], ['مهاجم', function (p) { return p.pos === 4; }],
    ['سجّل ٣+ أهداف', function (p) { return p.goals >= 3; }], ['صنع ٣+ أهداف', function (p) { return p.assists >= 3; }],
    ['سعره ٧م+', function (p) { return p.price >= 7; }], ['٤٠+ نقطة فانتسي', function (p) { return p.points >= 40; }],
    ['ملكيته ١٠٪+', function (p) { return p.selected >= 10; }]
  ];

  function gridGame(box, f) {
    var players = f.players.filter(function (p) { return p.minutes > 0; });
    var rows, cols, answers, wrong, selected, revealed;
    function valid(p, cell) { return p.team.id === rows[Math.floor(cell / 3)].id && cols[cell % 3][1](p); }
    function newGame() {
      answers = {}; wrong = {}; selected = null; revealed = false;
      var usable = f.teams.filter(function (t) { return players.some(function (p) { return p.team.id === t.id; }); });
      for (var i = 0; i < 300; i++) {
        var r = shuffle(usable).slice(0, 3), c = shuffle(CRIT).slice(0, 3);
        if (r.every(function (t) { return c.every(function (cr) { return players.some(function (p) { return p.team.id === t.id && cr[1](p); }); }); })) { rows = r; cols = c; return draw(); }
      }
      rows = usable.slice(0, 3); cols = CRIT.slice(0, 3); draw();
    }
    function draw() {
      clear(box);
      var used = Object.keys(answers).map(function (k) { return answers[k].id; });
      var g = box.appendChild(el('div', { style: { display: 'flex', gap: '5rem', alignItems: 'flex-start' } }));
      var board = g.appendChild(el('div'));
      board.appendChild(el('div', { style: { display: 'flex', gap: '1.4rem', marginBottom: '1.4rem' } }, [el('div', { style: { width: '23rem' } })].concat(cols.map(function (c) {
        return el('div', { style: { width: '25rem', height: '8rem', display: 'flex', alignItems: 'center', justifyContent: 'center', background: 'rgba(255,255,255,.07)', borderRadius: '1.4rem', fontWeight: 800, fontSize: '2.1rem' }, text: c[0] });
      }))));
      rows.forEach(function (t, r) {
        var line = board.appendChild(el('div', { style: { display: 'flex', gap: '1.4rem', marginBottom: '1.4rem' } }));
        line.appendChild(el('div', { style: { width: '23rem', display: 'flex', alignItems: 'center', gap: '1rem', fontWeight: 800, fontSize: '2rem' } }, [logoImg(t.badge, '5.4rem'), t.arabic]));
        for (var c = 0; c < 3; c++) (function (idx) {
          var a = answers[idx], hint = null;
          if (revealed && !a) hint = players.filter(function (p) { return valid(p, idx); }).sort(function (x, y) { return y.points - x.points; })[0];
          var p = a || hint;
          var cell = el('div.f', { tabindex: -1, onclick: function () { selected = idx; draw(); setTimeout(function () { var i = $('input', box); if (i) AZ.nav.focus(i); }, 0); },
            style: { width: '25rem', height: '15rem', borderRadius: '1.4rem', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center',
              background: a ? 'rgba(40,160,80,.35)' : hint ? 'rgba(255,255,255,.12)' : 'rgba(255,255,255,.05)',
              border: '.5rem solid ' + (a ? '#2a2' : wrong[idx] ? '#e6332a' : selected === idx ? '#e6332a' : 'transparent') } },
            p ? [logoImg(p.photo, '8rem'), el('div', { style: { fontWeight: 800, fontSize: '1.9rem' }, text: p.web })] : [el('div.muted', { style: { fontSize: '4rem' }, text: '+' })]);
          line.appendChild(cell);
        })(r * 3 + c);
      });
      var side = g.appendChild(el('div', { style: { width: '60rem' } }));
      side.appendChild(el('div', { style: { fontSize: '3.4rem', fontWeight: 900, marginBottom: '2rem' }, text: 'الصح: ' + Object.keys(answers).length + ' / ٩' }));
      if (selected !== null) {
        side.appendChild(el('div', { style: { color: '#f2ebdb', fontSize: '2.2rem', marginBottom: '1.4rem' }, text: 'الخانة: ' + rows[Math.floor(selected / 3)].arabic + ' + ' + cols[selected % 3][0] }));
        side.appendChild(picker(players, 'اكتب اسم اللاعب (إنجليزي)', function (p) {
          if (valid(p, selected) && used.indexOf(p.id) < 0) { answers[selected] = p; delete wrong[selected]; selected = null; }
          else { wrong[selected] = true; AZ.toast('خطأ — جرّب لاعباً آخر'); }
          draw();
        }));
      } else side.appendChild(el('div.muted', { style: { fontSize: '2.2rem', marginBottom: '2rem' }, text: 'اختر خانة ثم اكتب اسم لاعب يجمع الشرطين.' }));
      side.appendChild(el('div', null, [el('div.btn.f', { tabindex: -1, text: 'لعبة جديدة', onclick: newGame }), el('div.btn.f', { tabindex: -1, text: 'أظهر الحلول', onclick: function () { revealed = true; draw(); } })]));
      AZ.ui.ensureFocus(box);
    }
    newGame();
  }

  function hlGame(box, f) {
    var players = f.players.filter(function (p) { return p.minutes >= 270; });
    var current, next, streak = 0, best = AZ.store.get('game.hl.best', 0), reveal = false, lost = false;
    function pick(other) { return rand(players.filter(function (p) { return p.id !== other.id && p.points !== other.points; })); }
    function start() { streak = 0; lost = false; reveal = false; current = rand(players); next = pick(current); draw(); }
    function card(p, show) {
      return el('div', { style: { width: '46rem', padding: '3rem', background: 'rgba(255,255,255,.07)', borderRadius: '2.8rem', textAlign: 'center' } }, [
        el('div', { style: { display: 'flex', justifyContent: 'center' } }, logoImg(p.photo, '22rem')),
        el('div', { style: { fontSize: '3.2rem', fontWeight: 800 }, text: p.web }),
        el('div.muted', { style: { fontSize: '2rem' }, text: p.team.arabic + ' · ' + p.posAr }),
        el('div', { style: { fontSize: '4.6rem', fontWeight: 900, color: show ? '#f2ebdb' : '#fff' }, text: show ? p.points + ' نقطة' : '؟' })
      ]);
    }
    function guess(higher) {
      if (reveal) return;
      reveal = true; draw();
      var right = higher ? next.points > current.points : next.points < current.points;
      setTimeout(function () {
        if (right) { streak++; if (streak > best) { best = streak; AZ.store.set('game.hl.best', best); } current = next; next = pick(next); reveal = false; }
        else lost = true;
        draw();
      }, 1200);
    }
    function draw() {
      clear(box);
      box.appendChild(el('div', { style: { textAlign: 'center', fontSize: '2.8rem', marginBottom: '2rem' }, text: 'أيهم جمع نقاط فانتسي أكثر هذا الموسم؟' }));
      box.appendChild(el('div', { style: { display: 'flex', justifyContent: 'center', alignItems: 'center', gap: '6rem' } }, [card(current, true), el('div', { style: { fontSize: '5rem', fontWeight: 900, color: '#f2ebdb' }, text: 'VS' }), card(next, reveal)]));
      var bar = box.appendChild(el('div', { style: { textAlign: 'center', marginTop: '3rem' } }));
      if (lost) {
        bar.appendChild(el('div', { style: { color: '#e6332a', fontSize: '3rem', fontWeight: 900, marginBottom: '2rem' }, text: 'خسرت! السلسلة: ' + streak + ' · أفضل نتيجة: ' + best }));
        bar.appendChild(el('div.btn.primary.f', { tabindex: -1, text: 'حاول مرة ثانية', onclick: start }));
      } else {
        bar.appendChild(el('div.btn.primary.f', { tabindex: -1, text: '▲ أكثر', onclick: function () { guess(true); } }));
        bar.appendChild(el('div.btn.f', { tabindex: -1, text: '▼ أقل', onclick: function () { guess(false); } }));
        bar.appendChild(el('div.muted', { style: { fontSize: '2.4rem', marginTop: '1rem' }, text: 'السلسلة: ' + streak + ' · أفضل نتيجة: ' + best }));
      }
      AZ.nav.first(bar);
    }
    start();
  }

  function badgeGame(box, f) {
    var clubs = f.teams;
    var round, score, answer, options, chosen, pos;
    function next() {
      chosen = null; answer = rand(clubs);
      options = shuffle([answer].concat(shuffle(clubs.filter(function (c) { return c.id !== answer.id; })).slice(0, 3)));
      pos = (15 + Math.random() * 70).toFixed(0) + '% ' + (15 + Math.random() * 70).toFixed(0) + '%';
      draw();
    }
    function draw() {
      clear(box);
      box.appendChild(el('div', { style: { textAlign: 'center', fontSize: '2.8rem', marginBottom: '2rem' }, text: round < 5 ? 'الشعار ' + (round + 1) + ' من ٥ · النتيجة ' + score : 'النتيجة النهائية: ' + score + ' من ٥' }));
      if (round < 5) {
        var big = 'https://resources.premierleague.com/premierleague/badges/t' + answer.code + '.png';
        box.appendChild(el('div', { style: { width: '38rem', height: '38rem', margin: '0 auto 3rem', borderRadius: '3rem', background: '#f2ebdb ' + cssUrl(big) + ' no-repeat',
          backgroundSize: chosen ? '80%' : '420%', backgroundPosition: chosen ? 'center' : pos, transition: 'background-size .6s, background-position .6s' } }));
        var row = box.appendChild(el('div', { style: { textAlign: 'center' } }));
        options.forEach(function (c) {
          var b = el('div.btn.f', { tabindex: -1, text: c.arabic, onclick: function () { choose(c); } });
          if (chosen) { if (c.id === answer.id) b.style.background = '#2a8a3a'; else if (c.id === chosen.id) b.style.background = '#e6332a'; }
          row.appendChild(b);
        });
        AZ.nav.first(row);
      } else {
        var again = el('div.btn.primary.f', { tabindex: -1, text: 'العب مرة ثانية', onclick: function () { round = 0; score = 0; next(); } });
        box.appendChild(el('div', { style: { textAlign: 'center' } }, again)); AZ.nav.focus(again);
      }
    }
    function choose(c) {
      if (chosen) return;
      chosen = c; if (c.id === answer.id) score++;
      var keep = document.activeElement && document.activeElement.textContent;
      draw();
      $all('.btn', box).forEach(function (b) { if (b.textContent === keep) AZ.nav.focus(b); });
      setTimeout(function () { round++; if (round < 5) next(); else draw(); }, 1600);
    }
    round = 0; score = 0; next();
  }

  function scoutGame(box, f) {
    var players = f.players.filter(function (p) { return p.minutes >= 270; });
    var secret, guesses, MAX = 8;
    function start() { guesses = []; secret = rand(players.filter(function (p) { return p.points >= 25; })) || rand(players); draw(); }
    function tile(text, match) { return el('div', { style: { width: '15rem', height: '7rem', display: 'flex', alignItems: 'center', justifyContent: 'center', borderRadius: '1rem', fontSize: '1.8rem', fontWeight: 700, background: match ? 'rgba(40,160,80,.85)' : 'rgba(255,255,255,.07)' }, text: text }); }
    function compare(text, v, target, close) {
      var exact = Math.abs(v - target) < 0.01, near = Math.abs(v - target) <= close;
      return el('div', { dir: 'ltr', style: { width: '15rem', height: '7rem', display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '.6rem', borderRadius: '1rem', fontSize: '2rem', fontWeight: 800,
        background: exact ? 'rgba(40,160,80,.85)' : near ? 'rgba(245,194,26,.8)' : 'rgba(255,255,255,.07)', color: near && !exact ? '#0f0f12' : '#fff' }, text: text + (exact ? '' : target > v ? ' ↑' : ' ↓') });
    }
    function draw() {
      clear(box);
      var won = guesses.length && guesses[guesses.length - 1].id === secret.id, over = won || guesses.length >= MAX;
      var g = box.appendChild(el('div', { style: { display: 'flex', gap: '5rem', alignItems: 'flex-start' } }));
      var t = g.appendChild(el('div'));
      t.appendChild(el('div', { style: { display: 'flex', gap: '1rem', marginBottom: '1rem' } }, ['اللاعب', 'النادي', 'المركز', 'السعر', 'الأهداف', 'الصناعة'].map(function (h, i) {
        return el('div.muted', { style: { width: i ? '15rem' : '24rem', fontSize: '1.8rem', fontWeight: 700, textAlign: 'center' }, text: h });
      })));
      guesses.forEach(function (p) {
        t.appendChild(el('div', { style: { display: 'flex', gap: '1rem', marginBottom: '1rem' } }, [
          el('div', { style: { width: '24rem', height: '7rem', display: 'flex', alignItems: 'center', gap: '.8rem', padding: '0 1rem', borderRadius: '1rem', background: p.id === secret.id ? '#2a8a3a' : 'rgba(255,255,255,.07)', fontWeight: 800, fontSize: '2rem' } }, [logoImg(p.photo, '4rem'), p.web]),
          tile(p.team.arabic, p.team.id === secret.team.id), tile(p.posAr, p.pos === secret.pos),
          compare('£' + p.price.toFixed(1) + 'm', p.price, secret.price, 0.5), compare(String(p.goals), p.goals, secret.goals, 2), compare(String(p.assists), p.assists, secret.assists, 2)
        ]));
      });
      if (over) {
        t.appendChild(el('div', { style: { fontSize: '2.8rem', fontWeight: 900, margin: '2rem 0', color: won ? '#3c3' : '#e6332a' }, text: won ? '🎉 صح! اللاعب هو ' + secret.web : 'انتهت المحاولات — اللاعب هو ' + secret.web + ' (' + secret.team.arabic + ')' }));
        var again = t.appendChild(el('div.btn.primary.f', { tabindex: -1, text: 'لاعب جديد', onclick: start }));
        AZ.nav.focus(again);
      } else {
        var side = g.appendChild(el('div', { style: { width: '60rem' } }));
        side.appendChild(el('div', { style: { fontSize: '2.6rem', fontWeight: 800 }, text: 'المحاولة ' + (guesses.length + 1) + ' من ' + MAX }));
        side.appendChild(el('div.muted', { style: { fontSize: '2rem', marginBottom: '2rem' }, text: 'لاعب سرّي يلعب في البريميرليغ هذا الموسم.' }));
        side.appendChild(picker(players.filter(function (p) { return guesses.indexOf(p) < 0; }), 'اكتب اسم لاعب (إنجليزي)', function (p) { guesses.push(p); draw(); }));
        AZ.nav.focus($('input', side));
      }
    }
    start();
  }

  /* ---- Phone as controller over the TV's own local HTTP server ----
     MainActivity starts LocalControlServer with the app (pure-Java
     ServerSocket on the Wi-Fi address, port 8080+); it serves
     controller.html and the /aztv-relay queue with exactly the dev-server
     protocol, so controller.html needs no changes. This screen shows the
     REAL url + QR (AZ.qr) instead of the old "not available" note, polls
     POST op=state every 900 ms, and applies the drained commands itself.
     The poll timer is deliberately NOT stopped by the screen's destroy():
     the user leaves this screen to open a game, and the phone must keep
     working while the game is on screen — it stops only via the stop
     button below or by reopening this screen (which restarts the session).
     Commands: pick 1-4 arrives as a synthetic keydown (the choice games
     already listen for keys 1-4 on document), arrows via AZ.nav.move,
     OK clicks the focused element, back calls AZ.back().
     Question/options shown on the phone are best-effort, read from the
     open game's DOM (.quiz-opt buttons + the question line); if no game
     is open the phone still works as a remote. */
  var phoneLocal = { code: null, timer: null, base: null, seen: false };
  function phoneLocalBase() {
    try {
      if (window.AZNative && AZNative.controlUrl) {
        var u = AZNative.controlUrl();
        if (u) return u.replace(/\/$/, '');
      }
    } catch (e) { }
    // Dev-server fallback: the UI itself is served over HTTP.
    if (location.protocol === 'http:' || location.protocol === 'https:') return location.protocol + '//' + location.host;
    return '';
  }
  function phoneLocalStop() {
    if (phoneLocal.timer) { clearInterval(phoneLocal.timer); phoneLocal.timer = null; }
    phoneLocal.base = null; phoneLocal.seen = false;
  }
  function phoneLocalState() {
    try {
      var opts = $all('.quiz-opt');
      if (!opts.length) return null;
      var labels = [];
      opts.forEach(function (b) {
        var t = '';
        if (b.children && b.children.length > 1 && b.children[1].children && b.children[1].children.length)
          t = b.children[1].children[0].textContent;
        else t = (b.textContent || '').replace(/^\s*\d/, '');
        labels.push((t || '').trim());
      });
      var q = '';
      var box = opts[0].parentNode ? opts[0].parentNode.parentNode : null;
      if (box) {
        var divs = box.querySelectorAll('div');
        for (var i = 0; i < divs.length; i++) {
          if (divs[i].style && divs[i].style.fontSize === '3.4rem') { q = (divs[i].textContent || '').trim(); break; }
        }
      }
      return { q: q, options: labels };
    } catch (e) { return null; }
  }
  function phoneLocalApply(cmds) {
    (cmds || []).forEach(function (cmd) {
      if (!cmd || !cmd.c) return;
      if (cmd.c === 'pick') {
        var i = cmd.i || 0;
        if (i < 0 || i > 3) return;
        var ev = null;
        try { ev = new KeyboardEvent('keydown', { key: String(i + 1), bubbles: true, cancelable: true }); }
        catch (e) {
          ev = document.createEvent('Event');
          ev.initEvent('keydown', true, true);
          ev.key = String(i + 1);
        }
        document.dispatchEvent(ev);
      }
      else if (cmd.c === 'up' || cmd.c === 'down' || cmd.c === 'left' || cmd.c === 'right') AZ.nav.move(cmd.c);
      else if (cmd.c === 'ok') { var ae = document.activeElement; if (ae && ae.click) ae.click(); }
      else if (cmd.c === 'back') AZ.back();
    });
  }
  function phoneLocalScreen(box) {
    phoneLocalStop();
    clear(box);
    box.appendChild(el('h1', { text: '📱 التحكم من الجوال' }));
    var base = phoneLocalBase();
    if (!base) {
      box.appendChild(el('div.box', { style: { maxWidth: '100rem' } }, [
        el('div', { style: { fontWeight: 800, fontSize: '2.4rem', marginBottom: '1rem' }, text: 'التحكم من الجوال غير متاح الآن' }),
        el('div.muted', { style: { fontSize: '2rem' }, text: 'تأكد أن التلفزيون متصل بالواي فاي، ثم أعد فتح هذه الشاشة.' })
      ]));
      var b0 = box.appendChild(el('div', null, el('div.btn.primary.f', { tabindex: -1, text: 'رجوع', onclick: function () { AZ.back(); } })));
      AZ.nav.first(b0);
      return;
    }
    if (!phoneLocal.code) phoneLocal.code = String(100000 + Math.floor(Math.random() * 900000));
    phoneLocal.base = base;
    var url = base + '/controller.html?s=' + phoneLocal.code;
    box.appendChild(el('div.muted', { style: { fontSize: '1.9rem' }, text: 'امسح الرمز بهاتفك (على نفس شبكة الواي فاي)، ثم افتح أي لعبة: ستظهر أسئلتها على الجوال، واضغط الإجابة من هناك.' }));
    box.appendChild(el('div', { dir: 'ltr', style: { margin: '1.6rem 0', fontSize: '2.2rem', textAlign: 'right' }, text: url }));
    var qrWrap = box.appendChild(el('div', { style: { display: 'flex', gap: '3rem', alignItems: 'center', flexWrap: 'wrap' } }));
    var cv = document.createElement('canvas');
    cv.width = 360; cv.height = 360;
    cv.style.cssText = 'width:36rem;height:36rem;background:#fff;padding:1rem;border-radius:1rem;';
    qrWrap.appendChild(cv);
    var side = qrWrap.appendChild(el('div', { style: { maxWidth: '60rem' } }));
    side.appendChild(el('div', { style: { fontSize: '2.6rem', fontWeight: 800 }, text: 'رمز الجلسة: ' + phoneLocal.code }));
    side.appendChild(el('div.muted', { style: { fontSize: '1.9rem' }, text: 'إذا لم يعمل المسح، اكتب العنوان يدوياً في متصفح الجوال مع الرمز.' }));
    var st = side.appendChild(el('div', { style: { fontSize: '2.2rem', color: '#f2ebdb', fontWeight: 800, marginTop: '1rem' }, text: 'بانتظار اتصال الجوال…' }));
    var ok = false;
    try { ok = AZ.qr && AZ.qr.fits(url) && AZ.qr.draw(cv, url); } catch (e) { ok = false; }
    if (!ok) cv.style.display = 'none';
    function poll() {
      try {
        var x = new XMLHttpRequest();
        x.open('POST', base + '/aztv-relay?s=' + encodeURIComponent(phoneLocal.code) + '&op=state', true);
        x.setRequestHeader('Content-Type', 'application/json');
        x.timeout = 4000;
        x.onreadystatechange = function () {
          if (x.readyState !== 4) return;
          var d = null;
          try { d = JSON.parse(x.responseText || 'null'); } catch (e) { }
          if (!d) { st.textContent = 'تعذر الوصول إلى الخادم — تأكد أن الجوال على نفس الشبكة'; return; }
          if (d.cmds && d.cmds.length) phoneLocal.seen = true;
          st.textContent = phoneLocal.seen ? 'متصل ✓ — استخدم الجوال للتحكم' : 'بانتظار اتصال الجوال…';
          phoneLocalApply(d.cmds);
        };
        x.onerror = function () { st.textContent = 'تعذر الوصول إلى الخادم — تأكد أن الجوال على نفس الشبكة'; };
        x.send(JSON.stringify({ state: phoneLocalState() }));
      } catch (e) { }
    }
    poll();
    phoneLocal.timer = setInterval(poll, 900);
    var bb = box.appendChild(el('div', { style: { marginTop: '2rem' } }, el('div.btn.f', { tabindex: -1, text: 'إيقاف التحكم من الجوال', onclick: function () { phoneLocalStop(); AZ.back(); } })));
    AZ.nav.first(bb);
  }

  return {
    list: list,
    screen: function (id, f) {
      var g = list.filter(function (x) { return x.id === id; })[0];
      return {
        render: function (n) {
          var scroll = n.appendChild(el('div.scroll.sy', { 'data-region': 'content' }));
          scroll.appendChild(el('div', { style: { display: 'flex', alignItems: 'baseline', gap: '2rem' } }, [el('h1', { text: g.ar }),
            el('div', { dir: 'ltr', style: { fontWeight: 900, fontSize: '2.6rem', color: '#f2ebdb' }, text: g.title })]));
          var box = scroll.appendChild(el('div'));
          var old = { hl: hlGame, badge: badgeGame, scout: scoutGame, phone: function (box) { phoneLocalScreen(box); } };
          if (old[id]) old[id](box, f); else AZ.quiz.games[id](box);
        },
        destroy: function () { AZ.quiz.stopTimers(); }
      };
    }
  };
})();
