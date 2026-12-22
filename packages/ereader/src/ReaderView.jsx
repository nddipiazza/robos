import React, { useState, useEffect, useRef, useCallback } from 'react';
import { Icon } from './Icon.jsx';
import { api } from './api.js';
import { InlineSpeakerVolume } from './SmartSpeakerVolume.jsx';

const THEMES = [
  { id: 'theater', label: 'Theater', bg: '#181410', fg: '#f1e9dc', accent: '#e8a33d' },
  { id: 'sepia', label: 'Sepia', bg: '#f4ecd8', fg: '#3b2e1e', accent: '#9c5a14' },
  { id: 'paper', label: 'Paper', bg: '#fafafa', fg: '#1c1e21', accent: '#0f62fe' },
  { id: 'oled', label: 'OLED', bg: '#050505', fg: '#d6d3cd', accent: '#e8a33d' },
];

const FONTS = [
  { id: 'serif', label: 'Serif', stack: "'Iowan Old Style', 'Palatino Linotype', Palatino, Georgia, serif" },
  { id: 'sans', label: 'Sans', stack: "-apple-system, BlinkMacSystemFont, 'Segoe UI', Inter, Roboto, sans-serif" },
  { id: 'humanist', label: 'Humanist', stack: "Verdana, Tahoma, 'Trebuchet MS', sans-serif" },
  { id: 'mono', label: 'Mono', stack: "ui-monospace, 'JetBrains Mono', Menlo, Consolas, monospace" },
];

const PREFS_KEY = 'robos-ereader.reader-prefs.v1';

function loadReaderPrefs() {
  try {
    return JSON.parse(localStorage.getItem(PREFS_KEY)) || {};
  } catch {
    return {};
  }
}

export default function ReaderView({
  book,
  bookStat,
  artBaseUrl,
  onProgressUpdated,
  onStatMutated,
  onOpenConvertModal,
  onBackToLibrary,
  smartSpeakers = [],
  selectedSpeakerIp = '',
  onSetSpeakerVolume = null,
  onToggleSpeakerMute = null,
  onOpenSpeakerMixer = null,
}) {
  const [prefs, setPrefs] = useState(() => ({
    theme: 'theater',
    font: 'serif',
    fontSize: 19,
    lineHeight: 1.72,
    spread: false,
    pdfTextMode: false,
    ...loadReaderPrefs(),
  }));

  const [toc, setToc] = useState(null);
  const [loadingToc, setLoadingToc] = useState(false);
  const [chapterIndex, setChapterIndex] = useState(0);
  const [chapterData, setChapterData] = useState(null);
  const [loadingChapter, setLoadingChapter] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');

  const [pageNumber, setPageNumber] = useState(1);
  const [showTocDrawer, setShowTocDrawer] = useState(true);
  const [showAnnotationsDrawer, setShowAnnotationsDrawer] = useState(false);
  const [showSearchBar, setShowSearchBar] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [searchHits, setSearchHits] = useState([]);
  const [searching, setSearching] = useState(false);
  const [selectedExcerpt, setSelectedExcerpt] = useState('');
  const [highlightNote, setHighlightNote] = useState('');
  const [speaking, setSpeaking] = useState(false);
  const [audioSpeed, setAudioSpeed] = useState(1.0);

  const readerScrollRef = useRef(null);
  const audioElRef = useRef(null);

  useEffect(() => {
    try { localStorage.setItem(PREFS_KEY, JSON.stringify(prefs)); } catch {}
  }, [prefs]);

  const setPref = (k, v) => setPrefs(prev => ({ ...prev, [k]: v }));

  // Load TOC when book changes
  useEffect(() => {
    if (!book) return;
    let cancelled = false;
    setLoadingToc(true);
    setErrorMsg('');
    setToc(null);
    setChapterData(null);
    setSearchHits([]);

    const initialCh = Number(bookStat?.chapterIndex) || 0;
    const initialPg = Number(bookStat?.pageNumber) || 1;
    setChapterIndex(initialCh);
    setPageNumber(initialPg);

    api.openBookToc(book.id)
      .then((res) => {
        if (cancelled) return;
        if (!res?.ok) {
          setErrorMsg(res?.error || 'Could not open book');
          return;
        }
        setToc(res);
        if (res.mode === 'chapters' && res.chapterCount > 0) {
          const clamped = Math.max(0, Math.min(initialCh, res.chapterCount - 1));
          setChapterIndex(clamped);
        }
      })
      .catch((err) => {
        if (!cancelled) setErrorMsg(err.message || 'Failed to open book');
      })
      .finally(() => {
        if (!cancelled) setLoadingToc(false);
      });

    return () => { cancelled = true; };
  }, [book?.id]);

  // Load chapter content for chapter-based books (EPUB, AZW3, MOBI, FB2, TXT, or PDF Text Mode)
  useEffect(() => {
    if (!book || !toc) return;
    const needsChapterFetch = toc.mode === 'chapters' || (toc.mode === 'pdf' && prefs.pdfTextMode);
    if (!needsChapterFetch) return;

    let cancelled = false;
    setLoadingChapter(true);
    const targetIdx = toc.mode === 'pdf' ? Math.max(0, pageNumber - 1) : chapterIndex;

    api.readChapter(book.id, targetIdx)
      .then((res) => {
        if (cancelled) return;
        if (res?.ok) {
          setChapterData(res);
          if (readerScrollRef.current) readerScrollRef.current.scrollTop = 0;
          api.updateProgress(book.id, {
            chapterIndex: targetIdx,
            totalChapters: toc.chapterCount || 1,
            chapterTitle: res.title || '',
            scrollPct: 0,
          }).then(r => r?.stat && onProgressUpdated?.(book.id, r.stat)).catch(() => {});
        }
      })
      .catch((err) => {
        if (!cancelled) setErrorMsg(err.message);
      })
      .finally(() => {
        if (!cancelled) setLoadingChapter(false);
      });

    return () => { cancelled = true; };
  }, [book?.id, toc, chapterIndex, pageNumber, prefs.pdfTextMode]);

  const goPrev = useCallback(() => {
    if (!toc) return;
    if (toc.mode === 'pdf' || toc.mode === 'comic') {
      setPageNumber((p) => {
        const next = Math.max(1, p - 1);
        api.updateProgress(book.id, { pageNumber: next, totalPages: toc.pageCount || 1 })
          .then(r => r?.stat && onProgressUpdated?.(book.id, r.stat)).catch(() => {});
        return next;
      });
      return;
    }
    if (prefs.spread && readerScrollRef.current) {
      const el = readerScrollRef.current;
      if (el.scrollLeft > 20) {
        el.scrollBy({ left: -el.clientWidth, behavior: 'smooth' });
        return;
      }
    }
    setChapterIndex(idx => Math.max(0, idx - 1));
  }, [toc, book?.id, prefs.spread, onProgressUpdated]);

  const goNext = useCallback(() => {
    if (!toc) return;
    if (toc.mode === 'pdf' || toc.mode === 'comic') {
      const maxP = toc.pageCount || 9999;
      setPageNumber((p) => {
        const next = Math.min(maxP, p + 1);
        api.updateProgress(book.id, { pageNumber: next, totalPages: toc.pageCount || maxP })
          .then(r => r?.stat && onProgressUpdated?.(book.id, r.stat)).catch(() => {});
        return next;
      });
      return;
    }
    if (prefs.spread && readerScrollRef.current) {
      const el = readerScrollRef.current;
      if (el.scrollLeft + el.clientWidth < el.scrollWidth - 24) {
        el.scrollBy({ left: el.clientWidth, behavior: 'smooth' });
        return;
      }
    }
    setChapterIndex(idx => Math.min((toc.chapterCount || 1) - 1, idx + 1));
  }, [toc, book?.id, prefs.spread, onProgressUpdated]);

  // Keyboard arrow navigation
  useEffect(() => {
    const onKey = (e) => {
      if (e.target && ['INPUT', 'TEXTAREA', 'SELECT'].includes(e.target.tagName)) return;
      if (e.key === 'ArrowLeft') { e.preventDefault(); goPrev(); }
      else if (e.key === 'ArrowRight') { e.preventDefault(); goNext(); }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [goPrev, goNext]);

  const handleTextSelection = () => {
    const sel = window.getSelection?.()?.toString().trim() || '';
    if (sel.length >= 3) setSelectedExcerpt(sel.slice(0, 600));
  };

  const handleAddBookmark = async () => {
    if (!book) return;
    const label = toc?.mode === 'pdf' || toc?.mode === 'comic'
      ? `Page ${pageNumber}`
      : (chapterData?.title || `Chapter ${chapterIndex + 1}`);
    const excerpt = selectedExcerpt || (chapterData?.text || '').slice(0, 140);
    const res = await api.addBookmark(book.id, {
      chapterIndex,
      pageNumber: toc?.mode === 'pdf' || toc?.mode === 'comic' ? pageNumber : null,
      label,
      excerpt,
    });
    if (res?.stat) onStatMutated?.(book.id, res.stat);
    setShowAnnotationsDrawer(true);
  };

  const handleSaveHighlight = async () => {
    if (!book || !selectedExcerpt) return;
    const res = await api.addHighlight(book.id, {
      chapterIndex,
      text: selectedExcerpt,
      note: highlightNote,
    });
    if (res?.stat) onStatMutated?.(book.id, res.stat);
    setSelectedExcerpt('');
    setHighlightNote('');
    setShowAnnotationsDrawer(true);
  };

  const runSearch = async (e) => {
    e.preventDefault();
    if (!book || !searchQuery.trim()) return;
    setSearching(true);
    try {
      const res = await api.searchBook(book.id, searchQuery.trim());
      setSearchHits(res?.hits || []);
    } finally {
      setSearching(false);
    }
  };

  const toggleReadAloud = async () => {
    if (speaking) {
      setSpeaking(false);
      if (window.speechSynthesis) window.speechSynthesis.cancel();
      await api.stopSpeaking();
      return;
    }
    const text = (selectedExcerpt || chapterData?.text || '').trim();
    if (!text) return;
    setSpeaking(true);
    const res = await api.speakText(text.slice(0, 2200));
    if (res?.fallbackBrowserTts && window.speechSynthesis) {
      const u = new SpeechSynthesisUtterance(text.slice(0, 3500));
      u.onend = () => setSpeaking(false);
      u.onerror = () => setSpeaking(false);
      window.speechSynthesis.speak(u);
    }
  };

  if (!book) {
    return (
      <div className="reader-empty">
        <div className="reader-empty-card">
          <Icon name="openBook" size={44} />
          <h2>Choose a Book from Your Library</h2>
          <p>Open any EPUB, PDF, Amazon Kindle (AZW3, MOBI, AZW, KFX), Comic (CBZ), or Audiobook (M4B) from <strong>All Books</strong> or <strong>Series &amp; Authors</strong>.</p>
          <button id="btn-reader-browse" className="btn-accent" onClick={onBackToLibrary}>
            Browse Library
          </button>
        </div>
      </div>
    );
  }

  const activeTheme = THEMES.find(t => t.id === prefs.theme) || THEMES[0];
  const activeFont = FONTS.find(f => f.id === prefs.font) || FONTS[0];
  const bookmarks = bookStat?.bookmarks || [];
  const highlights = bookStat?.highlights || [];
  const overallPct = bookStat?.progressPct || 0;
  const coverSrc = `${artBaseUrl}/api/art/${encodeURIComponent(book.id)}.jpg`;

  return (
    <div className="reader-shell">
      {/* Top Reader Control Ribbon */}
      <div className="reader-toolbar">
        <div className="reader-toolbar-left">
          <button className="btn-icon" id="btn-reader-back" onClick={onBackToLibrary} title="Back to Library">
            <Icon name="chevronLeft" size={15} /> Library
          </button>
          <button
            className={`btn-icon ${showTocDrawer ? 'active' : ''}`}
            id="btn-toggle-toc"
            onClick={() => setShowTocDrawer(v => !v)}
            title="Toggle Table of Contents"
          >
            <Icon name="list" size={15} /> Contents
          </button>
          <div className="reader-book-meta">
            <span className="reader-book-title">{book.title}</span>
            <span className="reader-book-sub">
              {book.author}
              {book.series ? ` · ${book.series}${book.seriesIndex != null ? ` #${book.seriesIndex}` : ''}` : ''}
              <span className="fmt-pill">{book.bookFormat}</span>
            </span>
          </div>
        </div>

        <div className="reader-toolbar-right">
          {toc?.mode === 'pdf' && (
            <button
              className={`btn-icon ${prefs.pdfTextMode ? 'active' : ''}`}
              id="btn-pdf-text-mode"
              onClick={() => setPref('pdfTextMode', !prefs.pdfTextMode)}
              title="Switch between Native PDF Page View and Reflowable Dark-Mode Text"
            >
              {prefs.pdfTextMode ? 'PDF Page View' : 'Reflow Text'}
            </button>
          )}

          {(toc?.mode === 'chapters' || prefs.pdfTextMode) && (
            <>
              <div className="reader-theme-swatches" role="group" aria-label="Reading theme">
                {THEMES.map(th => (
                  <button
                    key={th.id}
                    className={`theme-dot ${prefs.theme === th.id ? 'active' : ''}`}
                    style={{ backgroundColor: th.bg, color: th.fg, borderColor: prefs.theme === th.id ? '#e8a33d' : '#4a4035' }}
                    onClick={() => setPref('theme', th.id)}
                    title={`${th.label} theme`}
                  >
                    Aa
                  </button>
                ))}
              </div>
              <select
                className="reader-select"
                aria-label="Reader font family"
                value={prefs.font}
                onChange={e => setPref('font', e.target.value)}
              >
                {FONTS.map(f => <option key={f.id} value={f.id}>{f.label}</option>)}
              </select>
              <div className="reader-stepper">
                <button className="btn-icon" onClick={() => setPref('fontSize', Math.max(13, prefs.fontSize - 1))} title="Smaller text">A−</button>
                <span>{prefs.fontSize}px</span>
                <button className="btn-icon" onClick={() => setPref('fontSize', Math.min(30, prefs.fontSize + 1))} title="Larger text">A+</button>
              </div>
              <button
                className={`btn-icon ${prefs.spread ? 'active' : ''}`}
                id="btn-toggle-spread"
                onClick={() => setPref('spread', !prefs.spread)}
                title="Toggle 2-Page Book Spread vs Scroll"
              >
                <Icon name="columns" size={15} /> {prefs.spread ? '2-Page' : 'Scroll'}
              </button>
            </>
          )}

          <button
            className={`btn-icon ${speaking ? 'active' : ''}`}
            id="btn-read-aloud"
            onClick={toggleReadAloud}
            title="Read current chapter aloud with RobOS Voice"
          >
            <Icon name={speaking ? 'stop' : 'volume'} size={15} />
            {speaking ? 'Stop Voice' : 'Read Aloud'}
          </button>

          {smartSpeakers.length > 0 && onSetSpeakerVolume && (() => {
            const isAll = selectedSpeakerIp === 'all';
            const pinned = isAll ? null : (smartSpeakers.find(s => s.ip === selectedSpeakerIp) || smartSpeakers[0]);
            const avg = smartSpeakers.reduce((acc, s) => acc + (typeof s.volume === 'number' ? s.volume : 0.65), 0) / smartSpeakers.length;
            const allMuted = smartSpeakers.every(s => s.muted);
            return (
              <InlineSpeakerVolume
                compact={true}
                isAll={isAll}
                device={pinned}
                label={isAll ? 'All Speakers' : (pinned?.name || 'Speaker')}
                allAverageVolume={avg}
                allMuted={allMuted}
                onSetVolume={onSetSpeakerVolume}
                onToggleMute={onToggleSpeakerMute}
                onOpenMixer={onOpenSpeakerMixer}
              />
            );
          })()}

          <button className="btn-icon" id="btn-add-bookmark" onClick={handleAddBookmark} title="Bookmark this page/chapter">
            <Icon name="bookmark" size={15} /> Bookmark
          </button>

          <button
            className={`btn-icon ${showAnnotationsDrawer ? 'active' : ''}`}
            id="btn-toggle-bookmarks"
            onClick={() => setShowAnnotationsDrawer(v => !v)}
            title="Bookmarks & Highlights"
          >
            Notes ({bookmarks.length + highlights.length})
          </button>

          <button
            className={`btn-icon ${showSearchBar ? 'active' : ''}`}
            id="btn-reader-search"
            onClick={() => setShowSearchBar(v => !v)}
            title="Search inside book"
          >
            <Icon name="search" size={15} />
          </button>

          <button
            className="btn-icon"
            id="btn-reader-convert"
            onClick={() => onOpenConvertModal?.(book)}
            title="Convert book format with Calibre SDK"
          >
            <Icon name="convert" size={15} /> Convert
          </button>
        </div>
      </div>

      {/* In-book search bar */}
      {showSearchBar && (
        <div className="reader-search-panel">
          <form onSubmit={runSearch} className="reader-search-form">
            <input
              id="reader-search-input"
              type="text"
              placeholder={`Search inside "${book.title}"…`}
              value={searchQuery}
              onChange={e => setSearchQuery(e.target.value)}
              autoFocus
            />
            <button type="submit" className="btn-accent" disabled={searching}>
              {searching ? 'Searching…' : 'Find'}
            </button>
            <button type="button" className="btn-secondary" onClick={() => { setShowSearchBar(false); setSearchHits([]); }}>
              Close
            </button>
          </form>
          {searchHits.length > 0 && (
            <div className="reader-search-hits">
              {searchHits.map((h, i) => (
                <button
                  key={i}
                  className="reader-hit-row"
                  onClick={() => {
                    if (h.pageNumber) setPageNumber(h.pageNumber);
                    else setChapterIndex(h.chapterIndex);
                  }}
                >
                  <strong>{h.chapterTitle}</strong>
                  <span>…{h.snippet}…</span>
                </button>
              ))}
            </div>
          )}
        </div>
      )}

      {/* Selection Highlight Prompt */}
      {selectedExcerpt && (
        <div className="reader-highlight-bar">
          <span className="highlight-preview">“{selectedExcerpt.slice(0, 110)}{selectedExcerpt.length > 110 ? '…' : ''}”</span>
          <input
            type="text"
            className="highlight-note-input"
            placeholder="Optional note…"
            value={highlightNote}
            onChange={e => setHighlightNote(e.target.value)}
          />
          <button id="btn-save-highlight" className="btn-accent" onClick={handleSaveHighlight}>Save Highlight</button>
          <button className="btn-secondary" onClick={() => setSelectedExcerpt('')}>Dismiss</button>
        </div>
      )}

      {/* Main Reader Stage */}
      <div className="reader-body">
        {showTocDrawer && toc && (
          <aside className="reader-toc-drawer">
            <div className="drawer-head">
              <span>Table of Contents ({toc.chapters?.length || 0})</span>
              <button className="row-btn" onClick={() => setShowTocDrawer(false)}>Hide</button>
            </div>
            <div className="drawer-scroll">
              {(toc.chapters || []).map((ch) => {
                const isActive = toc.mode === 'pdf'
                  ? pageNumber >= (ch.pageNumber || 1) && pageNumber < (ch.pageNumber || 1) + 5
                  : chapterIndex === ch.index;
                return (
                  <button
                    key={ch.id || ch.index}
                    className={`toc-item ${isActive ? 'active' : ''}`}
                    onClick={() => {
                      if (ch.pageNumber) setPageNumber(ch.pageNumber);
                      else setChapterIndex(ch.index);
                    }}
                  >
                    <span className="toc-label">{ch.title}</span>
                  </button>
                );
              })}
            </div>
          </aside>
        )}

        <div
          className="reader-viewport"
          style={
            toc?.mode === 'chapters' || prefs.pdfTextMode
              ? { backgroundColor: activeTheme.bg, color: activeTheme.fg }
              : undefined
          }
          onMouseUp={handleTextSelection}
        >
          {loadingToc && (
            <div className="reader-loading">Opening <strong>{book.title}</strong> ({book.bookFormat})…</div>
          )}

          {errorMsg && (
            <div className="reader-error">
              <p>{errorMsg}</p>
              <button className="btn-accent" onClick={() => onOpenConvertModal?.(book)}>
                Convert with Calibre SDK
              </button>
            </div>
          )}

          {/* Native Embedded PDF Mode */}
          {!loadingToc && !errorMsg && toc?.mode === 'pdf' && !prefs.pdfTextMode && (
            <div className="reader-pdf-stage">
              <iframe
                key={`${toc.streamUrl}#page=${pageNumber}`}
                title={book.title}
                src={`${toc.streamUrl}#page=${pageNumber}&view=FitH`}
                className="reader-pdf-frame"
              />
            </div>
          )}

          {/* Comic / CBZ Mode */}
          {!loadingToc && !errorMsg && toc?.mode === 'comic' && (
            <div className="reader-comic-stage">
              <img
                src={`${artBaseUrl}/api/books/${encodeURIComponent(book.id)}/comic-page/${Math.max(0, pageNumber - 1)}`}
                alt={`Page ${pageNumber}`}
                className="reader-comic-img"
              />
            </div>
          )}

          {/* M4B Audiobook Mode */}
          {!loadingToc && !errorMsg && toc?.mode === 'audiobook' && (
            <div className="reader-audiobook-stage">
              <img src={coverSrc} alt={book.title} className="audiobook-cover" />
              <h2>{book.title}</h2>
              <p className="audiobook-author">{book.author}</p>
              <audio
                ref={audioElRef}
                controls
                src={toc.streamUrl}
                className="audiobook-audio"
                onRateChange={(e) => setAudioSpeed(e.currentTarget.playbackRate)}
                onTimeUpdate={(e) => {
                  const cur = e.currentTarget.currentTime;
                  const dur = e.currentTarget.duration || 0;
                  if (dur > 0 && Math.floor(cur) % 10 === 0) {
                    const pct = Math.round((cur / dur) * 100);
                    api.updateProgress(book.id, { progressPct: pct });
                  }
                }}
              />
              <div className="audiobook-controls">
                {[0.85, 1.0, 1.25, 1.5, 1.75, 2.0].map(spd => (
                  <button
                    key={spd}
                    className={`row-btn ${audioSpeed === spd ? 'active' : ''}`}
                    onClick={() => {
                      setAudioSpeed(spd);
                      if (audioElRef.current) audioElRef.current.playbackRate = spd;
                    }}
                  >
                    {spd}x
                  </button>
                ))}
              </div>
            </div>
          )}

          {/* Reflowable Chapter Mode (EPUB, Amazon AZW3 / MOBI / AZW, FB2, TXT, MD, or PDF Text Mode) */}
          {!loadingToc && !errorMsg && (toc?.mode === 'chapters' || prefs.pdfTextMode) && (
            <div
              ref={readerScrollRef}
              className={`reader-prose-scroll ${prefs.spread ? 'spread-columns' : ''}`}
              style={{
                fontFamily: activeFont.stack,
                fontSize: `${prefs.fontSize}px`,
                lineHeight: prefs.lineHeight,
              }}
            >
              {loadingChapter ? (
                <div className="reader-loading">Loading chapter…</div>
              ) : chapterData ? (
                <article className="reader-chapter-article">
                  <header className="reader-chapter-header">
                    <span className="reader-chapter-kicker">
                      Chapter {(chapterData.index ?? chapterIndex) + 1} of {toc?.chapterCount || chapterData.totalChapters || 1}
                    </span>
                    <h2>{chapterData.title}</h2>
                  </header>
                  <div
                    className="reader-chapter-html"
                    dangerouslySetInnerHTML={{ __html: chapterData.html }}
                  />
                </article>
              ) : null}
            </div>
          )}
        </div>

        {/* Bookmarks & Highlights Drawer */}
        {showAnnotationsDrawer && (
          <aside className="reader-toc-drawer reader-notes-drawer">
            <div className="drawer-head">
              <span>Bookmarks &amp; Highlights</span>
              <button className="row-btn" onClick={() => setShowAnnotationsDrawer(false)}>Hide</button>
            </div>
            <div className="drawer-scroll">
              <div className="notes-group-title">Bookmarks ({bookmarks.length})</div>
              {bookmarks.length === 0 && <p className="notes-empty">No bookmarks yet.</p>}
              {bookmarks.map(bm => (
                <div key={bm.id} className="note-card">
                  <div className="note-card-top">
                    <button
                      className="note-jump"
                      onClick={() => {
                        if (bm.pageNumber) setPageNumber(bm.pageNumber);
                        else setChapterIndex(bm.chapterIndex || 0);
                      }}
                    >
                      {bm.label}
                    </button>
                    <button
                      className="note-del"
                      onClick={async () => {
                        const r = await api.removeBookmark(book.id, bm.id);
                        if (r?.stat) onStatMutated?.(book.id, r.stat);
                      }}
                    >
                      ×
                    </button>
                  </div>
                  {bm.excerpt && <p className="note-excerpt">{bm.excerpt}</p>}
                </div>
              ))}

              <div className="notes-group-title" style={{ marginTop: 14 }}>Highlights ({highlights.length})</div>
              {highlights.length === 0 && <p className="notes-empty">Select any passage in the book to save a highlight.</p>}
              {highlights.map(hl => (
                <div key={hl.id} className="note-card highlight-card">
                  <div className="note-card-top">
                    <button className="note-jump" onClick={() => setChapterIndex(hl.chapterIndex || 0)}>
                      Chapter {(hl.chapterIndex || 0) + 1}
                    </button>
                    <button
                      className="note-del"
                      onClick={async () => {
                        const r = await api.removeHighlight(book.id, hl.id);
                        if (r?.stat) onStatMutated?.(book.id, r.stat);
                      }}
                    >
                      ×
                    </button>
                  </div>
                  <blockquote className="note-quote">“{hl.text}”</blockquote>
                  {hl.note && <p className="note-excerpt">{hl.note}</p>}
                </div>
              ))}
            </div>
          </aside>
        )}
      </div>

      {/* Bottom Reader Progress & Chapter/Page Navigation Bar */}
      <footer className="reader-footer">
        <button className="btn-icon" id="btn-prev-chapter" onClick={goPrev}>
          <Icon name="chevronLeft" size={15} />
          {toc?.mode === 'pdf' || toc?.mode === 'comic' ? 'Prev Page' : 'Previous'}
        </button>

        <div className="reader-progress-center">
          {toc?.mode === 'pdf' || toc?.mode === 'comic' ? (
            <div className="reader-page-jump">
              <span>Page</span>
              <input
                type="number"
                min={1}
                max={toc.pageCount || 9999}
                value={pageNumber}
                onChange={(e) => {
                  const p = Math.max(1, Math.min(toc.pageCount || 9999, Number(e.target.value) || 1));
                  setPageNumber(p);
                  api.updateProgress(book.id, { pageNumber: p, totalPages: toc.pageCount || 1 })
                    .then(r => r?.stat && onProgressUpdated?.(book.id, r.stat)).catch(() => {});
                }}
              />
              <span>of {toc.pageCount || '?'} · {overallPct}% Read</span>
            </div>
          ) : (
            <div className="reader-chapter-progress">
              <span>
                {chapterData?.title || `Section ${chapterIndex + 1}`} ({chapterIndex + 1} / {toc?.chapterCount || 1}) · <strong>{overallPct}%</strong>
              </span>
              <input
                type="range"
                min={0}
                max={Math.max(0, (toc?.chapterCount || 1) - 1)}
                value={chapterIndex}
                onChange={e => setChapterIndex(Number(e.target.value))}
              />
            </div>
          )}
        </div>

        <button className="btn-icon" id="btn-next-chapter" onClick={goNext}>
          {toc?.mode === 'pdf' || toc?.mode === 'comic' ? 'Next Page' : 'Next'}
          <Icon name="chevronRight" size={15} />
        </button>
      </footer>
    </div>
  );
}
