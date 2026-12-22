import React, { useMemo, useState } from 'react';
import { Icon } from './Icon.jsx';

const when = (iso) => {
  if (!iso) return 'Not indexed yet';
  const d = new Date(iso);
  return `Synced ${d.toLocaleDateString()} ${d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}`;
};

const providerLabel = (protocol) => {
  const p = (protocol || '').toLowerCase();
  if (p === 'media-service') return 'RobOS Media Service';
  if (p === 'gdrive') return 'Google Drive';
  if (p === 'onedrive') return 'OneDrive';
  if (p === 'dropbox') return 'Dropbox';
  if (p === 's3') return 'S3';
  return p ? p.toUpperCase() : 'Cloud';
};

const normPath = (p) => String(p || '').replace(/\\/g, '/').replace(/\/+$/, '');

/**
 * Build immediate child subdirectories (and track counts) under `parentPath`
 * for tracks belonging to a server root (`isMediaService = true`) or local folder.
 */
function listChildDirectories(tracks, folderId, parentPath, isMediaService) {
  const prefix = normPath(parentPath);
  if (!prefix || !Array.isArray(tracks) || !tracks.length) return [];
  const childMap = new Map(); // childFullPath -> { name, path, trackCount, hasSubdirs }
  const prefixSlash = prefix + '/';

  for (const t of tracks) {
    if (!t) continue;
    if (isMediaService && t.mediaService?.folderId && t.mediaService.folderId !== folderId) continue;
    const rawFile = isMediaService ? t.mediaService?.remoteFilePath : t.filePath;
    if (!rawFile) continue;
    const cleanFile = normPath(rawFile);
    if (!cleanFile.startsWith(prefixSlash)) continue;
    const rel = cleanFile.slice(prefixSlash.length);
    const slashIdx = rel.indexOf('/');
    if (slashIdx <= 0) continue; // direct audio file in parentPath, not a subfolder
    const childName = rel.slice(0, slashIdx);
    const childFullPath = `${prefix}/${childName}`;
    const afterChild = rel.slice(slashIdx + 1);
    const deeperSlash = afterChild.indexOf('/');
    let entry = childMap.get(childFullPath);
    if (!entry) {
      entry = {
        id: `${isMediaService ? 'msdir' : 'localdir'}:${folderId}:${childFullPath}`,
        name: childName,
        path: childFullPath,
        trackCount: 0,
        hasSubdirs: false,
      };
      childMap.set(childFullPath, entry);
    }
    entry.trackCount += 1;
    if (deeperSlash > 0) entry.hasSubdirs = true;
  }

  return [...childMap.values()].sort((a, b) =>
    a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' })
  );
}

function SubfolderTree({
  tracks,
  folderId,
  parentPath,
  isMediaService,
  activeId,
  onSelect,
  expanded,
  toggleExpand,
  depth = 1,
}) {
  const children = useMemo(
    () => listChildDirectories(tracks, folderId, parentPath, isMediaService),
    [tracks, folderId, parentPath, isMediaService]
  );
  if (!children.length) return null;

  return (
    <div className="server-subfolders">
      {children.map(ch => {
        const isOpen = expanded.has(ch.id);
        const isActive = activeId === ch.id;
        return (
          <div key={ch.id} className="server-subfolder-group">
            <div
              className={`server-folder-row subfolder ${isActive ? 'active' : ''}`}
              style={{ paddingLeft: `${26 + depth * 16}px` }}
              onClick={() => onSelect(ch.id)}
              title={`${ch.path} (${ch.trackCount.toLocaleString()} tracks)`}
            >
              {ch.hasSubdirs ? (
                <button
                  type="button"
                  className={`folder-chevron ${isOpen ? 'open' : ''}`}
                  aria-label={`${isOpen ? 'Collapse' : 'Expand'} ${ch.name}`}
                  onClick={(e) => { e.stopPropagation(); toggleExpand(ch.id); }}
                >
                  <Icon name="chevron" size={12} />
                </button>
              ) : (
                <span className="folder-chevron-spacer" />
              )}
              <Icon name="folder" size={14} />
              <span className="server-folder-name">{ch.name}</span>
              <span className="server-folder-count">
                {ch.trackCount.toLocaleString()} {ch.trackCount === 1 ? 'track' : 'tracks'}
              </span>
            </div>
            {isOpen && ch.hasSubdirs && (
              <SubfolderTree
                tracks={tracks}
                folderId={folderId}
                parentPath={ch.path}
                isMediaService={isMediaService}
                activeId={activeId}
                onSelect={onSelect}
                expanded={expanded}
                toggleExpand={toggleExpand}
                depth={depth + 1}
              />
            )}
          </div>
        );
      })}
    </div>
  );
}

export default function FolderPanel({
  folders,
  tracks = [],
  activeId,
  onSelect,
  onAddLocal,
  onAddCloud,
  onOpenMediaService,
  onRescan,
  onRename,
  onRemove,
  onEnabled,
  busyId,
}) {
  const [confirmId, setConfirmId] = useState(null);
  const [alsoTracks, setAlsoTracks] = useState(true);
  const [editId, setEditId] = useState(null);
  const [editValue, setEditValue] = useState('');
  const [expanded, setExpanded] = useState(() => new Set());

  const toggleExpand = (key) => {
    setExpanded(prev => {
      const next = new Set(prev);
      if (next.has(key)) next.delete(key);
      else next.add(key);
      return next;
    });
  };

  const commitRename = (id) => {
    if (editValue.trim()) onRename(id, editValue);
    setEditId(null);
  };

  const totalRootFolders = folders.reduce(
    (sum, f) => sum + (f.kind === 'media-service' && Array.isArray(f.serverFolders) && f.serverFolders.length > 0 ? f.serverFolders.length : 1),
    0
  );

  // Quick pre-check of whether each server/local root has nested subdirectories
  const rootHasSubdirs = useMemo(() => {
    const flags = new Set();
    if (!Array.isArray(tracks) || !tracks.length) return flags;
    const watchedRoots = [];
    for (const f of folders) {
      if (f.kind === 'media-service' && Array.isArray(f.serverFolders)) {
        for (const sf of f.serverFolders) {
          if (sf?.path) watchedRoots.push({ id: sf.id, prefix: normPath(sf.path) + '/', isMs: true, folderId: f.id });
        }
      } else if (f.kind === 'local' && f.path) {
        watchedRoots.push({ id: `localdir:${f.id}:${normPath(f.path)}`, prefix: normPath(f.path) + '/', isMs: false, folderId: f.id });
      }
    }
    if (!watchedRoots.length) return flags;
    for (const t of tracks) {
      if (flags.size === watchedRoots.length) break;
      for (const r of watchedRoots) {
        if (flags.has(r.id)) continue;
        const fp = normPath(r.isMs ? t?.mediaService?.remoteFilePath : t?.filePath);
        if (fp.startsWith(r.prefix) && fp.slice(r.prefix.length).includes('/')) {
          flags.add(r.id);
        }
      }
    }
    return flags;
  }, [folders, tracks]);

  return (
    <aside className="folder-panel">
      <div className="folder-panel-head">
        <span>Library Folders ({totalRootFolders})</span>
        <div className="folder-head-actions">
          {onOpenMediaService && (
            <button
              className="row-btn"
              style={{ color: '#67e8f9', borderColor: 'rgba(0,188,212,0.55)', fontWeight: 600 }}
              title="Connect to a RobOS Media Server (Music, Albums, MCP)"
              onClick={onOpenMediaService}
            >
              + Media Service
            </button>
          )}
          <button className="row-btn" title="Add a folder from this computer" onClick={onAddLocal}>+ Local</button>
          <button className="row-btn" title="Browse Cloud Storage folders" onClick={onAddCloud}>+ Cloud</button>
          <button className="row-btn" title="Refresh folders marked Keep synced" onClick={() => onRescan(null)} disabled={!folders.length || !!busyId}>Refresh all</button>
        </div>
      </div>

      <div className={`folder-row ${activeId === null ? 'active' : ''}`} onClick={() => onSelect(null)}>
        <Icon name="library" size={15} />
        <div className="folder-text">
          <span className="folder-name">All Library Tracks</span>
          <span className="folder-sub">Combined view across all folders</span>
        </div>
      </div>

      {folders.length === 0 && (
        <p className="folder-empty">No folders linked yet. Add a local folder or link folders in RobOS Data Sources (Google Drive, OneDrive, SFTP, FTP).</p>
      )}

      {folders.map(f => {
        const serverFolders = f.kind === 'media-service' && Array.isArray(f.serverFolders) ? f.serverFolders : [];
        const localTreeKey = f.kind === 'local' && f.path ? `localdir:${f.id}:${normPath(f.path)}` : null;
        const localHasSubs = localTreeKey ? rootHasSubdirs.has(localTreeKey) : false;
        const localOpen = localTreeKey ? expanded.has(localTreeKey) : false;

        return (
          <div key={f.id} className={`folder-item ${activeId === f.id ? 'active' : ''} ${f.available ? '' : 'unavailable'}`}>
            <div className="folder-row" onClick={() => onSelect(f.id)}>
              {localHasSubs && (
                <button
                  type="button"
                  className={`folder-chevron ${localOpen ? 'open' : ''}`}
                  aria-label={`${localOpen ? 'Collapse' : 'Expand'} ${f.label} subfolders`}
                  onClick={(e) => { e.stopPropagation(); toggleExpand(localTreeKey); }}
                >
                  <Icon name="chevron" size={12} />
                </button>
              )}
              <Icon name={f.kind === 'cloud' || f.kind === 'media-service' ? 'cloud' : 'folder'} size={15} />
              <div className="folder-text">
                {editId === f.id ? (
                  <input className="folder-edit" autoFocus value={editValue}
                    onClick={(e) => e.stopPropagation()}
                    onChange={(e) => setEditValue(e.target.value)}
                    onBlur={() => commitRename(f.id)}
                    onKeyDown={(e) => { if (e.key === 'Enter') commitRename(f.id); if (e.key === 'Escape') setEditId(null); }} />
                ) : (
                  <span className="folder-name" onDoubleClick={() => { setEditId(f.id); setEditValue(f.label); }} title="Double-click to rename">
                    {f.label}
                  </span>
                )}
                <span className="folder-sub" title={f.kind === 'cloud' || f.kind === 'media-service' ? `${providerLabel(f.protocol)} · ${f.connectionName || ''} (${f.path})` : f.path}>
                  {f.kind === 'media-service'
                    ? `RobOS Media Service (MCP) · ${f.endpoint || f.path}`
                    : f.kind === 'cloud'
                      ? (f.connectionMissing ? 'Connection removed from Data Sources' : `${providerLabel(f.protocol)} · ${f.connectionName}`)
                      : (f.available ? f.path : `${f.path} (not found)`)}
                </span>
                <span className="folder-sub">
                  <strong>{f.trackCount.toLocaleString()} track{f.trackCount === 1 ? '' : 's'}</strong>
                  {serverFolders.length > 0 && ` across ${serverFolders.length} server folder${serverFolders.length === 1 ? '' : 's'}`}
                  {' · '}{when(f.lastSynced)}
                </span>
              </div>
            </div>

            {serverFolders.length > 0 && (
              <div className="server-folders-list" aria-label={`Folders on ${f.label}`}>
                <div className="server-folders-heading">
                  Folders on server ({serverFolders.length})
                </div>
                {serverFolders.map(sf => {
                  const hasSubs = rootHasSubdirs.has(sf.id);
                  const isOpen = expanded.has(sf.id);
                  const isActive = activeId === sf.id;
                  return (
                    <div key={sf.id} className="server-folder-group">
                      <div
                        className={`server-folder-row ${isActive ? 'active' : ''} ${sf.exists === false ? 'unavailable' : ''}`}
                        onClick={() => onSelect(sf.id)}
                        title={`Browse tracks in ${sf.path}`}
                      >
                        {hasSubs ? (
                          <button
                            type="button"
                            className={`folder-chevron ${isOpen ? 'open' : ''}`}
                            aria-label={`${isOpen ? 'Collapse' : 'Expand'} ${sf.path}`}
                            onClick={(e) => { e.stopPropagation(); toggleExpand(sf.id); }}
                          >
                            <Icon name="chevron" size={12} />
                          </button>
                        ) : (
                          <span className="folder-chevron-spacer" />
                        )}
                        <Icon name="folder" size={14} />
                        <div className="server-folder-meta">
                          <span className="server-folder-name">{sf.label}</span>
                          <span className="server-folder-path">{sf.path}</span>
                        </div>
                        <span className="server-folder-count">
                          {(sf.trackCount || 0).toLocaleString()} {(sf.trackCount || 0) === 1 ? 'track' : 'tracks'}
                        </span>
                      </div>
                      {isOpen && hasSubs && (
                        <SubfolderTree
                          tracks={tracks}
                          folderId={f.id}
                          parentPath={sf.path}
                          isMediaService={true}
                          activeId={activeId}
                          onSelect={onSelect}
                          expanded={expanded}
                          toggleExpand={toggleExpand}
                          depth={1}
                        />
                      )}
                    </div>
                  );
                })}
              </div>
            )}

            {localHasSubs && localOpen && (
              <div className="server-folders-list">
                <SubfolderTree
                  tracks={tracks}
                  folderId={f.id}
                  parentPath={f.path}
                  isMediaService={false}
                  activeId={activeId}
                  onSelect={onSelect}
                  expanded={expanded}
                  toggleExpand={toggleExpand}
                  depth={0}
                />
              </div>
            )}

            <div className="folder-actions">
              <label className="folder-sub" title="Keep this folder synced and check for updates at startup">
                <input type="checkbox" aria-label={`Keep ${f.label} synced`} checked={f.syncEnabled !== false}
                  disabled={!!busyId} onChange={e => onEnabled(f.id, e.target.checked)} /> Keep synced
              </label>
              <button
                className="row-btn"
                style={f.trackCount === 0 && !f.lastSynced ? { color: '#00bcd4', borderColor: 'rgba(0,188,212,0.4)' } : undefined}
                onClick={() => onRescan(f.id)}
                disabled={!!busyId || f.connectionMissing || f.syncEnabled === false}
              >
                {busyId === f.id ? 'Syncing...' : 'Refresh'}
              </button>
              <button className="row-btn row-btn-stop" onClick={() => { setConfirmId(confirmId === f.id ? null : f.id); setAlsoTracks(true); }}>Remove</button>
            </div>
            {f.syncError && <p className="cloud-error" role="status">Could not check for updates: {f.syncError}. Existing tracks are available; refresh to retry.</p>}
            {confirmId === f.id && (
              <div className="folder-confirm">
                <label>
                  <input type="checkbox" checked={alsoTracks} onChange={(e) => setAlsoTracks(e.target.checked)} />
                  Also remove its {f.trackCount.toLocaleString()} track{f.trackCount === 1 ? '' : 's'} from the library{f.kind === 'cloud' ? ' and delete the downloaded copies' : ''}
                </label>
                <div className="folder-confirm-actions">
                  <button className="btn-secondary" onClick={() => setConfirmId(null)}>Cancel</button>
                  <button className="btn-accent" onClick={() => { setConfirmId(null); onRemove(f.id, alsoTracks); }}>Remove folder</button>
                </div>
              </div>
            )}
          </div>
        );
      })}
    </aside>
  );
}
