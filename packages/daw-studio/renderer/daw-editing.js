'use strict';

/**
 * RobOS DAW Studio — Non-Destructive Multi-Track & Multi-Take Editing Engine
 *
 * Pure state/DSP editing primitives shared between Renderer (`window.DawEditing`)
 * and Node.js test suite (`module.exports`).
 *
 * Supports:
 *   - Multi-selection with Click, Ctrl/Cmd+Click, and Shift+Click range selection
 *     (for both Studio Tracks and Timeline Takes/Clips, preserving multi-mic phase alignment)
 *   - Undo / Redo snapshot history stack (Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z)
 *   - Pre-FX Track Input Gain (`track.gainDb`, -24..+24 dB) & Auto-Normalize
 *   - Per-Take Clip Gain (`clip.gainDb`), Fade-In/Out, Mute, Split (`S` / `Ctrl+B`),
 *     Left/Right Edge Trim (`offsetSec` / `durationSec`), Drag Move, Copy/Cut/Paste/Duplicate
 *   - Track Reorder, Duplicate (with or without takes), Color, Phase Invert, Batch Arm/Mute/Solo
 */

(function initDawEditing(root, factory) {
  if (typeof module !== 'undefined' && module.exports) {
    module.exports = factory();
  } else {
    root.DawEditing = factory();
  }
})(typeof window !== 'undefined' ? window : globalThis, function createDawEditing() {
  const STUDIO_COLORS = [
    '#ef4444', // Kick Red
    '#f97316', // Snare Orange
    '#eab308', // Tom Gold
    '#22c55e', // Floor Green
    '#06b6d4', // Overhead Cyan
    '#3b82f6', // Room Blue
    '#a855f7', // Guitar Purple
    '#ec4899', // Vocal Magenta
  ];

  function clamp(min, max, val) {
    const n = Number(val);
    if (!Number.isFinite(n)) return min;
    return Math.max(min, Math.min(max, n));
  }

  function cloneDeep(obj) {
    return JSON.parse(JSON.stringify(obj));
  }

  function uid(prefix = 'id') {
    return `${prefix}-${Math.random().toString(36).slice(2, 8)}${Date.now().toString(36).slice(-3)}`;
  }

  function dbToGain(db) {
    const d = Number(db) || 0;
    if (d <= -72) return 0;
    return Math.pow(10, d / 20);
  }

  function gainToDb(gain) {
    const g = Number(gain);
    if (!Number.isFinite(g) || g <= 0.00025) return -Infinity;
    return 20 * Math.log10(g);
  }

  function formatDb(db) {
    if (!Number.isFinite(db) || db <= -70) return '-∞ dB';
    const rounded = Number(db.toFixed(1));
    return `${rounded > 0 ? '+' : ''}${rounded.toFixed(1)} dB`;
  }

  // ─── Undo / Redo History Stack ────────────────────────────────────────────

  class UndoHistoryStack {
    constructor(maxDepth = 50) {
      this.maxDepth = maxDepth;
      this.undoStack = [];
      this.redoStack = [];
    }

    clear() {
      this.undoStack = [];
      this.redoStack = [];
    }

    pushSnapshot(project, label = 'Edit') {
      if (!project) return;
      this.undoStack.push({
        label,
        snapshot: cloneDeep(project),
      });
      if (this.undoStack.length > this.maxDepth) {
        this.undoStack.shift();
      }
      this.redoStack = [];
    }

    canUndo() {
      return this.undoStack.length > 0;
    }

    canRedo() {
      return this.redoStack.length > 0;
    }

    undo(currentProject) {
      if (!this.undoStack.length) return null;
      const prev = this.undoStack.pop();
      if (currentProject) {
        this.redoStack.push({
          label: prev.label,
          snapshot: cloneDeep(currentProject),
        });
      }
      return { project: prev.snapshot, label: prev.label };
    }

    redo(currentProject) {
      if (!this.redoStack.length) return null;
      const next = this.redoStack.pop();
      if (currentProject) {
        this.undoStack.push({
          label: next.label,
          snapshot: cloneDeep(currentProject),
        });
      }
      return { project: next.snapshot, label: next.label };
    }
  }

  // ─── Selection Engines (Click, Ctrl+Click, Shift+Click, Ctrl+A) ───────────

  function applyTrackClickSelection(tracks, selectedTrackIds, anchorTrackId, clickedId, mods = {}) {
    const list = Array.isArray(tracks) ? tracks : [];
    const next = new Set(selectedTrackIds || []);
    const isToggle = Boolean(mods.ctrlKey || mods.metaKey);
    const isRange = Boolean(mods.shiftKey);

    if (isRange && anchorTrackId && list.some(t => t.id === anchorTrackId)) {
      const i1 = list.findIndex(t => t.id === anchorTrackId);
      const i2 = list.findIndex(t => t.id === clickedId);
      if (i1 !== -1 && i2 !== -1) {
        if (!isToggle) next.clear();
        const lo = Math.min(i1, i2);
        const hi = Math.max(i1, i2);
        for (let i = lo; i <= hi; i++) next.add(list[i].id);
        return { selectedTrackIds: next, anchorTrackId };
      }
    }

    if (isToggle) {
      if (next.has(clickedId)) next.delete(clickedId);
      else next.add(clickedId);
      return { selectedTrackIds: next, anchorTrackId: clickedId };
    }

    next.clear();
    next.add(clickedId);
    return { selectedTrackIds: next, anchorTrackId: clickedId };
  }

  function findClipWithTrack(project, clipId) {
    const tracks = project?.tracks || [];
    for (let ti = 0; ti < tracks.length; ti++) {
      const clips = tracks[ti].clips || [];
      for (let ci = 0; ci < clips.length; ci++) {
        if (clips[ci].id === clipId) {
          return { track: tracks[ti], trackIndex: ti, clip: clips[ci], clipIndex: ci };
        }
      }
    }
    return null;
  }

  function applyClipClickSelection(project, selectedClipIds, anchorClipId, clickedClipId, mods = {}) {
    const next = new Set(selectedClipIds || []);
    const isToggle = Boolean(mods.ctrlKey || mods.metaKey);
    const isRange = Boolean(mods.shiftKey);

    if (isRange && anchorClipId) {
      const a = findClipWithTrack(project, anchorClipId);
      const b = findClipWithTrack(project, clickedClipId);
      if (a && b) {
        if (!isToggle) next.clear();
        const minTrack = Math.min(a.trackIndex, b.trackIndex);
        const maxTrack = Math.max(a.trackIndex, b.trackIndex);
        const aStart = Number(a.clip.startSec) || 0;
        const aEnd = aStart + (Number(a.clip.durationSec) || 0);
        const bStart = Number(b.clip.startSec) || 0;
        const bEnd = bStart + (Number(b.clip.durationSec) || 0);
        const minSec = Math.min(aStart, bStart) - 0.01;
        const maxSec = Math.max(aEnd, bEnd) + 0.01;

        for (let ti = minTrack; ti <= maxTrack; ti++) {
          for (const c of (project.tracks[ti]?.clips || [])) {
            const cs = Number(c.startSec) || 0;
            const ce = cs + (Number(c.durationSec) || 0);
            if (ce >= minSec && cs <= maxSec) {
              next.add(c.id);
            }
          }
        }
        return { selectedClipIds: next, anchorClipId };
      }
    }

    if (isToggle) {
      if (next.has(clickedClipId)) next.delete(clickedClipId);
      else next.add(clickedClipId);
      return { selectedClipIds: next, anchorClipId: clickedClipId };
    }

    next.clear();
    next.add(clickedClipId);
    return { selectedClipIds: next, anchorClipId: clickedClipId };
  }

  function selectAllInProject(project) {
    const trackIds = new Set();
    const clipIds = new Set();
    for (const t of (project?.tracks || [])) {
      trackIds.add(t.id);
      for (const c of (t.clips || [])) {
        clipIds.add(c.id);
      }
    }
    return { selectedTrackIds: trackIds, selectedClipIds: clipIds };
  }

  // ─── Clip / Take Non-Destructive Editing ──────────────────────────────────

  function ensureClipSourceMetadata(clip) {
    if (clip.offsetSec === undefined) clip.offsetSec = 0;
    if (clip.gainDb === undefined) clip.gainDb = 0;
    if (clip.fadeInSec === undefined) clip.fadeInSec = 0;
    if (clip.fadeOutSec === undefined) clip.fadeOutSec = 0;
    if (clip.muted === undefined) clip.muted = false;
    const dur = Number(clip.durationSec) || 0;
    if (!clip.sourceDurationSec || clip.sourceDurationSec < clip.offsetSec + dur) {
      clip.sourceDurationSec = Number((clip.offsetSec + dur).toFixed(4));
    }
    if (!Array.isArray(clip.sourcePeaks) && Array.isArray(clip.peaks) && clip.peaks.length) {
      clip.sourcePeaks = [...clip.peaks];
    }
    if (!Array.isArray(clip.sourceTransients) && Array.isArray(clip.transients)) {
      const off = Number(clip.offsetSec) || 0;
      clip.sourceTransients = clip.transients.map(h => ({
        ...h,
        sourceTimeSec: Number(((Number(h.timeSec) || 0) + off).toFixed(4)),
      }));
    }
    return clip;
  }

  function recomputeVisibleClipWindow(clip) {
    ensureClipSourceMetadata(clip);
    const srcDur = Math.max(0.05, Number(clip.sourceDurationSec) || Number(clip.durationSec) || 1);
    const off = clamp(0, srcDur - 0.04, Number(clip.offsetSec) || 0);
    const dur = clamp(0.04, srcDur - off, Number(clip.durationSec) || (srcDur - off));
    clip.offsetSec = Number(off.toFixed(4));
    clip.durationSec = Number(dur.toFixed(4));

    if (Array.isArray(clip.sourcePeaks) && clip.sourcePeaks.length) {
      const totalBins = clip.sourcePeaks.length;
      const i0 = Math.max(0, Math.floor((off / srcDur) * totalBins));
      const i1 = Math.min(totalBins, Math.max(i0 + 1, Math.ceil(((off + dur) / srcDur) * totalBins)));
      clip.peaks = clip.sourcePeaks.slice(i0, i1);
    }

    if (Array.isArray(clip.sourceTransients)) {
      clip.transients = clip.sourceTransients
        .filter(h => h.sourceTimeSec >= off - 0.002 && h.sourceTimeSec <= off + dur + 0.002)
        .map(h => ({
          timeSec: Number(Math.max(0, h.sourceTimeSec - off).toFixed(4)),
          peakDb: h.peakDb,
          velocity: h.velocity,
        }));
    }

    clip.fadeInSec = clamp(0, dur * 0.5, Number(clip.fadeInSec) || 0);
    clip.fadeOutSec = clamp(0, dur * 0.5, Number(clip.fadeOutSec) || 0);
    return clip;
  }

  function splitClipAtTime(clip, splitTimeSec) {
    ensureClipSourceMetadata(clip);
    const start = Number(clip.startSec) || 0;
    const dur = Number(clip.durationSec) || 0;
    const end = start + dur;
    if (splitTimeSec <= start + 0.04 || splitTimeSec >= end - 0.04) {
      return null;
    }

    const leftDur = Number((splitTimeSec - start).toFixed(4));
    const rightDur = Number((end - splitTimeSec).toFixed(4));
    const origOffset = Number(clip.offsetSec) || 0;

    const leftClip = cloneDeep(clip);
    leftClip.durationSec = leftDur;
    leftClip.fadeOutSec = Math.max(leftClip.fadeOutSec || 0, Math.min(0.008, leftDur * 0.2));
    recomputeVisibleClipWindow(leftClip);

    const rightClip = cloneDeep(clip);
    rightClip.id = uid('clip');
    rightClip.name = `${clip.name.replace(/\s+\(Part \d+\)$/i, '')} (Part 2)`;
    rightClip.startSec = Number(splitTimeSec.toFixed(4));
    rightClip.offsetSec = Number((origOffset + leftDur).toFixed(4));
    rightClip.durationSec = rightDur;
    rightClip.fadeInSec = Math.max(0, Math.min(0.008, rightDur * 0.2));
    recomputeVisibleClipWindow(rightClip);

    return [leftClip, rightClip];
  }

  function splitClipsInProject(project, { selectedClipIds, selectedTrackIds, splitTimeSec }) {
    const newClipIds = [];
    let splitCount = 0;
    const hasClipSel = selectedClipIds && selectedClipIds.size > 0;
    const hasTrackSel = selectedTrackIds && selectedTrackIds.size > 0;

    for (const track of (project?.tracks || [])) {
      if (!hasClipSel && hasTrackSel && !selectedTrackIds.has(track.id)) continue;
      const nextClips = [];
      for (const clip of (track.clips || [])) {
        const eligible = hasClipSel ? selectedClipIds.has(clip.id) : true;
        if (!eligible) {
          nextClips.push(clip);
          continue;
        }
        const parts = splitClipAtTime(clip, splitTimeSec);
        if (parts) {
          nextClips.push(parts[0], parts[1]);
          newClipIds.push(parts[1].id);
          splitCount++;
        } else {
          nextClips.push(clip);
        }
      }
      track.clips = nextClips;
    }
    return { splitCount, newClipIds };
  }

  function moveClipsByDelta(project, targetClipIds, deltaSec) {
    if (!targetClipIds || !targetClipIds.size) return 0;
    let minStart = Infinity;
    const matched = [];
    for (const track of (project?.tracks || [])) {
      for (const clip of (track.clips || [])) {
        if (targetClipIds.has(clip.id)) {
          const s = Number(clip.startSec) || 0;
          if (s < minStart) minStart = s;
          matched.push(clip);
        }
      }
    }
    if (!matched.length) return 0;
    // Clamp delta equally across all selected clips so multi-mic drum phase lock never slips at t=0!
    const safeDelta = Math.max(-minStart, Number(deltaSec) || 0);
    for (const clip of matched) {
      clip.startSec = Number(Math.max(0, (Number(clip.startSec) || 0) + safeDelta).toFixed(4));
    }
    return matched.length;
  }

  function isClipCompatibleWithTrack(clip, track) {
    if (!clip || !track) return false;
    const isLyricsClip = clip.mediaKind === 'lyrics' || Boolean(clip.lyricsData?.lines?.length);
    const isLyricsTrack = track.trackKind === 'lyrics' || track.category === 'lyrics';
    if (isLyricsClip || isLyricsTrack) {
      return isLyricsClip === isLyricsTrack;
    }
    const hasVideo = Boolean(clip.videoFile || clip.mediaKind === 'video');
    const hasAudio = Boolean(clip.wavFile || clip.relWav || (Array.isArray(clip.peaks) && clip.peaks.length && !hasVideo));
    const isDedicatedVideoTrack = track.trackKind === 'video' || track.category === 'video';
    if (isDedicatedVideoTrack) {
      return hasVideo;
    }
    if (hasVideo && !hasAudio) {
      return false;
    }
    return true;
  }

  function captureClipDragInitialLocations(project, targetClipIds) {
    const ids = targetClipIds instanceof Set ? targetClipIds : new Set(targetClipIds || []);
    const map = new Map();
    const tracks = project?.tracks || [];
    for (let ti = 0; ti < tracks.length; ti++) {
      const tr = tracks[ti];
      const clips = tr.clips || [];
      for (let ci = 0; ci < clips.length; ci++) {
        const c = clips[ci];
        if (ids.has(c.id)) {
          map.set(c.id, {
            startSec: Number(c.startSec) || 0,
            trackId: tr.id,
            trackIndex: ti,
            clipOrder: ci,
          });
        }
      }
    }
    return map;
  }

  /**
   * Move one or more clips horizontally in time (`deltaSec`) AND/OR vertically across compatible
   * track swimlanes (`hoverTrackId`) relative to `initialLocations`, so dragging back and forth
   * across lanes is 100% deterministic, phase-locked, and non-destructive.
   */
  function moveClipsAcrossTracks(
    project,
    initialLocations,
    targetClipIds,
    deltaSec = 0,
    {
      anchorClipId = null,
      hoverTrackId = null,
    } = {}
  ) {
    const ids = targetClipIds instanceof Set ? targetClipIds : new Set(targetClipIds || []);
    const tracks = project?.tracks || [];
    if (!ids.size || !tracks.length || !(initialLocations instanceof Map) || !initialLocations.size) {
      return { movedCount: 0, trackChanged: false, destinationTrackIds: new Set(), anchorDestTrackId: null };
    }

    const trackById = new Map(tracks.map(t => [t.id, t]));
    const clipObjById = new Map();

    // 1. Collect target clip objects and temporarily detach them so we can place them deterministically
    for (const tr of tracks) {
      if (!Array.isArray(tr.clips) || !tr.clips.length) continue;
      const kept = [];
      for (const c of tr.clips) {
        if (ids.has(c.id) && initialLocations.has(c.id)) {
          c.startSec = initialLocations.get(c.id).startSec;
          clipObjById.set(c.id, c);
        } else {
          kept.push(c);
        }
      }
      tr.clips = kept;
    }

    if (!clipObjById.size) {
      return { movedCount: 0, trackChanged: false, destinationTrackIds: new Set(), anchorDestTrackId: null };
    }

    // 2. Restore each clip to its original track first (sorted by initial clipOrder)
    const orderedIds = [...clipObjById.keys()].sort((a, b) => {
      const la = initialLocations.get(a);
      const lb = initialLocations.get(b);
      if (la.trackIndex !== lb.trackIndex) return la.trackIndex - lb.trackIndex;
      return (la.clipOrder || 0) - (lb.clipOrder || 0);
    });
    for (const id of orderedIds) {
      const loc = initialLocations.get(id);
      const origTrack = trackById.get(loc.trackId) || tracks[clamp(0, tracks.length - 1, loc.trackIndex || 0)];
      if (origTrack) {
        if (!Array.isArray(origTrack.clips)) origTrack.clips = [];
        origTrack.clips.push(clipObjById.get(id));
      }
    }

    // 3. Apply phase-locked horizontal delta across all moved clips
    moveClipsByDelta(project, ids, deltaSec);

    // 4. Resolve vertical swimlane transfer onto compatible tracks
    const effectiveAnchorId = (anchorClipId && clipObjById.has(anchorClipId)) ? anchorClipId : orderedIds[0];
    const anchorClip = clipObjById.get(effectiveAnchorId);
    const anchorOrigLoc = initialLocations.get(effectiveAnchorId);
    const origAnchorTrackId = anchorOrigLoc?.trackId || null;

    let trackChanged = false;
    let incompatibleHover = false;
    const destinationTrackIds = new Set();
    let anchorDestTrackId = origAnchorTrackId;

    if (hoverTrackId && hoverTrackId !== origAnchorTrackId && anchorClip) {
      const hoveredTrack = trackById.get(hoverTrackId);
      if (hoveredTrack && !isClipCompatibleWithTrack(anchorClip, hoveredTrack)) {
        incompatibleHover = true;
      } else if (hoveredTrack) {
        const compatTracks = tracks.filter(t => isClipCompatibleWithTrack(anchorClip, t));
        const origCompatIdx = compatTracks.findIndex(t => t.id === origAnchorTrackId);
        const hoverCompatIdx = compatTracks.findIndex(t => t.id === hoverTrackId);

        if (origCompatIdx !== -1 && hoverCompatIdx !== -1 && hoverCompatIdx !== origCompatIdx) {
          let minCompatIdx = Infinity;
          let maxCompatIdx = -Infinity;
          const compatIdxByClipId = new Map();

          for (const id of orderedIds) {
            const loc = initialLocations.get(id);
            const cIdx = compatTracks.findIndex(t => t.id === loc.trackId);
            if (cIdx !== -1) {
              compatIdxByClipId.set(id, cIdx);
              if (cIdx < minCompatIdx) minCompatIdx = cIdx;
              if (cIdx > maxCompatIdx) maxCompatIdx = cIdx;
            }
          }

          if (compatIdxByClipId.size > 0) {
            const rawCompatDelta = hoverCompatIdx - origCompatIdx;
            const safeCompatDelta = clamp(
              -minCompatIdx,
              compatTracks.length - 1 - maxCompatIdx,
              rawCompatDelta
            );

            if (safeCompatDelta !== 0) {
              // Detach clips moving across compatible lanes and append to destination swimlanes
              for (const tr of compatTracks) {
                tr.clips = (tr.clips || []).filter(c => !compatIdxByClipId.has(c.id));
              }
              for (const id of orderedIds) {
                if (!compatIdxByClipId.has(id)) continue;
                const destTrack = compatTracks[compatIdxByClipId.get(id) + safeCompatDelta];
                if (!Array.isArray(destTrack.clips)) destTrack.clips = [];
                destTrack.clips.push(clipObjById.get(id));
                destinationTrackIds.add(destTrack.id);
                if (id === effectiveAnchorId) anchorDestTrackId = destTrack.id;
              }
              trackChanged = true;
            }
          }
        }
      }
    }

    if (!trackChanged) {
      for (const id of orderedIds) {
        const loc = initialLocations.get(id);
        if (loc?.trackId) destinationTrackIds.add(loc.trackId);
      }
    }

    return {
      movedCount: clipObjById.size,
      trackChanged,
      incompatibleHover,
      destinationTrackIds,
      anchorDestTrackId,
    };
  }

  const END_TIME_MATCH_TOLERANCE_SEC = 0.15;

  function clipEndSec(clip) {
    return (Number(clip?.startSec) || 0) + (Number(clip?.durationSec) || 0);
  }

  function clipOverlapRatio(a, b) {
    const a0 = Number(a?.startSec) || 0;
    const a1 = clipEndSec(a);
    const b0 = Number(b?.startSec) || 0;
    const b1 = clipEndSec(b);
    const overlap = Math.max(0, Math.min(a1, b1) - Math.max(a0, b0));
    const minDur = Math.max(0.01, Math.min(a1 - a0, b1 - b0));
    return overlap / minDur;
  }

  /**
   * Returns selectedClipIds if non-empty; otherwise collects all clips belonging
   * to selectedTrackIds so keyboard/menu clip actions operate on selected tracks seamlessly.
   */
  function getEffectiveSelectedClipIds(project, selectedClipIds, selectedTrackIds) {
    const explicitClips = selectedClipIds instanceof Set ? selectedClipIds : new Set(selectedClipIds || []);
    if (explicitClips.size > 0) return new Set(explicitClips);
    const selTracks = selectedTrackIds instanceof Set ? selectedTrackIds : new Set(selectedTrackIds || []);
    const derived = new Set();
    if (selTracks.size > 0) {
      for (const tr of (project?.tracks || [])) {
        if (!selTracks.has(tr.id)) continue;
        for (const c of (tr.clips || [])) derived.add(c.id);
      }
    }
    return derived;
  }

  /**
   * When moving clips on the main timeline, keep any Loop Take Folder (`takeFolderId`)
   * siblings on the same track stacked & phase-aligned with their moved take.
   */
  function expandSameTrackTakeFolders(project, clipIds) {
    const out = new Set(clipIds || []);
    if (!out.size) return out;
    for (const tr of (project?.tracks || [])) {
      const clips = tr.clips || [];
      if (clips.length < 2) continue;
      const folderIds = new Set();
      for (const c of clips) {
        if (out.has(c.id) && c.takeFolderId) {
          folderIds.add(c.takeFolderId);
        }
      }
      if (!folderIds.size) continue;
      for (const c of clips) {
        if (c.takeFolderId && folderIds.has(c.takeFolderId)) {
          out.add(c.id);
        }
      }
    }
    return out;
  }

  /**
   * Resolves all linked clips across selected tracks / selected clips when the user
   * clicks, drags, trims, or right-clicks `anchorClipId` on one of the selected tracks.
   *
   * - mode === 'move' | 'edit': Pro-DAW group move/edit (Logic Pro, Studio One, Cubase, Pro Tools, Ableton):
   *     * When multiple tracks are selected (`inSelectedTrackGroup`), ALL regions across all selected tracks
   *       move/edit together in relative phase lock regardless of whether their start/end positions match!
   *     * When distinct clips are explicitly multi-selected (`inSelectedClipGroup`), all selected clips
   *       move/edit together regardless of start/end positions!
   * - mode === 'right': matches clips on selected tracks with identical ending times (±toleranceSec)
   * - mode === 'left':  matches clips on selected tracks with identical start times (±toleranceSec)
   */
  function resolveLinkedClipsForOperation(
    project,
    {
      selectedTrackIds,
      selectedClipIds,
      anchorClipId,
      mode = 'edit',
      toleranceSec = END_TIME_MATCH_TOLERANCE_SEC,
    } = {}
  ) {
    if (!anchorClipId) {
      return getEffectiveSelectedClipIds(project, selectedClipIds, selectedTrackIds);
    }
    const found = findClipWithTrack(project, anchorClipId);
    if (!found) {
      return getEffectiveSelectedClipIds(project, selectedClipIds, selectedTrackIds);
    }

    const anchorClip = found.clip;
    const anchorTrack = found.track;
    const anchorStart = Number(anchorClip.startSec) || 0;
    const anchorEnd = clipEndSec(anchorClip);

    const selTracks = selectedTrackIds instanceof Set ? selectedTrackIds : new Set(selectedTrackIds || []);
    const selClips = selectedClipIds instanceof Set ? selectedClipIds : new Set(selectedClipIds || []);
    const inSelectedTrackGroup = selTracks.has(anchorTrack.id) && selTracks.size > 1;
    const inSelectedClipGroup = selClips.has(anchorClip.id) && selClips.size > 1;

    if (!inSelectedTrackGroup && !inSelectedClipGroup) {
      const single = new Set([anchorClip.id]);
      return mode === 'move' ? expandSameTrackTakeFolders(project, single) : single;
    }

    if (mode !== 'left' && mode !== 'right') {
      const linked = new Set([anchorClip.id]);
      for (const tr of (project?.tracks || [])) {
        const includeWholeTrack = inSelectedTrackGroup && selTracks.has(tr.id);
        for (const c of (tr.clips || [])) {
          if (includeWholeTrack || (inSelectedClipGroup && selClips.has(c.id))) {
            linked.add(c.id);
          }
        }
      }
      return mode === 'move' ? expandSameTrackTakeFolders(project, linked) : linked;
    }

    // Edge trimming (`mode === 'left' | 'right'`): match co-aligned start or end edges across selected tracks
    const candidates = [];
    for (const tr of (project?.tracks || [])) {
      const trackEligible = inSelectedTrackGroup && selTracks.has(tr.id);
      for (const c of (tr.clips || [])) {
        if (c.id === anchorClip.id) continue;
        if (trackEligible || (inSelectedClipGroup && selClips.has(c.id))) {
          candidates.push(c);
        }
      }
    }

    const linked = new Set([anchorClip.id]);
    for (const c of candidates) {
      const cs = Number(c.startSec) || 0;
      const ce = clipEndSec(c);
      if (mode === 'right') {
        if (Math.abs(ce - anchorEnd) <= toleranceSec) linked.add(c.id);
      } else if (mode === 'left') {
        if (Math.abs(cs - anchorStart) <= toleranceSec) linked.add(c.id);
      }
    }

    // Fallback: if user explicitly Ctrl/Shift+Clicked distinct clips with non-matching edges,
    // still trim all explicitly selected clips relatively.
    if (linked.size === 1 && inSelectedClipGroup && !inSelectedTrackGroup) {
      for (const tr of (project?.tracks || [])) {
        for (const c of (tr.clips || [])) {
          if (selClips.has(c.id)) linked.add(c.id);
        }
      }
    }

    return linked;
  }

  function trimClipEdge(clip, edge, deltaSec) {
    ensureClipSourceMetadata(clip);
    const srcDur = Number(clip.sourceDurationSec) || Number(clip.durationSec) || 1;
    const origStart = Number(clip.startSec) || 0;
    const origOff = Number(clip.offsetSec) || 0;
    const origDur = Number(clip.durationSec) || 0.1;

    if (edge === 'left') {
      const minDelta = Math.max(-origStart, -origOff);
      const maxDelta = origDur - 0.05;
      const d = clamp(minDelta, maxDelta, deltaSec);
      clip.startSec = Number((origStart + d).toFixed(4));
      clip.offsetSec = Number((origOff + d).toFixed(4));
      clip.durationSec = Number((origDur - d).toFixed(4));
    } else if (edge === 'right') {
      const maxDur = srcDur - origOff;
      clip.durationSec = Number(clamp(0.05, maxDur, origDur + deltaSec).toFixed(4));
    }
    recomputeVisibleClipWindow(clip);
    return clip;
  }

  /**
   * Trims all clips in `targetClipIds` non-destructively from `initialClipsMap` snapshots,
   * preserving exact shared end times on right-edge trims and sample-accurate multi-mic
   * phase lock on left-edge trims.
   */
  function trimClipsBatch(
    project,
    initialClipsMap,
    targetClipIds,
    edge,
    deltaSec,
    {
      anchorClipId = null,
      snapBpm = 120,
      snapEnabled = false,
      toleranceSec = END_TIME_MATCH_TOLERANCE_SEC,
      totalSec = null,
      laneWidth = null,
      playheadSec = null,
      timeSelection = null,
      onSnapResult = null,
    } = {}
  ) {
    const ids = targetClipIds instanceof Set ? targetClipIds : new Set(targetClipIds || []);
    if (!ids.size) return 0;

    const entries = [];
    for (const tr of (project?.tracks || [])) {
      for (const clip of (tr.clips || [])) {
        if (!ids.has(clip.id)) continue;
        const initSnap = initialClipsMap instanceof Map ? initialClipsMap.get(clip.id) : initialClipsMap?.[clip.id];
        if (initSnap) {
          Object.assign(clip, cloneDeep(initSnap));
        }
        ensureClipSourceMetadata(clip);
        entries.push({
          clip,
          initStart: Number(clip.startSec) || 0,
          initOff: Number(clip.offsetSec) || 0,
          initDur: Number(clip.durationSec) || 0.1,
          initEnd: clipEndSec(clip),
          initSrcDur: Math.max(0.05, Number(clip.sourceDurationSec) || Number(clip.durationSec) || 1),
        });
      }
    }
    if (!entries.length) return 0;

    const anchorEntry = entries.find(e => e.clip.id === anchorClipId) || entries[0];
    const hasViewportContext = Number(totalSec) > 0 && Number(laneWidth) > 0;
    const tsParts = String(project?.timeSignature || '4/4').split('/');
    const beatsPerBar = Math.max(1, Math.round(Number(tsParts[0]) || 4));

    if (edge === 'right') {
      let desiredEnd = anchorEntry.initEnd + (Number(deltaSec) || 0);
      if (snapEnabled) {
        if (hasViewportContext) {
          const snapRes = resolveMagneticSnap(desiredEnd, {
            enabled: true,
            project,
            bpm: snapBpm,
            beatsPerBar,
            totalSec,
            laneWidth,
            excludeClipIds: ids,
            playheadSec,
            timeSelection,
            includePlayhead: true,
          });
          desiredEnd = snapRes.timeSec;
          if (typeof onSnapResult === 'function') onSnapResult(snapRes);
        } else {
          desiredEnd = snapTimeToBeatGrid(desiredEnd, snapBpm, true);
        }
      } else if (typeof onSnapResult === 'function') {
        onSnapResult(null);
      }
      const rawDelta = desiredEnd - anchorEntry.initEnd;

      const alignedGroup = entries.filter(e => Math.abs(e.initEnd - anchorEntry.initEnd) <= toleranceSec);
      const relativeGroup = entries.filter(e => Math.abs(e.initEnd - anchorEntry.initEnd) > toleranceSec);

      if (alignedGroup.length > 0) {
        let minAllowedEnd = 0.05;
        let maxAllowedEnd = Infinity;
        for (const e of alignedGroup) {
          minAllowedEnd = Math.max(minAllowedEnd, e.initStart + 0.05);
          maxAllowedEnd = Math.min(maxAllowedEnd, e.initStart + (e.initSrcDur - e.initOff));
        }
        const sharedEnd = minAllowedEnd <= maxAllowedEnd
          ? clamp(minAllowedEnd, maxAllowedEnd, desiredEnd)
          : desiredEnd;
        for (const e of alignedGroup) {
          const targetDur = sharedEnd - e.initStart;
          trimClipEdge(e.clip, 'right', targetDur - e.initDur);
        }
      }

      for (const e of relativeGroup) {
        trimClipEdge(e.clip, 'right', rawDelta);
      }
    } else if (edge === 'left') {
      let desiredStart = anchorEntry.initStart + (Number(deltaSec) || 0);
      if (snapEnabled) {
        if (hasViewportContext) {
          const snapRes = resolveMagneticSnap(desiredStart, {
            enabled: true,
            project,
            bpm: snapBpm,
            beatsPerBar,
            totalSec,
            laneWidth,
            excludeClipIds: ids,
            playheadSec,
            timeSelection,
            includePlayhead: true,
          });
          desiredStart = snapRes.timeSec;
          if (typeof onSnapResult === 'function') onSnapResult(snapRes);
        } else {
          desiredStart = snapTimeToBeatGrid(desiredStart, snapBpm, true);
        }
      } else if (typeof onSnapResult === 'function') {
        onSnapResult(null);
      }
      const rawDelta = desiredStart - anchorEntry.initStart;

      const alignedGroup = entries.filter(e => Math.abs(e.initStart - anchorEntry.initStart) <= toleranceSec);
      const relativeGroup = entries.filter(e => Math.abs(e.initStart - anchorEntry.initStart) > toleranceSec);

      if (alignedGroup.length > 0) {
        let minDelta = -Infinity;
        let maxDelta = Infinity;
        for (const e of alignedGroup) {
          minDelta = Math.max(minDelta, Math.max(-e.initStart, -e.initOff));
          maxDelta = Math.min(maxDelta, e.initDur - 0.05);
        }
        const uniformDelta = minDelta <= maxDelta ? clamp(minDelta, maxDelta, rawDelta) : rawDelta;
        for (const e of alignedGroup) {
          trimClipEdge(e.clip, 'left', uniformDelta);
        }
      }

      for (const e of relativeGroup) {
        trimClipEdge(e.clip, 'left', rawDelta);
      }
    }

    return entries.length;
  }

  function duplicateClipsInProject(project, targetClipIds) {
    if (!targetClipIds || !targetClipIds.size) return [];
    let minStart = Infinity;
    let maxEnd = 0;
    for (const track of (project?.tracks || [])) {
      for (const clip of (track.clips || [])) {
        if (targetClipIds.has(clip.id)) {
          const s = Number(clip.startSec) || 0;
          const e = s + (Number(clip.durationSec) || 0);
          if (s < minStart) minStart = s;
          if (e > maxEnd) maxEnd = e;
        }
      }
    }
    if (!Number.isFinite(minStart)) return [];
    const spanSec = Math.max(0.1, maxEnd - minStart);
    const createdIds = [];

    for (const track of (project?.tracks || [])) {
      const additions = [];
      for (const clip of (track.clips || [])) {
        if (!targetClipIds.has(clip.id)) continue;
        const copy = cloneDeep(clip);
        copy.id = uid('clip');
        copy.startSec = Number(((Number(clip.startSec) || 0) + spanSec).toFixed(4));
        additions.push(copy);
        createdIds.push(copy.id);
      }
      if (additions.length) track.clips.push(...additions);
    }
    return createdIds;
  }

  function copyClipsFromProject(project, targetClipIds) {
    if (!targetClipIds || !targetClipIds.size) return null;
    const entries = [];
    let minStart = Infinity;
    let baseTrackIdx = Infinity;

    const tracks = project?.tracks || [];
    for (let ti = 0; ti < tracks.length; ti++) {
      for (const clip of (tracks[ti].clips || [])) {
        if (!targetClipIds.has(clip.id)) continue;
        const s = Number(clip.startSec) || 0;
        if (s < minStart) minStart = s;
        if (ti < baseTrackIdx) baseTrackIdx = ti;
        entries.push({
          trackId: tracks[ti].id,
          trackIndex: ti,
          clip: cloneDeep(clip),
        });
      }
    }
    if (!entries.length) return null;
    return {
      minStartSec: minStart,
      baseTrackIdx,
      entries,
    };
  }

  function pasteClipsIntoProject(project, clipboard, pasteAtSec = 0, anchorTrackId = null) {
    if (!clipboard || !Array.isArray(clipboard.entries) || !clipboard.entries.length) return [];
    const tracks = project?.tracks || [];
    if (!tracks.length) return [];

    const anchorIdx = anchorTrackId ? tracks.findIndex(t => t.id === anchorTrackId) : -1;
    const createdIds = [];

    for (const item of clipboard.entries) {
      let destTrack = tracks.find(t => t.id === item.trackId);
      if (clipboard.entries.length === 1 && anchorIdx !== -1) {
        destTrack = tracks[anchorIdx];
      } else if (!destTrack) {
        const relIdx = clamp(0, tracks.length - 1, (anchorIdx !== -1 ? anchorIdx : 0) + (item.trackIndex - clipboard.baseTrackIdx));
        destTrack = tracks[relIdx];
      }
      if (!destTrack) continue;
      if (!Array.isArray(destTrack.clips)) destTrack.clips = [];
      const copy = cloneDeep(item.clip);
      copy.id = uid('clip');
      const relSec = (Number(item.clip.startSec) || 0) - clipboard.minStartSec;
      copy.startSec = Number(Math.max(0, pasteAtSec + relSec).toFixed(4));
      destTrack.clips.push(copy);
      createdIds.push(copy.id);
    }
    return createdIds;
  }

  function deleteClipsFromProject(project, targetClipIds) {
    if (!targetClipIds || !targetClipIds.size) return 0;
    let removed = 0;
    for (const track of (project?.tracks || [])) {
      const before = (track.clips || []).length;
      track.clips = (track.clips || []).filter(c => !targetClipIds.has(c.id));
      removed += before - track.clips.length;
    }
    return removed;
  }

  function normalizeClipGain(clip, targetPeakDb = -3.0) {
    const measuredPeak = Number(clip?.peakDb);
    if (!Number.isFinite(measuredPeak) || measuredPeak <= -80) return 0;
    clip.gainDb = Number(clamp(-24, 36, targetPeakDb - measuredPeak).toFixed(1));
    return clip.gainDb;
  }

  // ─── Track Editing & Track Gain Operations ────────────────────────────────

  function normalizeTrackGain(track, targetPeakDb = -6.0) {
    let maxPeak = -96;
    for (const c of (track?.clips || [])) {
      const pk = Number(c.peakDb);
      if (Number.isFinite(pk) && pk > maxPeak) maxPeak = pk;
    }
    if (maxPeak <= -80) {
      track.gainDb = 0;
      return 0;
    }
    track.gainDb = Number(clamp(-24, 36, targetPeakDb - maxPeak).toFixed(1));
    return track.gainDb;
  }

  function duplicateTracksInProject(project, trackIds, { includeClips = true } = {}) {
    const ids = trackIds instanceof Set ? trackIds : new Set(trackIds || []);
    if (!ids.size) return [];
    const nextTracks = [];
    const createdTrackIds = [];

    for (const track of (project?.tracks || [])) {
      nextTracks.push(track);
      if (!ids.has(track.id)) continue;
      const copy = cloneDeep(track);
      copy.id = uid('trk');
      copy.name = `${track.name} (Copy)`;
      copy.clips = includeClips
        ? (copy.clips || []).map(c => ({ ...c, id: uid('clip') }))
        : [];
      nextTracks.push(copy);
      createdTrackIds.push(copy.id);
    }
    project.tracks = nextTracks;
    return createdTrackIds;
  }

  function deleteTracksFromProject(project, trackIds) {
    const ids = trackIds instanceof Set ? trackIds : new Set(trackIds || []);
    if (!ids.size) return 0;
    const before = (project?.tracks || []).length;
    project.tracks = (project?.tracks || []).filter(t => !ids.has(t.id));
    return before - project.tracks.length;
  }

  function reorderTrackInProject(project, trackId, deltaOrTargetIdx, { isAbsoluteIndex = false } = {}) {
    const tracks = project?.tracks || [];
    const fromIdx = tracks.findIndex(t => t.id === trackId);
    if (fromIdx === -1) return false;
    const toIdx = isAbsoluteIndex
      ? clamp(0, tracks.length - 1, deltaOrTargetIdx)
      : clamp(0, tracks.length - 1, fromIdx + deltaOrTargetIdx);
    if (fromIdx === toIdx) return false;
    const [moved] = tracks.splice(fromIdx, 1);
    tracks.splice(toIdx, 0, moved);
    return true;
  }

  /**
   * Moves one or more selected tracks up (-1) or down (+1) together while preserving
   * relative track order across all selected tracks.
   */
  function reorderTracksBatch(project, trackIds, direction = -1) {
    const tracks = project?.tracks || [];
    const ids = trackIds instanceof Set ? trackIds : new Set(trackIds || []);
    if (!ids.size || tracks.length <= 1) return false;
    let movedAny = false;
    if (direction < 0) {
      for (let i = 1; i < tracks.length; i++) {
        if (ids.has(tracks[i].id) && !ids.has(tracks[i - 1].id)) {
          const tmp = tracks[i - 1];
          tracks[i - 1] = tracks[i];
          tracks[i] = tmp;
          movedAny = true;
        }
      }
    } else if (direction > 0) {
      for (let i = tracks.length - 2; i >= 0; i--) {
        if (ids.has(tracks[i].id) && !ids.has(tracks[i + 1].id)) {
          const tmp = tracks[i + 1];
          tracks[i + 1] = tracks[i];
          tracks[i] = tmp;
          movedAny = true;
        }
      }
    }
    return movedAny;
  }

  /**
   * Gangs continuous numeric mixer parameters (gainDb, volume, pan) across all selected tracks
   * relative to `startValuesMap` so dragging any selected track slider adjusts all selected tracks.
   */
  function adjustTracksNumericBatch(project, startValuesMap, targetTrackIds, prop, delta, min, max, precision = 2) {
    const ids = targetTrackIds instanceof Set ? targetTrackIds : new Set(targetTrackIds || []);
    let changed = 0;
    for (const tr of (project?.tracks || [])) {
      if (!ids.has(tr.id)) continue;
      const base = startValuesMap instanceof Map
        ? (startValuesMap.get(tr.id) ?? (Number(tr[prop]) || 0))
        : (Number(tr[prop]) || 0);
      const val = clamp(min, max, base + (Number(delta) || 0));
      tr[prop] = Number(val.toFixed(precision));
      changed++;
    }
    return changed;
  }

  function selectAllTracksOnly(project) {
    return {
      selectedTrackIds: new Set((project?.tracks || []).map(t => t.id)),
      selectedClipIds: new Set(),
    };
  }

  function selectAllClipsOnly(project) {
    const clipIds = new Set();
    for (const t of (project?.tracks || [])) {
      for (const c of (t.clips || [])) clipIds.add(c.id);
    }
    return {
      selectedTrackIds: new Set(),
      selectedClipIds: clipIds,
    };
  }

  function invertTrackSelection(project, currentSelectedTrackIds) {
    const cur = currentSelectedTrackIds instanceof Set ? currentSelectedTrackIds : new Set(currentSelectedTrackIds || []);
    const next = new Set();
    for (const t of (project?.tracks || [])) {
      if (!cur.has(t.id)) next.add(t.id);
    }
    return next;
  }

  function setTracksPropertyBatch(project, targetTrackIds /* Set | 'all' */, prop, value) {
    let changed = 0;
    const isAll = targetTrackIds === 'all';
    const ids = isAll ? null : (targetTrackIds instanceof Set ? targetTrackIds : new Set(targetTrackIds || []));
    for (const t of (project?.tracks || [])) {
      if (!isAll && !ids.has(t.id)) continue;
      if (prop === 'phaseInvert') {
        t.fx = { ...(t.fx || {}), phaseInvert: Boolean(value) };
      } else {
        t[prop] = value;
      }
      changed++;
    }
    return changed;
  }

  function trimClipsToPlayhead(project, targetClipIds, edge /* 'left' | 'right' */, playheadSec, selectedTrackIds = null) {
    const ids = targetClipIds instanceof Set ? targetClipIds : new Set(targetClipIds || []);
    const selTracks = selectedTrackIds instanceof Set ? selectedTrackIds : new Set(selectedTrackIds || []);
    let trimmed = 0;
    for (const tr of (project?.tracks || [])) {
      if (ids.size === 0 && selTracks.size > 0 && !selTracks.has(tr.id)) continue;
      for (const clip of (tr.clips || [])) {
        if (ids.size > 0 && !ids.has(clip.id)) continue;
        const start = Number(clip.startSec) || 0;
        const end = start + (Number(clip.durationSec) || 0);
        if (playheadSec <= start + 0.04 || playheadSec >= end - 0.04) continue;
        if (edge === 'left') {
          trimClipEdge(clip, 'left', playheadSec - start);
        } else {
          trimClipEdge(clip, 'right', playheadSec - end);
        }
        trimmed++;
      }
    }
    return trimmed;
  }

  function snapTimeToBeatGrid(timeSec, bpm = 120, enabled = false, subdivision = 2) {
    const t = Math.max(0, Number(timeSec) || 0);
    if (!enabled) return Number(t.toFixed(4));
    const safeBpm = clamp(30, 300, Number(bpm) || 120);
    const gridSec = (60 / safeBpm) / Math.max(1, subdivision);
    return Number((Math.round(t / gridSec) * gridSec).toFixed(4));
  }

  /**
   * Computes the finest musical grid step (from 1/64th notes up to multi-bar strides)
   * whose visual spacing on the timeline is at least `minSpacingPx` (~28px), so grid
   * ticks and magnetic snap lines scale smoothly with zoom and never crowd or fight the mouse.
   */
  function computeAdaptiveGridStepSec({
    bpm = 120,
    beatsPerBar = 4,
    totalSec = 16,
    laneWidth = 800,
    minSpacingPx = 22,
  } = {}) {
    const safeBpm = clamp(30, 300, Number(bpm) || 120);
    const secPerBeat = 60 / safeBpm;
    const safeBeatsPerBar = Math.max(1, Math.round(Number(beatsPerBar) || 4));
    const secPerBar = secPerBeat * safeBeatsPerBar;
    const pxPerSec = Math.max(1, Number(laneWidth) || 800) / Math.max(0.04, Number(totalSec) || 16);

    const candidates = [
      secPerBeat / 16, // 1/64th note
      secPerBeat / 8,  // 1/32nd note
      secPerBeat / 4,  // 1/16th note
      secPerBeat / 2,  // 1/8th note
      secPerBeat,      // 1/4th beat
      ...(safeBeatsPerBar >= 4 ? [secPerBeat * 2] : []), // half-bar (2 beats)
      secPerBar,
      secPerBar * 2,
      secPerBar * 4,
      secPerBar * 8,
      secPerBar * 16,
      secPerBar * 32,
      secPerBar * 64,
      secPerBar * 128,
      secPerBar * 256,
    ];
    for (let i = 0; i < candidates.length; i++) {
      if (candidates[i] * pxPerSec >= minSpacingPx) {
        return candidates[i];
      }
    }
    return secPerBar * 256;
  }

  /**
   * Human-friendly Magnetic Snap Engine (REAPER / Ableton / Logic style):
   *   - Outside a tight pixel radius (`4.5px` on visible grid lines, `6.5px` on structural anchors),
   *     motion is 100% smooth & continuous at sub-millisecond resolution (zero stair-stepping!).
   *   - Within the magnetic pixel threshold, snaps cleanly to:
   *       1. Session start (`0.000s`), Playhead cursor, Time Selection `From`/`To`, Project Markers,
   *          and other clips' start/end edges (`6.5px` radius).
   *       2. Generated Click Track beat transients when present (`5.5px` radius — true song beat grid!).
   *       3. Zoom-adaptive visible Beat / Bar grid lines (`4.5px` radius, capped at 16% of grid spacing).
   *   - When moving a clip (`clipDurationSec > 0`), checks BOTH the clip's left start edge AND right end
   *     edge against structural anchors so regions butt flush together from either side.
   */
  function resolveMagneticSnap(
    rawTimeSec,
    {
      enabled = false,
      project = null,
      bpm = 120,
      beatsPerBar = 4,
      totalSec = 16,
      laneWidth = 800,
      excludeClipIds = null,
      playheadSec = null,
      timeSelection = null,
      includePlayhead = true,
      clipDurationSec = null,
      anchorMagnetPx = 4.2,
      gridMagnetPx = 3.2,
    } = {}
  ) {
    const raw = Math.max(0, Number(rawTimeSec) || 0);
    if (!enabled) {
      return { timeSec: Number(raw.toFixed(4)), snapped: false, kind: null, guideSec: null };
    }

    const safeWidth = Math.max(40, Number(laneWidth) || 800);
    const safeTotalSec = Math.max(0.05, Number(totalSec) || 16);
    const pxPerSec = safeWidth / safeTotalSec;
    const excluded = excludeClipIds instanceof Set ? excludeClipIds : new Set(excludeClipIds || []);

    const anchorTolSec = anchorMagnetPx > 0 ? Math.max(0.0004, anchorMagnetPx / pxPerSec) : 0;
    const clickBeatTolSec = anchorMagnetPx > 0 ? Math.max(0.0004, Math.min(anchorMagnetPx, 3.8) / pxPerSec) : 0;

    const gridStepSec = computeAdaptiveGridStepSec({
      bpm: project?.bpm || bpm,
      beatsPerBar,
      totalSec: safeTotalSec,
      laneWidth: safeWidth,
    });
    const gridStepPx = gridStepSec * pxPerSec;
    const effectiveGridMagnetPx = gridMagnetPx > 0 ? Math.min(gridMagnetPx, gridStepPx * 0.14) : 0;
    const gridTolSec = effectiveGridMagnetPx > 0 ? Math.max(0.0004, effectiveGridMagnetPx / pxPerSec) : 0;

    // Gather structural anchors once
    const anchors = [{ sec: 0, kind: 'zero', tolSec: anchorTolSec }];
    if (includePlayhead && Number.isFinite(playheadSec) && playheadSec >= 0) {
      anchors.push({ sec: Number(playheadSec), kind: 'playhead', tolSec: anchorTolSec });
    }
    if (timeSelection && Number.isFinite(timeSelection.fromSec) && Number.isFinite(timeSelection.toSec)) {
      if (timeSelection.toSec > timeSelection.fromSec + 0.01) {
        anchors.push({ sec: Number(timeSelection.fromSec), kind: 'selection', tolSec: anchorTolSec });
        anchors.push({ sec: Number(timeSelection.toSec), kind: 'selection', tolSec: anchorTolSec });
      }
    }
    for (const m of (project?.markers || [])) {
      const ms = Number(m?.timeSec);
      if (Number.isFinite(ms) && ms >= 0) {
        anchors.push({ sec: ms, kind: 'marker', tolSec: anchorTolSec });
      }
    }

    const clickTrackSpans = [];
    const searchLo = raw - Math.max(anchorTolSec, gridTolSec) * 2 - 0.5;
    const searchHi = raw + (Number(clipDurationSec) > 0 ? Number(clipDurationSec) : 0) + Math.max(anchorTolSec, gridTolSec) * 2 + 0.5;

    for (const tr of (project?.tracks || [])) {
      const isClickTrack = !tr.muted && (
        tr.profileId === 'click-track' || /click\s*track/i.test(String(tr.name || ''))
      );
      for (const c of (tr.clips || [])) {
        if (!c || excluded.has(c.id)) continue;
        const cs = Number(c.startSec) || 0;
        const ce = clipEndSec(c);
        const isCountInClip = c.mediaKind === 'count-in' || Boolean(c.countInOnly);
        if (!isClickTrack || isCountInClip) {
          if (Math.abs(cs - raw) <= searchHi - raw + 1 || (clipDurationSec > 0 && Math.abs(cs - (raw + clipDurationSec)) <= anchorTolSec * 2)) {
            anchors.push({ sec: cs, kind: 'clip-edge', tolSec: anchorTolSec });
          }
          if (ce > cs && (Math.abs(ce - raw) <= searchHi - raw + 1 || (clipDurationSec > 0 && Math.abs(ce - (raw + clipDurationSec)) <= anchorTolSec * 2))) {
            anchors.push({ sec: ce, kind: 'clip-edge', tolSec: anchorTolSec });
          }
        }
        if ((isClickTrack || isCountInClip) && !c.muted && !tr.muted) {
          clickTrackSpans.push({ startSec: cs, endSec: ce });
          if (ce >= searchLo && cs <= searchHi && Array.isArray(c.transients)) {
            const cOff = Number(c.offsetSec) || 0;
            for (const hit of c.transients) {
              const rel = Number(hit?.timeSec);
              if (!Number.isFinite(rel)) continue;
              // `clip.transients` store clip-visible-relative `timeSec` (after recomputeVisibleClipWindow)
              const absBeat = cs + rel;
              if (absBeat >= searchLo && absBeat <= searchHi && absBeat <= ce + 0.005) {
                anchors.push({ sec: absBeat, kind: 'click-beat', tolSec: clickBeatTolSec, unusedOffset: cOff });
              }
            }
          }
        }
      }
    }

    const isInsideClickTrack = (sec) => clickTrackSpans.some(sp => sec >= sp.startSec - 0.02 && sec <= sp.endSec + 0.02);

    function findClosestHit(querySec, allowGrid) {
      let best = null;
      for (let i = 0; i < anchors.length; i++) {
        const a = anchors[i];
        const dist = Math.abs(querySec - a.sec);
        if (dist <= a.tolSec) {
          // Slight priority preference for explicit anchors (playhead/clip-edge/marker/zero) over click-beat when virtually tied
          const score = dist * pxPerSec + (a.kind === 'click-beat' ? 0.35 : 0);
          if (!best || score < best.score) {
            best = {
              targetSec: a.sec,
              offsetSec: a.sec - querySec,
              distPx: dist * pxPerSec,
              score,
              kind: a.kind,
            };
          }
        }
      }
      if (best) return best;

      if (allowGrid && !isInsideClickTrack(querySec)) {
        const nearestGrid = Math.round(querySec / gridStepSec) * gridStepSec;
        const dist = Math.abs(querySec - nearestGrid);
        if (dist <= gridTolSec) {
          return {
            targetSec: nearestGrid,
            offsetSec: nearestGrid - querySec,
            distPx: dist * pxPerSec,
            score: dist * pxPerSec + 1.0,
            kind: 'grid',
          };
        }
      }
      return null;
    }

    const startHit = findClosestHit(raw, true);
    let endHit = null;
    const dur = Number(clipDurationSec);
    if (Number.isFinite(dur) && dur > 0.02) {
      // Allow right edge of a dragged region to snap flush against structural anchors (clip edges, playhead, markers)
      endHit = findClosestHit(raw + dur, false);
    }

    let chosen = startHit;
    if (endHit && (!chosen || endHit.score < chosen.score - 0.25)) {
      // Ensure right-edge snap doesn't push clip start below 0
      if (raw + endHit.offsetSec >= -1e-6) {
        chosen = endHit;
      }
    }

    if (!chosen) {
      return { timeSec: Number(raw.toFixed(4)), snapped: false, kind: null, guideSec: null };
    }

    const snappedSec = Math.max(0, raw + chosen.offsetSec);
    return {
      timeSec: Number(snappedSec.toFixed(4)),
      snapped: true,
      kind: chosen.kind,
      guideSec: Number(chosen.targetSec.toFixed(4)),
    };
  }

  // ─── REAPER Tracking, Take Comping, Markers & Fade-to-Cursor Primitives ───

  function addProjectMarker(project, timeSec, name = '') {
    if (!project) return null;
    if (!Array.isArray(project.markers)) project.markers = [];
    const usedNums = new Set(project.markers.map(m => Number(m.num)).filter(n => Number.isFinite(n) && n >= 1));
    let num = 1;
    while (usedNums.has(num)) num++;
    const cleanSec = Number(Math.max(0, Number(timeSec) || 0).toFixed(4));
    const marker = {
      id: uid('mkr'),
      num,
      name: String(name || '').trim() || `M${num}`,
      timeSec: cleanSec,
    };
    project.markers.push(marker);
    project.markers.sort((a, b) => (Number(a.timeSec) || 0) - (Number(b.timeSec) || 0));
    return marker;
  }

  function jumpToProjectMarkerByNumber(project, num) {
    const markers = Array.isArray(project?.markers) ? project.markers : [];
    const target = markers.find(m => Number(m.num) === Number(num)) || markers[Number(num) - 1];
    return target ? Number(target.timeSec) || 0 : null;
  }

  function getProjectEndSec(project) {
    let maxEnd = 0;
    for (const tr of (project?.tracks || [])) {
      for (const c of (tr.clips || [])) {
        const end = clipEndSec(c);
        if (end > maxEnd) maxEnd = end;
      }
    }
    return Number(maxEnd.toFixed(4));
  }

  function findAdjacentTimelinePoint(project, currentSec, direction = 1) {
    const cur = Number(currentSec) || 0;
    const rawPoints = [0];
    for (const m of (project?.markers || [])) {
      rawPoints.push(Number(m.timeSec) || 0);
    }
    for (const tr of (project?.tracks || [])) {
      for (const c of (tr.clips || [])) {
        rawPoints.push(Number(c.startSec) || 0);
        rawPoints.push(clipEndSec(c));
      }
    }
    rawPoints.sort((a, b) => a - b);
    const points = [];
    for (const p of rawPoints) {
      if (!points.length || Math.abs(p - points[points.length - 1]) > 0.004) {
        points.push(Number(p.toFixed(4)));
      }
    }
    if (direction > 0) {
      for (const p of points) {
        if (p > cur + 0.005) return p;
      }
      return points.length ? points[points.length - 1] : cur;
    } else {
      for (let i = points.length - 1; i >= 0; i--) {
        if (points[i] < cur - 0.005) return points[i];
      }
      return 0;
    }
  }

  /**
   * Groups overlapping clips on `track` (>= 40% overlap or shared `takeFolderId`) into ordered
   * Take Clusters for Loop Recording & Comping Take Lanes.
   */
  function getTrackTakeClusters(track) {
    const clips = Array.isArray(track?.clips)
      ? track.clips.filter(c => c && c.mediaKind !== 'lyrics')
      : [];
    if (clips.length < 2) return [];

    const used = new Set();
    const clusters = [];

    for (let i = 0; i < clips.length; i++) {
      const seed = clips[i];
      if (used.has(seed.id)) continue;

      const group = [seed];
      used.add(seed.id);

      let expanded = true;
      while (expanded) {
        expanded = false;
        for (let j = 0; j < clips.length; j++) {
          const cand = clips[j];
          if (used.has(cand.id)) continue;
          const sameFolder = Boolean(seed.takeFolderId && cand.takeFolderId === seed.takeFolderId);
          const overlapsMember = group.some(member => clipOverlapRatio(member, cand) >= 0.4);
          if (sameFolder || overlapsMember) {
            group.push(cand);
            used.add(cand.id);
            expanded = true;
          }
        }
      }

      if (group.length >= 2) {
        group.sort((a, b) => {
          const pa = Number(a.takePassNumber) || 0;
          const pb = Number(b.takePassNumber) || 0;
          if (pa && pb && pa !== pb) return pa - pb;
          return clips.indexOf(a) - clips.indexOf(b);
        });
        let minStart = Infinity;
        let maxEnd = 0;
        for (const c of group) {
          const cs = Number(c.startSec) || 0;
          const ce = clipEndSec(c);
          if (cs < minStart) minStart = cs;
          if (ce > maxEnd) maxEnd = ce;
        }
        const activeTakes = group.filter(c => !c.muted);
        const activeIndex = group.findIndex(c => !c.muted);
        clusters.push({
          clusterId: group.find(c => c.takeFolderId)?.takeFolderId || `cluster-${group[0].id}`,
          startSec: Number.isFinite(minStart) ? minStart : 0,
          endSec: maxEnd,
          takes: group,
          activeTakes,
          activeIndex,
          totalTakes: group.length,
        });
      }
    }

    clusters.sort((a, b) => a.startSec - b.startSec);
    return clusters;
  }

  function findOverlappingTakeClusterOnTrack(track, playheadSec = 0) {
    const clusters = getTrackTakeClusters(track);
    if (!clusters.length) return [];
    const atCursor = clusters.find(cl => playheadSec >= cl.startSec - 0.02 && playheadSec <= cl.endSec + 0.02);
    return (atCursor || clusters[0]).takes;
  }

  /**
   * Slices a continuous multi-pass Loop Recording (`[loopStartSec, loopEndSec]`) across all
   * simultaneously armed audio + video tracks into phase-locked `Take 1 .. Take N` clips.
   *
   * - Automatically discards tiny post-wrap Spacebar reaction stubs (`< minTrailingPassSec`)
   *   when at least one full loop pass was completed.
   * - Mutes older overlapping takes in the same loop range and keeps the latest valid pass active (`muted: false`).
   * - Assigns shared `takeBatchId` per pass so multi-mic drums & video switch takes in phase lock!
   */
  function sliceLoopRecordingIntoTakes(
    project,
    {
      recordedClips = [],
      recordedVideoClips = [],
      loopStartSec = 0,
      loopEndSec = 0,
      minTrailingPassSec = null,
    } = {}
  ) {
    const lStart = Math.max(0, Number(loopStartSec) || 0);
    const lEnd = Number(loopEndSec) || 0;
    const loopSpan = Number((lEnd - lStart).toFixed(4));
    if (!project || !Array.isArray(project.tracks) || loopSpan < 0.2) {
      return { sliced: false, passCount: 0, activePassNumber: 0, activeClipIds: [], trackIdsWithMultipleTakes: [] };
    }

    const byClipId = new Map();
    for (const item of [...(recordedClips || []), ...(recordedVideoClips || [])]) {
      if (item?.trackId && item?.clip?.id && !byClipId.has(item.clip.id)) {
        byClipId.set(item.clip.id, item);
      }
    }
    const items = Array.from(byClipId.values());
    if (!items.length) {
      return { sliced: false, passCount: 0, activePassNumber: 0, activeClipIds: [], trackIdsWithMultipleTakes: [] };
    }

    // Measure continuous capture span across recorded items to build a unified pass schedule
    // so all armed mics & cameras produce the exact same number of phase-locked takes!
    let refSourceDur = 0;
    let refAlignedStart = lStart;
    for (const { clip } of items) {
      const sDur = Math.max(Number(clip.sourceDurationSec) || 0, Number(clip.durationSec) || 0);
      if (sDur > refSourceDur) {
        refSourceDur = sDur;
        refAlignedStart = Number.isFinite(Number(clip.startSec)) ? Number(clip.startSec) : lStart;
      }
    }
    if (refSourceDur <= 0.08) {
      return { sliced: false, passCount: 0, activePassNumber: 0, activeClipIds: [], trackIdsWithMultipleTakes: [] };
    }

    const lateStartSec = clamp(0, loopSpan * 0.45, Math.max(0, refAlignedStart - lStart));
    const passSpecs = [];
    let cursorOff = 0;
    let passIdx = 0;
    while (cursorOff < refSourceDur - 0.05 && passIdx < 128) {
      const passStartSec = passIdx === 0 ? Number((lStart + lateStartSec).toFixed(4)) : lStart;
      const targetPassLen = passIdx === 0 ? Math.max(0.08, loopSpan - lateStartSec) : loopSpan;
      const availDur = refSourceDur - cursorOff;
      const segDur = Number(Math.min(targetPassLen, availDur).toFixed(4));
      if (segDur < 0.08) break;
      passSpecs.push({
        passIdx,
        startSec: passStartSec,
        offsetDeltaSec: Number(cursorOff.toFixed(4)),
        durationSec: segDur,
      });
      cursorOff += targetPassLen;
      passIdx++;
    }

    // Discard tiny accidental reaction tail after wrapping when >= 1 full pass was already recorded
    const minTail = minTrailingPassSec !== null && Number.isFinite(Number(minTrailingPassSec))
      ? Math.max(0.08, Number(minTrailingPassSec))
      : Math.max(0.45, Math.min(1.5, loopSpan * 0.25));
    if (passSpecs.length >= 2) {
      const last = passSpecs[passSpecs.length - 1];
      if (last.durationSec < minTail) {
        passSpecs.pop();
      }
    }
    if (!passSpecs.length) {
      return { sliced: false, passCount: 0, activePassNumber: 0, activeClipIds: [], trackIdsWithMultipleTakes: [] };
    }

    // Prefer the latest pass if it covers >= 60% of the loop (or is the only pass); otherwise keep
    // the partial pass muted in Take Lanes and activate the last completed full pass!
    let activeSpecIdx = passSpecs.length - 1;
    if (passSpecs.length >= 2 && passSpecs[activeSpecIdx].durationSec < loopSpan * 0.60) {
      activeSpecIdx = passSpecs.length - 2;
    }

    const batchPrefix = uid('loopbatch');
    const activeClipIds = [];
    const trackIdsWithMultipleTakes = new Set();
    let maxTakeNumAssigned = 1;
    let existingMutedTotal = 0;

    for (const { trackId, clip: rawClip } of items) {
      const track = project.tracks.find(t => t.id === trackId);
      if (!track || !Array.isArray(track.clips)) continue;
      const rawIdx = track.clips.findIndex(c => c.id === rawClip.id);
      if (rawIdx === -1) continue;

      ensureClipSourceMetadata(rawClip);
      const baseClipOff = Number(rawClip.offsetSec) || 0;
      const baseVidOff = Number(rawClip.videoOffsetSec ?? rawClip.offsetSec) || 0;
      const clipSrcDur = Math.max(Number(rawClip.sourceDurationSec) || 0, Number(rawClip.durationSec) || 0, 0.1);

      // Find any pre-existing takes on this track in the same `[lStart, lEnd]` loop zone
      const probeBox = { startSec: lStart, durationSec: loopSpan };
      let folderId = null;
      let existingMaxTakeNum = 0;
      for (const existing of track.clips) {
        if (existing.id === rawClip.id || existing.mediaKind === 'lyrics') continue;
        if (clipOverlapRatio(existing, probeBox) >= 0.4) {
          existing.muted = true;
          existingMutedTotal++;
          if (!folderId && existing.takeFolderId) folderId = existing.takeFolderId;
          const num = Number(existing.takePassNumber) || 1;
          if (num > existingMaxTakeNum) existingMaxTakeNum = num;
          if (!existing.takePassNumber) {
            existingMaxTakeNum = Math.max(existingMaxTakeNum, 1);
            existing.takePassNumber = existingMaxTakeNum;
          }
        }
      }
      if (!folderId) folderId = uid('takedir');
      for (const existing of track.clips) {
        if (existing.id !== rawClip.id && existing.mediaKind !== 'lyrics' && clipOverlapRatio(existing, probeBox) >= 0.4) {
          existing.takeFolderId = folderId;
        }
      }

      const baseLabel = String(track.name || rawClip.name || 'Track').replace(/\s+Take$/i, '').trim();
      const slicedClips = [];

      for (let p = 0; p < passSpecs.length; p++) {
        const spec = passSpecs[p];
        const sliceOff = baseClipOff + spec.offsetDeltaSec;
        if (sliceOff >= clipSrcDur - 0.04) break;
        const sliceDur = Math.min(spec.durationSec, Math.max(0.05, clipSrcDur - sliceOff));
        const takeNum = existingMaxTakeNum + p + 1;
        if (takeNum > maxTakeNumAssigned) maxTakeNumAssigned = takeNum;

        const passClip = cloneDeep(rawClip);
        passClip.id = p === 0 ? rawClip.id : uid('take');
        passClip.name = `${baseLabel} — Take ${takeNum}`;
        passClip.startSec = spec.startSec;
        passClip.offsetSec = Number(sliceOff.toFixed(4));
        passClip.durationSec = Number(sliceDur.toFixed(4));
        passClip.sourceDurationSec = clipSrcDur;
        if (rawClip.videoFile || rawClip.mediaKind === 'video') {
          passClip.videoOffsetSec = Number((baseVidOff + spec.offsetDeltaSec).toFixed(4));
        }
        passClip.fadeInSec = Number(Math.min(0.008, sliceDur * 0.15).toFixed(4));
        passClip.fadeOutSec = Number(Math.min(0.008, sliceDur * 0.15).toFixed(4));
        passClip.takeFolderId = folderId;
        passClip.takePassNumber = takeNum;
        passClip.takeBatchId = `${batchPrefix}-pass-${p + 1}`;
        passClip.muted = p !== activeSpecIdx;

        recomputeVisibleClipWindow(passClip);
        if (Array.isArray(passClip.peaks) && passClip.peaks.length > 0) {
          let maxLin = 0;
          for (let k = 0; k < passClip.peaks.length; k++) {
            if (passClip.peaks[k] > maxLin) maxLin = passClip.peaks[k];
          }
          passClip.peakDb = maxLin > 0.00002 ? Number((20 * Math.log10(maxLin)).toFixed(1)) : -96;
        }
        slicedClips.push(passClip);
      }

      if (slicedClips.length > 0) {
        if (!slicedClips.some(c => !c.muted)) {
          slicedClips[slicedClips.length - 1].muted = false;
        }
        for (const sc of slicedClips) {
          if (!sc.muted) activeClipIds.push(sc.id);
        }
        track.clips.splice(rawIdx, 1, ...slicedClips);
        if (existingMaxTakeNum + slicedClips.length >= 2) {
          trackIdsWithMultipleTakes.add(track.id);
        }
      }
    }

    const activePassNumber = passSpecs[Math.min(activeSpecIdx, passSpecs.length - 1)]
      ? Math.min(maxTakeNumAssigned, (maxTakeNumAssigned - passSpecs.length) + activeSpecIdx + 1)
      : maxTakeNumAssigned;

    return {
      sliced: passSpecs.length >= 2 || existingMutedTotal > 0,
      passCount: passSpecs.length,
      totalTakesPerTrack: maxTakeNumAssigned,
      activePassNumber,
      activeClipIds,
      trackIdsWithMultipleTakes: Array.from(trackIdsWithMultipleTakes),
    };
  }

  /**
   * Turn a specific take ON or OFF inside its overlapping Take Cluster:
   * - `toggleIndependent: true` (Shift+Click): flips only `clipId.muted` without muting sibling takes (for layering).
   * - `toggleOnClickIfAlreadyActive: true` (clicking the ON/OFF button of an already-ON take when it is the sole active take):
   *   mutes it so you can audition the raw backing track with 0 takes active, then click any take to turn it ON again.
   * - Default radio click: unmutes `clipId` and mutes all competing takes in its cluster (plus linked multi-mic `takeBatchId` siblings!).
   */
  function setActiveTakeInCluster(
    project,
    trackId,
    clipId,
    {
      toggleOnClickIfAlreadyActive = false,
      toggleIndependent = false,
      syncLinkedBatch = true,
    } = {}
  ) {
    const tracks = project?.tracks || [];
    const primaryTrack = tracks.find(t => t.id === trackId);
    if (!primaryTrack) return { changed: false, active: false, affectedTrackIds: [] };
    const primaryClip = (primaryTrack.clips || []).find(c => c.id === clipId);
    if (!primaryClip) return { changed: false, active: false, affectedTrackIds: [] };

    const applyOnTrackClip = (tr, targetClip, desiredMutedState, isExclusive) => {
      const clusters = getTrackTakeClusters(tr);
      const clusterObj = clusters.find(cl => cl.takes.some(c => c.id === targetClip.id));
      const takes = clusterObj ? clusterObj.takes : [targetClip];
      if (!isExclusive) {
        targetClip.muted = desiredMutedState;
      } else {
        for (const c of takes) {
          c.muted = c.id === targetClip.id ? desiredMutedState : true;
        }
      }
    };

    const primaryClusters = getTrackTakeClusters(primaryTrack);
    const pCluster = primaryClusters.find(cl => cl.takes.some(c => c.id === clipId));
    const activeCountInCluster = pCluster ? pCluster.activeTakes.length : (primaryClip.muted ? 0 : 1);

    let nextMuted = false;
    let exclusive = !toggleIndependent;
    if (toggleIndependent) {
      nextMuted = !primaryClip.muted;
    } else if (!primaryClip.muted && activeCountInCluster === 1 && toggleOnClickIfAlreadyActive) {
      nextMuted = true;
    } else {
      nextMuted = false;
    }

    const affectedTrackIds = [primaryTrack.id];
    applyOnTrackClip(primaryTrack, primaryClip, nextMuted, exclusive);

    if (syncLinkedBatch && primaryClip.takeBatchId) {
      for (const tr of tracks) {
        if (tr.id === primaryTrack.id) continue;
        const sib = (tr.clips || []).find(c => c.takeBatchId === primaryClip.takeBatchId);
        if (sib) {
          applyOnTrackClip(tr, sib, nextMuted, exclusive);
          affectedTrackIds.push(tr.id);
        }
      }
    }

    return {
      changed: true,
      active: !nextMuted,
      takeName: primaryClip.name || 'Take',
      affectedTrackIds,
    };
  }

  /**
   * Promote/keep `clipId` as the winning take and delete all other competing takes in its cluster.
   */
  function keepOnlyTakeInCluster(project, trackId, clipId, { syncLinkedBatch = true } = {}) {
    const tracks = project?.tracks || [];
    const primaryTrack = tracks.find(t => t.id === trackId);
    if (!primaryTrack) return { removedCount: 0, keptClipIds: [] };
    const primaryClip = (primaryTrack.clips || []).find(c => c.id === clipId);
    if (!primaryClip) return { removedCount: 0, keptClipIds: [] };

    let removedCount = 0;
    const keptClipIds = [];

    const keepOnTrack = (tr, winner) => {
      winner.muted = false;
      keptClipIds.push(winner.id);
      const clusters = getTrackTakeClusters(tr);
      const clusterObj = clusters.find(cl => cl.takes.some(c => c.id === winner.id));
      if (!clusterObj) return;
      const dropIds = new Set(clusterObj.takes.filter(c => c.id !== winner.id).map(c => c.id));
      const before = tr.clips.length;
      tr.clips = tr.clips.filter(c => !dropIds.has(c.id));
      removedCount += before - tr.clips.length;
    };

    keepOnTrack(primaryTrack, primaryClip);

    if (syncLinkedBatch && primaryClip.takeBatchId) {
      for (const tr of tracks) {
        if (tr.id === primaryTrack.id) continue;
        const sib = (tr.clips || []).find(c => c.takeBatchId === primaryClip.takeBatchId);
        if (sib) keepOnTrack(tr, sib);
      }
    }

    return { removedCount, keptClipIds };
  }

  /**
   * Delete one unwanted take from a Take Cluster, automatically activating an adjacent take if
   * the deleted take had been the active audible one.
   */
  function deleteSingleTakeFromCluster(project, trackId, clipId, { syncLinkedBatch = true } = {}) {
    const tracks = project?.tracks || [];
    const primaryTrack = tracks.find(t => t.id === trackId);
    if (!primaryTrack) return { removedCount: 0 };
    const primaryClip = (primaryTrack.clips || []).find(c => c.id === clipId);
    if (!primaryClip) return { removedCount: 0 };

    let removedCount = 0;
    const deleteFromTrack = (tr, victim) => {
      const clusters = getTrackTakeClusters(tr);
      const clusterObj = clusters.find(cl => cl.takes.some(c => c.id === victim.id));
      const wasActive = !victim.muted;
      let fallbackClip = null;
      if (clusterObj && wasActive) {
        const idx = clusterObj.takes.findIndex(c => c.id === victim.id);
        const remaining = clusterObj.takes.filter(c => c.id !== victim.id);
        if (remaining.length > 0 && !remaining.some(c => !c.muted)) {
          fallbackClip = remaining[Math.min(remaining.length - 1, Math.max(0, idx - 1))] || remaining[0];
        }
      }
      const before = tr.clips.length;
      tr.clips = tr.clips.filter(c => c.id !== victim.id);
      removedCount += before - tr.clips.length;
      if (fallbackClip) fallbackClip.muted = false;
    };

    const batchId = primaryClip.takeBatchId;
    deleteFromTrack(primaryTrack, primaryClip);

    if (syncLinkedBatch && batchId) {
      for (const tr of tracks) {
        if (tr.id === primaryTrack.id) continue;
        const sib = (tr.clips || []).find(c => c.takeBatchId === batchId);
        if (sib) deleteFromTrack(tr, sib);
      }
    }

    return { removedCount };
  }

  function cycleOverlappingTake(project, targetTrackIds, playheadSec = 0, direction = 1) {
    const selTracks = targetTrackIds instanceof Set ? targetTrackIds : new Set(targetTrackIds || []);
    const tracks = (project?.tracks || []).filter(t => selTracks.size === 0 || selTracks.has(t.id));
    let switchedTracks = 0;
    const activeClipIds = [];
    let takeNumber = 0;
    let totalTakes = 0;

    for (const tr of tracks) {
      const cluster = findOverlappingTakeClusterOnTrack(tr, playheadSec);
      if (cluster.length < 2) continue;
      const curIdx = cluster.findIndex(c => !c.muted);
      const nextIdx = curIdx === -1
        ? 0
        : (curIdx + (direction >= 0 ? 1 : -1) + cluster.length) % cluster.length;
      cluster.forEach((c, idx) => {
        c.muted = idx !== nextIdx;
      });
      activeClipIds.push(cluster[nextIdx].id);
      takeNumber = nextIdx + 1;
      totalTakes = cluster.length;
      switchedTracks++;
    }

    return { switchedTracks, activeClipIds, takeNumber, totalTakes };
  }

  function cropToActiveTake(project, targetTrackIds, playheadSec = 0) {
    const selTracks = targetTrackIds instanceof Set ? targetTrackIds : new Set(targetTrackIds || []);
    const tracks = (project?.tracks || []).filter(t => selTracks.size === 0 || selTracks.has(t.id));
    let removedCount = 0;

    for (const tr of tracks) {
      const cluster = findOverlappingTakeClusterOnTrack(tr, playheadSec);
      if (cluster.length < 2) continue;
      const activeInCluster = cluster.filter(c => !c.muted);
      if (!activeInCluster.length) continue;
      const removeIds = new Set(cluster.filter(c => c.muted).map(c => c.id));
      if (!removeIds.size) continue;
      const before = tr.clips.length;
      tr.clips = tr.clips.filter(c => !removeIds.has(c.id));
      removedCount += before - tr.clips.length;
    }
    return removedCount;
  }

  function fadeClipsToPlayhead(project, targetClipIds, selectedTrackIds, side /* 'in' | 'out' */, playheadSec) {
    const ids = targetClipIds instanceof Set ? targetClipIds : new Set(targetClipIds || []);
    const selTracks = selectedTrackIds instanceof Set ? selectedTrackIds : new Set(selectedTrackIds || []);
    let updated = 0;
    for (const tr of (project?.tracks || [])) {
      if (ids.size === 0 && selTracks.size > 0 && !selTracks.has(tr.id)) continue;
      for (const clip of (tr.clips || [])) {
        if (ids.size > 0 && !ids.has(clip.id)) continue;
        ensureClipSourceMetadata(clip);
        const start = Number(clip.startSec) || 0;
        const dur = Math.max(0.05, Number(clip.durationSec) || 0.05);
        const end = start + dur;
        if (playheadSec <= start + 0.005 || playheadSec >= end - 0.005) continue;
        if (side === 'in') {
          clip.fadeInSec = Number(clamp(0, dur * 0.95, playheadSec - start).toFixed(4));
        } else {
          clip.fadeOutSec = Number(clamp(0, dur * 0.95, end - playheadSec).toFixed(4));
        }
        updated++;
      }
    }
    return updated;
  }

  function encodeStereoFloat32ToWavBytes(left, right, sampleRate = 48000) {
    const frames = Math.min(left.length, right.length);
    const numChannels = 2;
    const bytesPerSample = 2;
    const dataBytes = frames * numChannels * bytesPerSample;
    const buf = new ArrayBuffer(44 + dataBytes);
    const view = new DataView(buf);
    const writeAscii = (off, str) => {
      for (let i = 0; i < str.length; i++) view.setUint8(off + i, str.charCodeAt(i));
    };
    writeAscii(0, 'RIFF');
    view.setUint32(4, 36 + dataBytes, true);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    view.setUint32(16, 16, true);
    view.setUint16(20, 1, true); // PCM
    view.setUint16(22, numChannels, true);
    view.setUint32(24, sampleRate, true);
    view.setUint32(28, sampleRate * numChannels * bytesPerSample, true);
    view.setUint16(32, numChannels * bytesPerSample, true);
    view.setUint16(34, 16, true);
    writeAscii(36, 'data');
    view.setUint32(40, dataBytes, true);

    let offset = 44;
    for (let i = 0; i < frames; i++) {
      const l = Math.max(-1, Math.min(1, left[i] || 0));
      const r = Math.max(-1, Math.min(1, right[i] || 0));
      view.setInt16(offset, Math.round(l * 32767), true);
      view.setInt16(offset + 2, Math.round(r * 32767), true);
      offset += 4;
    }
    return new Uint8Array(buf);
  }

  return {
    STUDIO_COLORS,
    END_TIME_MATCH_TOLERANCE_SEC,
    clamp,
    cloneDeep,
    uid,
    dbToGain,
    gainToDb,
    formatDb,
    clipEndSec,
    UndoHistoryStack,
    applyTrackClickSelection,
    findClipWithTrack,
    applyClipClickSelection,
    getEffectiveSelectedClipIds,
    resolveLinkedClipsForOperation,
    selectAllInProject,
    selectAllTracksOnly,
    selectAllClipsOnly,
    invertTrackSelection,
    setTracksPropertyBatch,
    adjustTracksNumericBatch,
    ensureClipSourceMetadata,
    recomputeVisibleClipWindow,
    splitClipAtTime,
    splitClipsInProject,
    moveClipsByDelta,
    isClipCompatibleWithTrack,
    captureClipDragInitialLocations,
    moveClipsAcrossTracks,
    trimClipEdge,
    trimClipsBatch,
    trimClipsToPlayhead,
    duplicateClipsInProject,
    copyClipsFromProject,
    pasteClipsIntoProject,
    deleteClipsFromProject,
    normalizeClipGain,
    normalizeTrackGain,
    duplicateTracksInProject,
    deleteTracksFromProject,
    reorderTrackInProject,
    reorderTracksBatch,
    snapTimeToBeatGrid,
    computeAdaptiveGridStepSec,
    resolveMagneticSnap,
    addProjectMarker,
    jumpToProjectMarkerByNumber,
    getProjectEndSec,
    findAdjacentTimelinePoint,
    getTrackTakeClusters,
    findOverlappingTakeClusterOnTrack,
    sliceLoopRecordingIntoTakes,
    setActiveTakeInCluster,
    keepOnlyTakeInCluster,
    deleteSingleTakeFromCluster,
    cycleOverlappingTake,
    cropToActiveTake,
    fadeClipsToPlayhead,
    encodeStereoFloat32ToWavBytes,
  };
});
