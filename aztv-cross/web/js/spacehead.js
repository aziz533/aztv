/* Top of "مساحتي": your name and city (anywhere in the world), weather, next prayer with a countdown,
   Makkah time, today's date in Hijri and Gregorian, Ramadan countdown, adhkar and tasbih.
   Ported from the Apple TV app (SpaceHeader, PrayerTimes), reworked 2026-12-09:
   - Prayer times come from the free Aladhan API by city (timingsByCity, Umm al-Qura
     method 4), with a fallback to the same API by the city's coordinates; no keys
     anywhere. If both fail (no internet) the prayer card says so explicitly —
     no times are ever invented or silently computed.
   - Weather comes from Open-Meteo by the city's coordinates (the city itself is
     found with Open-Meteo Geocoding); no keys. Offline: an explicit error line.
   - Name + city are stored per profile (AZ.store 'space.name.<profile>' /
     'space.place.<profile>'), falling back to the old shared keys, so existing
     viewers keep their name and city.
   - Ramadan countdown is computed from the system Islamic calendar
     (Intl islamic-umalqura), never from a hard-coded date. */
AZ.space = (function () {
  var RIYADH = { name: 'الرياض', country: 'السعودية', cc: 'SA', lat: 24.7136, lon: 46.6753, tz: 'Asia/Riyadh', off: 10800 };
  var SAUDI = [
    ['الرياض', 24.7136, 46.6753], ['جدة', 21.4858, 39.1925], ['مكة المكرمة', 21.3891, 39.8579], ['المدينة المنورة', 24.5247, 39.5692],
    ['الدمام', 26.4207, 50.0888], ['الخبر', 26.2172, 50.1971], ['الطائف', 21.2703, 40.4158], ['أبها', 18.2164, 42.5053],
    ['تبوك', 28.3835, 36.5662], ['بريدة', 26.3260, 43.9750]
  ];
  function profSuffix() { try { var id = AZ.store.activeProfile(); return id ? '.' + id : ''; } catch (e) { return ''; } }
  function place() {
    var p = AZ.store.get('space.place' + profSuffix(), null);
    if (p) return p;
    return AZ.store.get('space.place', RIYADH);
  }
  function setPlace(p) { AZ.store.set('space.place' + profSuffix(), p); }
  function name() {
    var n = AZ.store.get('space.name' + profSuffix(), null);
    if (n !== null && n !== undefined) return n;
    return AZ.store.get('space.name', '');
  }
  function setName(n) { AZ.store.set('space.name' + profSuffix(), n); }

  /* ---------- formatting ---------- */
  var AR_DIGITS = '٠١٢٣٤٥٦٧٨٩';
  function ar(n) { return String(n).replace(/\d/g, function (d) { return AR_DIGITS.charAt(Number(d)); }); }
  function two(n) { return (n < 10 ? '0' : '') + n; }
  function clockAt(ms, offSec) { var d = new Date(ms + offSec * 1000), h = d.getUTCHours(); return { h: h, m: d.getUTCMinutes(), s: d.getUTCSeconds() }; }
  function hm(ms, offSec) { var c = clockAt(ms, offSec), h12 = c.h % 12 || 12; return ar(h12 + ':' + two(c.m)) + (c.h < 12 ? ' ص' : ' م'); }
  function countdown(sec) { sec = Math.max(0, Math.floor(sec)); return ar(two(Math.floor(sec / 3600)) + ':' + two(Math.floor(sec / 60) % 60) + ':' + two(sec % 60)); }
  var GMONTHS = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  var DAYS = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
  function hijri(ms) {
    try { return new Intl.DateTimeFormat('ar-SA-u-ca-islamic-umalqura', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Asia/Riyadh' }).format(new Date(ms)); }
    catch (e) { try { return new Intl.DateTimeFormat('ar-u-ca-islamic', { day: 'numeric', month: 'long', year: 'numeric' }).format(new Date(ms)); } catch (e2) { return ''; } }
  }
  function gregorian(ms) { var d = new Date(ms + 10800000); return ar(d.getUTCDate()) + ' ' + GMONTHS[d.getUTCMonth()] + ' ' + ar(d.getUTCFullYear()) + ' م'; }
  function weekday(ms) { return DAYS[new Date(ms + 10800000).getUTCDay()]; }

  /* UTC offset (ms) of an IANA timezone at a given moment, via Intl. */
  function tzOffsetMs(tz, ms) {
    try {
      var parts = new Intl.DateTimeFormat('en-US', { timeZone: tz, hour12: false, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit' }).formatToParts(new Date(ms));
      var o = {};
      parts.forEach(function (p) { o[p.type] = p.value; });
      var asUTC = Date.UTC(Number(o.year), Number(o.month) - 1, Number(o.day), Number(o.hour) % 24, Number(o.minute), Number(o.second));
      return asUTC - Math.floor(ms / 1000) * 1000;
    } catch (e) { return 0; }
  }

  /* ---------- prayer times (Aladhan API, free, no key) ----------
     timingsByCity with the city's name, Umm al-Qura method (4). Some city
     spellings (Arabic names) are not recognised by that endpoint, so a
     failure falls back to the same API by the city's coordinates — same
     source, same method, still no key. Both failing means offline: the
     caller shows an explicit error, never invented times. Result:
     { day: [[name, epochMs]...], tz } — cached per city+day for 6 h. */
  var ptCache = {};
  function prayerTimes(p, dayOffset) {
    var d = new Date(Date.now() + (dayOffset || 0) * 86400000);
    var ds = two(d.getDate()) + '-' + two(d.getMonth() + 1) + '-' + d.getFullYear();
    var key = (p.name || '') + '|' + (p.lat || '') + '|' + ds;
    var c = ptCache[key];
    if (c && Date.now() - c.t < 21600000) return c.p;
    function parse(r) {
      var data = (r && r.data) || {}, t = data.timings, meta = data.meta || {};
      var g = (data.date && data.date.gregorian) || {};
      var tz = meta.timezone || p.tz || 'UTC';
      var y = Number(g.year), mo = Number(g.month && g.month.number), da = Number(g.day);
      if (!t || !t.Fajr || !y || !mo || !da) throw new Error('bad timings');
      function at(hhmm) {
        var a = String(hhmm || '').split(':');
        var guess = Date.UTC(y, mo - 1, da, Number(a[0]) || 0, Number(a[1]) || 0);
        var off = tzOffsetMs(tz, guess);
        off = tzOffsetMs(tz, guess - off);
        return guess - off;
      }
      return { day: [['الفجر', at(t.Fajr)], ['الشروق', at(t.Sunrise)], ['الظهر', at(t.Dhuhr)], ['العصر', at(t.Asr)], ['المغرب', at(t.Maghrib)], ['العشاء', at(t.Isha)]], tz: tz };
    }
    var byCity = 'https://api.aladhan.com/v1/timingsByCity/' + ds + '?city=' + encodeURIComponent(p.name || '') +
      '&country=' + encodeURIComponent(p.country || '') + '&method=4';
    var byCoords = 'https://api.aladhan.com/v1/timings/' + ds + '?latitude=' + p.lat + '&longitude=' + p.lon + '&method=4';
    var pr = AZ.json(byCity, { timeout: 15000 }).then(parse).catch(function () {
      return AZ.json(byCoords, { timeout: 15000 }).then(parse);
    });
    ptCache[key] = { t: Date.now(), p: pr };
    return pr;
  }
  function nextPrayerFrom(pt, now) {
    var today = pt.day.filter(function (x) { return x[0] !== 'الشروق'; });
    for (var i = 0; i < today.length; i++) if (today[i][1] > now) return { name: today[i][0], at: today[i][1], tz: pt.tz };
    return null;
  }

  /* ---------- Ramadan countdown (system Islamic calendar) ----------
     Walks forward day by day (max ~380) with Intl islamic-umalqura until
     1 Ramadan; if today is already in Ramadan, counts down to 1 Shawwal. */
  function ramadanCountdown() {
    try {
      var fmt = new Intl.DateTimeFormat('en-u-ca-islamic-umalqura', { day: 'numeric', month: 'numeric' });
      if (!fmt.formatToParts) return null;
      var base = new Date(); base.setHours(0, 0, 0, 0);
      var baseMs = base.getTime();
      function parts(ms) {
        var o = {};
        fmt.formatToParts(new Date(ms)).forEach(function (x) { o[x.type] = x.value; });
        return { day: Number(o.day), month: Number(o.month) };
      }
      var cur = parts(baseMs);
      if (cur.month === 9) {
        for (var i = 1; i <= 30; i++) { if (parts(baseMs + i * 86400000).month === 10) return { inRamadan: true, days: i }; }
        return { inRamadan: true, days: 0 };
      }
      for (var j = 1; j <= 380; j++) {
        var r = parts(baseMs + j * 86400000);
        if (r.month === 9 && r.day === 1) return { inRamadan: false, days: j };
      }
    } catch (e) { }
    return null;
  }

  /* ---------- weather and city search (Open-Meteo, no key) ---------- */
  function weather(p) {
    var url = 'https://api.open-meteo.com/v1/forecast?latitude=' + p.lat + '&longitude=' + p.lon +
      '&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1';
    return AZ.json(url).then(function (r) {
      var c = r.current || {}, d = r.daily || {}, code = c.weather_code || 0;
      if (typeof r.utc_offset_seconds === 'number' && r.utc_offset_seconds !== p.off) { p.off = r.utc_offset_seconds; setPlace(p); }
      var label = code === 0 ? 'صافٍ' : code <= 2 ? 'غائم جزئيًا' : code === 3 ? 'غائم' : (code === 45 || code === 48) ? 'ضباب'
        : ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) ? 'أمطار' : (code >= 71 && code <= 77) ? 'ثلج' : code >= 95 ? 'عواصف رعدية' : 'غبار خفيف';
      var icon = code === 0 ? '☀️' : code <= 2 ? '⛅' : code === 3 ? '☁️' : (code === 45 || code === 48) ? '🌫️' : code >= 95 ? '⛈️' : (code >= 71 && code <= 77) ? '❄️' : code >= 51 ? '🌧️' : '🌤️';
      return { temp: c.temperature_2m, label: label, icon: icon, high: (d.temperature_2m_max || [])[0], low: (d.temperature_2m_min || [])[0] };
    });
  }
  function search(text) {
    var q = String(text || '').trim();
    if (q.length < 2) return Promise.resolve([]);
    return AZ.json('https://geocoding-api.open-meteo.com/v1/search?count=10&language=ar&format=json&name=' + encodeURIComponent(q)).then(function (r) {
      return (r.results || []).map(function (x) {
        var nm = x.name || q, adm = x.admin1;
        return { name: adm && adm !== nm ? nm + '، ' + adm : nm, country: x.country || '', cc: x.country_code || '', lat: x.latitude, lon: x.longitude, tz: x.timezone || 'UTC', off: 0 };
      });
    });
  }

  /* ---------- editor ---------- */
  function editor(onSaved) {
    AZ.ui.modal(function (box, close) {
      box.appendChild(el('h2', { text: 'اسمك ومدينتك' }));
      var nf = AZ.ui.field('اسمك', name(), {});
      box.appendChild(nf.node);
      var chosen = place();
      var cur = box.appendChild(el('div', { style: { fontSize: '2rem', margin: '1rem 0', color: '#f2ebdb' } }));
      function showCur() { cur.textContent = 'المدينة: ' + chosen.name + (chosen.country ? ' · ' + chosen.country : ''); }
      showCur();
      box.appendChild(el('div.muted', { style: { fontSize: '1.8rem' }, text: 'مدن السعودية' }));
      box.appendChild(el('div', null, SAUDI.map(function (c) {
        return el('div.btn.f', { tabindex: -1, text: c[0], onclick: function () { chosen = { name: c[0], country: 'السعودية', cc: 'SA', lat: c[1], lon: c[2], tz: 'Asia/Riyadh', off: 10800 }; showCur(); } });
      })));
      var sf = AZ.ui.field('أو ابحث عن أي مدينة في العالم', '', { onEnter: function () { var f = $('.item-line', res); if (f) AZ.nav.focus(f); } });
      box.appendChild(sf.node);
      var res = box.appendChild(el('div'));
      var timer;
      sf.input.addEventListener('input', function () {
        clearTimeout(timer);
        timer = setTimeout(function () {
          search(sf.input.value).then(function (list) {
            clear(res);
            list.forEach(function (p) {
              res.appendChild(el('div.item-line.f', { tabindex: -1, onclick: function () { chosen = p; showCur(); } }, [el('span', { text: p.name }), el('span.muted', { style: { marginInlineStart: '1rem' }, text: p.country })]));
            });
          }).catch(function () { });
        }, 400);
      });
      box.appendChild(el('div', { style: { marginTop: '2rem' } }, [
        el('div.btn.primary.f', { tabindex: -1, text: 'حفظ', onclick: function () {
          setName(nf.input.value.trim());
          if (chosen.cc === 'SA') chosen.off = 10800;
          setPlace(chosen); close(); onSaved();
        } }),
        el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })]));
    });
  }

  /* ---------- header ----------
     Calm big display: greeting + name, Makkah clock, Hijri/Gregorian date,
     next prayer with live countdown (Aladhan), all prayer times, weather
     (Open-Meteo), Ramadan countdown. Left open, the page is a quiet
     screensaver: the global Ambient Mode (main.js, 90 s idle) takes over
     with its slideshow + clock, and the adhkar card below rotates on its own. */
  function header() {
    var root = el('div', { style: { marginBottom: '1rem' } }), tick;
    function card(kids) { return el('div.box', { style: { flex: '1', minWidth: '40rem', margin: 0 } }, kids); }
    function build() {
      clear(root);
      var p = place(), nm = name(), h = clockAt(Date.now(), 10800).h;
      var greet = h < 12 ? 'صباح الخير' : 'مساء الخير';
      root.appendChild(el('div', { style: { display: 'flex', alignItems: 'center', gap: '2rem', margin: '1rem 0 1.6rem' } }, [
        el('h1', { style: { margin: 0 }, text: greet + (nm ? ' يا ' + nm : '') }),
        el('div.btn.f', { tabindex: -1, text: '✏️ ' + (nm ? 'غيّر اسمك أو مدينتك' : 'اكتب اسمك ومدينتك'), onclick: function () { editor(build); } })
      ]));
      var row = root.appendChild(el('div', { style: { display: 'flex', gap: '2rem', flexWrap: 'wrap' } }));
      var clock = el('div', { style: { fontSize: '5rem', fontWeight: 900 } }), hj = el('div', { style: { color: '#f2ebdb', fontSize: '2.2rem', fontWeight: 700 } }), gr = el('div.muted', { style: { fontSize: '1.9rem' } });
      row.appendChild(card([el('div.muted', { style: { fontSize: '1.8rem' }, text: 'بتوقيت مكة المكرمة' }), clock, hj, gr]));
      var pName = el('div', { style: { fontSize: '4rem', fontWeight: 900 }, text: 'جارِ تحميل المواقيت…' }), pLeft = el('div', { style: { color: '#3c3', fontSize: '3rem', fontWeight: 900 } }), all = el('div', { style: { display: 'flex', gap: '1.6rem', marginTop: '.8rem', fontSize: '1.6rem' } });
      var pCard = card([el('div.muted', { style: { fontSize: '1.8rem' }, text: 'الصلاة القادمة · ' + p.name }), pName, pLeft, all]);
      row.appendChild(pCard);
      var wx = el('div', { style: { fontSize: '4rem', fontWeight: 900 }, text: '…' }), wx2 = el('div.muted', { style: { fontSize: '1.8rem' } });
      row.appendChild(card([el('div.muted', { style: { fontSize: '1.8rem' }, text: p.name }), wx, wx2]));
      var rc = ramadanCountdown();
      var rcBig = el('div', { style: { fontSize: '4rem', fontWeight: 900 }, text: rc ? (rc.inRamadan ? '🌙 رمضان مبارك' : ar(rc.days) + ' يوم') : '—' });
      var rcSub = el('div.muted', { style: { fontSize: '1.9rem' }, text: rc ? (rc.inRamadan ? 'باقي ' + ar(rc.days) + ' يوم على نهاية رمضان' : 'باقي على رمضان') : 'تعذّر حساب التاريخ الهجري على هذا الجهاز' });
      row.appendChild(card([el('div.muted', { style: { fontSize: '1.8rem' }, text: 'رمضان' }), rcBig, rcSub]));
      weather(p).then(function (w) { wx.textContent = w.icon + ' ' + Math.round(w.temp) + '°'; wx2.textContent = w.label + ' · العظمى ' + Math.round(w.high) + '° · الصغرى ' + Math.round(w.low) + '°'; })
        .catch(function () { wx.textContent = 'تعذّر تحميل الطقس'; wx2.textContent = 'تحقق من الاتصال'; });
      var pt = null, ptErr = false, ptDay = -1;
      function offOf(ms, tz) { return (tzOffsetMs(tz || 'UTC', ms) / 1000) || 0; }
      function drawAll() {
        if (!pt) return;
        clear(all);
        pt.day.filter(function (x) { return x[0] !== 'الشروق'; }).forEach(function (x) {
          all.appendChild(el('div', { style: { textAlign: 'center' } }, [el('div.muted', { text: x[0] }), el('div', { style: { fontWeight: 700 }, text: hm(x[1], offOf(x[1], pt.tz)) })]));
        });
        ptDay = Math.floor(Date.now() / 86400000);
      }
      function loadPrayer() {
        ptErr = false;
        prayerTimes(place(), 0).then(function (r) {
          if (!document.body.contains(root)) return;
          pt = r; drawAll(); update();
        }).catch(function () {
          if (!document.body.contains(root)) return;
          ptErr = true;
          pName.textContent = 'تعذّر تحميل مواقيت الصلاة';
          pLeft.textContent = 'تحقق من الاتصال';
          clear(all);
          all.appendChild(el('div.btn.f', { tabindex: -1, text: '↻ إعادة المحاولة', onclick: function () { pName.textContent = 'جارِ تحميل المواقيت…'; pLeft.textContent = ''; loadPrayer(); } }));
        });
      }
      function update() {
        var now = Date.now(), c = clockAt(now, 10800);
        clock.textContent = ar((c.h % 12 || 12) + ':' + two(c.m) + ':' + two(c.s)) + (c.h < 12 ? ' ص' : ' م');
        hj.textContent = weekday(now) + ' ' + hijri(now);
        gr.textContent = gregorian(now);
        if (ptErr) return;
        if (!pt) return;
        if (Math.floor(now / 86400000) !== ptDay) { loadPrayer(); return; }
        var n = nextPrayerFrom(pt, now);
        if (!n) {
          /* All of today's prayers have passed: tomorrow's Fajr. */
          pName.textContent = 'الفجر غداً…';
          pLeft.textContent = '';
          prayerTimes(place(), 1).then(function (r) {
            if (!document.body.contains(root)) return;
            var f = r.day[0];
            pName.textContent = 'الفجر  ' + hm(f[1], offOf(f[1], r.tz));
            pLeft.textContent = 'باقي ' + countdown((f[1] - Date.now()) / 1000);
          }).catch(function () { });
          return;
        }
        pName.textContent = n.name + '  ' + hm(n.at, offOf(n.at, n.tz));
        pLeft.textContent = 'باقي ' + countdown((n.at - now) / 1000);
      }
      loadPrayer();
      update();
      clearInterval(tick);
      tick = setInterval(function () { if (!document.body.contains(root)) { clearInterval(tick); return; } update(); }, 1000);
    }
    build();
    return root;
  }

  /* ---------- adhkar (from the Sunnah only, each with its source) ---------- */
  var ADHKAR = [
    { text: 'سُبْحَانَ اللهِ وَبِحَمْدِهِ', note: 'مئة مرة في اليوم — تُحَطُّ الخطايا وإن كانت مثل زبد البحر', src: 'صحيح مسلم 2691' },
    { text: 'لَا إِلَهَ إِلَّا اللهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ، وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ', note: 'مئة مرة في اليوم', src: 'صحيح البخاري 3293' },
    { text: 'سُبْحَانَ اللهِ وَبِحَمْدِهِ، سُبْحَانَ اللهِ الْعَظِيمِ', note: 'كلمتان خفيفتان على اللسان ثقيلتان في الميزان', src: 'صحيح البخاري 6682' },
    { text: 'أَسْتَغْفِرُ اللهَ وَأَتُوبُ إِلَيْهِ', note: 'كان ﷺ يستغفر في اليوم أكثر من سبعين مرة', src: 'صحيح البخاري 6307' },
    { text: 'بِسْمِ اللهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ', note: 'ثلاث مرات صباحاً ومساءً', src: 'سنن أبي داود 5088' },
    { text: 'رَضِيتُ بِاللهِ رَبًّا، وَبِالْإِسْلَامِ دِينًا، وَبِمُحَمَّدٍ ﷺ نَبِيًّا', note: 'ثلاث مرات صباحاً ومساءً', src: 'سنن أبي داود 5072' },
    { text: 'سُبْحَانَ اللهِ وَبِحَمْدِهِ عَدَدَ خَلْقِهِ وَرِضَا نَفْسِهِ وَزِنَةَ عَرْشِهِ وَمِدَادَ كَلِمَاتِهِ', note: 'ثلاث مرات صباحاً', src: 'صحيح مسلم 2726' },
    { text: 'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ', note: 'كنز من كنوز الجنة', src: 'صحيح البخاري 4205' },
    { text: 'أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ، لَا إِلَهَ إِلَّا اللهُ وَحْدَهُ لَا شَرِيكَ لَهُ', note: 'من أذكار الصباح', src: 'صحيح مسلم 2723' },
    { text: 'يَا حَيُّ يَا قَيُّومُ بِرَحْمَتِكَ أَسْتَغِيثُ، أَصْلِحْ لِي شَأْنِي كُلَّهُ، وَلَا تَكِلْنِي إِلَى نَفْسِي طَرْفَةَ عَيْنٍ', note: 'من أذكار الصباح والمساء', src: 'سنن الترمذي 3524' }
  ];
  /* One dhikr at a time, rotating calmly every 20 s; Enter on it shows the
     next one. The timer stops itself once the card leaves the page. */
  function dhikrCard() {
    var i = Math.floor(Math.random() * ADHKAR.length);
    var txt = el('div.dhikr-text'), note = el('div.muted', { style: { fontSize: '1.9rem', marginTop: '1rem' } }), src = el('div.dhikr-src');
    var box = el('div.box', null, [
      el('div', { style: { fontWeight: 900, fontSize: '2.6rem', marginBottom: '1rem' }, text: '📿 أذكار من السنة' }),
      el('div.dhikr-body.f', { tabindex: -1, onclick: function () { next(); } }, [txt, note, src]),
      el('div.muted', { style: { fontSize: '1.7rem', marginTop: '1rem' }, text: 'يتبدل الذكر كل 20 ثانية بهدوء — واضغط عليه لعرض التالي.' })
    ]);
    function show() {
      var a = ADHKAR[i % ADHKAR.length];
      txt.textContent = a.text;
      note.textContent = a.note;
      src.textContent = 'المصدر: ' + a.src;
    }
    function next() { i++; show(); }
    show();
    var tick = setInterval(function () {
      if (!document.body.contains(box)) { clearInterval(tick); return; }
      next();
    }, 20000);
    return box;
  }

  /* ---------- tasbih / hamd / istighfar ----------
     Four counters (per profile, saved in AZ.store): press OK on a card to
     count one. A reset button zeroes them all. */
  function tasbihCard() {
    var key = AZ.store._pkey ? AZ.store._pkey('tasbih') : 'tasbih';
    var counts = AZ.store.get(key, {}) || {};
    var ITEMS = [['s', 'سُبْحَانَ اللهِ'], ['h', 'الْحَمْدُ لِلَّهِ'], ['t', 'اللهُ أَكْبَرُ'], ['i', 'أَسْتَغْفِرُ اللهَ']];
    function save() { AZ.store.set(key, counts); }
    var nums = {};
    var row = el('div', { style: { display: 'flex', gap: '2rem', flexWrap: 'wrap' } });
    ITEMS.forEach(function (it) {
      var n = el('div.tasbih-num', { text: ar(counts[it[0]] || 0) });
      nums[it[0]] = n;
      row.appendChild(el('div.card.f.tasbih-cell', { tabindex: -1, onclick: function () {
        counts[it[0]] = (counts[it[0]] || 0) + 1;
        n.textContent = ar(counts[it[0]]);
        save();
      } }, [el('div', { style: { fontSize: '3rem', fontWeight: 900 }, text: it[1] }), n]));
    });
    var box = el('div.box', null, [
      el('div', { style: { display: 'flex', alignItems: 'center', gap: '2rem', flexWrap: 'wrap' } }, [
        el('div.grow', { style: { fontWeight: 900, fontSize: '2.6rem' }, text: '📿 التسبيح والحمد والاستغفار' }),
        el('div.btn.f', { tabindex: -1, text: 'تصفير العدّاد', onclick: function () {
          counts = { s: 0, h: 0, t: 0, i: 0 };
          save();
          Object.keys(nums).forEach(function (k) { nums[k].textContent = ar(0); });
        } })
      ]),
      el('div.muted', { style: { fontSize: '1.9rem', margin: '1rem 0 1.6rem' }, text: 'اضغط OK على أي بطاقة لزيادة العدّاد — يُحفظ لكل ملف.' }),
      row
    ]);
    return box;
  }

  /* Live countdown to the Fantasy Premier League deadline. */
  function deadline(f) {
    var t = el('div', { dir: 'rtl', style: { fontSize: '3.6rem', fontWeight: 900, color: '#3c3' } });
    var box = el('div.box', { style: { display: 'flex', alignItems: 'center', gap: '2rem', margin: '1rem 0' } }, [
      el('div', { style: { fontSize: '4rem' }, text: '⏳' }),
      el('div.grow', null, [el('div', { style: { fontWeight: 800, fontSize: '2.4rem' }, text: 'فانتازي البريميرليغ — آخر موعد لتعديل فريقك في ' + f.gameweek }),
        el('div.muted', { style: { fontSize: '1.8rem' }, text: f.deadline ? weekday(f.deadline.getTime()) + ' ' + gregorian(f.deadline.getTime()) + ' · ' + hm(f.deadline.getTime(), 10800) + ' بتوقيت مكة' : '' })]),
      t]);
    function update() {
      if (!f.deadline) { t.textContent = '—'; return; }
      var s = Math.max(0, (f.deadline.getTime() - Date.now()) / 1000), days = Math.floor(s / 86400);
      t.textContent = (days ? ar(days) + ' يوم و ' : '') + countdown(s % 86400);
    }
    update();
    var tick = setInterval(function () { if (!document.body.contains(box)) { clearInterval(tick); return; } update(); }, 1000);
    return box;
  }

  return { header: header, deadline: deadline, editor: editor, place: place, setPlace: setPlace,
    name: name, setName: setName, search: search, weather: weather, prayerTimes: prayerTimes,
    ramadanCountdown: ramadanCountdown, adhkar: ADHKAR, dhikrCard: dhikrCard, tasbihCard: tasbihCard };
})();
