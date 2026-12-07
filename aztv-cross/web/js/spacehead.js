/* Top of "مساحتي": your name and city (anywhere in the world), weather, next prayer with a countdown,
   Makkah time, and today's date in Hijri and Gregorian. Ported from the Apple TV app (SpaceHeader, PrayerTimes). */
AZ.space = (function () {
  var RIYADH = { name: 'الرياض', country: 'السعودية', cc: 'SA', lat: 24.7136, lon: 46.6753, tz: 'Asia/Riyadh', off: 10800 };
  var SAUDI = [
    ['الرياض', 24.7136, 46.6753], ['جدة', 21.4858, 39.1925], ['مكة المكرمة', 21.3891, 39.8579], ['المدينة المنورة', 24.5247, 39.5692],
    ['الدمام', 26.4207, 50.0888], ['الخبر', 26.2172, 50.1971], ['الطائف', 21.2703, 40.4158], ['أبها', 18.2164, 42.5053],
    ['تبوك', 28.3835, 36.5662], ['بريدة', 26.3260, 43.9750]
  ];
  function place() { return AZ.store.get('space.place', RIYADH); }
  function setPlace(p) { AZ.store.set('space.place', p); }
  function name() { return AZ.store.get('space.name', ''); }

  /* ---------- prayer times (Umm al-Qura in Saudi Arabia, Muslim World League elsewhere; Asr shadow 1) ---------- */
  function rad(d) { return d * Math.PI / 180; }
  function deg(r) { return r * 180 / Math.PI; }
  function sinD(d) { return Math.sin(rad(d)); } function cosD(d) { return Math.cos(rad(d)); } function tanD(d) { return Math.tan(rad(d)); }
  function fixA(a) { a = a % 360; return a < 0 ? a + 360 : a; } function fixH(a) { a = a % 24; return a < 0 ? a + 24 : a; }
  function hijriMonth(ms) {
    try { return Number(new Intl.DateTimeFormat('en-u-ca-islamic-umalqura', { month: 'numeric' }).format(new Date(ms)).replace(/\D/g, '')); } catch (e) { return 0; }
  }
  /* dayStart: local midnight of the place, as a UTC timestamp. */
  function prayerDay(dayStart, p) {
    var off = (p.off || 0) / 3600, d = new Date(dayStart + (p.off || 0) * 1000);
    var Y = d.getUTCFullYear(), M = d.getUTCMonth() + 1, Dd = d.getUTCDate();
    if (M <= 2) { Y -= 1; M += 12; }
    var A = Math.floor(Y / 100), B = 2 - A + Math.floor(A / 4);
    var jd = Math.floor(365.25 * (Y + 4716)) + Math.floor(30.6001 * (M + 1)) + Dd + B - 1524.5 - p.lon / 360;
    function sun(j) {
      var D = j - 2451545.0, g = fixA(357.529 + 0.98560028 * D), q = fixA(280.459 + 0.98564736 * D);
      var L = fixA(q + 1.915 * sinD(g) + 0.020 * sinD(2 * g)), e = 23.439 - 0.00000036 * D;
      var RA = deg(Math.atan2(cosD(e) * sinD(L), cosD(L))) / 15;
      return { decl: deg(Math.asin(sinD(e) * sinD(L))), eqt: q / 15 - fixH(RA) };
    }
    function noon(t) { return fixH(12 - sun(jd + t).eqt); }
    function angleTime(angle, t, ccw) {
      var s = sun(jd + t), v = (-sinD(angle) - sinD(s.decl) * sinD(p.lat)) / (cosD(s.decl) * cosD(p.lat));
      var h = deg(Math.acos(Math.min(1, Math.max(-1, v)))) / 15;
      return noon(t) + (ccw ? -h : h);
    }
    function asrTime(t) { var s = sun(jd + t); return angleTime(-deg(Math.atan(1 / (1 + tanD(Math.abs(p.lat - s.decl))))), t, false); }
    var saudi = String(p.cc || '').toUpperCase() === 'SA';
    var fajr = angleTime(saudi ? 18.5 : 18, 5 / 24, true), sunrise = angleTime(0.833, 6 / 24, true), dhuhr = noon(12 / 24),
      asr = asrTime(13 / 24), maghrib = angleTime(0.833, 18 / 24, false);
    var ramadan = hijriMonth(dayStart + 43200000) === 9;
    var isha = saudi ? maghrib + (ramadan ? 2 : 1.5) : angleTime(17, 18 / 24, false);
    function at(h) { return dayStart + Math.round((h + off - p.lon / 15) * 3600) * 1000; }
    return [['الفجر', at(fajr)], ['الشروق', at(sunrise)], ['الظهر', at(dhuhr)], ['العصر', at(asr)], ['المغرب', at(maghrib)], ['العشاء', at(isha)]];
  }
  function dayStartOf(ms, p) { var o = (p.off || 0) * 1000; return Math.floor((ms + o) / 86400000) * 86400000 - o; }
  function nextPrayer(now, p) {
    var today = prayerDay(dayStartOf(now, p), p).filter(function (x) { return x[0] !== 'الشروق'; });
    for (var i = 0; i < today.length; i++) if (today[i][1] > now) return today[i];
    return prayerDay(dayStartOf(now, p) + 86400000, p)[0];
  }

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
      var cur = box.appendChild(el('div', { style: { fontSize: '2rem', margin: '1rem 0', color: '#f5c21a' } }));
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
          AZ.store.set('space.name', nf.input.value.trim());
          if (chosen.cc === 'SA') chosen.off = 10800;
          setPlace(chosen); close(); onSaved();
        } }),
        el('div.btn.f', { tabindex: -1, text: 'إلغاء', onclick: close })]));
    });
  }

  /* ---------- header ---------- */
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
      var clock = el('div', { style: { fontSize: '5rem', fontWeight: 900 } }), hj = el('div', { style: { color: '#f5c21a', fontSize: '2.2rem', fontWeight: 700 } }), gr = el('div.muted', { style: { fontSize: '1.9rem' } });
      row.appendChild(card([el('div.muted', { style: { fontSize: '1.8rem' }, text: 'بتوقيت مكة المكرمة' }), clock, hj, gr]));
      var pName = el('div', { style: { fontSize: '4rem', fontWeight: 900 } }), pLeft = el('div', { style: { color: '#3c3', fontSize: '3rem', fontWeight: 900 } }), all = el('div', { style: { display: 'flex', gap: '1.6rem', marginTop: '.8rem', fontSize: '1.6rem' } });
      row.appendChild(card([el('div.muted', { style: { fontSize: '1.8rem' }, text: 'الصلاة القادمة · ' + p.name }), pName, pLeft, all]));
      var wx = el('div', { style: { fontSize: '4rem', fontWeight: 900 }, text: '…' }), wx2 = el('div.muted', { style: { fontSize: '1.8rem' } });
      row.appendChild(card([el('div.muted', { style: { fontSize: '1.8rem' }, text: p.name }), wx, wx2]));
      weather(p).then(function (w) { wx.textContent = w.icon + ' ' + Math.round(w.temp) + '°'; wx2.textContent = w.label + ' · العظمى ' + Math.round(w.high) + '° · الصغرى ' + Math.round(w.low) + '°'; drawAll(); })
        .catch(function () { wx.textContent = '—'; });
      var lastDay = -1;
      function drawAll() {
        var now = Date.now(), day = prayerDay(dayStartOf(now, place()), place());
        clear(all);
        day.filter(function (x) { return x[0] !== 'الشروق'; }).forEach(function (x) {
          all.appendChild(el('div', { style: { textAlign: 'center' } }, [el('div.muted', { text: x[0] }), el('div', { style: { fontWeight: 700 }, text: hm(x[1], place().off || 0) })]));
        });
        lastDay = dayStartOf(now, place());
      }
      function update() {
        var now = Date.now(), c = clockAt(now, 10800), p2 = place();
        clock.textContent = ar((c.h % 12 || 12) + ':' + two(c.m) + ':' + two(c.s)) + (c.h < 12 ? ' ص' : ' م');
        hj.textContent = weekday(now) + ' ' + hijri(now);
        gr.textContent = gregorian(now);
        var n = nextPrayer(now, p2);
        pName.textContent = n[0] + '  ' + hm(n[1], p2.off || 0);
        pLeft.textContent = 'باقي ' + countdown((n[1] - now) / 1000);
        if (dayStartOf(now, p2) !== lastDay) drawAll();
      }
      update();
      clearInterval(tick);
      tick = setInterval(function () { if (!document.body.contains(root)) { clearInterval(tick); return; } update(); }, 1000);
    }
    build();
    return root;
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

  return { header: header, deadline: deadline };
})();
