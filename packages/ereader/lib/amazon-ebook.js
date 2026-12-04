'use strict';

/**
 * RobOS eReader — Native Pure-Node.js Amazon Kindle Format Engine
 *
 * Supports DRM-free Amazon formats without external binaries:
 *   - .mobi, .prc, .azw (Mobipocket v2–v7, Uncompressed, PalmDOC LZ77, and HUFF/CDIC)
 *   - .azw3 (Kindle Format 8 / KF8 HTML5 + embedded images, Uncompressed, LZ77, and HUFF/CDIC)
 *   - .azw4 (Amazon Print Replica — extracts the embedded PDF stream)
 *   - .kfx  (Kindle Format 10 Ion container detection & metadata inspection; delegates conversion to Calibre when available)
 */

const fs = require('node:fs');
const path = require('node:path');

const AMAZON_EXTS = new Set(['.azw', '.azw3', '.azw4', '.mobi', '.prc', '.kfx', '.tpz']);

function isAmazonFormat(filePathOrExt) {
  const s = String(filePathOrExt || '').trim().toLowerCase();
  if (AMAZON_EXTS.has(s)) return true;
  return AMAZON_EXTS.has(path.extname(s));
}

function decodeText(buf, encodingCode = 65001) {
  if (!buf || !buf.length) return '';
  if (encodingCode === 65001) return buf.toString('utf8');
  // CP1252 / Latin-1 fallback
  return buf.toString('latin1');
}

function decodeXmlEntities(str) {
  return String(str || '')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&#(\d+);/g, (_, d) => {
      const code = Number(d);
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : '';
    })
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => {
      const code = parseInt(h, 16);
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : '';
    });
}

function stripTagsToText(html) {
  return decodeXmlEntities(
    String(html || '')
      .replace(/<script[\s\S]*?<\/script>/gi, '')
      .replace(/<style[\s\S]*?<\/style>/gi, '')
      .replace(/<\/(p|div|h[1-6]|li|tr|blockquote|section|article)>/gi, '\n\n')
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<[^>]+>/g, '')
  )
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function sanitizeBookHtml(html, imageMap = null) {
  let body = String(html || '')
    .replace(/<\?xml\b[^>]*\?>/gi, '')
    .replace(/<!DOCTYPE[^>]*>/gi, '')
    .replace(/<head\b[^>]*>[\s\S]*?<\/head>/gi, '')
    .replace(/<script[\s\S]*?<\/script>/gi, '')
    .replace(/<style[\s\S]*?<\/style>/gi, '')
    .replace(/<svg\b[^>]*>[\s\S]*?<\/svg>/gi, (svg) => {
      // Keep inline cover/map image inside <svg><image xlink:href="..."/></svg> if present
      const m = svg.match(/(?:xlink:href|href)\s*=\s*["']([^"']+)["']/i);
      if (m) return `<img src="${m[1]}" class="ereader-inline-img" alt="" />`;
      return '';
    })
    .replace(/<\/?(?:html|body|guide|reference)\b[^>]*>/gi, '')
    .replace(/<link[^>]*>/gi, '')
    .replace(/\son[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(/<mbp:pagebreak\s*\/?>/gi, '<hr class="ereader-pagebreak" />')
    .replace(/<\/?mbp:[^>]*>/gi, '');

  // Strip trailing raw KF8 kindle:flow CSS streams (no HTML tags, just CSS rules)
  if (!/<(?:p|div|h[1-6]|span|img|blockquote|ul|ol|table)\b/i.test(body) && /\{[^}]*:[^}]*\}/.test(body)) {
    return '';
  }
  // Sometimes the last KF8 part has HTML followed by raw CSS flow streams after </div> or </p>
  const cssTailIdx = body.search(/(?:@namespace|@font-face|@page|\.[a-zA-Z0-9_-]+\s*\{\s*[a-z-]+\s*:)/);
  if (cssTailIdx >= 0 && !/<(?:p|div|h[1-6])\b/i.test(body.slice(cssTailIdx))) {
    body = body.slice(0, cssTailIdx);
  }

  // Rewrite MOBI recindex="00001" or kindle:embed:0001 image tags when imageMap is supplied
  if (imageMap && imageMap.size > 0) {
    body = body.replace(/<img\b([^>]*?)>/gi, (full, attrs) => {
      const recMatch = attrs.match(/\brecindex\s*=\s*["']?(\d+)["']?/i);
      const embedMatch = attrs.match(/kindle:embed:([0-9A-Za-z]+)/i);
      let idx = null;
      if (recMatch) idx = parseInt(recMatch[1], 10);
      else if (embedMatch) idx = parseInt(embedMatch[1], 32) || parseInt(embedMatch[1], 10);
      if (idx && imageMap.has(idx)) {
        return `<img src="${imageMap.get(idx)}" class="ereader-inline-img" alt="" />`;
      }
      if (/\bsrc\s*=\s*["']data:image\//i.test(attrs)) return full;
      return '';
    });
  } else {
    body = body.replace(/<img\b[^>]*\b(?:recindex|kindle:embed)[^>]*>/gi, '');
  }

  return body.trim();
}

// ── PalmDB Container Reader ──────────────────────────────────────────────────

function parsePalmDb(buf) {
  if (!buf || buf.length < 78) return null;
  const ident = buf.toString('latin1', 60, 68);
  if (ident !== 'BOOKMOBI' && ident !== 'TEXtREAd') {
    return null;
  }
  const dbName = buf.subarray(0, 32).toString('latin1').split('\0')[0].trim();
  const numRecords = buf.readUInt16BE(76);
  if (numRecords < 2 || 78 + numRecords * 8 > buf.length) return null;

  const offsets = [];
  for (let i = 0; i < numRecords; i++) {
    const pos = 78 + i * 8;
    const offset = buf.readUInt32BE(pos);
    offsets.push(offset);
  }

  const getRecord = (index) => {
    if (index < 0 || index >= numRecords) return null;
    const start = offsets[index];
    const end = index + 1 < numRecords ? offsets[index + 1] : buf.length;
    if (start >= buf.length || end < start) return null;
    return buf.subarray(start, Math.min(end, buf.length));
  };

  return { dbName, ident, numRecords, offsets, getRecord };
}

function parseMobiHeader(rec0, fullRecord0 = null) {
  if (!rec0 || rec0.length < 16) return null;
  const compression = rec0.readUInt16BE(0);
  const textLength = rec0.readUInt32BE(4);
  const textRecordCount = rec0.readUInt16BE(8);
  const recordSize = rec0.readUInt16BE(10);
  const encryptionType = rec0.readUInt16BE(12);

  const info = {
    compression,
    textLength,
    textRecordCount,
    recordSize,
    encryptionType,
    isEncrypted: encryptionType !== 0,
    mobiMagic: '',
    mobiHeaderLen: 0,
    mobiType: 0,
    encoding: 65001,
    mobiVersion: 1,
    fullName: '',
    firstNonBookIndex: 0xffffffff,
    firstImageIndex: 0xffffffff,
    huffRecordIndex: 0,
    huffRecordCount: 0,
    extraDataFlags: 0,
    kf8BoundaryIndex: 0xffffffff,
    exth: {},
  };

  if (rec0.length >= 24 && rec0.toString('latin1', 16, 20) === 'MOBI') {
    info.mobiMagic = 'MOBI';
    info.mobiHeaderLen = rec0.readUInt32BE(20);
    info.mobiType = rec0.readUInt32BE(24);
    info.encoding = rec0.readUInt32BE(28) || 65001;
    info.mobiVersion = rec0.length >= 40 ? rec0.readUInt32BE(36) : 2;
    if (rec0.length >= 84) info.firstNonBookIndex = rec0.readUInt32BE(80);
    if (rec0.length >= 92) {
      const fullNameOffset = rec0.readUInt32BE(84);
      const fullNameLen = rec0.readUInt32BE(88);
      const src = fullRecord0 || rec0;
      if (fullNameOffset > 0 && fullNameLen > 0 && fullNameOffset + fullNameLen <= src.length) {
        info.fullName = decodeText(src.subarray(fullNameOffset, fullNameOffset + fullNameLen), info.encoding).trim();
      }
    }
    if (rec0.length >= 112) info.firstImageIndex = rec0.readUInt32BE(108);
    if (rec0.length >= 120) {
      info.huffRecordIndex = rec0.readUInt32BE(112);
      info.huffRecordCount = rec0.readUInt32BE(116);
    }
    const exthFlags = rec0.length >= 132 ? rec0.readUInt32BE(128) : 0;
    if (rec0.length >= 244 && info.mobiHeaderLen >= 228) {
      info.extraDataFlags = rec0.readUInt16BE(242);
    }
    if (rec0.length >= 196 && info.mobiVersion < 8) {
      const boundary = rec0.readUInt32BE(192);
      if (boundary > 0 && boundary < 0xffffffff) info.kf8BoundaryIndex = boundary;
    }

    // Parse EXTH block if flag bit 0x40 is set
    if ((exthFlags & 0x40) !== 0) {
      const exthPos = 16 + info.mobiHeaderLen;
      if (exthPos + 12 <= rec0.length && rec0.toString('latin1', exthPos, exthPos + 4) === 'EXTH') {
        const exthLen = rec0.readUInt32BE(exthPos + 4);
        const exthCount = rec0.readUInt32BE(exthPos + 8);
        let p = exthPos + 12;
        const end = Math.min(rec0.length, exthPos + exthLen);
        const subjects = [];
        const authors = [];
        for (let i = 0; i < exthCount && p + 8 <= end; i++) {
          const recType = rec0.readUInt32BE(p);
          const recLen = rec0.readUInt32BE(p + 4);
          if (recLen < 8 || p + recLen > end) break;
          const payload = rec0.subarray(p + 8, p + recLen);
          p += recLen;

          if (recType === 100) authors.push(decodeText(payload, info.encoding).trim());
          else if (recType === 101) info.exth.publisher = decodeText(payload, info.encoding).trim();
          else if (recType === 103) info.exth.description = stripTagsToText(decodeText(payload, info.encoding));
          else if (recType === 104) info.exth.isbn = decodeText(payload, info.encoding).trim();
          else if (recType === 105) subjects.push(decodeText(payload, info.encoding).trim());
          else if (recType === 106) info.exth.pubDate = decodeText(payload, info.encoding).trim();
          else if (recType === 113) info.exth.asin = decodeText(payload, info.encoding).trim();
          else if (recType === 201 && payload.length >= 4) info.exth.coverOffset = payload.readUInt32BE(0);
          else if (recType === 202 && payload.length >= 4) info.exth.thumbOffset = payload.readUInt32BE(0);
          else if (recType === 503) info.exth.updatedTitle = decodeText(payload, info.encoding).trim();
          else if (recType === 524) info.exth.language = decodeText(payload, info.encoding).trim();
          else if (recType === 121 && payload.length >= 4) {
            const kf8Idx = payload.readUInt32BE(0);
            if (kf8Idx > 0 && kf8Idx < 0xffffffff) info.kf8BoundaryIndex = kf8Idx;
          }
        }
        if (authors.length) info.exth.author = authors.filter(Boolean).join(', ');
        if (subjects.length) info.exth.subjects = subjects.filter(Boolean);
      }
    }
  }

  return info;
}

// Strip trailing multibyte overlap / extra data entries from a MOBI text record
function trimTrailingExtraData(record, extraDataFlags) {
  if (!extraDataFlags || !record || !record.length) return record;
  let end = record.length;
  // Bits 1..15 represent variable-length trailing entries ending with a backwards varint size
  let flags = extraDataFlags >> 1;
  while (flags > 0 && end > 0) {
    if (flags & 1) {
      let size = 0;
      let shift = 0;
      let pos = end - 1;
      while (pos >= 0 && shift < 28) {
        const b = record[pos];
        size |= (b & 0x7f) << shift;
        pos--;
        shift += 7;
        if (b & 0x80) break;
      }
      if (size > 0 && size <= end) {
        end -= size;
      }
    }
    flags >>= 1;
  }
  // Bit 0: multibyte character overlap count in final byte
  if ((extraDataFlags & 1) && end > 0) {
    const overlap = (record[end - 1] & 0x03) + 1;
    if (overlap <= end) end -= overlap;
  }
  return record.subarray(0, end);
}

// ── PalmDOC LZ77 Decompressor (compression === 2) ────────────────────────────

function decompressPalmDoc(buf) {
  const out = [];
  let i = 0;
  const len = buf.length;
  while (i < len) {
    const c = buf[i++];
    if (c === 0x00 || (c >= 0x09 && c <= 0x7f)) {
      out.push(c);
    } else if (c >= 0x01 && c <= 0x08) {
      for (let j = 0; j < c && i < len; j++) {
        out.push(buf[i++]);
      }
    } else if (c >= 0x80 && c <= 0xbf) {
      if (i >= len) break;
      const next = buf[i++];
      const pair = ((c << 8) | next) & 0x3fff;
      const dist = pair >> 3;
      const copyLen = (pair & 0x07) + 3;
      if (dist > 0 && dist <= out.length) {
        let copyPos = out.length - dist;
        for (let j = 0; j < copyLen; j++) {
          out.push(out[copyPos++]);
        }
      }
    } else {
      // 0xc0..0xff: space + (c ^ 0x80)
      out.push(0x20, c ^ 0x80);
    }
  }
  return Buffer.from(out);
}

// ── HUFF/CDIC Decompressor (compression === 17480) ───────────────────────────

function createHuffCdicDecoder(pdb, baseRecIndex, huffIndex, huffCount) {
  if (!huffIndex || huffCount < 2) return null;
  const absHuff = baseRecIndex + huffIndex;
  const huffRec = pdb.getRecord(absHuff);
  if (!huffRec || huffRec.length < 24 || huffRec.toString('latin1', 0, 4) !== 'HUFF') return null;

  const off1 = huffRec.readUInt32BE(8);
  const off2 = huffRec.readUInt32BE(12);
  if (off1 + 256 * 4 > huffRec.length || off2 + 64 * 4 > huffRec.length) return null;

  const shiftLeft32 = (val, shift) => {
    if (shift <= 0) return Number(BigInt(val) & 0xffffffffn);
    if (shift >= 32) return 0;
    return Number((BigInt(val) << BigInt(shift)) & 0xffffffffn);
  };
  const maxShifted32 = (val, shift) => {
    if (shift <= 0) return Number(BigInt(val) & 0xffffffffn);
    if (shift >= 32) return 0xffffffff;
    return Number((((BigInt(val) + 1n) << BigInt(shift)) - 1n) & 0xffffffffn);
  };

  const dict1 = new Array(256);
  for (let i = 0; i < 256; i++) {
    const v = huffRec.readUInt32BE(off1 + i * 4);
    const codelen = v & 0x1f;
    const term = (v & 0x80) !== 0;
    let maxcode = v >>> 8;
    if (codelen === 0) {
      dict1[i] = { codelen: 0, term: false, maxcode: 0 };
    } else {
      if (term) {
        maxcode = maxShifted32(maxcode, 32 - codelen);
      }
      dict1[i] = { codelen, term, maxcode };
    }
  }

  const mincode = new Float64Array(33);
  const maxcode = new Float64Array(33);
  maxcode[0] = 0;
  for (let i = 1; i <= 32; i++) {
    const mn = huffRec.readUInt32BE(off2 + (i - 1) * 8);
    const mx = huffRec.readUInt32BE(off2 + (i - 1) * 8 + 4);
    mincode[i] = shiftLeft32(mn, 32 - i);
    maxcode[i] = maxShifted32(mx, 32 - i);
  }

  let entryBits = 0;
  const cdicTables = [];
  for (let r = 1; r < huffCount; r++) {
    const cdic = pdb.getRecord(absHuff + r);
    if (!cdic || cdic.length < 16 || cdic.toString('latin1', 0, 4) !== 'CDIC') continue;
    const phrases = cdic.readUInt32BE(8);
    const bits = cdic.readUInt32BE(12);
    if (!entryBits) entryBits = bits;
    const capacity = 1 << bits;
    const count = Math.min(phrases - cdicTables.length * capacity, capacity);
    const table = new Array(Math.max(0, count));
    for (let i = 0; i < count; i++) {
      if (16 + i * 2 + 2 > cdic.length) break;
      const off = cdic.readUInt16BE(16 + i * 2);
      const pPos = 16 + off;
      if (pPos + 2 > cdic.length) {
        table[i] = null;
        continue;
      }
      const blen = cdic.readUInt16BE(pPos);
      const sliceLen = blen & 0x7fff;
      const isLeaf = (blen & 0x8000) !== 0;
      const slice = cdic.subarray(pPos + 2, Math.min(cdic.length, pPos + 2 + sliceLen));
      table[i] = { slice, isLeaf };
    }
    cdicTables.push(table);
  }
  if (!cdicTables.length || !entryBits) return null;
  const entryMask = (1 << entryBits) - 1;

  function unpack(data, depth = 0, outChunks = []) {
    if (depth > 32 || !data || !data.length) return outChunks;
    const totalBits = data.length * 8;
    let bitsLeft = totalBits;
    let bitPos = 0;

    const readU32AtBit = (bOff) => {
      const byteIdx = bOff >>> 3;
      const bitShift = bOff & 7;
      const b0 = byteIdx < data.length ? data[byteIdx] : 0;
      const b1 = byteIdx + 1 < data.length ? data[byteIdx + 1] : 0;
      const b2 = byteIdx + 2 < data.length ? data[byteIdx + 2] : 0;
      const b3 = byteIdx + 3 < data.length ? data[byteIdx + 3] : 0;
      const b4 = byteIdx + 4 < data.length ? data[byteIdx + 4] : 0;
      const raw32 = (b0 * 0x1000000) + ((b1 << 16) | (b2 << 8) | b3);
      if (bitShift === 0) return raw32 >>> 0;
      return (((raw32 << bitShift) >>> 0) | (b4 >>> (8 - bitShift))) >>> 0;
    };

    while (bitsLeft > 0) {
      const dw = readU32AtBit(bitPos);
      const entry = dict1[dw >>> 24];
      let codelen = entry.codelen;
      let maxc = entry.maxcode;
      if (!entry.term) {
        if (codelen === 0) codelen = 9;
        while (codelen < 32 && dw < mincode[codelen]) {
          codelen++;
        }
        maxc = maxcode[codelen];
      }
      if (codelen === 0) break;
      bitsLeft -= codelen;
      if (bitsLeft < 0) break;
      bitPos += codelen;

      const r = Math.floor((maxc - dw) / (2 ** (32 - codelen)));
      const tbl = cdicTables[r >>> entryBits];
      const dictEntry = tbl ? tbl[r & entryMask] : null;
      if (!dictEntry) continue;
      if (dictEntry.isLeaf) {
        outChunks.push(dictEntry.slice);
      } else {
        unpack(dictEntry.slice, depth + 1, outChunks);
      }
    }
    return outChunks;
  }

  return (recordBuf) => Buffer.concat(unpack(recordBuf, 0, []));
}

// ── Cover Image Sniffer ──────────────────────────────────────────────────────

function detectImageMime(buf) {
  if (!buf || buf.length < 12) return null;
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) return 'image/jpeg';
  if (buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47) return 'image/png';
  if (buf[0] === 0x47 && buf[1] === 0x49 && buf[2] === 0x46 && buf[3] === 0x38) return 'image/gif';
  if (buf.toString('latin1', 0, 4) === 'RIFF' && buf.toString('latin1', 8, 12) === 'WEBP') return 'image/webp';
  return null;
}

// ── Public Inspection, Cover & Chapter Reader API ────────────────────────────

function openActiveSection(buf) {
  const pdb = parsePalmDb(buf);
  if (!pdb) return null;
  const rec0 = pdb.getRecord(0);
  const rootHeader = parseMobiHeader(rec0, rec0);
  if (!rootHeader) return null;

  // Combo MOBI6 + KF8 (.azw3) files have a MOBI6 root (mobiVersion < 8) + BOUNDARY + KF8 section!
  let baseRecIndex = 0;
  let activeHeader = rootHeader;
  if (rootHeader.mobiVersion < 8 && rootHeader.kf8BoundaryIndex > 0 && rootHeader.kf8BoundaryIndex + 1 < pdb.numRecords) {
    const boundaryRec = pdb.getRecord(rootHeader.kf8BoundaryIndex);
    const nextRecIndex = boundaryRec && boundaryRec.toString('latin1', 0, 8) === 'BOUNDARY'
      ? rootHeader.kf8BoundaryIndex + 1
      : rootHeader.kf8BoundaryIndex;
    const kf8Rec0 = pdb.getRecord(nextRecIndex);
    const kf8Header = parseMobiHeader(kf8Rec0, kf8Rec0);
    if (kf8Header && kf8Header.mobiMagic === 'MOBI' && kf8Header.textRecordCount > 0) {
      baseRecIndex = nextRecIndex;
      activeHeader = {
        ...kf8Header,
        sharedFirstImageIndex: rootHeader.firstImageIndex,
        exth: { ...rootHeader.exth, ...kf8Header.exth },
      };
    }
  }
  return { pdb, rootHeader, activeHeader, baseRecIndex };
}

function inspectAmazonMetadata(filePath) {
  const ext = path.extname(String(filePath || '')).toLowerCase();
  try {
    const stat = fs.statSync(filePath);
    // KFX (Ion binary container starts with 'CONT')
    const fd = fs.openSync(filePath, 'r');
    let headBuf;
    try {
      const readLen = Math.min(stat.size, 256 * 1024);
      headBuf = Buffer.alloc(readLen);
      fs.readSync(fd, headBuf, 0, readLen, 0);
    } finally {
      fs.closeSync(fd);
    }

    if (ext === '.kfx' || headBuf.toString('latin1', 0, 4) === 'CONT' || headBuf.subarray(0, 4).equals(Buffer.from([0xe0, 0x01, 0x00, 0xea]))) {
      return {
        format: 'KFX',
        title: '',
        author: '',
        description: 'Amazon Kindle KFX book container.',
        subject: '',
        year: null,
        hasCover: false,
        isEncrypted: false,
        chapterCount: null,
      };
    }

    // Read full file header/records if needed for metadata + cover check
    const fullBuf = stat.size <= 64 * 1024 * 1024 ? fs.readFileSync(filePath) : headBuf;
    const opened = openActiveSection(fullBuf);
    if (!opened) return null;

    const { pdb, rootHeader, activeHeader } = opened;
    const exth = activeHeader.exth || {};
    const title = exth.updatedTitle || activeHeader.fullName || rootHeader.fullName || pdb.dbName || '';
    const author = exth.author || '';
    const description = exth.description || '';
    const subject = Array.isArray(exth.subjects) && exth.subjects.length ? exth.subjects[0] : '';
    const yearMatch = String(exth.pubDate || '').match(/\b(18\d\d|19\d\d|20\d\d)\b/);
    const year = yearMatch ? Number(yearMatch[1]) : null;

    // Check if cover image exists
    const cover = extractAmazonCoverFromOpen(opened);

    return {
      format: ext.replace(/^\./, '').toUpperCase() || (activeHeader.mobiVersion >= 8 ? 'AZW3' : 'MOBI'),
      mobiVersion: activeHeader.mobiVersion,
      compression: activeHeader.compression,
      isEncrypted: activeHeader.isEncrypted,
      title,
      author,
      publisher: exth.publisher || '',
      isbn: exth.isbn || '',
      asin: exth.asin || '',
      language: exth.language || '',
      description,
      subject,
      subjects: exth.subjects || [],
      year,
      hasCover: Boolean(cover),
      chapterCount: null,
    };
  } catch {
    return null;
  }
}

function extractAmazonCoverFromOpen(opened) {
  if (!opened) return null;
  const { pdb, rootHeader, activeHeader, baseRecIndex } = opened;
  const exth = activeHeader.exth || {};
  const candidates = [];

  const imgBases = [
    rootHeader.firstImageIndex,
    baseRecIndex + (activeHeader.firstImageIndex || 0),
    activeHeader.firstImageIndex,
  ].filter(n => Number.isFinite(n) && n > 0 && n < pdb.numRecords);

  for (const imgBase of imgBases) {
    if (exth.coverOffset !== undefined) candidates.push(imgBase + exth.coverOffset);
    if (exth.thumbOffset !== undefined) candidates.push(imgBase + exth.thumbOffset);
    for (let k = 0; k < 6; k++) candidates.push(imgBase + k);
  }

  const seen = new Set();
  for (const idx of candidates) {
    if (seen.has(idx) || idx < 1 || idx >= pdb.numRecords) continue;
    seen.add(idx);
    const rec = pdb.getRecord(idx);
    const mime = detectImageMime(rec);
    if (mime && rec.length >= 512) {
      return { buffer: Buffer.from(rec), mime };
    }
  }

  // Fallback scan across non-text records for largest image > 2 KB
  let best = null;
  const scanStart = Math.max(1, Math.min(pdb.numRecords - 1, rootHeader.textRecordCount || 1));
  for (let idx = scanStart; idx < pdb.numRecords; idx++) {
    const rec = pdb.getRecord(idx);
    const mime = detectImageMime(rec);
    if (mime && (!best || rec.length > best.buffer.length)) {
      best = { buffer: Buffer.from(rec), mime };
      if (rec.length > 24 * 1024) break;
    }
  }
  return best;
}

function extractAmazonCover(filePath) {
  try {
    const stat = fs.statSync(filePath);
    if (stat.size > 128 * 1024 * 1024) return null;
    const buf = fs.readFileSync(filePath);
    const opened = openActiveSection(buf);
    return extractAmazonCoverFromOpen(opened);
  } catch {
    return null;
  }
}

/**
 * Extracts embedded PDF from an Amazon .azw4 (Print Replica) file if present.
 */
function extractAzw4PdfBuffer(filePath) {
  try {
    const buf = fs.readFileSync(filePath);
    const start = buf.indexOf(Buffer.from('%PDF-'));
    if (start < 0) return null;
    const eofIdx = buf.lastIndexOf(Buffer.from('%%EOF'));
    const end = eofIdx > start ? Math.min(buf.length, eofIdx + 6) : buf.length;
    return buf.subarray(start, end);
  } catch {
    return null;
  }
}

/**
 * Decompresses all text records of a DRM-free .mobi / .azw / .azw3 file and splits into chapters.
 */
const _bookCache = new Map(); // filePath -> { mtimeMs, parsed }

function decodeSectionHtml(pdb, header, baseRecIndex, fallbackRootHeader = null) {
  let decodeRecord = null;
  if (header.compression === 1) {
    decodeRecord = (r) => r;
  } else if (header.compression === 2) {
    decodeRecord = decompressPalmDoc;
  } else if (header.compression === 17480) {
    decodeRecord = createHuffCdicDecoder(pdb, baseRecIndex, header.huffRecordIndex, header.huffRecordCount);
    if (!decodeRecord && fallbackRootHeader && fallbackRootHeader.huffRecordCount >= 2) {
      decodeRecord = createHuffCdicDecoder(pdb, 0, fallbackRootHeader.huffRecordIndex, fallbackRootHeader.huffRecordCount);
    }
  }
  if (!decodeRecord) return { ok: false, unsupportedCompression: header.compression, html: '' };

  const chunks = [];
  const count = Math.min(header.textRecordCount, pdb.numRecords - baseRecIndex - 1);
  for (let i = 1; i <= count; i++) {
    const rawRec = pdb.getRecord(baseRecIndex + i);
    if (!rawRec) continue;
    const trimmed = trimTrailingExtraData(rawRec, header.extraDataFlags);
    chunks.push(decodeRecord(trimmed));
  }
  return { ok: true, html: decodeText(Buffer.concat(chunks), header.encoding) };
}

function readAmazonBook(filePath, { includeInlineImages = true } = {}) {
  const stat = fs.statSync(filePath);
  const cached = _bookCache.get(filePath);
  if (cached && cached.mtimeMs === stat.mtimeMs) {
    return cached.parsed;
  }

  const buf = fs.readFileSync(filePath);
  const opened = openActiveSection(buf);
  if (!opened) return null;

  const { pdb, rootHeader } = opened;
  let { activeHeader, baseRecIndex } = opened;

  if (activeHeader.isEncrypted) {
    return {
      encrypted: true,
      error: 'This Amazon Kindle file is DRM-encrypted.',
      title: activeHeader.exth?.updatedTitle || activeHeader.fullName || pdb.dbName,
      author: activeHeader.exth?.author || 'Unknown Author',
      chapters: [],
    };
  }

  let decoded = decodeSectionHtml(pdb, activeHeader, baseRecIndex, rootHeader);
  if ((!decoded.ok || !decoded.html.trim()) && baseRecIndex > 0) {
    baseRecIndex = 0;
    activeHeader = rootHeader;
    decoded = decodeSectionHtml(pdb, rootHeader, 0, null);
  }

  if (!decoded.ok) {
    return {
      unsupportedCompression: decoded.unsupportedCompression,
      error: `Unsupported MOBI compression (${decoded.unsupportedCompression}). Use Calibre Convert to read.`,
      title: activeHeader.exth?.updatedTitle || activeHeader.fullName || pdb.dbName,
      author: activeHeader.exth?.author || 'Unknown Author',
      chapters: [],
    };
  }

  const fullRawHtml = decoded.html;

  // Build map of 1-based image index -> data URI for inline book illustrations/maps
  const imageMap = new Map();
  if (includeInlineImages) {
    const imgStart = Number.isFinite(rootHeader.firstImageIndex) && rootHeader.firstImageIndex < pdb.numRecords
      ? rootHeader.firstImageIndex
      : (baseRecIndex + activeHeader.firstImageIndex);
    if (Number.isFinite(imgStart) && imgStart > 0 && imgStart < pdb.numRecords) {
      let imgBytesTotal = 0;
      for (let idx = imgStart, rel = 1; idx < pdb.numRecords && rel <= 120; idx++, rel++) {
        if (imgBytesTotal > 12 * 1024 * 1024) break;
        const imgRec = pdb.getRecord(idx);
        const mime = detectImageMime(imgRec);
        if (mime && imgRec.length <= 2 * 1024 * 1024) {
          imageMap.set(rel, `data:${mime};base64,${imgRec.toString('base64')}`);
          imgBytesTotal += imgRec.length;
        }
      }
    }
  }

  // Split into chapters: KF8 starts each section with <?xml ...?><html...> or <html...>, MOBI6 uses <mbp:pagebreak/>
  let rawParts = fullRawHtml
    .split(/(?=<\?xml\b[^>]*>\s*<html\b)|(?=<html\b[^>]*>)|<mbp:pagebreak\s*\/?>|<div[^>]+class=["'][^"']*pagebreak[^"']*["'][^>]*>\s*<\/div>/i)
    .map(s => s.trim())
    .filter(Boolean);

  if (rawParts.length <= 2 && fullRawHtml.length > 18000) {
    const byHeading = fullRawHtml.split(/(?=<h[12]\b[^>]*>)/i).map(s => s.trim()).filter(Boolean);
    if (byHeading.length >= 2) rawParts = byHeading;
  }

  // Chunk giant single blocks (> 80 KB) into comfortable ~35 KB reading sections
  const normalizedParts = [];
  for (const part of rawParts) {
    if (part.length > 90000) {
      const paras = part.split(/(?=<p\b[^>]*>)/i);
      let acc = '';
      for (const p of paras) {
        if (acc.length + p.length > 40000 && acc.length > 4000) {
          normalizedParts.push(acc);
          acc = p;
        } else {
          acc += p;
        }
      }
      if (acc.trim()) normalizedParts.push(acc);
    } else {
      normalizedParts.push(part);
    }
  }

  const chapters = [];
  for (const part of normalizedParts) {
    const html = sanitizeBookHtml(part, imageMap);
    const text = stripTagsToText(html);
    if (!text && !/<img\b/i.test(html)) continue;
    const hMatch = html.match(/<h[1-3][^>]*>([\s\S]*?)<\/h[1-3]>/i)
      || html.match(/<p[^>]*class=["'][^"']*(?:title|chapter|head)[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
    let chapterTitle = hMatch ? stripTagsToText(hMatch[1]).replace(/\s+/g, ' ').trim() : '';
    if (!chapterTitle || chapterTitle.length > 110) {
      const firstLine = text.split('\n').map(l => l.trim()).find(Boolean) || '';
      chapterTitle = firstLine.length > 0 && firstLine.length <= 72
        ? firstLine
        : `Section ${chapters.length + 1}`;
    }
    chapters.push({
      index: chapters.length,
      id: `ch_${chapters.length}`,
      title: chapterTitle,
      html: html || `<p>${text}</p>`,
      text,
    });
  }

  const exth = activeHeader.exth || {};
  const parsed = {
    title: exth.updatedTitle || activeHeader.fullName || rootHeader.fullName || pdb.dbName || path.basename(filePath),
    author: exth.author || 'Unknown Author',
    description: exth.description || '',
    chapterCount: chapters.length,
    chapters: chapters.map(({ index, id, title }) => ({ index, id, title })),
    _fullChapters: chapters,
  };

  if (_bookCache.size >= 8) {
    const oldest = _bookCache.keys().next().value;
    _bookCache.delete(oldest);
  }
  _bookCache.set(filePath, { mtimeMs: stat.mtimeMs, parsed });
  return parsed;
}

function readAmazonChapters(filePath) {
  const book = readAmazonBook(filePath);
  if (!book) return null;
  const { _fullChapters, ...toc } = book;
  return toc;
}

function readAmazonChapterContent(filePath, chapterIndex = 0) {
  const book = readAmazonBook(filePath);
  if (!book || !book._fullChapters || !book._fullChapters.length) return null;
  const idx = Math.max(0, Math.min(Number(chapterIndex) || 0, book._fullChapters.length - 1));
  const ch = book._fullChapters[idx];
  return {
    index: idx,
    totalChapters: book._fullChapters.length,
    title: ch.title,
    html: ch.html,
    text: ch.text,
  };
}

module.exports = {
  AMAZON_EXTS,
  isAmazonFormat,
  parsePalmDb,
  parseMobiHeader,
  decompressPalmDoc,
  inspectAmazonMetadata,
  extractAmazonCover,
  extractAzw4PdfBuffer,
  readAmazonChapters,
  readAmazonChapterContent,
};
