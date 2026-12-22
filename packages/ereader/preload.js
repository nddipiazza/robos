'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('robosEreader', {
  isElectron: true,
  getState: () => ipcRenderer.invoke('ereader:get-state'),
  pickLocalFolder: () => ipcRenderer.invoke('ereader:pick-folder'),
  pickBookFiles: () => ipcRenderer.invoke('ereader:pick-files'),
  addFolder: (spec, opts) => ipcRenderer.invoke('ereader:add-folder', spec, opts),
  removeFolder: (folderId, removeBooks) => ipcRenderer.invoke('ereader:remove-folder', folderId, removeBooks),
  renameFolder: (folderId, label) => ipcRenderer.invoke('ereader:rename-folder', folderId, label),
  setFolderEnabled: (folderId, enabled) => ipcRenderer.invoke('ereader:set-folder-enabled', folderId, enabled),
  syncFolder: (folderId) => ipcRenderer.invoke('ereader:sync-folder', folderId),
  openBookToc: (bookId) => ipcRenderer.invoke('ereader:book-toc', bookId),
  readChapter: (bookId, chapterIndex) => ipcRenderer.invoke('ereader:book-chapter', bookId, chapterIndex),
  searchBook: (bookId, query) => ipcRenderer.invoke('ereader:book-search', bookId, query),
  updateProgress: (bookId, progress) => ipcRenderer.invoke('ereader:update-progress', bookId, progress),
  setLoved: (bookIds, loved) => ipcRenderer.invoke('ereader:set-loved', bookIds, loved),
  setFinished: (bookIds, finished) => ipcRenderer.invoke('ereader:set-finished', bookIds, finished),
  addBookmark: (bookId, bm) => ipcRenderer.invoke('ereader:add-bookmark', bookId, bm),
  removeBookmark: (bookId, bmId) => ipcRenderer.invoke('ereader:remove-bookmark', bookId, bmId),
  addHighlight: (bookId, hl) => ipcRenderer.invoke('ereader:add-highlight', bookId, hl),
  removeHighlight: (bookId, hlId) => ipcRenderer.invoke('ereader:remove-highlight', bookId, hlId),
  createShelf: (data) => ipcRenderer.invoke('ereader:create-shelf', data),
  updateShelf: (shelfId, patch) => ipcRenderer.invoke('ereader:update-shelf', shelfId, patch),
  deleteShelf: (shelfId) => ipcRenderer.invoke('ereader:delete-shelf', shelfId),
  getCalibreStatus: () => ipcRenderer.invoke('ereader:calibre-status'),
  convertFormat: (opts) => ipcRenderer.invoke('ereader:calibre-convert', opts),
  searchOpenLibrary: (query) => ipcRenderer.invoke('ereader:openlibrary-search', query),
  generateAiReadingList: (payload) => ipcRenderer.invoke('ereader:ai-reading-list', payload),
  discoverMediaServers: () => ipcRenderer.invoke('ereader:discover-media-servers'),
  connectMediaServer: (input) => ipcRenderer.invoke('ereader:connect-media-server', input),
  speakText: (text) => ipcRenderer.invoke('ereader:speak-text', text),
  stopSpeaking: () => ipcRenderer.invoke('ereader:stop-speaking'),
  copyText: (text) => ipcRenderer.invoke('ereader:copy-text', text),
  openExternal: (url) => ipcRenderer.invoke('ereader:open-external', url),
  revealInFolder: (bookId) => ipcRenderer.invoke('ereader:reveal-in-folder', bookId),
  deleteBooksFromDisk: (bookIds) => ipcRenderer.invoke('ereader:delete-books-from-disk', bookIds),
  listSmartSpeakers: (opts) => ipcRenderer.invoke('ereader:list-smart-speakers', opts || {}),
  setSmartSpeakerVolume: (payload) => ipcRenderer.invoke('ereader:set-smart-speaker-volume', payload || {}),
  onStateUpdated: (cb) => {
    const handler = (_ev, data) => cb(data);
    ipcRenderer.on('ereader:state-updated', handler);
    return () => ipcRenderer.removeListener('ereader:state-updated', handler);
  },
});
