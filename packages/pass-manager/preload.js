'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('api', {
  getVaultStatus:     (opts) => ipcRenderer.invoke('get-vault-status', opts),
  listEntries:        (opts) => ipcRenderer.invoke('list-entries', opts),
  initStore:          (opts) => ipcRenderer.invoke('init-store', opts),
  unlockWithPassword: (opts) => ipcRenderer.invoke('unlock-password', opts),
  unlockWithHardwareKey: (opts) => ipcRenderer.invoke('unlock-hardware-key', opts),
  enrollHardwareKey:  (opts) => ipcRenderer.invoke('enroll-hardware-key', opts),
  loadVault:          (opts) => ipcRenderer.invoke('load-vault', opts),
  getEntry:           (p)    => ipcRenderer.invoke('get-entry', p),
  revealPassword:     (ref)  => ipcRenderer.invoke('reveal-password', ref),
  revealAllPasswords: ()     => ipcRenderer.invoke('reveal-all-passwords'),
  copyField:          (opts) => ipcRenderer.invoke('copy-field', opts),
  openUrl:            (ref)  => ipcRenderer.invoke('open-url', ref),
  windowAction:       (a)    => ipcRenderer.invoke('window-action', a),
  onClipboardCleared: (cb)   => {
    const handler = () => cb();
    ipcRenderer.on('clipboard-cleared', handler);
    return () => ipcRenderer.removeListener('clipboard-cleared', handler);
  },
  copyEntry:          (p)    => ipcRenderer.invoke('copy-entry', p),
  copyText:           (txt)  => ipcRenderer.invoke('copy-text', txt),
  saveEntry:          (opts) => ipcRenderer.invoke('save-entry', opts),
  addEntry:           (opts) => ipcRenderer.invoke('add-entry', opts),
  addMultiline:       (opts) => ipcRenderer.invoke('add-multiline', opts),
  deleteEntry:        (p)    => ipcRenderer.invoke('delete-entry', p),
  renameEntry:        (opts) => ipcRenderer.invoke('rename-entry', opts),
  generatePassword:   (opts) => ipcRenderer.invoke('generate-password', opts),
  generateEntry:      (opts) => ipcRenderer.invoke('generate-entry', opts),
  getDbInfo:          ()     => ipcRenderer.invoke('get-db-info'),
  openUnlockDialog:   ()     => ipcRenderer.invoke('open-unlock-dialog'),
  lockStore:          (opts) => ipcRenderer.invoke('lock-store', opts),
  getLockStatus:      ()     => ipcRenderer.invoke('get-lock-status'),
  chooseKdbxFile:     (opts) => ipcRenderer.invoke('choose-kdbx-file', opts),
  // Quick Import All from another .kdbx
  listImportCandidates: ()   => ipcRenderer.invoke('import-list-candidates'),
  chooseImportSource: ()     => ipcRenderer.invoke('import-choose-source'),
  chooseImportKeyFile: ()    => ipcRenderer.invoke('import-choose-key-file'),
  importDatabase:     (opts) => ipcRenderer.invoke('import-database', opts),
  // RobOS Server sync
  syncGetSettings:    ()     => ipcRenderer.invoke('sync-get-settings'),
  syncSaveSettings:   (opts) => ipcRenderer.invoke('sync-save-settings', opts),
  syncForgetServer:   ()     => ipcRenderer.invoke('sync-forget-server'),
  syncTest:           ()     => ipcRenderer.invoke('sync-test'),
  syncStatus:         ()     => ipcRenderer.invoke('sync-status'),
  syncListRemote:     ()     => ipcRenderer.invoke('sync-list-remote'),
  syncPublish:        (opts) => ipcRenderer.invoke('sync-publish', opts),
  syncLink:           (opts) => ipcRenderer.invoke('sync-link', opts),
  syncUnlink:         ()     => ipcRenderer.invoke('sync-unlink'),
  syncNow:            (opts) => ipcRenderer.invoke('sync-now', opts),
  syncRenameRemote:   (opts) => ipcRenderer.invoke('sync-rename-remote', opts),
  syncDeleteRemote:   (opts) => ipcRenderer.invoke('sync-delete-remote', opts),
  syncRevisions:      (opts) => ipcRenderer.invoke('sync-revisions', opts),
  syncRestoreRevision: (opts) => ipcRenderer.invoke('sync-restore-revision', opts),
  syncDownloadRevision: (opts) => ipcRenderer.invoke('sync-download-revision', opts),
  syncGoogleAccounts: ()     => ipcRenderer.invoke('sync-google-accounts'),
  syncDriveSet:       (opts) => ipcRenderer.invoke('sync-drive-set', opts),
  syncDriveSync:      (opts) => ipcRenderer.invoke('sync-drive-sync', opts),
  syncDriveDisable:   (opts) => ipcRenderer.invoke('sync-drive-disable', opts),
  syncDriveCreateVault: (opts) => ipcRenderer.invoke('sync-drive-create-vault', opts),
  syncDiscardIncoming: (opts) => ipcRenderer.invoke('sync-discard-incoming', opts),
  syncDriveOpen:      (url)  => ipcRenderer.invoke('sync-drive-open', url),
  onSyncStatus:       (cb)   => {
    const handler = (_, data) => cb(data);
    ipcRenderer.on('kdbx:sync-status', handler);
    return () => ipcRenderer.removeListener('kdbx:sync-status', handler);
  },
  autoLockGet:        ()     => ipcRenderer.invoke('autolock-get'),
  autoLockSet:        (opts) => ipcRenderer.invoke('autolock-set', opts),
  onLocked:           (cb)   => {
    const handler = (_, data) => cb(data);
    ipcRenderer.on('kdbx:locked', handler);
    return () => ipcRenderer.removeListener('kdbx:locked', handler);
  },
  onTouchStatus:      (cb)   => {
    const handler = (_, data) => cb(data);
    ipcRenderer.on('kdbx:touch-status', handler);
    return () => ipcRenderer.removeListener('kdbx:touch-status', handler);
  },
});
