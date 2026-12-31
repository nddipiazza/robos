'use strict';
// Canonical form. Two rules make digests stable across machines and editors:
//   1. object keys carry no order (hashing sorts them);
//   2. arrays do carry order (steps, fields and views are sequences).
// Display order is separate and purely cosmetic, so it can change without changing any digest.
const crypto = require('node:crypto');

const sha256 = data => crypto.createHash('sha256').update(data).digest('hex');
const lf = text => text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');

function canonical(value) {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (value && typeof value === 'object') {
    return `{${Object.keys(value).sort().map(k => `${JSON.stringify(k)}:${canonical(value[k])}`).join(',')}}`;
  }
  if (typeof value === 'number' && !Number.isFinite(value)) throw new Error('Only finite numbers are allowed');
  return JSON.stringify(value);
}
const digest = value => sha256(canonical(value));

// The order a person wants to read keys in. Unlisted keys follow alphabetically.
const READING_ORDER = ('@context @id @type source id is name title label operation implements module entity field key type of to '
  + 'find load create update delete transition require call query run go say path method level by from via with where orderBy '
  + 'set as else each when text tone art alt value bind state data view empty').split(' ');
const rank = key => { const i = READING_ORDER.indexOf(key); return i < 0 ? READING_ORDER.length : i; };
const readingKeys = o => Object.keys(o).sort((a, b) => rank(a) - rank(b) || (a < b ? -1 : 1));

// Prettier-style JSON: anything that fits on one line stays on one line.
function pretty(value, indent = 0, column = indent, width = 110) {
  const flat = inline(value);
  if (column + flat.length <= width) return flat;
  const pad = ' '.repeat(indent + 2);
  if (Array.isArray(value)) {
    return `[\n${value.map(v => pad + pretty(v, indent + 2)).join(',\n')}\n${' '.repeat(indent)}]`;
  }
  if (value && typeof value === 'object') {
    return `{\n${readingKeys(value).map(k => {
      const lead = `${JSON.stringify(k)}: `;
      return pad + lead + pretty(value[k], indent + 2, indent + 2 + lead.length);
    }).join(',\n')}\n${' '.repeat(indent)}}`;
  }
  return flat;
}
function inline(value) {
  if (Array.isArray(value)) return `[${value.map(inline).join(', ')}]`;
  if (value && typeof value === 'object') {
    const keys = readingKeys(value);
    return keys.length ? `{ ${keys.map(k => `${JSON.stringify(k)}: ${inline(value[k])}`).join(', ')} }` : '{}';
  }
  return JSON.stringify(value);
}

module.exports = { sha256, canonical, digest, pretty, inline, readingKeys, lf };
