/* Football data (ESPN scores and tables, UK TV listings, Fantasy Premier League, Riyadh weather) — ported from the Apple TV app. No keys needed. */
AZ.sports = (function () {
  var LEAGUES = [
    { id: 'eng.1', name: 'الدوري الإنجليزي', short: 'البريميرليغ', arab: 'beIN SPORTS', arabNames: ['beIN SPORTS'],
      euro: ['Sky Sports', 'TNT Sports', 'Sky Sport', 'Canal+ Sport', 'Canal+ Foot', 'DAZN', 'Viaplay'] },
    { id: 'ksa.1', name: 'دوري روشن السعودي', short: 'روشن', arab: 'Thamanya', arabNames: ['Thamanya', 'Thmanyah', 'ثمانية'],
      euro: ['TNT Sports', 'DAZN'] },
    /* 2026-12-09: دوري أبطال أوروبا — ESPN يغطيه بنفس نمط scoreboard/
       standings (المعرّف uefa.champions موثّق في مرجع ESPN العام)؛ الناقل
       العربي beIN SPORTS، وبلا قوائم بريطانية (مثل روشن). */
    { id: 'uefa.champions', name: 'دوري أبطال أوروبا', short: 'دوري الأبطال', arab: 'beIN SPORTS', arabNames: ['beIN SPORTS'],
      euro: ['TNT Sports', 'Canal+ Sport', 'Canal+ Foot', 'DAZN', 'Sky Sport', 'Liga de Campeones', 'Ziggo Sport'] }
  ];
  var CLUBS = {
    '349': 'بورنموث', '359': 'أرسنال', '362': 'أستون فيلا', '337': 'برينتفورد', '331': 'برايتون', '363': 'تشيلسي', '388': 'كوفنتري',
    '384': 'كريستال بالاس', '368': 'إيفرتون', '370': 'فولهام', '306': 'هال سيتي', '373': 'إبسويتش', '357': 'ليدز يونايتد', '364': 'ليفربول',
    '382': 'مانشستر سيتي', '360': 'مانشستر يونايتد', '361': 'نيوكاسل', '393': 'نوتنغهام فورست', '366': 'سندرلاند', '367': 'توتنهام',
    '380': 'وولفرهامبتون', '371': 'وست هام', '375': 'ليستر سيتي', '376': 'ساوثهامبتون', '379': 'بيرنلي',
    '21833': 'أبها', '8346': 'الأهلي', '131746': 'الدرعية', '8363': 'الاتفاق', '21446': 'الفيصلي', '13033': 'الفتح', '21827': 'الفيحاء',
    '21964': 'الحزم', '929': 'الهلال', '2276': 'الاتحاد', '21829': 'الخليج', '22028': 'الخلود', '817': 'النصر', '22022': 'القادسية',
    '21965': 'الرياض', '793': 'الشباب', '18459': 'التعاون', '130899': 'نيوم'
  };
  var FPL_AR = {
    ARS: 'أرسنال', AVL: 'أستون فيلا', BOU: 'بورنموث', BRE: 'برينتفورد', BHA: 'برايتون', CHE: 'تشيلسي', COV: 'كوفنتري', CRY: 'كريستال بالاس',
    EVE: 'إيفرتون', FUL: 'فولهام', HUL: 'هال سيتي', IPS: 'إبسويتش', LEE: 'ليدز', LIV: 'ليفربول', MCI: 'مانشستر سيتي', MUN: 'مانشستر يونايتد',
    NEW: 'نيوكاسل', NFO: 'نوتنغهام فورست', TOT: 'توتنهام', SUN: 'سندرلاند', WOL: 'وولفرهامبتون', WHU: 'وست هام', LEI: 'ليستر',
    SOU: 'ساوثهامبتون', BUR: 'بيرنلي'
  };
  var ALIASES = {
    'man city': 'manchester city', 'man utd': 'manchester united', 'man united': 'manchester united', 'spurs': 'tottenham hotspur',
    'tottenham': 'tottenham hotspur', 'wolves': 'wolverhampton wanderers', 'nottm forest': 'nottingham forest', 'notts forest': 'nottingham forest',
    'forest': 'nottingham forest', 'brighton': 'brighton and hove albion', 'brighton and hove': 'brighton and hove albion',
    'newcastle': 'newcastle united', 'west ham': 'west ham united', 'leeds': 'leeds united', 'ipswich': 'ipswich town', 'hull': 'hull city',
    'coventry': 'coventry city', 'leicester': 'leicester city', 'sheffield utd': 'sheffield united'
  };
  var cache = {};

  function cached(key, ms, make) {
    var c = cache[key];
    if (c && Date.now() - c.t < ms) return c.p;
    var p = make().catch(function (e) { delete cache[key]; throw e; });
    cache[key] = { t: Date.now(), p: p };
    return p;
  }
  function fold(s) { return String(s || '').toLowerCase().normalize ? String(s || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '') : String(s || '').toLowerCase(); }
  function clubKey(name) {
    var n = fold(name).replace(/&/g, 'and');
    [' fc', 'afc ', ' afc', '.', "'"].forEach(function (j) { n = n.split(j).join(''); });
    n = n.trim();
    return ALIASES[n] || n;
  }
  function arabicClub(c) { return CLUBS[c.id] || NAME_AR[clubKey(c.name).replace(/-/g, ' ')] || c.name; }
  /* أسماء عربية لأشهر أندية دوري الأبطال (خارج الإنجليزي وروشن — بلا
     معرّفات ESPN محفوظة، فالمطابقة هنا بالاسم بعد التطبيع). */
  var NAME_AR = {
    'real madrid': 'ريال مدريد', 'barcelona': 'برشلونة', 'bayern munich': 'بايرن ميونخ',
    'paris saint germain': 'باريس سان جيرمان', 'inter milan': 'إنتر ميلان', 'ac milan': 'ميلان',
    'juventus': 'يوفنتوس', 'borussia dortmund': 'بوروسيا دورتموند', 'atletico madrid': 'أتلتيكو مدريد',
    'atletico de madrid': 'أتلتيكو مدريد', 'benfica': 'بنفيكا', 'porto': 'بورتو',
    'ajax': 'أياكس', 'psv eindhoven': 'آيندهوفن', 'celtic': 'سلتيك', 'rangers': 'رينجرز',
    'napoli': 'نابولي', 'atalanta': 'أتالانتا', 'roma': 'روما', 'lazio': 'لاتسيو',
    'sevilla': 'إشبيلية', 'valencia': 'فالنسيا', 'real sociedad': 'ريال سوسيداد',
    'villarreal': 'فياريال', 'athletic bilbao': 'أتلتيك بلباو', 'sporting cp': 'سبورتينغ لشبونة',
    'galatasaray': 'غلطة سراي', 'fenerbahce': 'فنربخشة', 'besiktas': 'بشكتاش',
    'shakhtar donetsk': 'شاختار', 'dynamo kyiv': 'دينامو كييف', 'rb leipzig': 'لايبزيغ',
    'bayer leverkusen': 'باير ليفركوزن', 'eintracht frankfurt': 'آينتراخت فرانكفورت',
    'psg': 'باريس سان جيرمان', 'inter': 'إنتر ميلان', 'milan': 'ميلان'
  };

  function monthKey(d) {
    // ESPN takes whole months; use Riyadh time like the Apple TV app
    var r = new Date(d.getTime() + 3 * 3600000);
    var m = r.getUTCMonth() + 1;
    return r.getUTCFullYear() + (m < 10 ? '0' : '') + m;
  }

  function matches(league) {
    return cached('m' + league.id, 60000, function () {
      var start = new Date(Date.now() - 86400000), end = new Date(Date.now() + 8 * 86400000);
      var months = [monthKey(start)]; if (monthKey(end) !== months[0]) months.push(monthKey(end));
      return Promise.all(months.map(function (m) {
        return AZ.json('https://site.api.espn.com/apis/site/v2/sports/soccer/' + league.id + '/scoreboard?dates=' + m).catch(function () { return {}; });
      })).then(function (roots) {
        var out = [];
        roots.forEach(function (root) {
          (root.events || []).forEach(function (e) {
            var comp = (e.competitions || [])[0]; if (!comp || !comp.competitors || comp.competitors.length !== 2) return;
            var date = new Date(e.date); if (isNaN(date)) return;
            var hc = comp.competitors.filter(function (c) { return c.homeAway === 'home'; })[0] || comp.competitors[0];
            var ac = comp.competitors.filter(function (c) { return c.homeAway === 'away'; })[0] || comp.competitors[1];
            function club(c) { var t = c.team || {}; return { id: t.id || '', name: t.displayName || '', short: t.abbreviation || '', logo: t.logo || '' }; }
            var type = (e.status && e.status.type) || {};
            var state = (type.name || '').indexOf('POSTPONED') >= 0 ? 'postponed' : type.state === 'in' ? 'live' : type.state === 'post' ? 'finished' : 'scheduled';
            out.push({ id: e.id, league: league, date: date, state: state, clock: state === 'live' ? (e.status.displayClock || '') : '',
              home: club(hc), away: club(ac), hs: state === 'scheduled' ? null : hc.score, as: state === 'scheduled' ? null : ac.score, uk: [] });
          });
        });
        out = out.filter(function (m) { return (m.date >= start && m.date <= end) || m.state === 'live'; });
        var p = league.id === 'eng.1' ? attachUK(out) : Promise.resolve(out);
        return p.then(function (list) { return list.sort(function (a, b) { return a.date - b.date; }); });
      });
    });
  }

  function between(s, a, b) { var i = s.indexOf(a); if (i < 0) return null; var j = s.indexOf(b, i + a.length); return j < 0 ? null : s.slice(i + a.length, j); }

  function ukRows() {
    return cached('uk', 3600000, function () {
      return AZ.http('https://www.live-footballontv.com/live-premier-league-football-on-tv.html', { timeout: 15000 }).then(function (html) {
        var rows = [], months = { Jan: 1, Feb: 2, Mar: 3, Apr: 4, May: 5, Jun: 6, Jul: 7, Aug: 8, Sep: 9, Oct: 10, Nov: 11, Dec: 12 };
        html.split('<div class="anchor"><a id="').slice(1).forEach(function (part) {
          var m = part.match(/^(\d{4})([A-Za-z]{3})(\d{2})"/); if (!m || !months[m[2]]) return;
          var key = m[1] + (months[m[2]] < 10 ? '0' : '') + months[m[2]] + m[3];
          part.split('<div class="fixture">').slice(1).forEach(function (fx) {
            var teams = between(fx, 'fixture__teams">', '</div>'); if (!teams) return;
            var sides = teams.split(' v '); if (sides.length !== 2) return;
            var ch = fx.split('class="channel-pill"').slice(1).map(function (x) { return (between(x, '>', '</span>') || '').trim(); }).filter(Boolean);
            rows.push({ date: key, home: clubKey(sides[0]), away: clubKey(sides[1]), channels: ch });
          });
        });
        return rows;
      }).catch(function () { return []; });
    });
  }

  function londonDay(d) {
    // UK listing days are London dates: close enough with UTC + 0/1 (BST, last Sunday Mar–Oct)
    var y = d.getUTCFullYear(), bstStart = lastSunday(y, 2), bstEnd = lastSunday(y, 9);
    var off = d >= bstStart && d < bstEnd ? 3600000 : 0;
    var l = new Date(d.getTime() + off), mo = l.getUTCMonth() + 1, da = l.getUTCDate();
    return l.getUTCFullYear() + (mo < 10 ? '0' : '') + mo + (da < 10 ? '0' : '') + da;
  }
  function lastSunday(y, month) { var d = new Date(Date.UTC(y, month + 1, 0, 1)); d.setUTCDate(d.getUTCDate() - d.getUTCDay()); return d; }

  function attachUK(list) {
    return ukRows().then(function (rows) {
      list.forEach(function (m) {
        var k = londonDay(m.date), h = clubKey(m.home.name), a = clubKey(m.away.name);
        var r = rows.filter(function (x) { return x.date === k && x.home === h && x.away === a; })[0];
        if (r) m.uk = r.channels;
      });
      return list;
    });
  }

  function table(league) {
    return cached('t' + league.id, 1800000, function () {
      return AZ.json('https://site.api.espn.com/apis/v2/sports/soccer/' + league.id + '/standings').then(function (root) {
        var rows = [];
        (root.children || [root]).forEach(function (child) {
          ((child.standings || {}).entries || []).forEach(function (e) {
            var t = e.team || {}, stats = {};
            (e.stats || []).forEach(function (s) { if (s.name) stats[s.name] = s.value; });
            rows.push({ club: { id: t.id || '', name: t.displayName || '', logo: ((t.logos || [])[0] || {}).href || '' },
              rank: stats.rank || 0, played: stats.gamesPlayed || 0, points: stats.points || 0, gd: stats.pointDifferential || 0 });
          });
        });
        return rows.sort(function (a, b) { return a.rank - b.rank || b.points - a.points; });
      });
    });
  }

  function weather() {
    return cached('w', 900000, function () {
      return AZ.json('https://api.open-meteo.com/v1/forecast?latitude=24.71&longitude=46.68&current=temperature_2m,weather_code,apparent_temperature,relative_humidity_2m&daily=temperature_2m_max,temperature_2m_min&timezone=Asia%2FRiyadh&forecast_days=1')
        .then(function (r) {
          var c = r.current || {}, d = r.daily || {}, code = c.weather_code || 0;
          var label = code === 0 ? 'صافٍ' : code <= 2 ? 'غائم جزئيًا' : code === 3 ? 'غائم' : (code === 45 || code === 48) ? 'ضباب'
            : ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) ? 'أمطار' : code >= 95 ? 'عواصف رعدية' : 'غبار خفيف';
          var icon = code === 0 ? '☀️' : code <= 2 ? '⛅' : code === 3 ? '☁️' : (code === 45 || code === 48) ? '🌫️' : code >= 95 ? '⛈️' : code >= 51 ? '🌧️' : '🌤️';
          return { temp: c.temperature_2m, feels: c.apparent_temperature, hum: c.relative_humidity_2m, label: label, icon: icon,
            high: (d.temperature_2m_max || [])[0], low: (d.temperature_2m_min || [])[0] };
        });
    });
  }

  function fantasy() {
    return cached('fpl', 1800000, function () {
      return AZ.json('https://fantasy.premierleague.com/api/bootstrap-static/', { timeout: 30000 }).then(function (root) {
        var teams = {}, teamList = [];
        (root.teams || []).forEach(function (t) {
          var x = { id: t.id, name: t.name, short: t.short_name, code: t.code, arabic: FPL_AR[t.short_name] || t.name,
            badge: 'https://resources.premierleague.com/premierleague/badges/70/t' + t.code + '.png' };
          teams[t.id] = x; teamList.push(x);
        });
        var POS = ['', 'حارس', 'مدافع', 'وسط', 'مهاجم'];
        var players = (root.elements || []).filter(function (e) { return teams[e.team] && e.element_type >= 1 && e.element_type <= 4; }).map(function (e) {
          return { id: e.id, web: e.web_name || e.second_name, full: (e.first_name || '') + ' ' + (e.second_name || ''), team: teams[e.team],
            pos: e.element_type, posAr: POS[e.element_type], price: (e.now_cost || 0) / 10, expected: parseFloat(e.ep_next) || 0,
            form: parseFloat(e.form) || 0, selected: parseFloat(e.selected_by_percent) || 0, goals: e.goals_scored || 0, assists: e.assists || 0,
            points: e.total_points || 0, minutes: e.minutes || 0, available: (e.status || 'a') === 'a',
            photo: 'https://resources.premierleague.com/premierleague25/photos/players/110x140/' + e.code + '.png' };
        });
        var next = (root.events || []).filter(function (ev) { return ev.is_next; })[0];
        return { gameweek: next ? 'الجولة ' + next.id : 'الجولة القادمة', deadline: next && next.deadline_time ? new Date(next.deadline_time) : null,
          players: players, teams: teamList };
      });
    });
  }

  /* Best IPTV channel for a match: the UK original (4K/HDR first), else the Arab broadcaster. */
  function findChannel(names, channels) {
    function norm(s) { return fold(s).replace(/[^a-z0-9 ]/g, ' ').split(/\s+/).filter(Boolean).join(' '); }
    function rank(c) { var n = c.name.toUpperCase(); return /4K|UHD|HDR/.test(n) ? 0 : /FHD|1080/.test(n) ? 1 : /HD/.test(n) ? 2 : 3; }
    for (var i = 0; i < names.length; i++) {
      var target = norm(names[i]);
      if (!target) continue;
      var hits = channels.filter(function (c) { return norm(c.name).indexOf(target) >= 0; });
      if (hits.length) return hits.sort(function (a, b) { return rank(a) - rank(b); })[0];
    }
    return null;
  }

  /* 2026-12-09: the match's channels in the viewer's own list.
     euro (per league above) = the well-known European broadcasters, any
     country's feed («Sky Sport» also finds Sky Sport Italia/Deutschland);
     only channels that really exist in the list are shown. The UK listing
     (Premier League) comes first. Every list is 4K/UHD/HDR first. */
  function chFold(s) {
    var t = String(s || '').toLowerCase();
    if (t.normalize) t = t.normalize('NFD');
    t = t.replace(/[\u0300-\u036f\u064b-\u0652\u0654\u0655]/g, '').replace(/[\u0623\u0625\u0622\u0671]/g, '\u0627')
      .replace(/\u0629/g, '\u0647').replace(/\u0649/g, '\u064a');
    return t.replace(/[^a-z0-9\u0600-\u06ff]+/g, ' ').trim();
  }
  function quality(c) { var n = String(c.name || '').toUpperCase(); return /4K|UHD|HDR|2160/.test(n) ? 0 : /FHD|1080/.test(n) ? 1 : /HD/.test(n) ? 2 : 3; }
  function foreignNames(m) {
    var seen = {}, out = [];
    (m.uk || []).concat(m.league.euro || []).forEach(function (n) { var k = n.toLowerCase(); if (!seen[k]) { seen[k] = 1; out.push(n); } });
    return out;
  }
  function foreignLabel(m) { return ((m.uk && m.uk.length) ? m.uk : (m.league.euro || [])).slice(0, 2).join(' · '); }
  function matchOptions(m, channels) {
    var folded = channels.map(function (c) { return { c: c, n: chFold(c.name) }; });
    var seen = {}, foreign = [], arabic = [];
    foreignNames(m).forEach(function (name, i) {
      var t = chFold(name); if (!t) return;
      folded.forEach(function (x) {
        if (x.n.indexOf(t) >= 0 && x.n.indexOf('news') < 0 && !seen[x.c.url]) { seen[x.c.url] = 1; foreign.push({ c: x.c, i: i, k: foreign.length }); }
      });
    });
    foreign.sort(function (a, b) { return (quality(a.c) - quality(b.c)) || (a.i - b.i) || (a.k - b.k); });
    (m.league.arabNames || [m.league.arab]).forEach(function (name) {
      var t = chFold(name); if (!t) return;
      folded.forEach(function (x) {
        if (x.n.indexOf(t) >= 0 && x.n.indexOf('news') < 0 && !seen[x.c.url]) { seen[x.c.url] = 1; arabic.push({ c: x.c, k: arabic.length }); }
      });
    });
    arabic.sort(function (a, b) { return (quality(a.c) - quality(b.c)) || (a.k - b.k); });
    return { foreign: foreign.slice(0, 40).map(function (x) { return x.c; }), arabic: arabic.slice(0, 30).map(function (x) { return x.c; }) };
  }

  return { LEAGUES: LEAGUES, matches: matches, table: table, weather: weather, fantasy: fantasy, findChannel: findChannel,
    matchOptions: matchOptions, foreignNames: foreignNames, foreignLabel: foreignLabel, quality: quality,
    arabicClub: arabicClub, normalize: fold };
})();
