import React, { useState, useEffect, useRef } from 'react';
import { Icon } from './Icon.jsx';

function clamp01(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0.65;
  return Math.max(0, Math.min(1, n));
}

export function InlineSpeakerVolume({
  device,
  label = '',
  isAll = false,
  allAverageVolume = 0.65,
  allMuted = false,
  onSetVolume,
  onToggleMute,
  onOpenMixer = null,
  compact = false,
}) {
  const extVol = isAll ? clamp01(allAverageVolume) : clamp01(device?.volume ?? 0.65);
  const muted = isAll ? Boolean(allMuted) : Boolean(device?.muted);
  const [draft, setDraft] = useState(extVol);
  const draggingRef = useRef(false);
  const debounceRef = useRef(null);

  useEffect(() => {
    if (!draggingRef.current) {
      setDraft(extVol);
    }
  }, [extVol, device?.ip, isAll]);

  useEffect(() => () => {
    if (debounceRef.current) clearTimeout(debounceRef.current);
  }, []);

  const targetIp = isAll ? 'all' : device?.ip;
  if (!targetIp) return null;

  const commitSlider = (nextVal, immediate = false) => {
    const v = clamp01(nextVal);
    setDraft(v);
    if (debounceRef.current) clearTimeout(debounceRef.current);
    if (immediate) {
      onSetVolume?.(targetIp, v, v === 0);
    } else {
      debounceRef.current = setTimeout(() => {
        onSetVolume?.(targetIp, v, v === 0);
      }, 110);
    }
  };

  const pct = Math.round((muted ? 0 : draft) * 100);

  return (
    <div
      className="smart-vol-inline"
      style={{
        display: 'inline-flex',
        alignItems: 'center',
        gap: compact ? '5px' : '7px',
        padding: compact ? '3px 7px' : '5px 10px',
        borderRadius: '8px',
        background: 'rgba(255,255,255,0.04)',
        border: '1px solid rgba(255,255,255,0.1)',
      }}
      title={`${isAll ? 'All Smart Speakers' : (device?.name || 'Smart Speaker')} Volume (${pct}%)`}
    >
      {label && (
        <button
          type="button"
          onClick={onOpenMixer || undefined}
          style={{
            background: 'transparent',
            border: 'none',
            color: '#d8cbb8',
            fontSize: '11.5px',
            fontWeight: 600,
            cursor: onOpenMixer ? 'pointer' : 'default',
            padding: 0,
            maxWidth: '105px',
            whiteSpace: 'nowrap',
            overflow: 'hidden',
            textOverflow: 'ellipsis',
          }}
          title={onOpenMixer ? 'Choose room speaker / open volume mixer' : label}
        >
          {label}
        </button>
      )}
      <button
        type="button"
        onClick={() => onToggleMute?.(targetIp, !muted)}
        style={{
          background: 'transparent',
          border: 'none',
          color: muted ? '#f29b97' : '#e8a33d',
          cursor: 'pointer',
          padding: '2px',
          display: 'inline-flex',
          alignItems: 'center',
        }}
        title={muted ? 'Unmute smart speaker' : 'Mute smart speaker'}
      >
        <Icon name={muted || pct === 0 ? 'volumeMute' : 'volume'} size={15} />
      </button>
      {!compact && (
        <button
          type="button"
          onClick={() => commitSlider(draft - 0.05, true)}
          style={{
            background: 'rgba(255,255,255,0.06)',
            border: '1px solid rgba(255,255,255,0.1)',
            color: '#f6efe2',
            borderRadius: '5px',
            width: '20px',
            height: '20px',
            lineHeight: '16px',
            fontSize: '12px',
            cursor: 'pointer',
            padding: 0,
          }}
          title="Decrease volume 5%"
        >
          −
        </button>
      )}
      <input
        type="range"
        min="0"
        max="100"
        step="1"
        value={pct}
        aria-label={`${isAll ? 'All smart speakers' : (device?.name || 'Smart speaker')} volume`}
        style={{ width: compact ? '68px' : '92px', accentColor: '#e8a33d', cursor: 'pointer' }}
        onPointerDown={() => { draggingRef.current = true; }}
        onPointerUp={(e) => {
          draggingRef.current = false;
          commitSlider(Number(e.currentTarget.value) / 100, true);
        }}
        onChange={(e) => commitSlider(Number(e.target.value) / 100, false)}
      />
      {!compact && (
        <button
          type="button"
          onClick={() => commitSlider(draft + 0.05, true)}
          style={{
            background: 'rgba(255,255,255,0.06)',
            border: '1px solid rgba(255,255,255,0.1)',
            color: '#f6efe2',
            borderRadius: '5px',
            width: '20px',
            height: '20px',
            lineHeight: '16px',
            fontSize: '12px',
            cursor: 'pointer',
            padding: 0,
          }}
          title="Increase volume 5%"
        >
          +
        </button>
      )}
      <span style={{ fontSize: '11.5px', fontWeight: 600, minWidth: '32px', textAlign: 'right', color: muted ? '#f29b97' : '#d8cbb8' }}>
        {muted ? 'Mute' : `${pct}%`}
      </span>
      {onOpenMixer && (
        <button
          type="button"
          onClick={onOpenMixer}
          style={{ background: 'transparent', border: 'none', color: '#b5a795', cursor: 'pointer', padding: '2px', display: 'inline-flex' }}
          title="All Smart Speakers Volume Mixer"
        >
          <Icon name="speaker" size={13} />
        </button>
      )}
    </div>
  );
}

export function SmartSpeakerMixerPopover({
  open,
  onClose,
  speakers = [],
  activeIp = '',
  isScanning = false,
  onRefresh,
  onSetVolume,
  onToggleMute,
  onSelectSpeaker = null,
}) {
  const panelRef = useRef(null);

  useEffect(() => {
    if (!open) return undefined;
    const onKey = (e) => { if (e.key === 'Escape') onClose?.(); };
    const onDown = (e) => {
      if (panelRef.current && !panelRef.current.contains(e.target)) {
        if (e.target.closest && e.target.closest('[data-speaker-mixer-toggle]')) return;
        onClose?.();
      }
    };
    window.addEventListener('keydown', onKey);
    window.addEventListener('mousedown', onDown);
    return () => {
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('mousedown', onDown);
    };
  }, [open, onClose]);

  if (!open) return null;

  const avgVol = speakers.length
    ? speakers.reduce((sum, s) => sum + clamp01(s.volume ?? 0.65), 0) / speakers.length
    : 0.65;
  const allMuted = speakers.length > 0 && speakers.every(s => s.muted);

  return (
    <div
      ref={panelRef}
      id="smart-speaker-volume-popover"
      style={{
        position: 'fixed',
        top: '62px',
        right: '20px',
        width: '410px',
        maxWidth: 'calc(100vw - 32px)',
        maxHeight: '76vh',
        overflowY: 'auto',
        zIndex: 1200,
        background: '#221d18',
        border: '1px solid rgba(232, 163, 61, 0.45)',
        borderRadius: '12px',
        padding: '14px 16px',
        boxShadow: '0 20px 50px rgba(0, 0, 0, 0.7)',
        color: '#f6efe2',
      }}
      onClick={(e) => e.stopPropagation()}
    >
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '8px', marginBottom: '12px' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
          <Icon name="volume" size={17} />
          <strong style={{ fontSize: '14px' }}>Smart Speaker Volume</strong>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
          {onRefresh && (
            <button type="button" className="row-btn" disabled={isScanning} onClick={onRefresh}>
              {isScanning ? 'Scanning…' : 'Scan LAN'}
            </button>
          )}
          <button type="button" className="row-btn" onClick={onClose} aria-label="Close speaker volume mixer">✕</button>
        </div>
      </div>

      {speakers.length === 0 ? (
        <div style={{ fontSize: '12.5px', color: '#a89f92', padding: '12px 4px' }}>
          No Smart Speakers discovered yet. Click <strong>Scan LAN</strong> to find Google Cast &amp; ESPHome smart speakers on your network.
        </div>
      ) : (
        <div style={{ display: 'flex', flexDirection: 'column', gap: '9px' }}>
          {speakers.length > 1 && (
            <div style={{
              padding: '9px 10px',
              borderRadius: '9px',
              background: 'rgba(232, 163, 61, 0.11)',
              border: '1px solid rgba(232, 163, 61, 0.34)',
              display: 'flex',
              flexDirection: 'column',
              gap: '6px',
            }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: '12.5px' }}>
                <strong style={{ color: '#e8a33d' }}>All Smart Speakers ({speakers.length})</strong>
                {onSelectSpeaker && (
                  <button
                    type="button"
                    className="row-btn"
                    style={{ fontSize: '11px', padding: '2px 8px' }}
                    onClick={() => onSelectSpeaker('all')}
                  >
                    {activeIp === 'all' ? '● Toolbar Pin' : 'Pin to Reader'}
                  </button>
                )}
              </div>
              <InlineSpeakerVolume
                isAll={true}
                allAverageVolume={avgVol}
                allMuted={allMuted}
                onSetVolume={onSetVolume}
                onToggleMute={onToggleMute}
              />
            </div>
          )}

          {speakers.map((spk) => {
            const isPinned = activeIp === spk.ip;
            return (
              <div
                key={spk.ip}
                style={{
                  padding: '9px 10px',
                  borderRadius: '9px',
                  background: isPinned ? 'rgba(232, 163, 61, 0.09)' : 'rgba(0, 0, 0, 0.24)',
                  border: isPinned ? '1px solid rgba(232, 163, 61, 0.45)' : '1px solid rgba(255, 255, 255, 0.07)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: '6px',
                }}
              >
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '8px' }}>
                  <div style={{ minWidth: 0 }}>
                    <div style={{ fontSize: '13px', fontWeight: 600, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                      {spk.name}
                    </div>
                    <div style={{ fontSize: '11px', color: '#a89f92' }}>
                      {spk.model || 'Smart Speaker'} · <code>{spk.ip}</code>
                    </div>
                  </div>
                  {onSelectSpeaker && (
                    <button
                      type="button"
                      className="row-btn"
                      style={{ fontSize: '11px', padding: '2px 8px', flexShrink: 0 }}
                      onClick={() => onSelectSpeaker(spk.ip)}
                    >
                      {isPinned ? '● Toolbar Pin' : 'Pin to Reader'}
                    </button>
                  )}
                </div>
                <InlineSpeakerVolume
                  device={spk}
                  onSetVolume={onSetVolume}
                  onToggleMute={onToggleMute}
                />
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
