/* Remote-control navigation: arrow keys move focus to the nearest focusable (.f) on screen, Enter clicks, Back goes back. */
AZ.keys = {
  LEFT: 37, UP: 38, RIGHT: 39, DOWN: 40, ENTER: 13,
  BACK: [8, 27, 461, 10009], PLAY: [415, 179], PAUSE: [19], PLAYPAUSE: [179, 85, 10252], STOP: [413],
  FF: [417, 228], RW: [412, 227], CHUP: [427, 33, 166], CHDOWN: [428, 34, 167],
  RED: [403], GREEN: [404], YELLOW: [405], BLUE: [406],
  INFO: [165]   /* Android KEYCODE_INFO (and webOS Info): the quality badge */
};
AZ.isKey = function (code, list) { return list.indexOf(code) >= 0; };

AZ.nav = (function () {
  var regionMemory = {};

  /* RTL scrollLeft (2026-12-08 — السبب الجذري لتعطل التمرير الأفقي):
     التطبيق dir=rtl ويعمل في WebView/Chromium، وفيه scrollLeft سالب في RTL:
     0 عند البداية (أقصى اليمين) وينقص حتى -(scrollWidth-clientWidth) كلما
     تمرّر المحتوى يساراً. الكود القديم كان يقصّ scrollLeft على مدى LTR
     [0, maxX] فيعيد أي قيمة سالبة إلى 0، فكان التركيز يتحرك لكن الصف
     الأفقي لا يتحرك أبداً (يمين يعمل لأنه باتجاه البداية، ويسار لا يحرّك
     الشاشة). حسابات الإزاحة نفسها صحيحة الاتجاه في الوضع السالب؛ القصّ
     وحده كان يكسرها. في LTR يبقى المدى [0, maxX] كما كان. */
  function isRtl(node) {
    var n = node;
    while (n) {
      if (n.style && n.style.direction) return n.style.direction === 'rtl';
      n = n.parentNode;
    }
    return true;   /* التطبيق كله dir=rtl (انظر index.html) */
  }
  function clampScrollLeft(p, v) {
    var maxX = p.scrollWidth - p.clientWidth;
    if (maxX <= 0) return 0;
    if (isRtl(p)) return Math.max(-maxX, Math.min(0, v));
    return Math.max(0, Math.min(maxX, v));
  }

  function visible(node) {
    if (!node || node.offsetParent === null && getComputedStyle(node).position !== 'fixed') return false;
    var r = node.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }

  function scope() {
    var layer = $('#layer');
    if (layer.firstChild) return layer;
    return $('#app');
  }

  function focusables(root) { return $all('.f', root || scope()).filter(function (n) { return !n.disabled && visible(n); }); }

  function regionOf(node) { while (node && node !== document.body) { if (node.dataset && node.dataset.region) return node; node = node.parentNode; } return null; }

  /* Phase 6 — scroll ANY ancestor that can scroll (scrollHeight >
     clientHeight), not only .sy/.sx containers: a missing class used to
     leave focus moving invisibly below the fold. Vertical and horizontal
     are handled independently, and scrollTop is clamped to the range. */
  function scrollIntoView(node) {
    var p = node.parentNode;
    while (p && p !== document.body) {
      if (p.classList) {
        var canY = p.scrollHeight > p.clientHeight + 1 || p.classList.contains('sy');
        var canX = p.scrollWidth > p.clientWidth + 1 || p.classList.contains('sx');
        if (canY || canX) {
          var pr = p.getBoundingClientRect(), r = node.getBoundingClientRect();
          if (canY) {
            var padY = Math.min(pr.height * 0.18, 140);
            if (r.top < pr.top + padY) p.scrollTop -= (pr.top + padY - r.top);
            else if (r.bottom > pr.bottom - padY) p.scrollTop += (r.bottom - (pr.bottom - padY));
            if (p.scrollTop < 0) p.scrollTop = 0;
            var maxY = p.scrollHeight - p.clientHeight;
            if (p.scrollTop > maxY) p.scrollTop = maxY < 0 ? 0 : maxY;
          }
          if (canX) {
            var padX = Math.min(pr.width * 0.12, 160);
            if (r.left < pr.left + padX) p.scrollLeft -= (pr.left + padX - r.left);
            else if (r.right > pr.right - padX) p.scrollLeft += (r.right - (pr.right - padX));
            /* القصّ واعٍ للاتجاه: في RTL المدى [-maxX, 0] لا [0, maxX]
               (انظر clampScrollLeft أعلاه) — القصّ القديم هنا كان يعيد
               التمرير إلى 0 في كل مرة. */
            p.scrollLeft = clampScrollLeft(p, p.scrollLeft);
          }
        }
      }
      p = p.parentNode;
    }
    if (typeof node.onfocusvisible === 'function') node.onfocusvisible();
  }

  function focus(node) {
    if (!node) return false;
    node.focus();
    scrollIntoView(node);
    var reg = regionOf(node);
    if (reg) regionMemory[reg.dataset.region] = node;
    var ev = document.createEvent('Event'); ev.initEvent('azfocus', true, true); node.dispatchEvent(ev);
    return true;
  }

  function best(dir) {
    var cur = document.activeElement;
    var list = focusables();
    if (!cur || list.indexOf(cur) < 0) {
      // nothing focused yet: start inside the visible screen, not on the tabs
      var screenNode = $all('#screen > .screen-node').filter(function (n) { return n.style.display !== 'none'; }).pop();
      var inside = screenNode && scope() === $('#app') ? focusables(screenNode) : [];
      return inside[0] || list[0] || null;
    }
    var a = cur.getBoundingClientRect();
    var ax = a.left + a.width / 2, ay = a.top + a.height / 2;
    // 1) keep candidates that lie in the direction; 2) take the nearest "row" (smallest gap);
    // 3) inside that row pick the one closest on the other axis.
    var horiz = dir === 'left' || dir === 'right';
    /* Directional metrics for a node: null when it is not in the pressed
       direction. p = gap on the pressed axis (the "row"), s = distance on
       the other axis. Sideways moves penalise non-overlapping rows so a
       sideways press stays on the same row when one exists. */
    function metrics(n) {
      var b = n.getBoundingClientRect();
      var bx = b.left + b.width / 2, by = b.top + b.height / 2;
      var primary, secondary, overlap;
      if (horiz) {
        if ((dir === 'right' ? bx - ax : ax - bx) <= 1) return null;
        primary = Math.max(0, dir === 'right' ? b.left - a.right : a.left - b.right);
        overlap = b.top < a.bottom - 2 && b.bottom > a.top + 2;
        secondary = overlap ? 0 : Math.min(Math.abs(b.top - a.bottom), Math.abs(a.top - b.bottom));
        // sideways moves stay on the same row when one exists
        if (!overlap) primary += 100000;
      } else {
        if ((dir === 'down' ? by - ay : ay - by) <= 1) return null;
        primary = Math.max(0, dir === 'down' ? b.top - a.bottom : a.top - b.bottom);
        overlap = b.left < a.right - 2 && b.right > a.left + 2;
        secondary = Math.abs(bx - ax);
      }
      return { p: primary, s: secondary };
    }
    var cands = [];
    list.forEach(function (n) {
      if (n === cur) return;
      var m = metrics(n);
      if (m) cands.push({ n: n, p: m.p, s: m.s });
    });
    if (!cands.length) return null;
    var minP = Infinity;
    cands.forEach(function (c) { if (c.p < minP) minP = c.p; });
    /* Vertical band tolerance (2026-12-08): 0.6 × the focused tile's height
       (was 0.5). The recent-channels row sits 86 px above the channel grid
       (group title + row/grid padding), so with 0.5 (80 px for a 160 px
       tile) Up from the first grid row could never reach it — the side
       tool rows, which overlap the tile's band at p=0, always won. At 0.6
       (96 px) the overlapping recent tile (p=86, score far lower) is back
       in the band and wins on score. The score itself is unchanged, so the
       nearest row still wins everywhere else; the nav-smoke suite
       (down-walks-groups, region-memory guard) re-verifies this. */
    var tol = horiz ? 40 : Math.max(24, a.height * 0.6);
    var winner = null, score = Infinity;
    cands.forEach(function (c) {
      if (c.p > minP + tol) return;
      var s = c.s + c.p * 0.5;
      if (s < score) { score = s; winner = c.n; }
    });
    if (winner) {
      var from = regionOf(cur), to = regionOf(winner);
      if (to && to !== from) {
        var mem = regionMemory[to.dataset.region];
        if (mem && mem !== winner && document.body.contains(mem) && visible(mem) && to.contains(mem)) {
          /* Cross-region memory used to replace the spatial winner unchecked:
             a remembered pill/tile far below the current position could win
             on an UP/LEFT/RIGHT press — the "strange jump down" (the memory
             is seeded with the start group on every channels-screen build,
             so even a fresh user hit it). Only use it when it is itself in
             the pressed direction, in the nearest row band, and no worse
             than the winner by more than the band tolerance, so it stays a
             plausible neighbour. */
          var mm = metrics(mem);
          if (mm && mm.p <= minP + tol && (mm.s + mm.p * 0.5) <= score + tol) winner = mem;
        }
      }
    }
    return winner;
  }

  return {
    focus: focus,
    move: function (dir) {
      var n = best(dir);
      if (n) return focus(n);
      /* Phase 6 — no focusable in that direction (e.g. the next row is
         off-screen): page-scroll the nearest scrollable ancestor so the
         D-pad press always visibly does something, then focus the nearest
         item now in view. Focus is never left on nothing. */
      var cur = document.activeElement;
      var p = cur ? cur.parentNode : null, sc = null;
      while (p && p !== document.body) {
        if ((dir === 'down' || dir === 'up') && p.scrollHeight > p.clientHeight + 4) { sc = p; break; }
        if ((dir === 'left' || dir === 'right') && p.scrollWidth > p.clientWidth + 4) { sc = p; break; }
        p = p.parentNode;
      }
      if (!sc) return false;
      var step = Math.round((dir === 'down' || dir === 'up' ? sc.clientHeight : sc.clientWidth) * 0.7);
      if (dir === 'down') sc.scrollTop = Math.min(sc.scrollHeight - sc.clientHeight, sc.scrollTop + step);
      else if (dir === 'up') sc.scrollTop = Math.max(0, sc.scrollTop - step);
      /* إشارة الخطوة صحيحة في الاتجاهين (يمين نحو البداية، يسار بعيداً
         عنها) في LTR وفي RTL السالب؛ القصّ وحده كان LTR فقط — الآن واعٍ
         للاتجاه عبر clampScrollLeft. */
      else if (dir === 'right') sc.scrollLeft = clampScrollLeft(sc, sc.scrollLeft + step);
      else sc.scrollLeft = clampScrollLeft(sc, sc.scrollLeft - step);
      var sr = sc.getBoundingClientRect();
      var list = focusables(sc).filter(function (el) {
        var r = el.getBoundingClientRect();
        return r.bottom > sr.top && r.top < sr.bottom && r.right > sr.left && r.left < sr.right;
      });
      if (list.length) {
        var cx = cur ? cur.getBoundingClientRect() : null;
        list.sort(function (a, b) {
          var ar = a.getBoundingClientRect(), br = b.getBoundingClientRect();
          var da = cx ? Math.abs((ar.left + ar.width / 2) - (cx.left + cx.width / 2)) + Math.abs((ar.top + ar.height / 2) - (cx.top + cx.height / 2)) : ar.top;
          var db = cx ? Math.abs((br.left + br.width / 2) - (cx.left + cx.width / 2)) + Math.abs((br.top + br.height / 2) - (cx.top + cx.height / 2)) : br.top;
          return da - db;
        });
        return focus(list[0]);
      }
      return true;
    },
    first: function (root) { var l = focusables(root); return focus(l[0]); },
    /* Focus a node inside root, or the first focusable when it is gone. */
    restore: function (node, root) { if (node && document.body.contains(node) && visible(node)) return focus(node); return this.first(root); },
    forget: function (region) { delete regionMemory[region]; },
    remember: function (region, node) { regionMemory[region] = node; }
  };
})();

AZ.onKey = null;          // the player sets this while it is open
AZ.backHandlers = [];      // extra handlers (modals); last one wins

AZ.back = function () {
  if (AZ.player && AZ.player.isOpen()) { AZ.player.close(); return true; }
  if (AZ.backHandlers.length) { AZ.backHandlers[AZ.backHandlers.length - 1](); return true; }
  return AZ.ui ? AZ.ui.back() : false;
};

document.addEventListener('keydown', function (e) {
  var code = e.keyCode;
  if (AZ.onKey && AZ.onKey(code, e) === true) { e.preventDefault(); return; }
  var ae = document.activeElement;
  var typing = ae && ae.tagName === 'INPUT';
  if (AZ.isKey(code, AZ.keys.BACK)) {
    if (typing && code === 8) return;          // Backspace edits text
    e.preventDefault();
    AZ.back();
    return;
  }
  var dir = { 37: 'left', 38: 'up', 39: 'right', 40: 'down' }[code];
  if (dir) {
    if (typing && (dir === 'left' || dir === 'right') && ae.value) return;
    e.preventDefault();
    AZ.nav.move(dir);
    return;
  }
  if (code === 13 && ae && ae.classList.contains('f') && !typing) {
    e.preventDefault();
    ae.click();
  }
}, true);

/* Phase 6 — when the viewport changes (Android system bars appear or
   disappear, rotation, overscan), keep the focused item visible instead
   of leaving it clipped below the fold. */
window.addEventListener('resize', function () {
  var ae = document.activeElement;
  if (ae && ae.classList && ae.classList.contains('f')) AZ.nav.focus(ae);
});
