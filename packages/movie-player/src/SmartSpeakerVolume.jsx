import React, { useState, useEffect, useRef } from 'react';
import { Icon } from './Icon.jsx';

function clamp01(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0.65;
  return Math.max(0, Math.min(1, n));
}

export function LocalMediaVolume({ getMediaEl, onOpenMixer = null, compact = false }) {
  const [vol, setVol] = useState(1);
  const [muted, setMuted] = useState(false);

  useEffect(() => {
    const el = getMediaEl?.();
    if (!el) return undefined;
    const sync = () => {
      setVol(typeof el.volume === 'number' ? el.volume : 1);
      setMuted(Boolean(el.muted));
    };
    sync();
    el.addEventListener('volumechange', sync);
    return () => el.removeEventListener('volumechange', sync);
  });

  const pct = Math.round((muted ? 0 : vol) * 100);

  return (
    <div
      className="smart-vol-inline"
      style={{
        display: 'inline-flex',
        alignItems: 'center',
        gap: compact ? '5px' : '7px',
        padding: compact ? '3px 7px' : '4px 10px',
        borderRadius: '8px',
        background: 'rgba(255,255,255,0.04)',
        border: '1px solid rgba(255,255,255,0.09)',
      }}
      title={`Local Video Volume (${pct}%)`}
    >
      <button
        type="button"
        onClick={() => {
          const el = getMediaEl?.();
          if (el) {
            el.muted = !el.muted;
            setMuted(Boolean(el.muted));
          }
        }}
        style={{
          background: 'transparent',
          border: 'none',
          color: muted ? '#e88a86' : 'var(--accent, #e8a33d)',
          cursor: 'pointer',
          padding: '2px',
          display: 'inline-flex',
        }}
        title={muted ? 'Unmute video' : 'Mute video'}
      >
        <Icon name={muted || pct === 0 ? 'volumeMute' : 'volume'} size={15} />
      </button>
      <input
        type="range"
        min="0"
        max="100"
        step="1"
        value={pct}
        aria-label="Local video volume"
        style={{ width: compact ? '68px' : '84px', accentColor: '#e8a33d', cursor: 'pointer' }}
        onChange={(e) => {
          const next = clamp01(Number(e.target.value) / 100);
          const el = getMediaEl?.();
          if (el) {
            el.volume = next;
            if (next > 0 && el.muted) el.muted = false;
          }
          setVol(next);
          if (next > 0) setMuted(false);
        }}
      />
      <span style={{ fontSize: '11.5px', fontWeight: 600, minWidth: '30px', textAlign: 'right', color: muted ? '#e88a86' : 'var(--text-secondary, #d8cbb8)' }}>
        {muted ? 'Mute' : `${pct}%`}
      </span>
      {onOpenMixer && (
        <button
          type="button"
          onClick={onOpenMixer}
          style={{ background: 'transparent', border: 'none', color: 'var(--text-muted, #9a948c)', cursor: 'pointer', padding: '2px', display: 'inline-flex' }}
          title="Smart Speaker & TV Volume Mixer"
        >
          <Icon name="speaker" size={13} />
        </button>
      )}
    </div>
  );
}

export function InlineSpeakerVolume({
  device,
  label = '',
  isAll = false,
  allAverageVolume = 0.65,
  allMuted = false,
  onSetVolume,
  onStepVolume,
  onToggleMute,
  onOpenMixer = null,
  compact = false,
}) {
  const stepOnly = Boolean(device && device.volumeMode === 'step');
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

  if (stepOnly) {
    return (
      <div
        className="smart-vol-inline"
        style={{
          display: 'inline-flex',
          alignItems: 'center',
          gap: '5px',
          padding: compact ? '2px 6px' : '4px 8px',
          borderRadius: '8px',
          background: 'rgba(255,255,255,0.04)',
          border: '1px solid rgba(255,255,255,0.08)',
        }}
        title={`${device?.name || 'Smart TV'} Volume`}
      >
        {label && <span style={{ fontSize: '11px', color: 'var(--text-muted)', marginRight: '2px' }}>{label}</span>}
        <button
          type="button"
          className="btn-chip"
          style={{ padding: '3px 7px' }}
          onClick={() => onToggleMute?.(targetIp)}
          title={`Mute / Unmute ${device?.name || 'TV'}`}
        >
          <Icon name="volumeMute" size={13} />
        </button>
        <button
          type="button"
          className="btn-chip"
          style={{ padding: '3px 8px', fontWeight: 700 }}
          onClick={() => onStepVolume?.(targetIp, -0.05, 'down')}
          title="Volume Down"
        >
          Vol −
        </button>
        <button
          type="button"
          className="btn-chip"
          style={{ padding: '3px 8px', fontWeight: 700 }}
          onClick={() => onStepVolume?.(targetIp, 0.05, 'up')}
          title="Volume Up"
        >
          Vol +
        </button>
        {onOpenMixer && (
          <button
            type="button"
            className="btn-chip"
            style={{ padding: '3px 7px' }}
            onClick={onOpenMixer}
            title="Smart Speaker & TV Volume Mixer"
          >
            <Icon name="speaker" size={12} />
          </button>
        )}
      </div>
    );
  }

  const pct = Math.round((muted ? 0 : draft) * 100);

  return (
    <div
      className="smart-vol-inline"
      style={{
        display: 'inline-flex',
        alignItems: 'center',
        gap: compact ? '5px' : '7px',
        padding: compact ? '3px 7px' : '4px 10px',
        borderRadius: '8px',
        background: 'rgba(255,255,255,0.04)',
        border: '1px solid rgba(255,255,255,0.09)',
        minWidth: compact ? '156px' : '195px',
      }}
      title={`${isAll ? 'All Speakers' : (device?.name || 'Speaker')} Volume (${pct}%)`}
    >
      {label && (
        <span style={{ fontSize: '11px', color: 'var(--text-muted)', whiteSpace: 'nowrap', maxWidth: '90px', overflow: 'hidden', textOverflow: 'ellipsis' }}>
          {label}
        </span>
      )}
      <button
        type="button"
        onClick={() => onToggleMute?.(targetIp, !muted)}
        style={{
          background: 'transparent',
          border: 'none',
          color: muted ? '#e88a86' : 'var(--accent, #e8a33d)',
          cursor: 'pointer',
          padding: '2px',
          display: 'inline-flex',
          alignItems: 'center',
        }}
        title={muted ? 'Unmute speaker' : 'Mute speaker'}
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
            color: 'var(--text-primary, #f4efe8)',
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
        aria-label={`${isAll ? 'All speakers' : (device?.name || 'Speaker')} volume`}
        style={{ width: compact ? '72px' : '88px', accentColor: '#e8a33d', cursor: 'pointer' }}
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
            color: 'var(--text-primary, #f4efe8)',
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
      <span style={{ fontSize: '11.5px', fontWeight: 600, minWidth: '32px', textAlign: 'right', color: muted ? '#e88a86' : 'var(--text-secondary, #d8cbb8)' }}>
        {muted ? 'Mute' : `${pct}%`}
      </span>
      {onOpenMixer && (
        <button
          type="button"
          onClick={onOpenMixer}
          style={{ background: 'transparent', border: 'none', color: 'var(--text-muted, #9a948c)', cursor: 'pointer', padding: '2px', display: 'inline-flex' }}
          title="Smart Speaker & TV Volume Mixer"
        >
          <Icon name="speaker" size={13} />
        </button>
      )}
    </div>
  );
}

export function SpeakerCardVolumeControl({
  device,
  title = 'Volume Control',
  onSetVolume,
  onStepVolume,
  onToggleMute,
}) {
  if (!device) return null;
  return (
    <div style={{
      margin: '10px 0 12px',
      padding: '8px 10px',
      borderRadius: '8px',
      background: 'rgba(0,0,0,0.24)',
      border: '1px solid rgba(255,255,255,0.07)',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-between',
      gap: '8px',
      flexWrap: 'wrap',
    }}>
      <span style={{ fontSize: '12px', fontWeight: 600, color: 'var(--text-secondary, #c9c3bb)' }}>
        {title}
      </span>
      <InlineSpeakerVolume
        device={device}
        onSetVolume={onSetVolume}
        onStepVolume={onStepVolume}
        onToggleMute={onToggleMute}
      />
    </div>
  );
}

export function SmartSpeakerMixerPopover({
  open,
  onClose,
  speakers = [],
  tvs = [],
  activeIp = '',
  isScanning = false,
  onRefresh,
  onSetVolume,
  onStepVolume,
  onToggleMute,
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

  const continuousSpeakers = speakers.filter(s => s && s.volumeMode !== 'step');
  const avgVol = continuousSpeakers.length
    ? continuousSpeakers.reduce((sum, s) => sum + clamp01(s.volume ?? 0.65), 0) / continuousSpeakers.length
    : 0.65;
  const allMuted = continuousSpeakers.length > 0 && continuousSpeakers.every(s => s.muted);
  const speakerIpSet = new Set(speakers.map(s => s.ip));
  const distinctTvs = tvs.filter(t => t && !speakerIpSet.has(t.ip));

  return (
    <div
      ref={panelRef}
      id="smart-speaker-volume-popover"
      style={{
        position: 'fixed',
        top: '62px',
        right: '20px',
        width: '415px',
        maxWidth: 'calc(100vw - 32px)',
        maxHeight: '78vh',
        overflowY: 'auto',
        zIndex: 1200,
        background: 'var(--bg-card, #221d18)',
        border: '1px solid rgba(232, 163, 61, 0.42)',
        borderRadius: '12px',
        padding: '14px 16px',
        boxShadow: '0 20px 50px rgba(0, 0, 0, 0.68)',
        color: 'var(--text-primary, #f4efe8)',
      }}
      onClick={(e) => e.stopPropagation()}
    >
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: '8px', marginBottom: '12px' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
          <Icon name="volume" size={17} />
          <strong style={{ fontSize: '14px' }}>Smart Speaker &amp; TV Volume</strong>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
          {onRefresh && (
            <button type="button" className="btn-chip" disabled={isScanning} onClick={onRefresh}>
              {isScanning ? 'Scanning…' : 'Refresh'}
            </button>
          )}
          <button type="button" className="btn-chip" onClick={onClose} aria-label="Close speaker volume mixer">✕</button>
        </div>
      </div>

      {speakers.length === 0 && distinctTvs.length === 0 ? (
        <div style={{ fontSize: '12.5px', color: 'var(--text-muted, #9a948c)', padding: '12px 4px' }}>
          No Smart Speakers or TVs discovered yet. Click <strong>Refresh</strong> to scan your local network.
        </div>
      ) : (
        <div style={{ display: 'flex', flexDirection: 'column', gap: '9px' }}>
          {speakers.length > 0 && (
            <div style={{ fontSize: '11.5px', fontWeight: 700, color: 'var(--text-muted)', textTransform: 'uppercase', letterSpacing: '0.04em' }}>
              Smart Speakers ({speakers.length})
            </div>
          )}
          {continuousSpeakers.length > 1 && (
            <div style={{
              padding: '9px 10px',
              borderRadius: '9px',
              background: 'rgba(232, 163, 61, 0.11)',
              border: '1px solid rgba(232, 163, 61, 0.32)',
              display: 'flex',
              flexDirection: 'column',
              gap: '6px',
            }}>
              <strong style={{ fontSize: '12.5px', color: '#e8a33d' }}>All Smart Speakers ({continuousSpeakers.length})</strong>
              <InlineSpeakerVolume
                isAll={true}
                allAverageVolume={avgVol}
                allMuted={allMuted}
                onSetVolume={onSetVolume}
                onStepVolume={onStepVolume}
                onToggleMute={onToggleMute}
              />
            </div>
          )}

          {speakers.map((spk) => (
            <div
              key={spk.ip}
              style={{
                padding: '9px 10px',
                borderRadius: '9px',
                background: activeIp === spk.ip ? 'rgba(232, 163, 61, 0.08)' : 'rgba(0, 0, 0, 0.22)',
                border: activeIp === spk.ip ? '1px solid rgba(232, 163, 61, 0.45)' : '1px solid rgba(255, 255, 255, 0.07)',
                display: 'flex',
                flexDirection: 'column',
                gap: '6px',
              }}
            >
              <div>
                <div style={{ fontSize: '13px', fontWeight: 600 }}>{spk.name}</div>
                <div style={{ fontSize: '11px', color: 'var(--text-muted, #9a948c)' }}>
                  {spk.model || 'Smart Speaker'} · <code>{spk.ip}</code>
                </div>
              </div>
              <InlineSpeakerVolume
                device={spk}
                onSetVolume={onSetVolume}
                onStepVolume={onStepVolume}
                onToggleMute={onToggleMute}
              />
            </div>
          ))}

          {distinctTvs.length > 0 && (
            <>
              <div style={{ fontSize: '11.5px', fontWeight: 700, color: 'var(--text-muted)', textTransform: 'uppercase', letterSpacing: '0.04em', marginTop: '4px' }}>
                Smart TVs ({distinctTvs.length})
              </div>
              {distinctTvs.map((tv) => (
                <div
                  key={`tv-${tv.ip}`}
                  style={{
                    padding: '9px 10px',
                    borderRadius: '9px',
                    background: activeIp === tv.ip ? 'rgba(232, 163, 61, 0.08)' : 'rgba(0, 0, 0, 0.22)',
                    border: activeIp === tv.ip ? '1px solid rgba(232, 163, 61, 0.45)' : '1px solid rgba(255, 255, 255, 0.07)',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: '6px',
                  }}
                >
                  <div>
                    <div style={{ fontSize: '13px', fontWeight: 600 }}>{tv.isDefault ? '★ ' : ''}{tv.name}</div>
                    <div style={{ fontSize: '11px', color: 'var(--text-muted, #9a948c)' }}>
                      {tv.model || tv.platformName || 'Smart TV'} · <code>{tv.ip}</code>
                    </div>
                  </div>
                  <InlineSpeakerVolume
                    device={tv}
                    onSetVolume={onSetVolume}
                    onStepVolume={onStepVolume}
                    onToggleMute={onToggleMute}
                  />
                </div>
              ))}
            </>
          )}
        </div>
      )}
    </div>
  );
}
