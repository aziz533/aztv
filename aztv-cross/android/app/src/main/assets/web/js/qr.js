/* Minimal QR Code encoder — pure JS, no library, no network (Phase 4).
   Byte mode, error correction level L, versions 1–10, automatic version
   selection, mask chosen by the standard penalty rules. Only used to draw
   the setup code as a QR in Settings → مشاركة الإعداد; the text code stays
   the fallback whenever the code is longer than a version-10 code can hold
   (271 bytes). Verified against the reference `qrcode` Python library
   (see AZTV-CROSS-CHANGES.md, Phase 4). */
AZ.qr = (function () {
  /* ---- Galois field GF(256), primitive polynomial 0x11D ---- */
  var EXP = [], LOG = [];
  (function () {
    var x = 1, i;
    for (i = 0; i < 255; i++) { EXP[i] = x; LOG[x] = i; x <<= 1; if (x & 0x100) x ^= 0x11D; }
    for (i = 255; i < 512; i++) EXP[i] = EXP[i - 255];
  })();
  function gfMul(a, b) { return (a === 0 || b === 0) ? 0 : EXP[LOG[a] + LOG[b]]; }

  /* Generator polynomial of `degree` error-correction codewords, highest
     coefficient first: prod (x + a^i). */
  function rsGenerator(degree) {
    var g = [1], i, j;
    for (i = 0; i < degree; i++) {
      var next = [];
      for (j = 0; j <= g.length; j++) next[j] = 0;
      for (j = 0; j < g.length; j++) {
        next[j] ^= g[j];
        next[j + 1] ^= gfMul(g[j], EXP[i]);
      }
      g = next;
    }
    return g;
  }
  function rsRemainder(data, degree) {
    var gen = rsGenerator(degree), res = data.slice(), i, j;
    for (i = 0; i < degree; i++) res.push(0);
    for (i = 0; i < data.length; i++) {
      var coef = res[i];
      if (coef) for (j = 0; j < gen.length; j++) res[i + j] ^= gfMul(gen[j], coef);
    }
    return res.slice(data.length);
  }

  /* Version table, error correction level L:
     [total codewords, EC codewords per block, [[blocks, data codewords], …]]
     (data codewords = total − EC; do not confuse with the byte capacity,
     which is two bytes less for versions 2–5 because of the mode/count bits). */
  var VERSIONS = [
    null,
    [26, 7, [[1, 19]]],
    [44, 10, [[1, 34]]],
    [70, 15, [[1, 55]]],
    [100, 20, [[1, 80]]],
    [134, 26, [[1, 108]]],
    [172, 18, [[2, 68]]],
    [196, 20, [[2, 78]]],
    [242, 24, [[2, 97]]],
    [292, 30, [[2, 116]]],
    [346, 18, [[2, 68], [2, 69]]]
  ];
  /* Alignment pattern centres per version. */
  var ALIGN = [null, [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34],
    [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]];
  var MAX_BYTES = 271;   /* version 10, level L, byte mode */

  function utf8Bytes(s) {
    var out = [], i, c, d, cp;
    for (i = 0; i < s.length; i++) {
      c = s.charCodeAt(i);
      if (c < 0x80) out.push(c);
      else if (c < 0x800) out.push(0xC0 | (c >> 6), 0x80 | (c & 0x3F));
      else if (c >= 0xD800 && c < 0xDC00 && i + 1 < s.length) {
        d = s.charCodeAt(i + 1);
        if (d >= 0xDC00 && d < 0xE000) {
          cp = 0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00);
          out.push(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
          i++;
        } else out.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 0x3F), 0x80 | (c & 0x3F));
      } else out.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 0x3F), 0x80 | (c & 0x3F));
    }
    return out;
  }

  function dataCapacity(version) {
    var n = 0;
    VERSIONS[version][2].forEach(function (g) { n += g[0] * g[1]; });
    return n;
  }
  function pickVersion(byteLen) {
    for (var v = 1; v <= 10; v++) {
      var bits = 4 + (v < 10 ? 8 : 16) + byteLen * 8;
      if (bits <= dataCapacity(v) * 8) return v;
    }
    return 0;
  }

  function dataCodewords(version, bytes) {
    var cap = dataCapacity(version), bits = [], data = [], i, j, b;
    function put(val, len) { for (var k = len - 1; k >= 0; k--) bits.push((val >> k) & 1); }
    put(4, 4);   /* byte mode */
    put(bytes.length, version < 10 ? 8 : 16);
    bytes.forEach(function (x) { put(x, 8); });
    var term = Math.min(4, cap * 8 - bits.length);
    for (i = 0; i < term; i++) bits.push(0);
    while (bits.length % 8) bits.push(0);
    for (i = 0; i < bits.length; i += 8) {
      b = 0;
      for (j = 0; j < 8; j++) b = (b << 1) | bits[i + j];
      data.push(b);
    }
    var pads = [0xEC, 0x11], pi = 0;
    while (data.length < cap) { data.push(pads[pi % 2]); pi++; }
    return data;
  }

  function buildCodewords(version, bytes) {
    var v = VERSIONS[version], data = dataCodewords(version, bytes), ecPer = v[1];
    var blocks = [], off = 0, i, j;
    v[2].forEach(function (g) {
      for (i = 0; i < g[0]; i++) {
        blocks.push({ data: data.slice(off, off + g[1]), ec: null });
        off += g[1];
      }
    });
    blocks.forEach(function (bl) { bl.ec = rsRemainder(bl.data, ecPer); });
    var out = [], maxData = 0;
    blocks.forEach(function (bl) { if (bl.data.length > maxData) maxData = bl.data.length; });
    for (i = 0; i < maxData; i++) blocks.forEach(function (bl) { if (i < bl.data.length) out.push(bl.data[i]); });
    for (i = 0; i < ecPer; i++) blocks.forEach(function (bl) { out.push(bl.ec[i]); });
    return out;
  }

  /* ---- Matrix ---- */
  function getBit(x, i) { return ((x >>> i) & 1) !== 0; }

  function formatBits(mask) {
    var data = (1 << 3) | mask;   /* EC level L = 01 */
    var rem = data, i;
    for (i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    return ((data << 10) | rem) ^ 0x5412;
  }
  function versionBits(version) {
    var rem = version, i;
    for (i = 0; i < 12; i++) rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
    return (version << 12) | rem;
  }

  function buildMatrix(version, codewords) {
    var size = version * 4 + 17;
    var modules = [], isFunc = [], y, x;
    for (y = 0; y < size; y++) { modules[y] = []; isFunc[y] = []; for (x = 0; x < size; x++) { modules[y][x] = false; isFunc[y][x] = false; } }
    function setFunc(cx, cy, dark) { modules[cy][cx] = dark; isFunc[cy][cx] = true; }
    function finder(cx, cy) {
      var dx, dy;
      for (dy = -4; dy <= 4; dy++) for (dx = -4; dx <= 4; dx++) {
        var dist = Math.max(Math.abs(dx), Math.abs(dy));
        var xx = cx + dx, yy = cy + dy;
        if (xx >= 0 && xx < size && yy >= 0 && yy < size) setFunc(xx, yy, dist !== 2 && dist !== 4);
      }
    }
    /* Timing patterns FIRST: the finders drawn next overwrite the timing
       where they overlap (their bottom/right edges sit on row/column 6). */
    for (var i = 0; i < size; i++) { setFunc(6, i, i % 2 === 0); setFunc(i, 6, i % 2 === 0); }
    finder(3, 3); finder(size - 4, 3); finder(3, size - 4);
    /* Alignment patterns: every centre pair except the three finder
       corners. Patterns on the timing row/column ARE drawn (they overwrite
       the timing there) — only the finder corners are skipped. */
    var centers = ALIGN[version];
    for (var a = 0; a < centers.length; a++) for (var b = 0; b < centers.length; b++) {
      if ((a === 0 && b === 0) || (a === 0 && b === centers.length - 1) || (a === centers.length - 1 && b === 0)) continue;
      var cx = centers[a], cy = centers[b];
      for (var dy = -2; dy <= 2; dy++) for (var dx = -2; dx <= 2; dx++)
        setFunc(cx + dx, cy + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
    }
    /* Reserve format info areas (filled in after masking) and version info.
       Second copy: row 8, columns size−8…size−1 (8 modules), and column 8,
       rows size−7…size−1 (7 modules) — plus the dark module at
       (row size−8, column 8), which is why this loop reserves 8 rows. */
    for (i = 0; i < 9; i++) { isFunc[8][i] = true; isFunc[i][8] = true; }
    for (i = 0; i < 8; i++) { isFunc[8][size - 1 - i] = true; isFunc[size - 1 - i][8] = true; }
    if (version >= 7) for (i = 0; i < 18; i++) {
      var bit = getBit(versionBits(version), i);
      var ax = size - 11 + i % 3, by = Math.floor(i / 3);
      setFunc(ax, by, bit); setFunc(by, ax, bit);
    }
    /* Data bits, zig-zag from the bottom right, skipping column 6. */
    var bitIdx = 0, totalBits = codewords.length * 8;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right === 6) right = 5;
      for (var vert = 0; vert < size; vert++) {
        for (var j = 0; j < 2; j++) {
          var xx = right - j;
          var upward = ((right + 1) & 2) === 0;
          var yy = upward ? size - 1 - vert : vert;
          if (!isFunc[yy][xx] && bitIdx < totalBits) {
            modules[yy][xx] = getBit(codewords[bitIdx >>> 3], 7 - (bitIdx & 7));
            bitIdx++;
          }
        }
      }
    }
    return { size: size, modules: modules, isFunc: isFunc };
  }

  function maskBit(mask, x, y) {
    switch (mask) {
      case 0: return (x + y) % 2 === 0;
      case 1: return y % 2 === 0;
      case 2: return x % 3 === 0;
      case 3: return (x + y) % 3 === 0;
      case 4: return (Math.floor(y / 2) + Math.floor(x / 3)) % 2 === 0;
      case 5: return (x * y) % 2 + (x * y) % 3 === 0;
      case 6: return ((x * y) % 2 + (x * y) % 3) % 2 === 0;
      default: return ((x + y) % 2 + (x * y) % 3) % 2 === 0;
    }
  }
  function applyMask(m, mask) {
    for (var y = 0; y < m.size; y++) for (var x = 0; x < m.size; x++)
      if (!m.isFunc[y][x] && maskBit(mask, x, y)) m.modules[y][x] = !m.modules[y][x];
  }
  function drawFormat(m, mask) {
    var bits = formatBits(mask), size = m.size, i;
    function set(cx, cy, bit) { m.modules[cy][cx] = bit; m.isFunc[cy][cx] = true; }
    /* First copy: column 8, rows 0–8, then row 8, columns 7–0. */
    for (i = 0; i <= 5; i++) set(8, i, getBit(bits, i));
    set(8, 7, getBit(bits, 6));
    set(8, 8, getBit(bits, 7));
    set(7, 8, getBit(bits, 8));
    for (i = 9; i < 15; i++) set(14 - i, 8, getBit(bits, i));
    /* Second copy: row 8, right side, then column 8, bottom side. */
    for (i = 0; i < 8; i++) set(size - 1 - i, 8, getBit(bits, i));
    for (i = 8; i < 15; i++) set(8, size - 15 + i, getBit(bits, i));
    set(8, size - 8, true);   /* dark module: row size−8, column 8 */
  }

  /* Standard penalty rules (ISO/IEC 18004): runs, 2x2 blocks, finder-like
     patterns, dark-module proportion. */
  function penalty(m) {
    var size = m.size, score = 0, x, y, runColor, runLen;
    function runScore(len) { return len >= 5 ? 3 + (len - 5) : 0; }
    for (y = 0; y < size; y++) {
      runColor = m.modules[y][0]; runLen = 1;
      for (x = 1; x < size; x++) {
        if (m.modules[y][x] === runColor) runLen++;
        else { score += runScore(runLen); runColor = m.modules[y][x]; runLen = 1; }
      }
      score += runScore(runLen);
    }
    for (x = 0; x < size; x++) {
      runColor = m.modules[0][x]; runLen = 1;
      for (y = 1; y < size; y++) {
        if (m.modules[y][x] === runColor) runLen++;
        else { score += runScore(runLen); runColor = m.modules[y][x]; runLen = 1; }
      }
      score += runScore(runLen);
    }
    for (y = 0; y < size - 1; y++) for (x = 0; x < size - 1; x++) {
      var c = m.modules[y][x];
      if (c === m.modules[y][x + 1] && c === m.modules[y + 1][x] && c === m.modules[y + 1][x + 1]) score += 3;
    }
    /* Finder-like pattern 1011101 with four light modules before or after
       it, in either direction (11-bit sliding window). */
    for (y = 0; y < size; y++) {
      var bits = 0;
      for (x = 0; x < size; x++) {
        bits = ((bits << 1) & 0x7FF) | (m.modules[y][x] ? 1 : 0);
        if (x >= 10 && (bits === 0x5D0 || bits === 0x05D)) score += 40;
      }
    }
    for (x = 0; x < size; x++) {
      bits = 0;
      for (y = 0; y < size; y++) {
        bits = ((bits << 1) & 0x7FF) | (m.modules[y][x] ? 1 : 0);
        if (y >= 10 && (bits === 0x5D0 || bits === 0x05D)) score += 40;
      }
    }
    var dark = 0;
    for (y = 0; y < size; y++) for (x = 0; x < size; x++) if (m.modules[y][x]) dark++;
    var percent = dark * 100 / (size * size);
    var low = Math.floor(percent / 5) * 5, high = low + 5;
    score += Math.min(Math.abs(low - 50), Math.abs(high - 50)) / 5 * 10;
    return score;
  }

  function encode(text) {
    var bytes = utf8Bytes(String(text || ''));
    var version = pickVersion(bytes.length);
    if (!version) return null;
    var codewords = buildCodewords(version, bytes);
    /* Evaluate the penalty BEFORE drawing the format info: the reference
       evaluators score the symbol with the format modules still unset
       (false), and drawing them first can flip the mask ranking. */
    var bestMask = 0, bestScore = Infinity, mask;
    for (mask = 0; mask < 8; mask++) {
      var m = buildMatrix(version, codewords);
      applyMask(m, mask);
      var s = penalty(m);
      if (s < bestScore) { bestScore = s; bestMask = mask; }
    }
    var fin = buildMatrix(version, codewords);
    applyMask(fin, bestMask);
    drawFormat(fin, bestMask);
    return { version: version, size: fin.size, modules: fin.modules, mask: bestMask };
  }

  return {
    maxBytes: MAX_BYTES,
    byteLength: function (text) { return utf8Bytes(String(text || '')).length; },
    fits: function (text) { return utf8Bytes(String(text || '')).length <= MAX_BYTES; },
    /* {version, size, modules, mask} or null when the text is too long. */
    matrix: function (text) { return encode(text); },
    /* Draws the code centred on a square canvas (white, 4-module quiet
       zone). Returns false when the text is too long for any version. */
    draw: function (canvas, text) {
      var q = encode(text);
      if (!q || !canvas || !canvas.getContext) return false;
      var ctx = canvas.getContext('2d');
      var n = q.size + 8, cell = canvas.width / n;
      ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = '#000';
      for (var y = 0; y < q.size; y++) for (var x = 0; x < q.size; x++)
        if (q.modules[y][x]) ctx.fillRect(Math.round((x + 4) * cell), Math.round((y + 4) * cell), Math.ceil(cell), Math.ceil(cell));
      return true;
    }
  };
})();
