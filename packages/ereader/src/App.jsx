import React, { useState, useEffect, useMemo, useDeferredValue, useRef } from 'react';
import { Icon } from './Icon.jsx';
import ReaderView from './ReaderView.jsx';
import { api } from './api.js';
import { InlineSpeakerVolume, SmartSpeakerMixerPopover } from './SmartSpeakerVolume.jsx';
import {
  buildBookIndex,
  searchBooksIndex,
  sortBooks,
  normalizeAuthorDisplay,
  formatBytes,
} from '../lib/library-index.js';

const BROWSE_SECTIONS = [
  { id: 'home', label: 'Plex Home Deck', icon: 'sparkle' },
  { id: 'all', label: 'All Books (Grid)', icon: 'grid' },
  { id: 'series_grid', label: 'Book Series', icon: 'library' },
  { id: 'authors', label: 'Authors', icon: 'user' },
  { id: 'formats', label: 'Formats (EPUB / PDF / Kindle)', icon: 'book' },
  { id: 'genres', label: 'Genres & Subjects', icon: 'tag' },
  { id: 'table', label: 'All Books (A–Z List)', icon: 'list' },
];

const LIST_SECTIONS = [
  { id: 'continue', label: 'Continue Reading', icon: 'openBook' },
  { id: 'loved', label: 'My Reading List', icon: 'heart' },
  { id: 'recent', label: 'Recently Added', icon: 'clock' },
  { id: 'finished', label: 'Finished Books', icon: 'check' },
];

const AMBIENT_PRESETS = [
  { id: 'fireplace', name: 'Library Fireplace', desc: 'Warm low crackle & hearth rumble for cozy reading', freq: 140 },
  { id: 'rain', name: 'Rain on Windowpane', desc: 'Soft steady rainfall filtered for deep focus', freq: 650 },
  { id: 'study', name: 'Midnight Study (Brown Noise)', desc: 'Velvety deep brownian noise masking distractions', freq: 95 },
  { id: 'cafe', name: 'Quiet Bookshop Ambience', desc: 'Gentle warm room tone for afternoon chapters', freq: 340 },
];

const LAST_BOOK_KEY = 'robos-ereader.active-book.v1';
const PINNED_SPEAKER_KEY = 'robos-ereader.smart-speaker.v1';

function canDeleteBookFromFilesystem(book) {
  return Boolean(book && book.sourceKind !== 'calibre-server');
}

function describeBookFilesystemLocation(book) {
  if (!book) return { badge: 'Local', location: '', isRemote: false };
  if (book.sourceKind === 'media-service' || book.mediaService?.endpoint) {
    const srv = book.mediaService?.serverName || book.mediaService?.endpoint || 'RobOS Media Server';
    return {
      badge: `Server: ${srv}`,
      location: book.remoteFilePath || `${book.mediaService?.endpoint || ''} (${book.remoteItemId || book.id})`,
      isRemote: true,
    };
  }
  if (book.sourceKind === 'ssh' || book.remoteSpec?.host) {
    const host = book.remoteSpec?.user ? `${book.remoteSpec.user}@${book.remoteSpec.host}` : book.remoteSpec?.host;
    return {
      badge: `SSH: ${host}`,
      location: book.remoteSpec?.remotePath || book.filePath || '',
      isRemote: true,
    };
  }
  return {
    badge: 'Local',
    location: book.filePath || '',
    isRemote: false,
  };
}

function BookCoverCard({ book, stat, artBaseUrl, onRead, onInspect, onToggleLoved, onDelete }) {
  const pct = stat?.progressPct || 0;
  const completed = Boolean(stat?.completed);
  const loved = Boolean(stat?.loved);
  const coverUrl = `${artBaseUrl}/api/art/${encodeURIComponent(book.id)}.jpg`;

  return (
    <div
      className="book-card"
      onDoubleClick={() => onRead(book)}
      onContextMenu={(e) => {
        e.preventDefault();
        onInspect(book);
      }}
    >
      <div className="book-poster-wrap" onClick={() => onRead(book)}>
        <img
          src={coverUrl}
          alt={book.title}
          loading="lazy"
          className="book-poster-img"
        />
        <span className={`book-fmt-badge fmt-${(book.formatFamily || 'epub').toLowerCase()}`}>
          {book.bookFormat}
        </span>
        {completed ? (
          <span className="book-watched-badge" title="Finished">✓ READ</span>
        ) : pct > 0 ? (
          <div className="book-progress-track" title={`${pct}% read`}>
            <div className="book-progress-fill" style={{ width: `${Math.max(4, pct)}%` }} />
          </div>
        ) : null}

        <div className="book-poster-overlay">
          <button
            type="button"
            className="poster-play-btn"
            onClick={(e) => { e.stopPropagation(); onRead(book); }}
            title="Open in Reader"
          >
            <Icon name="openBook" size={20} />
            <span>{pct > 0 && !completed ? 'Resume' : 'Read'}</span>
          </button>
          <div className="poster-overlay-actions">
            <button
              type="button"
              className={`poster-mini-btn ${loved ? 'loved' : ''}`}
              onClick={(e) => { e.stopPropagation(); onToggleLoved(book); }}
              title={loved ? 'Remove from Reading List' : 'Add to My Reading List'}
            >
              <Icon name="heart" size={14} fill={loved ? 'currentColor' : 'none'} />
            </button>
            <button
              type="button"
              className="poster-mini-btn"
              onClick={(e) => { e.stopPropagation(); onInspect(book); }}
              title="Book Details & Calibre Actions"
            >
              •••
            </button>
            {onDelete && canDeleteBookFromFilesystem(book) && (
              <button
                type="button"
                className="poster-mini-btn"
                style={{ color: '#f29b97' }}
                onClick={(e) => { e.stopPropagation(); onDelete([book]); }}
                title="Delete Book from Filesystem…"
              >
                <Icon name="trash" size={13} />
              </button>
            )}
          </div>
        </div>
      </div>

      <div className="book-card-meta">
        <div className="book-card-title" title={book.title} onClick={() => onInspect(book)}>
          {book.title}
        </div>
        <div className="book-card-sub" title={normalizeAuthorDisplay(book.author)}>
          {book.series ? (
            <span className="book-series-tag">
              {book.series}{book.seriesIndex != null ? ` #${book.seriesIndex}` : ''}
            </span>
          ) : (
            normalizeAuthorDisplay(book.author)
          )}
        </div>
      </div>
    </div>
  );
}

function PosterShelfRow({ title, subtitle, books, stats, artBaseUrl, onRead, onInspect, onToggleLoved, onDelete, onViewAll }) {
  if (!books || books.length === 0) return null;
  return (
    <section className="plex-shelf-row">
      <div className="plex-shelf-header">
        <div>
          <h3>{title}</h3>
          {subtitle && <span className="plex-shelf-sub">{subtitle}</span>}
        </div>
        {onViewAll && (
          <button className="row-btn" onClick={onViewAll}>
            View All ({books.length})
          </button>
        )}
      </div>
      <div className="plex-shelf-scroller">
        {books.slice(0, 18).map(book => (
          <BookCoverCard
            key={book.id}
            book={book}
            stat={stats[book.id]}
            artBaseUrl={artBaseUrl}
            onRead={onRead}
            onInspect={onInspect}
            onToggleLoved={onToggleLoved}
            onDelete={onDelete}
          />
        ))}
      </div>
    </section>
  );
}

export default function App() {
  const [activeTab, setActiveTab] = useState('library'); // 'library' | 'series' | 'reader' | 'shelves' | 'calibre' | 'history' | 'ambient'
  const [books, setBooks] = useState([]);
  const [folders, setFolders] = useState([]);
  const [shelves, setShelves] = useState([]);
  const [stats, setStats] = useState({});
  const [calibreStatus, setCalibreStatus] = useState(null);
  const [serverInfo, setServerInfo] = useState(null);

  const [section, setSection] = useState('home');
  const [detailFilter, setDetailFilter] = useState(null); // { type: 'author' | 'series' | 'genre' | 'format', key, label }
  const [formatFilter, setFormatFilter] = useState('ALL');
  const [folderScope, setFolderScope] = useState('');
  const [sortBy, setSortBy] = useState('recent');
  const [searchQuery, setSearchQuery] = useState('');
  const [showFolderDrawer, setShowFolderDrawer] = useState(false);

  const [activeBookId, setActiveBookId] = useState(() => {
    try { return localStorage.getItem(LAST_BOOK_KEY) || null; } catch { return null; }
  });
  const [selectedSeriesKey, setSelectedSeriesKey] = useState('');
  const [selectedShelfId, setSelectedShelfId] = useState('');
  const [inspectBook, setInspectBook] = useState(null);

  // Modals & action states
  const [showAddSourceModal, setShowAddSourceModal] = useState(false);
  const [sourceMode, setSourceMode] = useState('ssh'); // 'ssh' | 'local' | 'media-service' | 'calibre'
  const [sourceInput, setSourceInput] = useState('192.168.1.25:/downloads/books');
  const [sourceLabel, setSourceLabel] = useState('');
  const [syncingFolderId, setSyncingFolderId] = useState(null);

  const [convertModalBook, setConvertModalBook] = useState(null);
  const [convertTargetFmt, setConvertTargetFmt] = useState('epub');
  const [converting, setConverting] = useState(false);

  const [showAiModal, setShowAiModal] = useState(false);
  const [aiPrompt, setAiPrompt] = useState('');
  const [aiBusy, setAiBusy] = useState(false);
  const [newShelfName, setNewShelfName] = useState('');

  const [olQueryTitle, setOlQueryTitle] = useState('');
  const [olResults, setOlResults] = useState([]);
  const [olBusy, setOlBusy] = useState(false);

  const [selectedBookIds, setSelectedBookIds] = useState(() => new Set());
  const [booksPendingDelete, setBooksPendingDelete] = useState(null);
  const [deletingBooks, setDeletingBooks] = useState(false);
  const [deleteBooksError, setDeleteBooksError] = useState('');

  const [smartSpeakers, setSmartSpeakers] = useState([]);
  const [scanningSpeakers, setScanningSpeakers] = useState(false);
  const [showSpeakerVolMixer, setShowSpeakerVolMixer] = useState(false);
  const [selectedSpeakerIp, setSelectedSpeakerIp] = useState(() => {
    try { return localStorage.getItem(PINNED_SPEAKER_KEY) || ''; } catch { return ''; }
  });

  const [activeAmbient, setActiveAmbient] = useState(null);
  const [toast, setToast] = useState('');
  const audioCtxRef = useRef(null);
  const ambientNodesRef = useRef(null);
  const toastTimerRef = useRef(null);

  const showStatus = (msg) => {
    setToast(msg);
    if (toastTimerRef.current) clearTimeout(toastTimerRef.current);
    toastTimerRef.current = setTimeout(() => setToast(''), 4200);
  };

  const applySnapshot = (snap) => {
    if (!snap) return;
    if (Array.isArray(snap.books)) setBooks(snap.books);
    if (Array.isArray(snap.folders)) setFolders(snap.folders);
    if (Array.isArray(snap.shelves)) setShelves(snap.shelves);
    if (snap.stats && typeof snap.stats === 'object') setStats(snap.stats);
    if (snap.calibreStatus) setCalibreStatus(snap.calibreStatus);
    if (snap.serverInfo) setServerInfo(snap.serverInfo);
  };

  const refreshSmartSpeakers = async (scanLan = false) => {
    if (typeof api.listSmartSpeakers !== 'function') return;
    if (scanLan) setScanningSpeakers(true);
    try {
      const res = await api.listSmartSpeakers({ scanLan });
      const list = Array.isArray(res?.speakers) ? res.speakers : (Array.isArray(res) ? res : []);
      setSmartSpeakers(list);
      if (list.length > 0) {
        setSelectedSpeakerIp(prev => (prev && (prev === 'all' || list.some(s => s.ip === prev)) ? prev : list[0].ip));
      }
      if (scanLan) showStatus(`Found ${list.length} Smart Speaker(s) on network.`);
    } catch (err) {
      if (scanLan) showStatus(`Speaker scan error: ${err.message}`);
    } finally {
      if (scanLan) setScanningSpeakers(false);
    }
  };

  const applySpeakerPatch = (targetIp, patchFn) => {
    setSmartSpeakers(prev => prev.map(s => {
      if (!s) return s;
      if (targetIp === 'all' || s.ip === targetIp) {
        const next = patchFn(s);
        return {
          ...next,
          volumePct: Math.round((typeof next.volume === 'number' ? next.volume : 0.65) * 100),
        };
      }
      return s;
    }));
  };

  const handleSetSpeakerVolume = async (targetIp, level, muted) => {
    if (!targetIp || typeof api.setSmartSpeakerVolume !== 'function') return;
    const clamped = Math.max(0, Math.min(1, Number(level)));
    applySpeakerPatch(targetIp, s => ({
      ...s,
      volume: clamped,
      muted: typeof muted === 'boolean' ? muted : (clamped === 0 ? true : false),
    }));
    try {
      await api.setSmartSpeakerVolume({
        ip: targetIp,
        level: clamped,
        ...(typeof muted === 'boolean' ? { muted } : {}),
      });
    } catch (err) {
      showStatus(`Volume error: ${err.message}`);
    }
  };

  const handleToggleSpeakerMute = async (targetIp, explicitMuted) => {
    if (!targetIp || typeof api.setSmartSpeakerVolume !== 'function') return;
    const spk = smartSpeakers.find(s => s.ip === targetIp);
    const nextMuted = typeof explicitMuted === 'boolean' ? explicitMuted : !Boolean(spk?.muted);
    applySpeakerPatch(targetIp, s => ({ ...s, muted: nextMuted }));
    try {
      await api.setSmartSpeakerVolume({
        ip: targetIp,
        muted: nextMuted,
        action: nextMuted ? 'mute' : 'unmute',
      });
    } catch (err) {
      showStatus(`Mute error: ${err.message}`);
    }
  };

  const handleSelectPinnedSpeaker = (ip) => {
    setSelectedSpeakerIp(ip);
    try { localStorage.setItem(PINNED_SPEAKER_KEY, ip); } catch {}
  };

  useEffect(() => {
    api.getState().then(applySnapshot).catch(err => showStatus(`Load error: ${err.message}`));
    refreshSmartSpeakers(false);
    const unsub = api.onStateUpdated((snap) => applySnapshot(snap));
    return () => { if (typeof unsub === 'function') unsub(); };
  }, []);

  const artBaseUrl = serverInfo?.baseUrl || '';

  const scopedBooks = useMemo(() => {
    let list = books;
    if (folderScope) list = list.filter(b => b.folderId === folderScope);
    if (formatFilter !== 'ALL') {
      list = list.filter(b => (b.formatFamily || '').toUpperCase() === formatFilter || (b.bookFormat || '').toUpperCase() === formatFilter);
    }
    return list;
  }, [books, folderScope, formatFilter]);

  const index = useMemo(() => buildBookIndex(scopedBooks, stats), [scopedBooks, stats]);
  const deferredQuery = useDeferredValue(searchQuery);
  const searchResults = useMemo(
    () => (deferredQuery.trim() ? searchBooksIndex(index, deferredQuery) : null),
    [index, deferredQuery]
  );

  const activeBook = useMemo(
    () => books.find(b => b.id === activeBookId) || index.continueReading[0] || index.recentlyAdded[0] || null,
    [books, activeBookId, index]
  );

  const openBookInReader = (book) => {
    if (!book) return;
    setActiveBookId(book.id);
    try { localStorage.setItem(LAST_BOOK_KEY, book.id); } catch {}
    setInspectBook(null);
    setActiveTab('reader');
  };

  const toggleLoved = async (book) => {
    const cur = Boolean(stats[book.id]?.loved);
    const res = await api.setLoved([book.id], !cur);
    if (res?.stats) setStats(res.stats);
    else if (res?.changed) setStats(prev => ({ ...prev, ...res.changed }));
    showStatus(!cur ? `Added “${book.title}” to My Reading List` : `Removed “${book.title}” from My Reading List`);
  };

  const toggleFinished = async (book) => {
    const cur = Boolean(stats[book.id]?.completed);
    const res = await api.setFinished([book.id], !cur);
    if (res?.stats) setStats(res.stats);
    else if (res?.changed) setStats(prev => ({ ...prev, ...res.changed }));
    showStatus(!cur ? `Marked “${book.title}” as Read` : `Marked “${book.title}” as Unread`);
  };

  const requestDeleteBooks = (targetBooks) => {
    const seen = new Set();
    const clean = [];
    for (const b of Array.isArray(targetBooks) ? targetBooks : []) {
      if (!canDeleteBookFromFilesystem(b) || !b.id || seen.has(b.id)) continue;
      seen.add(b.id);
      clean.push(b);
    }
    if (!clean.length) {
      showStatus('Selected book(s) cannot be deleted from the filesystem.');
      return;
    }
    setDeleteBooksError('');
    setBooksPendingDelete(clean);
  };

  const confirmDeleteBooksFromDisk = async () => {
    if (!booksPendingDelete || !booksPendingDelete.length || deletingBooks) return;
    if (typeof api.deleteBooksFromDisk !== 'function') {
      setDeleteBooksError('Filesystem deletion is unavailable in this session.');
      return;
    }
    setDeletingBooks(true);
    setDeleteBooksError('');
    try {
      const ids = booksPendingDelete.map(b => b.id);
      const res = await api.deleteBooksFromDisk(ids);
      applySnapshot(res);

      const deletedIdSet = new Set(Array.isArray(res?.deletedIds) ? res.deletedIds : []);
      if (deletedIdSet.size > 0) {
        setSelectedBookIds(prev => {
          const next = new Set(prev);
          for (const id of deletedIdSet) next.delete(id);
          return next;
        });
        setInspectBook(prev => (prev && deletedIdSet.has(prev.id) ? null : prev));
        if (activeBookId && deletedIdSet.has(activeBookId)) {
          setActiveBookId(null);
          try { localStorage.removeItem(LAST_BOOK_KEY); } catch {}
          if (activeTab === 'reader') setActiveTab('library');
        }
      }

      const failedList = Array.isArray(res?.failed) ? res.failed : [];
      if (failedList.length > 0) {
        const remaining = booksPendingDelete.filter(b => !deletedIdSet.has(b.id));
        setBooksPendingDelete(remaining.length ? remaining : null);
        const msg = failedList.map(f => `${f.title || f.id}: ${f.error}`).slice(0, 3).join(' · ');
        setDeleteBooksError(msg || res?.error || 'Some book files could not be deleted.');
        if (deletedIdSet.size > 0) {
          showStatus(`Deleted ${deletedIdSet.size} book(s); ${failedList.length} failed.`);
        }
      } else {
        const count = deletedIdSet.size || booksPendingDelete.length;
        const firstTitle = booksPendingDelete[0]?.title || 'book';
        setBooksPendingDelete(null);
        showStatus(count === 1
          ? `Deleted “${firstTitle}” from filesystem.`
          : `Deleted ${count} book files from filesystem.`);
      }
    } catch (err) {
      setDeleteBooksError(err.message || String(err));
    } finally {
      setDeletingBooks(false);
    }
  };

  const handleAddSourceSubmit = async (e) => {
    e.preventDefault();
    if (!sourceInput.trim()) return;
    setSyncingFolderId('adding');
    try {
      const kindHint = sourceMode === 'media-service' ? 'media-service' : sourceMode === 'calibre' && sourceInput.startsWith('http') ? 'calibre-server' : '';
      const res = await api.addFolder(sourceInput.trim(), { label: sourceLabel.trim(), kind: kindHint });
      applySnapshot(res);
      setShowAddSourceModal(false);
      setSourceLabel('');
      showStatus(`Indexed library source: ${sourceInput.trim()}`);
    } catch (err) {
      showStatus(`Could not add source: ${err.message}`);
    } finally {
      setSyncingFolderId(null);
    }
  };

  const handlePickNativeFolder = async () => {
    const res = await api.pickLocalFolder();
    if (res?.ok) {
      applySnapshot(res);
      setShowAddSourceModal(false);
      showStatus('Added local book folder!');
    }
  };

  const handlePickFiles = async () => {
    const res = await api.pickBookFiles();
    if (res?.ok) {
      applySnapshot(res);
      showStatus(`Added ${res.added || 0} book file(s)!`);
    }
  };

  const handleRescan = async (folderId = null) => {
    setSyncingFolderId(folderId || 'all');
    try {
      const res = await api.syncFolder(folderId);
      applySnapshot(res);
      showStatus('Library folders synced!');
    } catch (err) {
      showStatus(`Sync error: ${err.message}`);
    } finally {
      setSyncingFolderId(null);
    }
  };

  const handleRunConvert = async (e) => {
    e.preventDefault();
    if (!convertModalBook) return;
    setConverting(true);
    try {
      const res = await api.convertFormat({
        bookId: convertModalBook.id,
        targetFormat: convertTargetFmt,
      });
      if (res?.books) applySnapshot(res);
      else if (res?.snapshot) applySnapshot(res.snapshot);
      showStatus(`✓ Converted “${convertModalBook.title}” to ${convertTargetFmt.toUpperCase()} (${res.engine || 'Calibre'})`);
      setConvertModalBook(null);
    } catch (err) {
      showStatus(`Conversion error: ${err.message}`);
    } finally {
      setConverting(false);
    }
  };

  const handleGenerateAiShelf = async (e) => {
    e.preventDefault();
    if (!aiPrompt.trim()) return;
    setAiBusy(true);
    try {
      const res = await api.generateAiReadingList({ prompt: aiPrompt.trim() });
      if (res?.shelves) setShelves(res.shelves);
      if (res?.shelf) setSelectedShelfId(res.shelf.id);
      setShowAiModal(false);
      setAiPrompt('');
      setActiveTab('shelves');
      showStatus(`✦ Created AI Reading Shelf: “${res?.shelf?.name || 'Curated'}”`);
    } catch (err) {
      showStatus(`AI Curator error: ${err.message}`);
    } finally {
      setAiBusy(false);
    }
  };

  const handleCreateShelf = async (e) => {
    e.preventDefault();
    if (!newShelfName.trim()) return;
    const res = await api.createShelf({ name: newShelfName.trim() });
    if (res?.shelves) setShelves(res.shelves);
    if (res?.shelf) setSelectedShelfId(res.shelf.id);
    setNewShelfName('');
    showStatus(`Created shelf “${res?.shelf?.name}”`);
  };

  // Procedural WebAudio Ambient Soundscape Generator
  const toggleAmbientPreset = (preset) => {
    if (ambientNodesRef.current) {
      try { ambientNodesRef.current.stop(); } catch {}
      ambientNodesRef.current = null;
    }
    if (activeAmbient === preset.id) {
      setActiveAmbient(null);
      return;
    }
    try {
      const Ctx = window.AudioContext || window.webkitAudioContext;
      if (!audioCtxRef.current) audioCtxRef.current = new Ctx();
      const ctx = audioCtxRef.current;
      if (ctx.state === 'suspended') ctx.resume();

      const bufferSize = ctx.sampleRate * 2;
      const noiseBuffer = ctx.createBuffer(1, bufferSize, ctx.sampleRate);
      const output = noiseBuffer.getChannelData(0);
      let lastOut = 0.0;
      for (let i = 0; i < bufferSize; i++) {
        const white = Math.random() * 2 - 1;
        output[i] = (lastOut + (0.02 * white)) / 1.02;
        lastOut = output[i];
        output[i] *= 3.2;
      }
      const whiteNoise = ctx.createBufferSource();
      whiteNoise.buffer = noiseBuffer;
      whiteNoise.loop = true;

      const filter = ctx.createBiquadFilter();
      filter.type = 'lowpass';
      filter.frequency.value = preset.freq;

      const gain = ctx.createGain();
      gain.gain.value = 0.14;

      whiteNoise.connect(filter);
      filter.connect(gain);
      gain.connect(ctx.destination);
      whiteNoise.start(0);

      ambientNodesRef.current = {
        stop: () => {
          try { whiteNoise.stop(); whiteNoise.disconnect(); gain.disconnect(); } catch {}
        },
      };
      setActiveAmbient(preset.id);
      showStatus(`Playing reading soundscape: ${preset.name}`);
    } catch {}
  };

  // Filtered list for grid/table sections
  const displayedGridBooks = useMemo(() => {
    if (detailFilter) {
      if (detailFilter.type === 'author') {
        const found = index.authors.find(a => a.key === detailFilter.key);
        return found ? found.books : [];
      }
      if (detailFilter.type === 'series') {
        const found = index.series.find(s => s.key === detailFilter.key);
        return found ? found.books : [];
      }
      if (detailFilter.type === 'genre') {
        const found = index.genres.find(g => g.key === detailFilter.key);
        return found ? found.books : [];
      }
      if (detailFilter.type === 'format') {
        return index.books.filter(b => (b.formatFamily || '').toLowerCase() === detailFilter.key);
      }
    }
    if (section === 'continue') return index.continueReading;
    if (section === 'loved') return index.readingList;
    if (section === 'recent') return index.recentlyAdded;
    if (section === 'finished') return index.finishedBooks;
    return sortBooks(index.books, sortBy, stats);
  }, [index, section, detailFilter, sortBy, stats]);

  const activeSeriesObj = useMemo(() => {
    if (!index.series.length) return null;
    return index.series.find(s => s.key === selectedSeriesKey) || index.series[0];
  }, [index.series, selectedSeriesKey]);

  const heroBook = index.continueReading[0]
    || index.series[0]?.coverBook
    || index.recentlyAdded[0]
    || null;

  return (
    <div className="ereader-app">
      {/* Top Warm Theater Header (Matches RobOS Audio Player & Movie Player) */}
      <header className="app-header">
        <div className="header-brand">
          <div className="brand-icon-badge">
            <Icon name="openBook" size={20} />
          </div>
          <div>
            <h1>RobOS eReader</h1>
            <div className="subtitle">
              {books.length.toLocaleString()} Books · EPUB, PDF &amp; Amazon Kindle · {calibreStatus?.installed ? `Calibre ${calibreStatus.version || 'SDK'} Ready` : 'Native + OPDS 1.2'}
            </div>
          </div>
        </div>

        <div className="header-actions">
          <button
            id="btn-open-add-source"
            className="btn-icon btn-highlight"
            onClick={() => setShowAddSourceModal(true)}
            title="Connect 192.168.1.25:/downloads/books, RobOS Media Server, local folder, or Calibre Library"
          >
            <Icon name="plus" size={14} /> Add Books / Server
          </button>
          {api.isElectron && (
            <button className="btn-icon" id="btn-open-files" onClick={handlePickFiles} title="Open individual EPUB, PDF, AZW3, or MOBI files">
              <Icon name="folder" size={14} /> Open File
            </button>
          )}
          <button
            className="btn-icon"
            id="btn-header-ai-shelf"
            onClick={() => setShowAiModal(true)}
            title="Optional AI Reading List Curator"
          >
            <Icon name="sparkle" size={14} /> AI Librarian
          </button>
          <button
            className="btn-icon"
            id="btn-header-sync"
            onClick={() => handleRescan(null)}
            disabled={Boolean(syncingFolderId)}
            title="Rescan all connected book folders & servers"
          >
            <Icon name="refresh" size={14} /> {syncingFolderId ? 'Syncing…' : 'Sync'}
          </button>
          <button
            className={`btn-icon ${showSpeakerVolMixer ? 'active' : ''}`}
            id="btn-smart-speaker-volume"
            data-speaker-mixer-toggle="1"
            onClick={() => {
              if (!showSpeakerVolMixer) refreshSmartSpeakers(false);
              setShowSpeakerVolMixer(v => !v);
            }}
            title="Control volume & mute on Smart Speakers across your home"
          >
            <Icon name="volume" size={14} /> Speaker Vol {smartSpeakers.length ? `(${smartSpeakers.length})` : ''}
          </button>
        </div>
      </header>
      <SmartSpeakerMixerPopover
        open={showSpeakerVolMixer}
        onClose={() => setShowSpeakerVolMixer(false)}
        speakers={smartSpeakers}
        activeIp={selectedSpeakerIp}
        isScanning={scanningSpeakers}
        onRefresh={() => refreshSmartSpeakers(true)}
        onSetVolume={handleSetSpeakerVolume}
        onToggleMute={handleToggleSpeakerMute}
        onSelectSpeaker={handleSelectPinnedSpeaker}
      />

      {/* Navigation Tabs (Matches Audio & Movie Player) */}
      <nav className="nav-tabs" aria-label="Primary sections">
        <button
          id="tab-library"
          className={`tab-btn ${activeTab === 'library' ? 'active' : ''}`}
          onClick={() => setActiveTab('library')}
        >
          <Icon name="grid" size={14} /> Library ({books.length})
        </button>
        <button
          id="tab-series"
          className={`tab-btn ${activeTab === 'series' ? 'active' : ''}`}
          onClick={() => setActiveTab('series')}
        >
          <Icon name="library" size={14} /> Series &amp; Authors ({index.series.length})
        </button>
        <button
          id="tab-reader"
          className={`tab-btn ${activeTab === 'reader' ? 'active' : ''}`}
          onClick={() => setActiveTab('reader')}
        >
          <Icon name="openBook" size={14} /> Now Reading {activeBook ? `· ${activeBook.title.slice(0, 22)}` : ''}
        </button>
        <button
          id="tab-shelves"
          className={`tab-btn ${activeTab === 'shelves' ? 'active' : ''}`}
          onClick={() => setActiveTab('shelves')}
        >
          <Icon name="heart" size={14} /> Shelves &amp; Lists ({shelves.length + (index.readingList.length ? 1 : 0)})
        </button>
        <button
          id="tab-calibre"
          className={`tab-btn ${activeTab === 'calibre' ? 'active' : ''}`}
          onClick={() => setActiveTab('calibre')}
        >
          <Icon name="convert" size={14} /> Calibre &amp; OPDS
        </button>
        <button
          id="tab-history"
          className={`tab-btn ${activeTab === 'history' ? 'active' : ''}`}
          onClick={() => setActiveTab('history')}
        >
          <Icon name="clock" size={14} /> Reading History
        </button>
        <button
          id="tab-ambient"
          className={`tab-btn ${activeTab === 'ambient' ? 'active' : ''}`}
          onClick={() => setActiveTab('ambient')}
        >
          <Icon name="headphones" size={14} /> Soundscapes {activeAmbient ? '●' : ''}
        </button>
      </nav>

      {/* Main Content Workspace */}
      <main className="ereader-main">
        {/* ── TAB 1: PLEX-LIKE LIBRARY BROWSER ────────────────────────────── */}
        {activeTab === 'library' && (
          <div className="lib-layout">
            {/* Left Sidebar */}
            <aside className="lib-sidebar">
              <div className="lib-nav-group">
                <div className="lib-nav-heading">Browse Books</div>
                {BROWSE_SECTIONS.map(item => (
                  <button
                    key={item.id}
                    id={`nav-sec-${item.id}`}
                    className={`lib-nav-item ${!detailFilter && section === item.id ? 'active' : ''}`}
                    onClick={() => { setDetailFilter(null); setSection(item.id); }}
                  >
                    <Icon name={item.icon} size={15} />
                    <span>{item.label}</span>
                  </button>
                ))}
              </div>

              <div className="lib-nav-group">
                <div className="lib-nav-heading">Reading Progress &amp; Lists</div>
                {LIST_SECTIONS.map(item => {
                  const cnt = item.id === 'continue' ? index.continueReading.length
                    : item.id === 'loved' ? index.readingList.length
                      : item.id === 'finished' ? index.finishedBooks.length
                        : null;
                  return (
                    <button
                      key={item.id}
                      id={`nav-sec-${item.id}`}
                      className={`lib-nav-item ${!detailFilter && section === item.id ? 'active' : ''}`}
                      onClick={() => { setDetailFilter(null); setSection(item.id); }}
                    >
                      <Icon name={item.icon} size={15} />
                      <span>{item.label}</span>
                      {cnt ? <span className="nav-badge">{cnt}</span> : null}
                    </button>
                  );
                })}
              </div>

              <div className="lib-nav-group">
                <div className="lib-nav-heading">Formats</div>
                {['ALL', 'EPUB', 'PDF', 'KINDLE', 'AUDIOBOOK'].map(fmt => (
                  <button
                    key={fmt}
                    className={`lib-nav-item ${formatFilter === fmt ? 'active' : ''}`}
                    onClick={() => setFormatFilter(fmt)}
                  >
                    <span>{fmt === 'ALL' ? 'All Formats' : fmt === 'KINDLE' ? 'Amazon Kindle (AZW3/MOBI)' : fmt}</span>
                  </button>
                ))}
              </div>
            </aside>

            {/* Center Content Area */}
            <div className="lib-content">
              {/* Top Filter & Search Bar */}
              <div className="lib-toolbar">
                <div className="search-box">
                  <Icon name="search" size={15} />
                  <input
                    id="library-search-input"
                    type="text"
                    placeholder="Search books, authors, series, ISBN, or format…"
                    value={searchQuery}
                    onChange={e => setSearchQuery(e.target.value)}
                  />
                  {searchQuery && (
                    <button className="clear-search" onClick={() => setSearchQuery('')}>×</button>
                  )}
                </div>

                <div className="lib-toolbar-controls">
                  {folders.length > 1 && (
                    <select
                      className="toolbar-select"
                      value={folderScope}
                      onChange={e => setFolderScope(e.target.value)}
                      aria-label="Filter by source folder"
                    >
                      <option value="">All Sources ({folders.length})</option>
                      {folders.map(f => (
                        <option key={f.id} value={f.id}>{f.label} ({f.bookCount})</option>
                      ))}
                    </select>
                  )}

                  <select
                    className="toolbar-select"
                    value={sortBy}
                    onChange={e => setSortBy(e.target.value)}
                    aria-label="Sort books"
                  >
                    <option value="recent">Recently Added</option>
                    <option value="title">Title (A–Z)</option>
                    <option value="author">Author (A–Z)</option>
                    <option value="series">Series Order</option>
                    <option value="year">Release Year</option>
                    <option value="format">Format</option>
                    <option value="progress">Reading Progress</option>
                  </select>

                  <button
                    id="btn-toggle-folders"
                    className={`btn-icon ${showFolderDrawer ? 'active' : ''}`}
                    onClick={() => setShowFolderDrawer(v => !v)}
                  >
                    <Icon name="folder" size={14} /> Sources ({folders.length})
                  </button>
                </div>
              </div>

              {/* Scrollable Canvas */}
              <div className="lib-scroll">
                {books.length === 0 ? (
                  <div className="empty-library-hero">
                    <Icon name="openBook" size={48} />
                    <h2>Welcome to RobOS eReader — Your Plex for Books</h2>
                    <p>
                      Point RobOS eReader at a local folder, <code>192.168.1.25:/downloads/books</code>, a <strong>RobOS Media Server</strong>, or a <strong>Calibre Library</strong> to browse EPUB, PDF, and Amazon Kindle books with rich cover art and instant reading.
                    </p>
                    <div className="empty-actions">
                      <button className="btn-accent" onClick={() => { setSourceMode('ssh'); setSourceInput('192.168.1.25:/downloads/books'); setShowAddSourceModal(true); }}>
                        Connect 192.168.1.25:/downloads/books
                      </button>
                      <button className="btn-secondary" onClick={() => { setSourceMode('media-service'); setSourceInput('http://192.168.1.25:19234'); setShowAddSourceModal(true); }}>
                        Connect RobOS Media Server (:19234)
                      </button>
                      {api.isElectron && (
                        <button className="btn-secondary" onClick={handlePickNativeFolder}>
                          Add Local Folder…
                        </button>
                      )}
                    </div>
                  </div>
                ) : searchResults ? (
                  <div className="search-results-view">
                    <h2 className="section-heading">Search Results for “{searchQuery}” ({searchResults.books.length})</h2>
                    <div className="book-grid">
                      {searchResults.books.map(b => (
                        <BookCoverCard
                          key={b.id}
                          book={b}
                          stat={stats[b.id]}
                          artBaseUrl={artBaseUrl}
                          onRead={openBookInReader}
                          onInspect={setInspectBook}
                          onToggleLoved={toggleLoved}
                          onDelete={requestDeleteBooks}
                        />
                      ))}
                    </div>
                  </div>
                ) : detailFilter ? (
                  <div>
                    <div className="detail-breadcrumb">
                      <button className="btn-icon" onClick={() => setDetailFilter(null)}>
                        <Icon name="chevronLeft" size={14} /> Back
                      </button>
                      <h2>{detailFilter.label} ({displayedGridBooks.length})</h2>
                    </div>
                    <div className="book-grid">
                      {displayedGridBooks.map(b => (
                        <BookCoverCard
                          key={b.id}
                          book={b}
                          stat={stats[b.id]}
                          artBaseUrl={artBaseUrl}
                          onRead={openBookInReader}
                          onInspect={setInspectBook}
                          onToggleLoved={toggleLoved}
                          onDelete={requestDeleteBooks}
                        />
                      ))}
                    </div>
                  </div>
                ) : section === 'home' ? (
                  /* Plex Home Deck: Hero Banner + Horizontal Categorized Shelves */
                  <div className="plex-home-deck">
                    {heroBook && (
                      <div className="plex-hero-banner">
                        <img
                          src={`${artBaseUrl}/api/art/${encodeURIComponent(heroBook.id)}.jpg`}
                          alt={heroBook.title}
                          className="plex-hero-cover"
                        />
                        <div className="plex-hero-copy">
                          <div className="plex-hero-badges">
                            <span className="hero-kicker">
                              {stats[heroBook.id]?.inProgress ? 'CONTINUE READING' : 'FEATURED IN YOUR LIBRARY'}
                            </span>
                            <span className="fmt-pill">{heroBook.bookFormat}</span>
                            {heroBook.series && (
                              <span className="series-pill">
                                {heroBook.series}{heroBook.seriesIndex != null ? ` #${heroBook.seriesIndex}` : ''}
                              </span>
                            )}
                          </div>
                          <h2>{heroBook.title}</h2>
                          <div className="plex-hero-author">
                            By <strong>{normalizeAuthorDisplay(heroBook.author)}</strong>
                            {heroBook.year ? ` · ${heroBook.year}` : ''}
                            {heroBook.genre ? ` · ${heroBook.genre}` : ''}
                          </div>
                          <p className="plex-hero-overview">{heroBook.overview}</p>
                          <div className="plex-hero-actions">
                            <button id="btn-hero-read" className="btn-accent" onClick={() => openBookInReader(heroBook)}>
                              <Icon name="openBook" size={16} />
                              {stats[heroBook.id]?.inProgress ? `Resume (${stats[heroBook.id].progressPct}%)` : 'Read Now'}
                            </button>
                            <button className="btn-secondary" onClick={() => toggleLoved(heroBook)}>
                              <Icon name="heart" size={15} fill={stats[heroBook.id]?.loved ? 'currentColor' : 'none'} />
                              {stats[heroBook.id]?.loved ? 'In Reading List' : '+ Reading List'}
                            </button>
                            <button className="btn-secondary" onClick={() => setConvertModalBook(heroBook)}>
                              <Icon name="convert" size={15} /> Convert Format
                            </button>
                            <button className="btn-secondary" onClick={() => setInspectBook(heroBook)}>
                              Details
                            </button>
                            {canDeleteBookFromFilesystem(heroBook) && (
                              <button
                                className="btn-secondary"
                                style={{ color: '#f29b97', borderColor: 'rgba(217, 83, 79, 0.45)' }}
                                title="Delete from filesystem"
                                onClick={() => requestDeleteBooks([heroBook])}
                              >
                                <Icon name="trash" size={14} /> Delete
                              </button>
                            )}
                          </div>
                        </div>
                      </div>
                    )}

                    <PosterShelfRow
                      title="Continue Reading"
                      subtitle="Pick up right where you left off across all your RobOS machines"
                      books={index.continueReading}
                      stats={stats}
                      artBaseUrl={artBaseUrl}
                      onRead={openBookInReader}
                      onInspect={setInspectBook}
                      onToggleLoved={toggleLoved}
                      onDelete={requestDeleteBooks}
                      onViewAll={() => setSection('continue')}
                    />

                    <PosterShelfRow
                      title="Recently Added Books"
                      subtitle="Fresh arrivals in your book folders & RobOS Media Server"
                      books={index.recentlyAdded}
                      stats={stats}
                      artBaseUrl={artBaseUrl}
                      onRead={openBookInReader}
                      onInspect={setInspectBook}
                      onToggleLoved={toggleLoved}
                      onDelete={requestDeleteBooks}
                      onViewAll={() => setSection('all')}
                    />

                    {index.kindleBooks.length > 0 && (
                      <PosterShelfRow
                        title="Amazon Kindle Editions (AZW3 & MOBI)"
                        subtitle="Native KF8 / HUFF-CDIC & Mobipocket reader + Calibre conversion"
                        books={index.kindleBooks}
                        stats={stats}
                        artBaseUrl={artBaseUrl}
                        onRead={openBookInReader}
                        onInspect={setInspectBook}
                        onToggleLoved={toggleLoved}
                        onDelete={requestDeleteBooks}
                        onViewAll={() => { setFormatFilter('KINDLE'); setSection('all'); }}
                      />
                    )}

                    {index.pdfBooks.length > 0 && (
                      <PosterShelfRow
                        title="PDF Books, Handbooks & Periodicals"
                        subtitle="High-DPI page view + dark-mode reflowable text & Read-Aloud"
                        books={index.pdfBooks}
                        stats={stats}
                        artBaseUrl={artBaseUrl}
                        onRead={openBookInReader}
                        onInspect={setInspectBook}
                        onToggleLoved={toggleLoved}
                        onDelete={requestDeleteBooks}
                        onViewAll={() => { setFormatFilter('PDF'); setSection('all'); }}
                      />
                    )}

                    {index.genres.slice(0, 3).map(g => (
                      <PosterShelfRow
                        key={g.key}
                        title={g.name}
                        books={g.books}
                        stats={stats}
                        artBaseUrl={artBaseUrl}
                        onRead={openBookInReader}
                        onInspect={setInspectBook}
                        onToggleLoved={toggleLoved}
                        onDelete={requestDeleteBooks}
                        onViewAll={() => setDetailFilter({ type: 'genre', key: g.key, label: g.name })}
                      />
                    ))}
                  </div>
                ) : section === 'authors' ? (
                  <div>
                    <h2 className="section-heading">Authors ({index.authors.length})</h2>
                    <div className="collection-grid">
                      {index.authors.map(a => (
                        <button
                          key={a.key}
                          className="collection-tile"
                          onClick={() => setDetailFilter({ type: 'author', key: a.key, label: a.name })}
                        >
                          <img src={`${artBaseUrl}/api/art/${encodeURIComponent(a.coverBook.id)}.jpg`} alt={a.name} />
                          <div className="collection-tile-info">
                            <strong>{a.name}</strong>
                            <span>{a.count} book{a.count === 1 ? '' : 's'}{a.seriesCount ? ` · ${a.seriesCount} series` : ''}</span>
                          </div>
                        </button>
                      ))}
                    </div>
                  </div>
                ) : section === 'series_grid' ? (
                  <div>
                    <h2 className="section-heading">Book Series &amp; Box Sets ({index.series.length})</h2>
                    <div className="collection-grid">
                      {index.series.map(s => (
                        <button
                          key={s.key}
                          className="collection-tile"
                          onClick={() => setDetailFilter({ type: 'series', key: s.key, label: s.name })}
                        >
                          <img src={`${artBaseUrl}/api/art/${encodeURIComponent(s.coverBook.id)}.jpg`} alt={s.name} />
                          <div className="collection-tile-info">
                            <strong>{s.name}</strong>
                            <span>{s.count} volumes · {s.author}</span>
                          </div>
                        </button>
                      ))}
                    </div>
                  </div>
                ) : section === 'formats' ? (
                  <div>
                    <h2 className="section-heading">Formats &amp; Containers</h2>
                    <div className="collection-grid">
                      {index.formats.map(f => (
                        <button
                          key={f.key}
                          className="collection-tile"
                          onClick={() => setDetailFilter({ type: 'format', key: f.key, label: `${f.name} Books` })}
                        >
                          <img src={`${artBaseUrl}/api/art/${encodeURIComponent(f.books[0].id)}.jpg`} alt={f.name} />
                          <div className="collection-tile-info">
                            <strong>{f.name}</strong>
                            <span>{f.count.toLocaleString()} book{f.count === 1 ? '' : 's'}</span>
                          </div>
                        </button>
                      ))}
                    </div>
                  </div>
                ) : section === 'genres' ? (
                  <div>
                    <h2 className="section-heading">Genres &amp; Subjects ({index.genres.length})</h2>
                    <div className="collection-grid">
                      {index.genres.map(g => (
                        <button
                          key={g.key}
                          className="collection-tile"
                          onClick={() => setDetailFilter({ type: 'genre', key: g.key, label: g.name })}
                        >
                          <img src={`${artBaseUrl}/api/art/${encodeURIComponent(g.coverBook.id)}.jpg`} alt={g.name} />
                          <div className="collection-tile-info">
                            <strong>{g.name}</strong>
                            <span>{g.count.toLocaleString()} book{g.count === 1 ? '' : 's'}</span>
                          </div>
                        </button>
                      ))}
                    </div>
                  </div>
                ) : section === 'table' ? (
                  <div className="book-table-wrap">
                    {selectedBookIds.size > 0 && (() => {
                      const selectedList = books.filter(b => selectedBookIds.has(b.id) && canDeleteBookFromFilesystem(b));
                      return (
                        <div style={{
                          display: 'flex',
                          alignItems: 'center',
                          gap: '10px',
                          padding: '8px 12px',
                          marginBottom: '10px',
                          borderRadius: '8px',
                          background: 'rgba(232, 163, 61, 0.12)',
                          border: '1px solid rgba(232, 163, 61, 0.35)',
                        }}>
                          <strong style={{ fontSize: '13px' }}>{selectedBookIds.size} book(s) selected</strong>
                          {selectedList.length > 0 && (
                            <button
                              className="row-btn danger"
                              style={{ display: 'inline-flex', alignItems: 'center', gap: '5px' }}
                              onClick={() => requestDeleteBooks(selectedList)}
                            >
                              <Icon name="trash" size={13} /> Delete {selectedList.length} File(s) from Filesystem…
                            </button>
                          )}
                          <button className="row-btn" onClick={() => setSelectedBookIds(new Set())}>Clear Selection</button>
                        </div>
                      );
                    })()}
                    <table className="book-table">
                      <thead>
                        <tr>
                          <th style={{ width: '32px' }}>
                            <input
                              type="checkbox"
                              aria-label="Select visible books"
                              checked={displayedGridBooks.slice(0, 400).length > 0 && displayedGridBooks.slice(0, 400).every(b => selectedBookIds.has(b.id))}
                              onChange={(e) => {
                                const visible = displayedGridBooks.slice(0, 400);
                                if (e.target.checked) {
                                  setSelectedBookIds(new Set(visible.map(b => b.id)));
                                } else {
                                  setSelectedBookIds(new Set());
                                }
                              }}
                            />
                          </th>
                          <th>Title</th>
                          <th>Author</th>
                          <th>Series</th>
                          <th>Format</th>
                          <th>Year</th>
                          <th>Size</th>
                          <th>Progress</th>
                          <th>Actions</th>
                        </tr>
                      </thead>
                      <tbody>
                        {displayedGridBooks.slice(0, 400).map(b => {
                          const st = stats[b.id] || {};
                          const checked = selectedBookIds.has(b.id);
                          return (
                            <tr key={b.id} onDoubleClick={() => openBookInReader(b)}>
                              <td>
                                <input
                                  type="checkbox"
                                  checked={checked}
                                  aria-label={`Select ${b.title}`}
                                  onChange={(e) => {
                                    setSelectedBookIds(prev => {
                                      const next = new Set(prev);
                                      if (e.target.checked) next.add(b.id);
                                      else next.delete(b.id);
                                      return next;
                                    });
                                  }}
                                />
                              </td>
                              <td className="td-title">{b.title}</td>
                              <td>{normalizeAuthorDisplay(b.author)}</td>
                              <td>{b.series ? `${b.series}${b.seriesIndex != null ? ` #${b.seriesIndex}` : ''}` : '—'}</td>
                              <td><span className="fmt-pill">{b.bookFormat}</span></td>
                              <td>{b.year || '—'}</td>
                              <td>{formatBytes(b.sizeBytes)}</td>
                              <td>{st.completed ? '✓ Read' : st.progressPct ? `${st.progressPct}%` : 'New'}</td>
                              <td>
                                <button className="row-btn" onClick={() => openBookInReader(b)}>Read</button>{' '}
                                <button className="row-btn" onClick={() => setInspectBook(b)}>Info</button>
                                {canDeleteBookFromFilesystem(b) && (
                                  <>
                                    {' '}
                                    <button className="row-btn danger" title="Delete from filesystem" onClick={() => requestDeleteBooks([b])}>
                                      Delete
                                    </button>
                                  </>
                                )}
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                ) : (
                  <div>
                    <h2 className="section-heading">
                      {section === 'continue' ? 'Continue Reading'
                        : section === 'loved' ? 'My Reading List'
                          : section === 'finished' ? 'Finished Books'
                            : 'All Books'} ({displayedGridBooks.length.toLocaleString()})
                    </h2>
                    <div className="book-grid">
                      {displayedGridBooks.slice(0, 240).map(b => (
                        <BookCoverCard
                          key={b.id}
                          book={b}
                          stat={stats[b.id]}
                          artBaseUrl={artBaseUrl}
                          onRead={openBookInReader}
                          onInspect={setInspectBook}
                          onToggleLoved={toggleLoved}
                          onDelete={requestDeleteBooks}
                        />
                      ))}
                    </div>
                  </div>
                )}
              </div>
            </div>

            {/* Right Collapsible Library Folders Panel (Matches Audio & Movie Player) */}
            {showFolderDrawer && (
              <aside className="folder-panel">
                <div className="folder-panel-head">
                  <strong>Library Sources ({folders.length})</strong>
                  <div style={{ display: 'flex', gap: 6 }}>
                    <button className="row-btn" onClick={() => setShowAddSourceModal(true)}>+ Add</button>
                    <button className="row-btn" onClick={() => handleRescan(null)}>Refresh</button>
                  </div>
                </div>
                <div className="folder-list-scroll">
                  {folders.map(f => (
                    <div key={f.id} className={`folder-card ${folderScope === f.id ? 'active' : ''}`}>
                      <div className="folder-card-main" onClick={() => setFolderScope(folderScope === f.id ? '' : f.id)}>
                        <Icon name={f.kind === 'local' ? 'folder' : 'server'} size={15} />
                        <div className="folder-card-text">
                          <strong>{f.label}</strong>
                          <span>{f.path}</span>
                          <span>{f.bookCount.toLocaleString()} books · {f.seriesCount || 0} series</span>
                        </div>
                      </div>
                      {f.syncError && <div className="folder-error">{f.syncError}</div>}
                      <div className="folder-card-actions">
                        <button className="row-btn" onClick={() => handleRescan(f.id)}>
                          {syncingFolderId === f.id ? 'Syncing…' : 'Rescan'}
                        </button>
                        <button
                          className="row-btn danger"
                          onClick={async () => {
                            const res = await api.removeFolder(f.id, true);
                            applySnapshot(res);
                          }}
                        >
                          Remove
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              </aside>
            )}
          </div>
        )}

        {/* ── TAB 2: SERIES & AUTHORS NAVIGATOR (Like Movie Player's TV Navigator!) ─ */}
        {activeTab === 'series' && (
          <div className="series-navigator-layout">
            <aside className="series-sidebar">
              <div className="lib-nav-heading">Book Series ({index.series.length})</div>
              <div className="series-list-scroll">
                {index.series.map(s => (
                  <button
                    key={s.key}
                    className={`series-nav-btn ${activeSeriesObj?.key === s.key ? 'active' : ''}`}
                    onClick={() => setSelectedSeriesKey(s.key)}
                  >
                    <div className="series-nav-title">{s.name}</div>
                    <div className="series-nav-sub">
                      {s.count} books · {s.completedCount}/{s.count} read
                    </div>
                  </button>
                ))}
              </div>
            </aside>

            <div className="series-detail-stage">
              {activeSeriesObj ? (
                <>
                  <div className="series-banner">
                    <img
                      src={`${artBaseUrl}/api/art/${encodeURIComponent(activeSeriesObj.coverBook.id)}.jpg`}
                      alt={activeSeriesObj.name}
                      className="series-banner-cover"
                    />
                    <div>
                      <span className="hero-kicker">BOOK SERIES READING ORDER</span>
                      <h2>{activeSeriesObj.name}</h2>
                      <p className="plex-hero-author">
                        {activeSeriesObj.author} · {activeSeriesObj.count} Volumes · {activeSeriesObj.completedCount} Finished
                      </p>
                      <button
                        className="btn-accent"
                        style={{ marginTop: 12 }}
                        onClick={() => {
                          const nextUnread = activeSeriesObj.books.find(b => !stats[b.id]?.completed) || activeSeriesObj.books[0];
                          openBookInReader(nextUnread);
                        }}
                      >
                        <Icon name="openBook" size={15} /> Continue Series
                      </button>
                    </div>
                  </div>

                  <div className="series-volumes-list">
                    {activeSeriesObj.books.map((b, idx) => {
                      const st = stats[b.id] || {};
                      return (
                        <div key={b.id} className="series-volume-row" onDoubleClick={() => openBookInReader(b)}>
                          <img
                            src={`${artBaseUrl}/api/art/${encodeURIComponent(b.id)}.jpg`}
                            alt={b.title}
                            className="volume-thumb"
                            onClick={() => openBookInReader(b)}
                          />
                          <div className="volume-body">
                            <div className="volume-head">
                              <span className="volume-num">
                                {b.seriesIndex != null ? `Book #${b.seriesIndex}` : `Vol. ${idx + 1}`}
                              </span>
                              <span className="fmt-pill">{b.bookFormat}</span>
                              {st.completed && <span className="read-tag">✓ Finished</span>}
                              {!st.completed && st.progressPct > 0 && <span className="prog-tag">{st.progressPct}% Read</span>}
                            </div>
                            <h3 onClick={() => openBookInReader(b)}>{b.title}</h3>
                            <p>{b.overview}</p>
                          </div>
                          <div className="volume-actions">
                            <button className="btn-accent" onClick={() => openBookInReader(b)}>
                              {st.inProgress ? 'Resume' : 'Read'}
                            </button>
                            <button className="btn-secondary" onClick={() => setInspectBook(b)}>Info</button>
                            {canDeleteBookFromFilesystem(b) && (
                              <button
                                className="btn-secondary"
                                style={{ color: '#f29b97', borderColor: 'rgba(217, 83, 79, 0.45)' }}
                                title="Delete from filesystem"
                                onClick={() => requestDeleteBooks([b])}
                              >
                                <Icon name="trash" size={14} />
                              </button>
                            )}
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </>
              ) : (
                <div className="reader-empty"><p>No multi-book series detected yet.</p></div>
              )}
            </div>
          </div>
        )}

        {/* ── TAB 3: FULL MULTI-FORMAT BOOK READER ────────────────────────── */}
        {activeTab === 'reader' && (
          <ReaderView
            book={activeBook}
            bookStat={activeBook ? stats[activeBook.id] : null}
            artBaseUrl={artBaseUrl}
            onProgressUpdated={(bookId, st) => setStats(prev => ({ ...prev, [bookId]: st }))}
            onStatMutated={(bookId, st) => setStats(prev => ({ ...prev, [bookId]: st }))}
            onOpenConvertModal={(b) => setConvertModalBook(b)}
            onBackToLibrary={() => setActiveTab('library')}
            smartSpeakers={smartSpeakers}
            selectedSpeakerIp={selectedSpeakerIp}
            onSetSpeakerVolume={handleSetSpeakerVolume}
            onToggleSpeakerMute={handleToggleSpeakerMute}
            onOpenSpeakerMixer={() => setShowSpeakerVolMixer(true)}
          />
        )}

        {/* ── TAB 4: SHELVES & OPTIONAL AI READING LISTS ──────────────────── */}
        {activeTab === 'shelves' && (
          <div className="series-navigator-layout">
            <aside className="series-sidebar">
              <div className="lib-nav-heading">Reading Shelves</div>
              <form onSubmit={handleCreateShelf} className="shelf-create-form">
                <input
                  type="text"
                  placeholder="New shelf name…"
                  value={newShelfName}
                  onChange={e => setNewShelfName(e.target.value)}
                />
                <button type="submit" className="btn-accent">+</button>
              </form>
              <button className="btn-icon" style={{ width: '100%', marginBottom: 10, justifyContent: 'center' }} onClick={() => setShowAiModal(true)}>
                <Icon name="sparkle" size={14} /> ✦ Build Shelf with AI
              </button>
              <div className="series-list-scroll">
                <button
                  className={`series-nav-btn ${!selectedShelfId ? 'active' : ''}`}
                  onClick={() => setSelectedShelfId('')}
                >
                  <div className="series-nav-title">♥ My Reading List</div>
                  <div className="series-nav-sub">{index.readingList.length} saved books</div>
                </button>
                {shelves.map(sh => (
                  <button
                    key={sh.id}
                    className={`series-nav-btn ${selectedShelfId === sh.id ? 'active' : ''}`}
                    onClick={() => setSelectedShelfId(sh.id)}
                  >
                    <div className="series-nav-title">{sh.name}</div>
                    <div className="series-nav-sub">{sh.bookIds?.length || 0} books</div>
                  </button>
                ))}
              </div>
            </aside>

            <div className="series-detail-stage">
              {(() => {
                const activeShelf = shelves.find(s => s.id === selectedShelfId);
                const shelfBooks = activeShelf
                  ? (activeShelf.bookIds || []).map(id => books.find(b => b.id === id)).filter(Boolean)
                  : index.readingList;
                return (
                  <>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 18 }}>
                      <div>
                        <h2 className="section-heading" style={{ marginBottom: 4 }}>
                          {activeShelf ? activeShelf.name : 'My Reading List'}
                        </h2>
                        <p style={{ color: 'var(--text-muted)', fontSize: 13 }}>
                          {activeShelf?.description || 'Books starred across your library and synced across RobOS machines.'}
                        </p>
                      </div>
                      {activeShelf && (
                        <button
                          className="row-btn danger"
                          onClick={async () => {
                            const r = await api.deleteShelf(activeShelf.id);
                            if (r?.shelves) setShelves(r.shelves);
                            setSelectedShelfId('');
                          }}
                        >
                          Delete Shelf
                        </button>
                      )}
                    </div>
                    <div className="book-grid">
                      {shelfBooks.map(b => (
                        <BookCoverCard
                          key={b.id}
                          book={b}
                          stat={stats[b.id]}
                          artBaseUrl={artBaseUrl}
                          onRead={openBookInReader}
                          onInspect={setInspectBook}
                          onToggleLoved={toggleLoved}
                          onDelete={requestDeleteBooks}
                        />
                      ))}
                    </div>
                  </>
                );
              })()}
            </div>
          </div>
        )}

        {/* ── TAB 5: CALIBRE SDK, CONVERTER & OPDS 1.2 HUB ────────────────── */}
        {activeTab === 'calibre' && (
          <div className="calibre-hub">
            <div className="calibre-cards-grid">
              <div className="calibre-panel">
                <h3>Calibre SDK &amp; Format Engine</h3>
                <p className="panel-desc">
                  RobOS eReader combines Calibre CLI tools (<code>ebook-convert</code>, <code>calibredb</code>, <code>ebook-meta</code>) with a zero-dependency native EPUB, PDF &amp; Amazon Kindle (KF8/AZW3 HUFF-CDIC + MOBI) reader.
                </p>
                <div className="calibre-kv-list">
                  <div><span>Calibre Suite:</span> <strong>{calibreStatus?.installed ? `Installed (${calibreStatus.version || 'Active'})` : 'Using Native RobOS Fallback Engine'}</strong></div>
                  <div><span>ebook-convert:</span> <code>{calibreStatus?.binaries?.ebookConvert || 'Native EPUB/TXT fallback'}</code></div>
                  <div><span>calibredb / SQLite:</span> <code>{calibreStatus?.binaries?.calibredb || 'node:sqlite DatabaseSync ready'}</code></div>
                  <div><span>Supported Formats:</span> <strong>EPUB, PDF, AZW, AZW3, AZW4, MOBI, PRC, KFX, CBZ, FB2, M4B, TXT, MD</strong></div>
                </div>
              </div>

              <div className="calibre-panel">
                <h3>OPDS 1.2 &amp; Calibre Content Server Feeds</h3>
                <p className="panel-desc">
                  Connect KOReader, Foliate, Moon+ Reader, Panels, or any Calibre client directly to your RobOS Server or desktop eReader:
                </p>
                <div className="calibre-endpoints">
                  <div className="endpoint-row">
                    <span>OPDS 1.2 Catalog:</span>
                    <code>{serverInfo?.opdsUrl || 'http://192.168.1.25:19236/opds'}</code>
                    <button className="row-btn" onClick={() => { api.copyText(serverInfo?.opdsUrl || 'http://192.168.1.25:19236/opds'); showStatus('Copied OPDS URL!'); }}>Copy</button>
                  </div>
                  <div className="endpoint-row">
                    <span>Calibre AJAX API:</span>
                    <code>{(serverInfo?.calibreUrl || 'http://192.168.1.25:19236/calibre') + '/ajax/books'}</code>
                    <button className="row-btn" onClick={() => { api.copyText((serverInfo?.calibreUrl || 'http://192.168.1.25:19236/calibre') + '/ajax/books'); showStatus('Copied Calibre API URL!'); }}>Copy</button>
                  </div>
                  <div className="endpoint-row">
                    <span>RobOS Server Web UI:</span>
                    <code>http://192.168.1.25:19236</code>
                    <button className="row-btn" onClick={() => api.openExternal('http://192.168.1.25:19236')}>Open</button>
                  </div>
                </div>
              </div>
            </div>

            {/* Open Library CC0 Metadata Lookup */}
            <div className="calibre-panel" style={{ marginTop: 18 }}>
              <h3>Open Library CC0 Metadata &amp; Cover Inspector</h3>
              <form
                className="ol-search-form"
                onSubmit={async (e) => {
                  e.preventDefault();
                  if (!olQueryTitle.trim()) return;
                  setOlBusy(true);
                  try {
                    const r = await api.searchOpenLibrary({ title: olQueryTitle.trim() });
                    setOlResults(r?.results || []);
                  } catch (err) {
                    showStatus(err.message);
                  } finally {
                    setOlBusy(false);
                  }
                }}
              >
                <input
                  type="text"
                  placeholder="Search Open Library by book title or ISBN…"
                  value={olQueryTitle}
                  onChange={e => setOlQueryTitle(e.target.value)}
                />
                <button type="submit" className="btn-accent" disabled={olBusy}>
                  {olBusy ? 'Searching…' : 'Lookup Metadata'}
                </button>
              </form>
              {olResults.length > 0 && (
                <div className="ol-results-list">
                  {olResults.map(r => (
                    <div key={r.key} className="ol-result-card">
                      {r.coverUrl && <img src={r.coverUrl} alt={r.title} />}
                      <div>
                        <strong>{r.title}</strong>
                        <div>{r.author} {r.year ? `(${r.year})` : ''}</div>
                        {r.isbn && <code>ISBN: {r.isbn}</code>}
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>
        )}

        {/* ── TAB 6: READING HISTORY & ANNOTATIONS ────────────────────────── */}
        {activeTab === 'history' && (
          <div className="history-tab">
            <h2 className="section-heading">Reading History &amp; Activity</h2>
            <div className="history-list">
              {books
                .filter(b => stats[b.id]?.lastRead || stats[b.id]?.completed || stats[b.id]?.inProgress)
                .sort((a, b) => Date.parse(stats[b.id]?.lastRead || 0) - Date.parse(stats[a.id]?.lastRead || 0))
                .map(b => {
                  const st = stats[b.id] || {};
                  return (
                    <div key={b.id} className="history-row">
                      <img src={`${artBaseUrl}/api/art/${encodeURIComponent(b.id)}.jpg`} alt={b.title} />
                      <div className="history-row-info">
                        <strong>{b.title}</strong>
                        <span>{normalizeAuthorDisplay(b.author)} · <span className="fmt-pill">{b.bookFormat}</span></span>
                        <span>
                          {st.completed ? '✓ Finished' : `${st.progressPct || 0}% Read`}
                          {st.chapterTitle ? ` · ${st.chapterTitle}` : ''}
                          {(st.bookmarks?.length || st.highlights?.length) ? ` · ${(st.bookmarks?.length || 0)} bookmarks, ${(st.highlights?.length || 0)} highlights` : ''}
                        </span>
                      </div>
                      <button className="btn-accent" onClick={() => openBookInReader(b)}>Resume</button>
                    </div>
                  );
                })}
              {books.every(b => !stats[b.id]?.lastRead && !stats[b.id]?.completed && !stats[b.id]?.inProgress) && (
                <p style={{ color: 'var(--text-muted)' }}>Books you read will appear here, synced across all your RobOS machines.</p>
              )}
            </div>
          </div>
        )}

        {/* ── TAB 7: READING SOUNDSCAPES ───────────────────────────────────── */}
        {activeTab === 'ambient' && (
          <div className="calibre-hub">
            {smartSpeakers.length > 0 && (
              <div className="calibre-panel" style={{ marginBottom: 22 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 10, marginBottom: 12 }}>
                  <div>
                    <h3 style={{ margin: 0 }}>Smart Speakers Room Volume ({smartSpeakers.length})</h3>
                    <p className="panel-desc" style={{ margin: '4px 0 0' }}>
                      Adjust volume or mute on any Google Cast or ESPHome smart speaker while you read.
                    </p>
                  </div>
                  <button className="row-btn" disabled={scanningSpeakers} onClick={() => refreshSmartSpeakers(true)}>
                    {scanningSpeakers ? 'Scanning…' : 'Scan LAN'}
                  </button>
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(290px, 1fr))', gap: 10 }}>
                  {smartSpeakers.map(sp => (
                    <div key={sp.ip} style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 10, padding: '9px 11px', borderRadius: 9, background: 'rgba(0,0,0,0.24)', border: '1px solid rgba(255,255,255,0.08)' }}>
                      <div style={{ minWidth: 0 }}>
                        <strong style={{ display: 'block', fontSize: 13, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{sp.name}</strong>
                        <span style={{ fontSize: 11, color: 'var(--text-muted)' }}><code>{sp.ip}</code></span>
                      </div>
                      <InlineSpeakerVolume
                        compact={true}
                        device={sp}
                        onSetVolume={handleSetSpeakerVolume}
                        onToggleMute={handleToggleSpeakerMute}
                      />
                    </div>
                  ))}
                </div>
              </div>
            )}
            <h2 className="section-heading">Procedural Reading Soundscapes</h2>
            <p style={{ color: 'var(--text-muted)', marginBottom: 18 }}>
              Zero-cloud procedural WebAudio soundscapes synthesized locally while you read.
            </p>
            <div className="calibre-cards-grid">
              {AMBIENT_PRESETS.map(p => {
                const on = activeAmbient === p.id;
                return (
                  <div key={p.id} className={`calibre-panel ambient-card ${on ? 'active' : ''}`}>
                    <h3>{p.name}</h3>
                    <p className="panel-desc">{p.desc}</p>
                    <button className={on ? 'btn-accent' : 'btn-secondary'} onClick={() => toggleAmbientPreset(p)}>
                      {on ? '■ Stop Soundscape' : '▶ Start Soundscape'}
                    </button>
                  </div>
                );
              })}
            </div>
          </div>
        )}
      </main>

      {/* Bottom Now-Reading Bar (Matches Audio & Movie Player Dock) */}
      {activeBook && activeTab !== 'reader' && (
        <footer className="now-reading-dock">
          <div className="dock-book" onClick={() => openBookInReader(activeBook)}>
            <img src={`${artBaseUrl}/api/art/${encodeURIComponent(activeBook.id)}.jpg`} alt={activeBook.title} />
            <div>
              <div className="dock-title">{activeBook.title}</div>
              <div className="dock-sub">
                {normalizeAuthorDisplay(activeBook.author)} · <span className="fmt-pill">{activeBook.bookFormat}</span>
              </div>
            </div>
          </div>
          <div className="dock-progress">
            <div className="dock-bar-bg">
              <div className="dock-bar-fill" style={{ width: `${stats[activeBook.id]?.progressPct || 0}%` }} />
            </div>
            <span>{stats[activeBook.id]?.progressPct || 0}% Read</span>
          </div>
          <div className="dock-actions">
            <button className="btn-accent" onClick={() => openBookInReader(activeBook)}>
              <Icon name="openBook" size={15} /> Open Reader
            </button>
          </div>
        </footer>
      )}

      {/* ── MODAL: ADD SOURCE (`192.168.1.25:/downloads/books`, Media Server, Local, Calibre) ─ */}
      {showAddSourceModal && (
        <div className="modal-backdrop" onClick={() => setShowAddSourceModal(false)}>
          <div className="modal-card" onClick={e => e.stopPropagation()}>
            <div className="modal-head">
              <h3>Add Book Folder, SSH Filesystem, Media Server, or Calibre Library</h3>
              <button className="row-btn" onClick={() => setShowAddSourceModal(false)}>×</button>
            </div>
            <div className="source-mode-tabs">
              <button
                type="button"
                className={`row-btn ${sourceMode === 'ssh' ? 'active' : ''}`}
                onClick={() => { setSourceMode('ssh'); setSourceInput('192.168.1.25:/downloads/books'); }}
              >
                Filesystem / SSH (host:/path)
              </button>
              <button
                type="button"
                className={`row-btn ${sourceMode === 'media-service' ? 'active' : ''}`}
                onClick={() => { setSourceMode('media-service'); setSourceInput('http://192.168.1.25:19234'); }}
              >
                RobOS Media Server (:19234)
              </button>
              <button
                type="button"
                className={`row-btn ${sourceMode === 'calibre' ? 'active' : ''}`}
                onClick={() => { setSourceMode('calibre'); setSourceInput('http://192.168.1.25:19236'); }}
              >
                Calibre DB / OPDS Server
              </button>
            </div>

            <form onSubmit={handleAddSourceSubmit} className="modal-form">
              <label>
                {sourceMode === 'ssh'
                  ? 'Local Directory or Remote SSH Path (e.g. 192.168.1.25:/downloads/books or /downloads/books)'
                  : sourceMode === 'media-service'
                    ? 'RobOS Media Server URL'
                    : 'Calibre metadata.db Folder or Calibre / OPDS Server URL'}
              </label>
              <input
                id="input-source-spec"
                type="text"
                value={sourceInput}
                onChange={e => setSourceInput(e.target.value)}
                placeholder="192.168.1.25:/downloads/books"
              />
              <label>Friendly Label (optional)</label>
              <input
                type="text"
                value={sourceLabel}
                onChange={e => setSourceLabel(e.target.value)}
                placeholder="RobOS Server Books (/downloads/books)"
              />
              <div className="modal-actions">
                {api.isElectron && (
                  <button type="button" className="btn-secondary" onClick={handlePickNativeFolder}>
                    Browse Local Folder…
                  </button>
                )}
                <button type="button" className="btn-secondary" onClick={() => setShowAddSourceModal(false)}>Cancel</button>
                <button id="btn-submit-source" type="submit" className="btn-accent" disabled={Boolean(syncingFolderId)}>
                  {syncingFolderId ? 'Indexing Books…' : 'Connect & Index Books'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ── MODAL: BOOK DETAILS & CALIBRE ACTIONS ────────────────────────── */}
      {inspectBook && (
        <div className="modal-backdrop" onClick={() => setInspectBook(null)}>
          <div className="modal-card modal-book-detail" onClick={e => e.stopPropagation()}>
            <div className="book-detail-grid">
              <img src={`${artBaseUrl}/api/art/${encodeURIComponent(inspectBook.id)}.jpg`} alt={inspectBook.title} className="detail-cover" />
              <div className="detail-info">
                <div style={{ display: 'flex', gap: 8, alignItems: 'center', marginBottom: 6 }}>
                  <span className="fmt-pill">{inspectBook.bookFormat}</span>
                  {inspectBook.series && (
                    <span className="series-pill">
                      {inspectBook.series}{inspectBook.seriesIndex != null ? ` #${inspectBook.seriesIndex}` : ''}
                    </span>
                  )}
                </div>
                <h2>{inspectBook.title}</h2>
                <p className="detail-author">{normalizeAuthorDisplay(inspectBook.author)} {inspectBook.year ? `· ${inspectBook.year}` : ''}</p>
                <p className="detail-overview">{inspectBook.overview}</p>
                <div className="detail-tech">
                  <div><span>Path:</span> <code>{inspectBook.remoteSpec ? `${inspectBook.remoteSpec.host}:${inspectBook.remoteSpec.remotePath}` : (inspectBook.remoteFilePath || inspectBook.filePath)}</code></div>
                  <div><span>Size:</span> <strong>{formatBytes(inspectBook.sizeBytes)}</strong> · <span>Genre:</span> <strong>{inspectBook.genre}</strong></div>
                </div>
                <div className="modal-actions" style={{ justifyContent: 'flex-start', marginTop: 16 }}>
                  <button className="btn-accent" onClick={() => openBookInReader(inspectBook)}>
                    <Icon name="openBook" size={15} /> Read Now
                  </button>
                  <button className="btn-secondary" onClick={() => toggleLoved(inspectBook)}>
                    {stats[inspectBook.id]?.loved ? '♥ Saved in Reading List' : '+ Reading List'}
                  </button>
                  <button className="btn-secondary" onClick={() => toggleFinished(inspectBook)}>
                    {stats[inspectBook.id]?.completed ? 'Mark Unread' : '✓ Mark Read'}
                  </button>
                  <button className="btn-secondary" onClick={() => { setConvertModalBook(inspectBook); setInspectBook(null); }}>
                    <Icon name="convert" size={14} /> Convert Format
                  </button>
                  {api.isElectron && (inspectBook.sourceKind === 'local' || inspectBook.sourceKind === 'local-file' || inspectBook.sourceKind === 'calibre-db') && (
                    <button className="btn-secondary" onClick={() => api.revealInFolder(inspectBook.id)}>
                      <Icon name="folder" size={14} /> Show in File Manager
                    </button>
                  )}
                  {canDeleteBookFromFilesystem(inspectBook) && (
                    <button
                      id="btn-book-detail-delete-disk"
                      className="btn-secondary"
                      style={{ color: '#f29b97', borderColor: 'rgba(217, 83, 79, 0.45)', display: 'inline-flex', alignItems: 'center', gap: '6px' }}
                      onClick={() => { const target = inspectBook; setInspectBook(null); requestDeleteBooks([target]); }}
                    >
                      <Icon name="trash" size={14} /> Delete from Filesystem…
                    </button>
                  )}
                  <button className="btn-secondary" onClick={() => setInspectBook(null)}>Close</button>
                </div>
              </div>
            </div>
          </div>
        </div>
      )}

      {/* ── MODAL: CONFIRM FILESYSTEM DELETION ───────────────────────────── */}
      {booksPendingDelete && booksPendingDelete.length > 0 && (() => {
        const count = booksPendingDelete.length;
        const locs = booksPendingDelete.map(describeBookFilesystemLocation);
        const remoteCount = locs.filter(l => l.isRemote).length;
        const localCount = count - remoteCount;
        const whereDesc = remoteCount > 0 && localCount > 0
          ? 'both your local disk and the remote RobOS Server filesystem'
          : (remoteCount > 0 ? 'the RobOS Server filesystem' : 'your local disk');
        return (
          <div
            className="modal-backdrop"
            onClick={() => { if (!deletingBooks) { setBooksPendingDelete(null); setDeleteBooksError(''); } }}
          >
            <div
              id="modal-confirm-delete-books"
              className="modal-card"
              style={{ maxWidth: '580px', width: '92%' }}
              onClick={e => e.stopPropagation()}
            >
              <div className="modal-head">
                <h3 style={{ display: 'flex', alignItems: 'center', gap: '8px', color: '#f29b97', margin: 0 }}>
                  <Icon name="trash" size={18} />
                  Delete {count === 1 ? 'Book File' : `${count} Book Files`} from Filesystem?
                </h3>
                <button
                  className="row-btn"
                  disabled={deletingBooks}
                  onClick={() => { setBooksPendingDelete(null); setDeleteBooksError(''); }}
                >
                  ×
                </button>
              </div>
              <p style={{ fontSize: '13.5px', color: 'var(--text-secondary, #d8cbb8)', lineHeight: 1.48, margin: '8px 0 12px' }}>
                This will <strong>permanently delete</strong> {count === 1 ? 'this book file' : `these ${count} book files`} from {whereDesc} and remove {count === 1 ? 'it' : 'them'} from your library, reading shelves, and progress history. <strong>This action cannot be undone.</strong>
              </p>
              <div style={{
                maxHeight: '220px',
                overflowY: 'auto',
                background: 'rgba(0, 0, 0, 0.28)',
                border: '1px solid rgba(255, 255, 255, 0.09)',
                borderRadius: '8px',
                padding: '9px 11px',
                marginBottom: '12px',
                display: 'flex',
                flexDirection: 'column',
                gap: '8px',
              }}>
                {booksPendingDelete.slice(0, 25).map((b, idx) => {
                  const info = locs[idx];
                  return (
                    <div key={b.id || idx} style={{ fontSize: '12.5px', borderBottom: idx < Math.min(count, 25) - 1 ? '1px solid rgba(255,255,255,0.06)' : 'none', paddingBottom: '6px' }}>
                      <div style={{ fontWeight: 600, color: '#f6efe2' }}>
                        {b.title || 'Untitled Book'}
                        {b.author ? ` — ${normalizeAuthorDisplay(b.author)}` : ''}{' '}
                        {b.bookFormat ? <span className="fmt-pill" style={{ fontSize: '10px', marginLeft: 4 }}>{b.bookFormat}</span> : null}
                      </div>
                      <div style={{ fontSize: '11.5px', color: '#a89f92', wordBreak: 'break-all', marginTop: '3px' }}>
                        <span style={{ color: info.isRemote ? '#e8a33d' : '#9ec5ab', fontWeight: 600 }}>[{info.badge}]</span>{' '}
                        <code>{info.location}</code>
                      </div>
                    </div>
                  );
                })}
                {count > 25 && (
                  <div style={{ fontSize: '12px', color: 'var(--text-muted)' }}>
                    …and {count - 25} more book file(s)
                  </div>
                )}
              </div>
              {deleteBooksError && (
                <div className="folder-error" style={{ marginBottom: '12px' }}>
                  {deleteBooksError}
                </div>
              )}
              <div className="modal-actions">
                <button
                  type="button"
                  className="btn-secondary"
                  disabled={deletingBooks}
                  onClick={() => { setBooksPendingDelete(null); setDeleteBooksError(''); }}
                >
                  Cancel
                </button>
                <button
                  id="btn-confirm-delete-books"
                  type="button"
                  className="btn-accent"
                  disabled={deletingBooks}
                  style={{ background: '#c94440', borderColor: '#c94440', color: '#fff' }}
                  onClick={confirmDeleteBooksFromDisk}
                >
                  {deletingBooks ? 'Deleting…' : (count === 1 ? 'Delete File Permanently' : `Delete ${count} Files Permanently`)}
                </button>
              </div>
            </div>
          </div>
        );
      })()}

      {/* ── MODAL: CALIBRE FORMAT CONVERTER ──────────────────────────────── */}
      {convertModalBook && (
        <div className="modal-backdrop" onClick={() => setConvertModalBook(null)}>
          <div className="modal-card" onClick={e => e.stopPropagation()}>
            <div className="modal-head">
              <h3>Convert Format — Calibre SDK</h3>
              <button className="row-btn" onClick={() => setConvertModalBook(null)}>×</button>
            </div>
            <form onSubmit={handleRunConvert} className="modal-form">
              <p style={{ fontSize: 13, color: 'var(--text-muted)' }}>
                Source: <strong>{convertModalBook.title}</strong> (<code>{convertModalBook.bookFormat}</code>)
              </p>
              <label>Target eBook Format</label>
              <select value={convertTargetFmt} onChange={e => setConvertTargetFmt(e.target.value)}>
                <option value="epub">EPUB (.epub — Universal Open Standard)</option>
                <option value="azw3">Amazon Kindle KF8 (.azw3)</option>
                <option value="mobi">Amazon Mobipocket (.mobi)</option>
                <option value="pdf">PDF Document (.pdf)</option>
                <option value="txt">Plain Text (.txt)</option>
              </select>
              <div className="modal-actions">
                <button type="button" className="btn-secondary" onClick={() => setConvertModalBook(null)}>Cancel</button>
                <button id="btn-confirm-convert" type="submit" className="btn-accent" disabled={converting}>
                  {converting ? 'Converting with Calibre…' : `Convert to ${convertTargetFmt.toUpperCase()}`}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ── MODAL: OPTIONAL AI READING LIST CURATOR ──────────────────────── */}
      {showAiModal && (
        <div className="modal-backdrop" onClick={() => setShowAiModal(false)}>
          <div className="modal-card" onClick={e => e.stopPropagation()}>
            <div className="modal-head">
              <h3>✦ AI Reading List Curator (Optional)</h3>
              <button className="row-btn" onClick={() => setShowAiModal(false)}>×</button>
            </div>
            <form onSubmit={handleGenerateAiShelf} className="modal-form">
              <p style={{ fontSize: 13, color: 'var(--text-muted)' }}>
                Describe a mood, topic, or learning goal. Your configured RobOS Agent picks and orders matching books from your library.
              </p>
              <textarea
                rows={3}
                placeholder="e.g., Fast-paced psychological thrillers for a weekend, or a step-by-step Java & SQL learning path…"
                value={aiPrompt}
                onChange={e => setAiPrompt(e.target.value)}
              />
              <div className="modal-actions">
                <button type="button" className="btn-secondary" onClick={() => setShowAiModal(false)}>Cancel</button>
                <button type="submit" className="btn-accent" disabled={!aiPrompt.trim() || aiBusy}>
                  {aiBusy ? 'Curating Shelf…' : '✦ Build Reading Shelf'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {toast && <div className="ereader-toast" role="status">{toast}</div>}
    </div>
  );
}
