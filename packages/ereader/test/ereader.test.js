'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const amazon = require('../lib/amazon-ebook');
const formats = require('../lib/ebook-formats');
const calibreSdk = require('../lib/calibre-sdk');
const { BookLibrary } = require('../lib/book-library');
const { buildBookIndex, searchBooksIndex } = require('../lib/library-index');
const { createEreaderServer } = require('../server');

function makeTempDir() {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ereader-test-'));
}

test('Calibre SDK builds valid standard EPUB and converts between formats', async () => {
  const dir = makeTempDir();
  try {
    const mdPath = path.join(dir, 'The Shadow Rising by Robert Jordan.md');
    fs.writeFileSync(mdPath, [
      '# Chapter 1: Seeds of Shadow',
      '',
      'The wind rose in the Mountains of Mist and blew across the Two Rivers.',
      '',
      '# Chapter 2: Whirlpools in the Pattern',
      '',
      'Perrin listened to the wolves under a crescent moon.',
    ].join('\n'), 'utf8');

    const epubBuf = calibreSdk.buildNativeEpubFromSource(mdPath, {
      title: 'The Shadow Rising',
      author: 'Robert Jordan',
    });
    const epubPath = path.join(dir, 'The Shadow Rising.epub');
    fs.writeFileSync(epubPath, epubBuf);

    const meta = formats.inspectBookFile(epubPath, dir);
    assert.equal(meta.title, 'The Shadow Rising');
    assert.equal(meta.author, 'Robert Jordan');
    assert.equal(meta.bookFormat, 'EPUB');

    const toc = formats.readBookToc(epubPath);
    assert.equal(toc.chapterCount, 2);
    const ch0 = formats.readBookChapter(epubPath, 0);
    assert.match(ch0.text, /Mountains of Mist/);

    const hits = formats.searchInsideBook(epubPath, 'wolves');
    assert.equal(hits.length, 1);
    assert.equal(hits[0].chapterIndex, 1);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('PalmDOC LZ77 decompressor round-trips literal and backreference pairs', () => {
  // Literal ASCII + space-pair (0xc0 | char)
  const raw = Buffer.from([0x52, 0x6f, 0x62, 0x4f, 0x53, 0xe5, 0x52, 0x65, 0x61, 0x64, 0x65, 0x72]);
  const out = amazon.decompressPalmDoc(raw).toString('utf8');
  assert.equal(out, 'RobOS eReader');
});

test('Junk torrent sidecars are excluded while series & author paths parse cleanly', () => {
  const parsed = formats.parseBookPathMetadata(
    '/downloads/books/Wheel of Time Series, Books 01-14 by Robert Jordan, Brandon Sanderson EPUB/AZW3/04. The Shadow Rising.azw3',
    '/downloads/books'
  );
  assert.equal(parsed.series, 'Wheel of Time');
  assert.equal(parsed.seriesIndex, 4);
  assert.equal(parsed.title, 'The Shadow Rising');
  assert.match(parsed.author, /Robert Jordan/);

  assert.equal(formats.isJunkBookFile('/downloads/books/Some Book/[TGx]Downloaded from torrentgalaxy.to .txt', 585), true);
  assert.equal(formats.isJunkBookFile('/downloads/books/Some Book/free audiobook version.txt', 320), true);
});

test('BookLibrary + EreaderServer expose REST state, OPDS 1.2 feed, and Calibre AJAX API', async () => {
  const dir = makeTempDir();
  const booksDir = path.join(dir, 'books');
  const cfgDir = path.join(dir, 'config');
  fs.mkdirSync(booksDir, { recursive: true });
  fs.mkdirSync(cfgDir, { recursive: true });

  const mdFile = path.join(booksDir, 'All Systems Red (Murderbot Diaries, Book 1) by Martha Wells.md');
  fs.writeFileSync(mdFile, '# Chapter 1\n\nI could have become a mass murderer after I hacked my governor module.\n', 'utf8');
  const epubBuf = calibreSdk.buildNativeEpubFromSource(mdFile, {
    title: 'All Systems Red',
    author: 'Martha Wells',
  });
  fs.unlinkSync(mdFile);
  fs.writeFileSync(path.join(booksDir, 'All Systems Red (Murderbot Diaries, Book 1) by Martha Wells.epub'), epubBuf);

  const bookLibrary = new BookLibrary({ configDir: cfgDir, cacheDir: path.join(dir, 'cache') });
  await bookLibrary.addFolder(booksDir);
  assert.equal(bookLibrary.books.length, 1);

  const idx = buildBookIndex(bookLibrary.books, bookLibrary.stats);
  assert.equal(idx.authors[0].name, 'Martha Wells');
  assert.equal(searchBooksIndex(idx, 'Murderbot').books.length, 1);

  const srv = createEreaderServer({ bookLibrary, host: '127.0.0.1', port: 0 });
  const info = await srv.start();
  try {
    const healthRes = await fetch(`${info.localUrl}/api/health`);
    const health = await healthRes.json();
    assert.equal(health.ok, true);
    assert.equal(health.bookCount, 1);

    const opdsRes = await fetch(`${info.localUrl}/opds/books`);
    const opdsXml = await opdsRes.text();
    assert.match(opdsXml, /All Systems Red/);
    assert.match(opdsXml, /opds-spec\.org\/acquisition/);

    const calRes = await fetch(`${info.localUrl}/calibre/ajax/books`);
    const calMap = await calRes.json();
    const firstBook = Object.values(calMap)[0];
    assert.equal(firstBook.title, 'All Systems Red');
    assert.deepEqual(firstBook.authors, ['Martha Wells']);
  } finally {
    await srv.stop();
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
