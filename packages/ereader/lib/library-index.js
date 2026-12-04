'use strict';

/**
 * RobOS eReader — Fast Library Indexer ("Plex for Books")
 *
 * Builds grouped views across 100,000+ books:
 *   - All Books (cover grid & table)
 *   - Continue Reading / Recently Added / My Reading List / Finished
 *   - Series & Collections (chronological reading order #1, #2, #3...)
 *   - Authors (with book counts & cover collages)
 *   - Formats (EPUB, PDF, Kindle AZW3/MOBI/AZW/KFX, Audiobook M4B, Comics CBZ)
 *   - Genres & Subjects
 *   - Decades
 */

function fold(str) {
  return String(str || '')
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .trim();
}

function normalizeAuthorDisplay(raw) {
  const s = String(raw || '').trim();
  if (!s) return 'Unknown Author';
  // Convert "Last, First" (when single author with 1 comma) into "First Last" for cleaner display
  const parts = s.split(',').map(p => p.trim()).filter(Boolean);
  if (parts.length === 2 && !parts[0].includes(' ') && parts[1].split(/\s+/).length <= 2) {
    return `${parts[1]} ${parts[0]}`;
  }
  return s;
}

function formatBytes(bytes) {
  const n = Number(bytes) || 0;
  if (n <= 0) return '';
  if (n >= 1024 * 1024 * 1024) return `${(n / (1024 * 1024 * 1024)).toFixed(2)} GB`;
  if (n >= 1024 * 1024) return `${(n / (1024 * 1024)).toFixed(1)} MB`;
  return `${Math.max(1, Math.round(n / 1024))} KB`;
}

function buildBookIndex(books = [], stats = {}) {
  const authorMap = new Map();
  const seriesMap = new Map();
  const formatMap = new Map();
  const genreMap = new Map();
  const decadeMap = new Map();

  const allBooks = books.filter(Boolean);

  for (const book of allBooks) {
    const authorDisplay = normalizeAuthorDisplay(book.author || book.artist || 'Unknown Author');
    const authorKey = fold(authorDisplay) || 'unknown author';
    if (!authorMap.has(authorKey)) {
      authorMap.set(authorKey, {
        key: authorKey,
        name: authorDisplay,
        books: [],
        seriesSet: new Set(),
      });
    }
    const aEntry = authorMap.get(authorKey);
    aEntry.books.push(book);
    if (book.series) aEntry.seriesSet.add(book.series);

    if (book.series) {
      const seriesKey = fold(book.series);
      if (!seriesMap.has(seriesKey)) {
        seriesMap.set(seriesKey, {
          key: seriesKey,
          name: book.series,
          author: authorDisplay,
          books: [],
        });
      }
      seriesMap.get(seriesKey).books.push(book);
    }

    const fmtFamily = book.formatFamily || 'EPUB';
    if (!formatMap.has(fmtFamily)) {
      formatMap.set(fmtFamily, { key: fmtFamily.toLowerCase(), name: fmtFamily, books: [] });
    }
    formatMap.get(fmtFamily).books.push(book);

    const gList = Array.isArray(book.genres) && book.genres.length ? book.genres : [book.genre || 'Books & Literature'];
    for (const rawG of gList.slice(0, 3)) {
      const g = String(rawG || '').trim() || 'Books & Literature';
      const gKey = fold(g);
      if (!genreMap.has(gKey)) {
        genreMap.set(gKey, { key: gKey, name: g, books: [] });
      }
      genreMap.get(gKey).books.push(book);
    }

    if (book.year && book.year >= 1800 && book.year <= 2099) {
      const dec = `${Math.floor(book.year / 10) * 10}s`;
      if (!decadeMap.has(dec)) {
        decadeMap.set(dec, { key: dec, name: dec, decade: Math.floor(book.year / 10) * 10, books: [] });
      }
      decadeMap.get(dec).books.push(book);
    }
  }

  const seriesList = [...seriesMap.values()]
    .map((s) => {
      s.books.sort((a, b) => {
        const ia = a.seriesIndex ?? 9999;
        const ib = b.seriesIndex ?? 9999;
        if (ia !== ib) return ia - ib;
        return String(a.title || '').localeCompare(String(b.title || ''), undefined, { numeric: true });
      });
      const completedCount = s.books.filter(b => stats[b.id]?.completed).length;
      const inProgressCount = s.books.filter(b => stats[b.id]?.inProgress).length;
      return {
        ...s,
        count: s.books.length,
        completedCount,
        inProgressCount,
        coverBook: s.books.find(b => b.hasEmbeddedArt || b.artUrl) || s.books[0],
      };
    })
    .sort((a, b) => b.count - a.count || a.name.localeCompare(b.name));

  const authorsList = [...authorMap.values()]
    .map((a) => {
      a.books.sort((x, y) => (y.year || 0) - (x.year || 0) || String(x.title || '').localeCompare(String(y.title || '')));
      return {
        key: a.key,
        name: a.name,
        count: a.books.length,
        seriesCount: a.seriesSet.size,
        books: a.books,
        coverBook: a.books.find(b => b.hasEmbeddedArt || b.artUrl) || a.books[0],
      };
    })
    .sort((a, b) => {
      if (a.name === 'Unknown Author') return 1;
      if (b.name === 'Unknown Author') return -1;
      return b.count - a.count || a.name.localeCompare(b.name);
    });

  const formatsList = [...formatMap.values()]
    .map(f => ({ ...f, count: f.books.length }))
    .sort((a, b) => b.count - a.count);

  const genresList = [...genreMap.values()]
    .map(g => ({ ...g, count: g.books.length, coverBook: g.books.find(b => b.hasEmbeddedArt || b.artUrl) || g.books[0] }))
    .sort((a, b) => b.count - a.count || a.name.localeCompare(b.name));

  const decadesList = [...decadeMap.values()]
    .map(d => ({ ...d, count: d.books.length }))
    .sort((a, b) => b.decade - a.decade);

  const continueReading = allBooks
    .filter(b => stats[b.id]?.inProgress && !stats[b.id]?.completed)
    .sort((a, b) => Date.parse(stats[b.id]?.lastRead || 0) - Date.parse(stats[a.id]?.lastRead || 0));

  const readingList = allBooks
    .filter(b => stats[b.id]?.loved)
    .sort((a, b) => Date.parse(stats[b.id]?.lovedAt || 0) - Date.parse(stats[a.id]?.lovedAt || 0));

  const finishedBooks = allBooks
    .filter(b => stats[b.id]?.completed)
    .sort((a, b) => Date.parse(stats[b.id]?.lastRead || 0) - Date.parse(stats[a.id]?.lastRead || 0));

  const recentlyAdded = allBooks
    .slice()
    .sort((a, b) => (b.mtimeMs || Date.parse(b.addedAt || 0) || 0) - (a.mtimeMs || Date.parse(a.addedAt || 0) || 0));

  const kindleBooks = allBooks.filter(b => b.formatFamily === 'Kindle');
  const epubBooks = allBooks.filter(b => b.formatFamily === 'EPUB');
  const pdfBooks = allBooks.filter(b => b.formatFamily === 'PDF');

  return {
    books: allBooks,
    authors: authorsList,
    series: seriesList,
    formats: formatsList,
    genres: genresList,
    decades: decadesList,
    continueReading,
    readingList,
    finishedBooks,
    recentlyAdded,
    kindleBooks,
    epubBooks,
    pdfBooks,
  };
}

function searchBooksIndex(index, rawQuery) {
  const q = fold(rawQuery);
  if (!q) return null;
  const tokens = q.split(/\s+/).filter(Boolean);
  const matches = (str) => {
    const f = fold(str);
    return tokens.every(t => f.includes(t));
  };

  return {
    books: index.books.filter(b => matches(`${b.title} ${b.author || ''} ${b.series || ''} ${b.bookFormat || ''} ${b.genre || ''} ${b.isbn || ''}`)).slice(0, 120),
    series: index.series.filter(s => matches(`${s.name} ${s.author}`)).slice(0, 20),
    authors: index.authors.filter(a => matches(a.name)).slice(0, 20),
  };
}

function sortBooks(books, sortBy = 'title', stats = {}) {
  const copy = books.slice();
  if (sortBy === 'recent') {
    return copy.sort((a, b) => (b.mtimeMs || Date.parse(b.addedAt || 0) || 0) - (a.mtimeMs || Date.parse(a.addedAt || 0) || 0));
  }
  if (sortBy === 'author') {
    return copy.sort((a, b) => normalizeAuthorDisplay(a.author).localeCompare(normalizeAuthorDisplay(b.author)) || String(a.title || '').localeCompare(String(b.title || '')));
  }
  if (sortBy === 'year') {
    return copy.sort((a, b) => (b.year || 0) - (a.year || 0) || String(a.title || '').localeCompare(String(b.title || '')));
  }
  if (sortBy === 'series') {
    return copy.sort((a, b) => {
      if (a.series && !b.series) return -1;
      if (!a.series && b.series) return 1;
      if (a.series !== b.series) return String(a.series || '').localeCompare(String(b.series || ''));
      return (a.seriesIndex ?? 999) - (b.seriesIndex ?? 999);
    });
  }
  if (sortBy === 'progress') {
    return copy.sort((a, b) => (stats[b.id]?.progressPct || 0) - (stats[a.id]?.progressPct || 0));
  }
  if (sortBy === 'format') {
    return copy.sort((a, b) => String(a.bookFormat || '').localeCompare(String(b.bookFormat || '')) || String(a.title || '').localeCompare(String(b.title || '')));
  }
  return copy.sort((a, b) => String(a.title || '').replace(/^['"“‘]+/, '').localeCompare(String(b.title || '').replace(/^['"“‘]+/, ''), undefined, { numeric: true, sensitivity: 'base' }));
}

module.exports = {
  fold,
  normalizeAuthorDisplay,
  formatBytes,
  buildBookIndex,
  searchBooksIndex,
  sortBooks,
};
