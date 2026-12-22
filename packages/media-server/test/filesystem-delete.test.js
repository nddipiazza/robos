'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

const { createMediaServer } = require('../server');
const { MediaCatalogStore } = require('../lib/catalog-store');
const mediaClient = require('../../robos-lib/media-service-client');
const { MediaLibrary: AudioMediaLibrary } = require('../../audio-player/lib/media-library');
const { MediaLibrary: MovieMediaLibrary } = require('../../movie-player/lib/media-library');
const { BookLibrary } = require('../../ereader/lib/book-library');
const { createEreaderServer } = require('../../ereader/server');
const calibreSdk = require('../../ereader/lib/calibre-sdk');

function makeTempDir(prefix) {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

function httpRequestJson(method, url, body = null) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const payload = body ? JSON.stringify(body) : null;
    const req = http.request({
      hostname: u.hostname,
      port: u.port,
      path: u.pathname + u.search,
      method,
      headers: payload ? {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(payload),
      } : {},
    }, (res) => {
      let raw = '';
      res.on('data', c => { raw += c; });
      res.on('end', () => {
        try {
          resolve({ status: res.statusCode, data: JSON.parse(raw) });
        } catch (err) {
          reject(err);
        }
      });
    });
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

test('Media Server filesystem deletion unlinks configured service files and rejects outside/symlink escapes', async () => {
  const root = makeTempDir('robos-ms-del-');
  const srvInstance = (() => {
    const configDir = path.join(root, 'config');
    const cacheDir = path.join(root, 'cache');
    const musicDir = path.join(root, 'media', 'music');
    const movieDir = path.join(root, 'media', 'movies');
    const outsideDir = path.join(root, 'outside');
    fs.mkdirSync(musicDir, { recursive: true });
    fs.mkdirSync(movieDir, { recursive: true });
    fs.mkdirSync(outsideDir, { recursive: true });

    const songFile = path.join(musicDir, 'Test Song.mp3');
    const movieFile = path.join(movieDir, 'Test Movie (2025).mp4');
    const outsideFile = path.join(outsideDir, 'DoNotDelete.mp3');
    const symlinkEscape = path.join(musicDir, 'EscapeLink.mp3');

    fs.writeFileSync(songFile, Buffer.alloc(2048, 0x41));
    fs.writeFileSync(movieFile, Buffer.alloc(4096, 0x42));
    fs.writeFileSync(outsideFile, Buffer.alloc(2048, 0x43));
    fs.symlinkSync(outsideFile, symlinkEscape);

    const store = new MediaCatalogStore({
      homeDir: path.join(root, 'ms-home'),
      dataDir: path.join(root, 'ms-data'),
      cacheDir,
      autoWatch: false,
      initialServices: [
        { id: 'music', name: 'Music', kind: 'music', folders: [musicDir], enabled: true },
        { id: 'movies', name: 'Movies', kind: 'movies', folders: [movieDir], enabled: true },
      ],
    });

    return { store, songFile, movieFile, outsideFile, symlinkEscape };
  })();

  const srv = createMediaServer({
    host: '127.0.0.1',
    port: 0,
    store: srvInstance.store,
    autoScanOnStart: false,
    autoWatch: false,
  });
  let started = false;
  try {
    await srvInstance.store.scan();
    const serverHandle = await srv.start();
    started = true;
    const baseUrl = `http://127.0.0.1:${serverHandle.port}`;

    const songItem = srvInstance.store.items.find(i => i.filePath === srvInstance.songFile);
    const movieItem = srvInstance.store.items.find(i => i.filePath === srvInstance.movieFile);
    assert.ok(songItem, 'Expected song item in catalog');
    assert.ok(movieItem, 'Expected movie item in catalog');

    // Add song to a server playlist to verify playlist pruning
    srvInstance.store.upsertPlaylist({ id: 'pl_test', name: 'Mix', itemIds: [songItem.id, movieItem.id] });

    // Inject a forged item pointing outside configured service folders
    const forgedOutsideId = 'itm_forged_outside';
    const forgedOutsideItem = {
      id: forgedOutsideId,
      serviceId: 'music',
      mediaType: 'music',
      title: 'Forged Outside',
      filePath: srvInstance.outsideFile,
    };
    srvInstance.store.items.push(forgedOutsideItem);
    srvInstance.store._rebuildMaps();

    // Attempt to delete forged outside item -> MUST fail and preserve outsideFile!
    const outsideAttempt = await mediaClient.deleteMediaServerItems(baseUrl, [forgedOutsideId]);
    assert.equal(outsideAttempt.deleted.length, 0);
    assert.equal(outsideAttempt.failed.length, 1);
    assert.match(outsideAttempt.failed[0].error, /outside configured media service folders/i);
    assert.equal(fs.existsSync(srvInstance.outsideFile), true, 'Outside file must NOT be deleted');

    // Attempt to delete symlink inside musicDir pointing outside -> MUST fail and preserve outsideFile!
    const escapeItem = srvInstance.store.items.find(i => i.filePath === srvInstance.symlinkEscape);
    if (escapeItem) {
      const symlinkAttempt = await mediaClient.deleteMediaServerItems(baseUrl, [escapeItem.id]);
      assert.equal(symlinkAttempt.deleted.length, 0);
      assert.equal(symlinkAttempt.failed.length, 1);
      assert.equal(fs.existsSync(srvInstance.outsideFile), true, 'Symlink target outside root must NOT be deleted');
    }

    // Delete valid song via media-service-client POST /api/items/delete
    const revBefore = srvInstance.store.catalogRevision;
    const delSong = await mediaClient.deleteMediaServerItems(baseUrl, [songItem.id]);
    assert.equal(delSong.ok, true);
    assert.deepEqual(delSong.deletedIds, [songItem.id]);
    assert.equal(fs.existsSync(srvInstance.songFile), false, 'Song file should be deleted from disk');
    assert.equal(srvInstance.store.byId.has(songItem.id), false, 'Song item should be pruned from store');
    assert.ok(srvInstance.store.catalogRevision > revBefore, 'Catalog revision should increment');
    assert.deepEqual(srvInstance.store.listPlaylists()[0].itemIds, [movieItem.id], 'Server playlist should prune deleted song');

    // Delete valid movie via DELETE /api/items/:id
    const delMovie = await httpRequestJson('DELETE', `${baseUrl}/api/items/${encodeURIComponent(movieItem.id)}`);
    assert.equal(delMovie.status, 200);
    assert.equal(delMovie.data.ok, true);
    assert.equal(fs.existsSync(srvInstance.movieFile), false, 'Movie file should be deleted from disk');
    assert.equal(srvInstance.store.byId.has(movieItem.id), false, 'Movie item should be pruned from store');
  } finally {
    if (started) await srv.stop().catch(() => {});
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test('Audio Player and Movie Player MediaLibrary.removeTracksByIds prune tracks, playlists, and stats cleanly', () => {
  const root = makeTempDir('robos-players-del-');
  try {
    const audioLib = new AudioMediaLibrary({ configDir: path.join(root, 'audio-cfg') });
    audioLib.mergeTracks([
      { id: 'trk_a1', title: 'Track 1', artist: 'Artist A', album: 'Album A', filePath: '/tmp/a1.mp3', src: 'file:///tmp/a1.mp3' },
      { id: 'trk_a2', title: 'Track 2', artist: 'Artist A', album: 'Album A', filePath: '/tmp/a2.mp3', src: 'file:///tmp/a2.mp3' },
    ]);
    const audioPl = audioLib.createPlaylist({ name: 'Synth', tracks: audioLib.tracks.slice() });
    audioLib.setLoved(['trk_a1', 'trk_a2'], true);

    const resAudio = audioLib.removeTracksByIds(['trk_a1']);
    assert.equal(resAudio.removedCount, 1);
    assert.deepEqual(audioLib.tracks.map(t => t.id), ['trk_a2']);
    assert.deepEqual(audioLib.getPlaylist(audioPl.id).tracks.map(t => t.id), ['trk_a2']);
    assert.equal(audioLib.stats.trk_a1, undefined);
    assert.equal(audioLib.stats.trk_a2.loved, true);

    const movieLib = new MovieMediaLibrary({ configDir: path.join(root, 'movie-cfg') });
    movieLib.mergeTracks([
      { id: 'mov_1', title: 'Episode 1', artist: '1080p', album: 'Show X', filePath: '/tmp/e1.mp4', src: 'file:///tmp/e1.mp4' },
      { id: 'mov_2', title: 'Episode 2', artist: '1080p', album: 'Show X', filePath: '/tmp/e2.mp4', src: 'file:///tmp/e2.mp4' },
    ]);
    const moviePl = movieLib.createPlaylist({ name: 'Weekend Watchlist', tracks: movieLib.tracks.slice() });
    movieLib.setWatched(['mov_1', 'mov_2'], true);

    const resMovie = movieLib.removeTracksByIds(['mov_1']);
    assert.equal(resMovie.removedCount, 1);
    assert.deepEqual(movieLib.tracks.map(t => t.id), ['mov_2']);
    assert.deepEqual(movieLib.getPlaylist(moviePl.id).tracks.map(t => t.id), ['mov_2']);
    assert.equal(movieLib.stats.mov_1, undefined);
    assert.equal(movieLib.stats.mov_2.completed, true);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test('RobOS eReader deletes both local and remote Media Server books via BookLibrary & REST API', async () => {
  const root = makeTempDir('robos-ereader-del-');
  let msSrv = null;
  let erSrv = null;

  try {
    const serverBooksDir = path.join(root, 'server-books');
    const localBooksDir = path.join(root, 'local-books');
    fs.mkdirSync(serverBooksDir, { recursive: true });
    fs.mkdirSync(localBooksDir, { recursive: true });

    // Build two real EPUB files in temp dirs
    const mdSource = path.join(root, 'seed.md');
    fs.writeFileSync(mdSource, '# Chapter 1\n\nTemporary test book content.\n', 'utf8');
    const serverBookPath = path.join(serverBooksDir, 'Server SciFi Book.epub');
    const localBookPath = path.join(localBooksDir, 'Local Fantasy Book.epub');
    fs.writeFileSync(serverBookPath, calibreSdk.buildNativeEpubFromSource(mdSource, { title: 'Server SciFi Book', author: 'Author One' }));
    fs.writeFileSync(localBookPath, calibreSdk.buildNativeEpubFromSource(mdSource, { title: 'Local Fantasy Book', author: 'Author Two' }));

    // Start ephemeral RobOS Media Server indexing serverBooksDir
    const msStore = new MediaCatalogStore({
      homeDir: path.join(root, 'ms-home'),
      dataDir: path.join(root, 'ms-data'),
      cacheDir: path.join(root, 'ms-cache'),
      autoWatch: false,
      initialServices: [
        { id: 'books', name: 'Books', kind: 'books', folders: [serverBooksDir], enabled: true },
      ],
    });
    await msStore.scan();
    msSrv = createMediaServer({ host: '127.0.0.1', port: 0, store: msStore, autoScanOnStart: false, autoWatch: false });
    const msHandle = await msSrv.start();
    const msUrl = `http://127.0.0.1:${msHandle.port}`;

    // Initialize eReader BookLibrary + eReader HTTP Server with both local folder and Media Server
    const erConfigDir = path.join(root, 'er-cfg');
    const erCacheDir = path.join(root, 'er-cache');
    const bookLibrary = new BookLibrary({ configDir: erConfigDir, cacheDir: erCacheDir });
    await bookLibrary.addFolder(localBooksDir, { label: 'Local Books' });
    await bookLibrary.addFolder(msUrl, { label: 'Server Books', kind: 'media-service' });

    erSrv = createEreaderServer({ bookLibrary, host: '127.0.0.1', port: 0 });
    const erHandle = await erSrv.start();
    const erUrl = erHandle.localUrl;

    const localBook = bookLibrary.books.find(b => b.title === 'Local Fantasy Book');
    const remoteBook = bookLibrary.books.find(b => b.title === 'Server SciFi Book');
    assert.ok(localBook, 'Local book indexed in eReader');
    assert.ok(remoteBook, 'Remote Media Server book indexed in eReader');

    const shelf = bookLibrary.createShelf({ name: 'To Read', bookIds: [localBook.id, remoteBook.id] });
    bookLibrary.setLoved([localBook.id, remoteBook.id], true);

    // Delete both local and server-side books through eReader's POST /api/books/delete endpoint
    const delResp = await httpRequestJson('POST', `${erUrl}/api/books/delete`, {
      bookIds: [localBook.id, remoteBook.id],
    });
    assert.equal(delResp.status, 200);
    assert.equal(delResp.data.ok, true);
    assert.equal(delResp.data.deletedIds.length, 2);

    // Both files on disk (client local disk AND server disk) must be gone!
    assert.equal(fs.existsSync(localBookPath), false, 'Local book file should be deleted from disk');
    assert.equal(fs.existsSync(serverBookPath), false, 'Server book file should be deleted from Media Server disk');

    // Catalog, shelves, and stats must all be pruned on both eReader and Media Server
    assert.equal(bookLibrary.books.length, 0);
    assert.equal(msStore.items.length, 0);
    assert.deepEqual(bookLibrary.listShelves().find(s => s.id === shelf.id).bookIds, []);
    assert.equal(bookLibrary.stats[localBook.id], undefined);
    assert.equal(bookLibrary.stats[remoteBook.id], undefined);
  } finally {
    if (erSrv) await erSrv.stop().catch(() => {});
    if (msSrv) await msSrv.stop().catch(() => {});
    fs.rmSync(root, { recursive: true, force: true });
  }
});
