// Unified RobOS eReader API Bridge:
// Uses Electron contextBridge (`window.robosEreader`) on desktop,
// and falls back to REST endpoints (`/api/*`) when hosted on RobOS Server (:19236)!

async function httpJson(url, options = {}) {
  const mountPrefix = (typeof window !== 'undefined' && window.__ROBOS_EREADER_BASE__) || '';
  const fullUrl = (mountPrefix && typeof url === 'string' && url.startsWith('/'))
    ? `${mountPrefix}${url}`
    : url;
  const res = await fetch(fullUrl, {
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    ...options,
  });
  const data = await res.json();
  if (!res.ok || data?.ok === false) {
    throw new Error(data?.error || `HTTP ${res.status}`);
  }
  return data;
}

const webBridge = {
  isElectron: false,
  getState: () => httpJson('/api/state'),
  pickLocalFolder: async () => ({ canceled: true, webMode: true }),
  pickBookFiles: async () => ({ canceled: true, webMode: true }),
  addFolder: (spec, opts = {}) => httpJson('/api/folders', { method: 'POST', body: JSON.stringify({ path: spec, ...opts }) }),
  removeFolder: (folderId, removeBooks = true) => httpJson(`/api/folders/${encodeURIComponent(folderId)}?removeBooks=${removeBooks}`, { method: 'DELETE' }),
  renameFolder: async () => webBridge.getState(),
  setFolderEnabled: async () => webBridge.getState(),
  syncFolder: (folderId = null) => httpJson('/api/folders/sync', { method: 'POST', body: JSON.stringify({ folderId }) }),
  openBookToc: (bookId) => httpJson(`/api/books/${encodeURIComponent(bookId)}/toc`),
  readChapter: (bookId, chapterIndex = 0) => httpJson(`/api/books/${encodeURIComponent(bookId)}/chapter/${chapterIndex}`),
  searchBook: (bookId, query) => httpJson(`/api/books/${encodeURIComponent(bookId)}/search?q=${encodeURIComponent(query)}`),
  updateProgress: (bookId, progress) => httpJson('/api/progress', { method: 'POST', body: JSON.stringify({ bookId, ...progress }) }),
  setLoved: (bookIds, loved = true) => httpJson('/api/loved', { method: 'POST', body: JSON.stringify({ bookIds, loved }) }),
  setFinished: (bookIds, finished = true) => httpJson('/api/finished', { method: 'POST', body: JSON.stringify({ bookIds, finished }) }),
  addBookmark: (bookId, bm) => httpJson('/api/bookmarks', { method: 'POST', body: JSON.stringify({ bookId, ...bm }) }),
  removeBookmark: (bookId, bmId) => httpJson(`/api/bookmarks/${encodeURIComponent(bookId)}/${encodeURIComponent(bmId)}`, { method: 'DELETE' }),
  addHighlight: (bookId, hl) => httpJson('/api/highlights', { method: 'POST', body: JSON.stringify({ bookId, ...hl }) }),
  removeHighlight: (bookId, hlId) => httpJson(`/api/highlights/${encodeURIComponent(bookId)}/${encodeURIComponent(hlId)}`, { method: 'DELETE' }),
  createShelf: (data) => httpJson('/api/shelves', { method: 'POST', body: JSON.stringify(data) }),
  updateShelf: (shelfId, patch) => httpJson(`/api/shelves/${encodeURIComponent(shelfId)}`, { method: 'PATCH', body: JSON.stringify(patch) }),
  deleteShelf: (shelfId) => httpJson(`/api/shelves/${encodeURIComponent(shelfId)}`, { method: 'DELETE' }),
  getCalibreStatus: () => httpJson('/api/calibre/status'),
  convertFormat: (opts) => httpJson('/api/calibre/convert', { method: 'POST', body: JSON.stringify(opts) }),
  searchOpenLibrary: (query) => httpJson('/api/calibre/openlibrary', { method: 'POST', body: JSON.stringify(query) }),
  generateAiReadingList: (payload) => httpJson('/api/ai/reading-list', { method: 'POST', body: JSON.stringify(payload) }),
  discoverMediaServers: async () => ({ ok: true, servers: [] }),
  connectMediaServer: (input) => httpJson('/api/folders', { method: 'POST', body: JSON.stringify({ path: input.url || input.endpoint, label: input.name, kind: 'media-service' }) }),
  speakText: async () => ({ ok: false, fallbackBrowserTts: true }),
  stopSpeaking: async () => ({ ok: true }),
  copyText: async (text) => {
    if (navigator.clipboard) await navigator.clipboard.writeText(String(text || ''));
    return { ok: true };
  },
  openExternal: async (url) => {
    window.open(url, '_blank', 'noopener');
    return { ok: true };
  },
  revealInFolder: async () => ({ ok: false }),
  deleteBooksFromDisk: (bookIds) => httpJson('/api/books/delete', { method: 'POST', body: JSON.stringify({ bookIds }) }),
  listSmartSpeakers: (opts = {}) => httpJson(`/api/smart-speakers?scan=${opts.scanLan ? '1' : '0'}`),
  setSmartSpeakerVolume: (payload = {}) => httpJson('/api/smart-speakers/volume', { method: 'POST', body: JSON.stringify(payload) }),
  onStateUpdated: () => () => {},
};

export const api = (typeof window !== 'undefined' && window.robosEreader) ? window.robosEreader : webBridge;
