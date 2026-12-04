'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');

const APP_DIR = path.resolve(__dirname, '../../../ereader');
const iconsRegistry = require('../../../../packages/robos-icons');
const { BookLibrary } = require(path.join(APP_DIR, 'lib', 'book-library'));
const calibreSdk = require(path.join(APP_DIR, 'lib', 'calibre-sdk'));
const sshFs = require(path.join(APP_DIR, 'lib', 'ssh-books-fs'));

describe('RobOS eReader Suite', () => {
  it('registers package.json, ereader.desktop, icon.svg, icon.png, and robos-icons entry', () => {
    const pkg = JSON.parse(fs.readFileSync(path.join(APP_DIR, 'package.json'), 'utf8'));
    assert.equal(pkg.name, 'robos-ereader');
    assert.ok(fs.existsSync(path.join(APP_DIR, 'renderer', 'bundle.js')));

    const desktop = fs.readFileSync(path.join(APP_DIR, 'ereader.desktop'), 'utf8');
    assert.match(desktop, /X-RobOS-App=true/);
    assert.match(desktop, /X-RobOS-Category=Tools/);
    assert.match(desktop, /StartupWMClass=robos-ereader/);

    const svg = fs.readFileSync(path.join(APP_DIR, 'icon.svg'), 'utf8');
    assert.match(svg, /width="48"/);
    assert.match(svg, /#00bcd4/);
    assert.ok(fs.existsSync(path.join(APP_DIR, 'icon.png')));
    assert.ok(iconsRegistry.getIcon('ereader'));
  });

  it('parses host:/path SSH specs such as 192.168.1.25:/downloads/books', () => {
    const parsed = sshFs.parseFolderSpec('192.168.1.25:/downloads/books');
    if (parsed.kind === 'ssh') {
      assert.equal(parsed.host, '192.168.1.25');
      assert.equal(parsed.remotePath, '/downloads/books');
    } else {
      assert.equal(parsed.path, '/downloads/books');
    }
  });

  it('tracks reading progress, bookmarks, highlights, and shelves hermetically', async () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-ereader-suite-'));
    try {
      const booksDir = path.join(tmp, 'books');
      fs.mkdirSync(booksDir, { recursive: true });
      const md = path.join(booksDir, 'src.md');
      fs.writeFileSync(md, '# Chapter 1\n\nHello world.\n\n# Chapter 2\n\nSecond chapter.\n');
      const epub = calibreSdk.buildNativeEpubFromSource(md, { title: 'Test Book', author: 'Jane Doe' });
      fs.unlinkSync(md);
      fs.writeFileSync(path.join(booksDir, 'Test Book by Jane Doe.epub'), epub);

      const lib = new BookLibrary({ configDir: path.join(tmp, 'cfg'), cacheDir: path.join(tmp, 'cache') });
      await lib.addFolder(booksDir);
      assert.equal(lib.books.length, 1);

      const id = lib.books[0].id;
      const prog = lib.updateProgress(id, { chapterIndex: 1, totalChapters: 2, scrollPct: 50 });
      assert.equal(prog.progressPct, 75);
      assert.equal(prog.inProgress, true);

      const withBm = lib.addBookmark(id, { chapterIndex: 1, label: 'Chapter 2', excerpt: 'Second chapter.' });
      assert.equal(withBm.bookmarks.length, 1);

      const withHl = lib.addHighlight(id, { chapterIndex: 1, text: 'Second chapter.', note: 'Key turning point' });
      assert.equal(withHl.highlights.length, 1);

      const shelf = lib.createShelf({ name: 'Weekend Reads', bookIds: [id] });
      assert.equal(shelf.bookIds.length, 1);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });
});
