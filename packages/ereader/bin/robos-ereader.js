#!/usr/bin/env node
'use strict';

/**
 * RobOS eReader & Calibre CLI
 *
 * Usage:
 *   robos-ereader status
 *   robos-ereader list [--format epub|pdf|kindle] [--query "..."]
 *   robos-ereader add-folder <path | host:/downloads/books | http://host:19234>
 *   robos-ereader sync
 *   robos-ereader convert <bookIdOrPath> --to <epub|azw3|mobi|pdf|txt>
 *   robos-ereader serve [--port 19236]
 */

const fs = require('node:fs');
const path = require('node:path');
const { BookLibrary } = require('../lib/book-library');
const calibreSdk = require('../lib/calibre-sdk');
const { createEreaderServer } = require('../server');

async function main() {
  const args = process.argv.slice(2);
  const cmd = args[0] || 'status';
  const lib = new BookLibrary();

  if (cmd === 'status') {
    const snap = lib.getSnapshot();
    const byFmt = {};
    for (const b of snap.books) byFmt[b.bookFormat] = (byFmt[b.bookFormat] || 0) + 1;
    console.log(JSON.stringify({
      ok: true,
      totalBooks: snap.books.length,
      folders: snap.folders.map(f => ({ id: f.id, label: f.label, kind: f.kind, path: f.path, bookCount: f.bookCount })),
      byFormat: byFmt,
      calibre: snap.calibreStatus,
    }, null, 2));
    return;
  }

  if (cmd === 'add-folder') {
    const target = args[1];
    if (!target) {
      console.error('Usage: robos-ereader add-folder <path | 192.168.1.25:/downloads/books | url>');
      process.exit(1);
    }
    const folder = await lib.addFolder(target);
    console.log(JSON.stringify({ ok: true, folder, totalBooks: lib.books.length }, null, 2));
    return;
  }

  if (cmd === 'sync') {
    const snap = await lib.syncFolder(null);
    console.log(JSON.stringify({ ok: true, totalBooks: snap.books.length, folders: snap.folders.length }, null, 2));
    return;
  }

  if (cmd === 'list') {
    const fmtIdx = args.indexOf('--format');
    const qIdx = args.indexOf('--query');
    const fmt = fmtIdx >= 0 ? String(args[fmtIdx + 1] || '').toLowerCase() : '';
    const q = qIdx >= 0 ? String(args[qIdx + 1] || '').toLowerCase() : '';
    let books = lib.books;
    if (fmt) books = books.filter(b => String(b.bookFormat).toLowerCase() === fmt || String(b.formatFamily).toLowerCase() === fmt);
    if (q) books = books.filter(b => `${b.title} ${b.author} ${b.series || ''}`.toLowerCase().includes(q));
    console.log(JSON.stringify({ count: books.length, books: books.slice(0, 50) }, null, 2));
    return;
  }

  if (cmd === 'convert') {
    const target = args[1];
    const toIdx = args.indexOf('--to');
    const toFmt = toIdx >= 0 ? args[toIdx + 1] : 'epub';
    if (!target) {
      console.error('Usage: robos-ereader convert <bookId|filePath> --to <epub|azw3|mobi|pdf|txt>');
      process.exit(1);
    }
    let inputPath = target;
    let title = '';
    let author = '';
    if (!fs.existsSync(target)) {
      const book = lib.getBook(target);
      if (!book) throw new Error(`Book not found: ${target}`);
      inputPath = await lib.ensureBookLocalFile(book);
      title = book.title;
      author = book.author;
    }
    const res = await calibreSdk.convertBookFormat({ inputPath, targetFormat: toFmt, title, author });
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (cmd === 'serve') {
    const pIdx = args.indexOf('--port');
    const port = pIdx >= 0 ? Number(args[pIdx + 1]) : undefined;
    const srv = createEreaderServer({ bookLibrary: lib, port });
    const info = await srv.start();
    console.log(`[RobOS eReader Server] Listening on ${info.lanUrl} (OPDS: ${info.opdsUrl})`);
    return;
  }

  console.error(`Unknown command: ${cmd}`);
  process.exit(1);
}

main().catch((err) => {
  console.error('Error:', err.message);
  process.exit(1);
});
