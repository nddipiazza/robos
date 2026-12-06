'use strict';

const { inflateRawSync } = require('node:zlib');

const LIMIT = 10 * 1024 * 1024;
const END = 0x06054b50;
const CENTRAL = 0x02014b50;
const LOCAL = 0x04034b50;

function htmlEntries(archive) {
  function invalid() { throw new Error('Google Drive returned an unreadable document export.'); }
  if (archive.length < 22 || archive.length > LIMIT) invalid();
  let footer = archive.length - 22;
  const minimum = Math.max(0, footer - 65_535);
  for (; footer >= minimum; footer--) {
    if (archive.readUInt32LE(footer) === END && footer + 22 + archive.readUInt16LE(footer + 20) === archive.length) break;
  }
  if (footer < minimum || archive.readUInt16LE(footer + 4) || archive.readUInt16LE(footer + 6)) invalid();
  const files = archive.readUInt16LE(footer + 10);
  let offset = archive.readUInt32LE(footer + 16);
  let budget = LIMIT;
  const output = [];
  for (let count = 0; count < files; count++) {
    if (offset + 46 > footer || archive.readUInt32LE(offset) !== CENTRAL) invalid();
    const method = archive.readUInt16LE(offset + 10);
    const bytes = archive.readUInt32LE(offset + 20);
    const original = archive.readUInt32LE(offset + 24);
    const nameLength = archive.readUInt16LE(offset + 28);
    const file = archive.readUInt32LE(offset + 42);
    const name = archive.toString('utf8', offset + 46, offset + 46 + nameLength);
    offset += 46 + nameLength + archive.readUInt16LE(offset + 30) + archive.readUInt16LE(offset + 32);
    if (offset > footer) invalid();
    if (!/\.html?$/i.test(name)) continue;
    if (file + 30 > footer || archive.readUInt32LE(file) !== LOCAL || original > budget) invalid();
    const start = file + 30 + archive.readUInt16LE(file + 26) + archive.readUInt16LE(file + 28);
    if (start + bytes > footer || (method !== 0 && method !== 8)) invalid();
    const compressed = archive.subarray(start, start + bytes);
    const data = method === 8 ? inflateRawSync(compressed, { maxOutputLength: Math.max(1, budget) }) : compressed;
    if (data.length !== original) invalid();
    budget -= data.length;
    output.push(data.toString('utf8'));
  }
  if (!output.length) invalid();
  return output;
}

module.exports = { htmlEntries };
