#!/usr/bin/env python3
"""Compose & render a 16-bar seamless stereo JRPG battle theme for Fantasy: Light Warriors.

Uses band-limited additive synthesis (warm brass/string lead with vibrato, baroque
arpeggio strings, galloping bass, and synthesized kick/snare/hi-hat percussion) so
there is zero harsh square-wave aliasing, exported as 44.1 kHz stereo 192 kbps MP3.
"""

import math
import subprocess
import sys
import tempfile
import wave
from pathlib import Path
import numpy as np

SR = 44100
BPM = 152.0
SPB = 60.0 / BPM

NOTE_IDX = {
    'C': 0, 'C#': 1, 'Db': 1, 'D': 2, 'D#': 3, 'Eb': 3, 'E': 4, 'F': 5,
    'F#': 6, 'Gb': 6, 'G': 7, 'G#': 8, 'Ab': 8, 'A': 9, 'A#': 10, 'Bb': 10, 'B': 11,
}


def midi_to_hz(note: str) -> float:
    name, octave = note[:-1], int(note[-1])
    m = 12 * (octave + 1) + NOTE_IDX[name]
    return 440.0 * (2.0 ** ((m - 69) / 12.0))


def bandlimited_lead(freq: float, n: int, vibrato_hz: float = 5.4, vibrato_depth: float = 0.0055) -> np.ndarray:
    """Warm band-limited brass/square-hybrid lead with subtle delayed vibrato."""
    t = np.arange(n, dtype=np.float64) / SR
    vib_env = np.clip((t - 0.09) / 0.14, 0.0, 1.0)
    inst_freq = freq * (1.0 + vibrato_depth * vib_env * np.sin(2.0 * np.pi * vibrato_hz * t))
    phase = 2.0 * np.pi * np.cumsum(inst_freq) / SR
    sig = np.zeros(n, dtype=np.float64)
    # Rich odd + soft even harmonics, band-limited below Nyquist * 0.4
    harmonics = [(1, 1.0), (2, 0.34), (3, 0.42), (4, 0.16), (5, 0.22), (6, 0.08), (7, 0.10)]
    for h, amp in harmonics:
        if freq * h < SR * 0.4:
            sig += amp * np.sin(h * phase)
    return sig / 1.9


def bandlimited_strings(freq: float, n: int) -> np.ndarray:
    """Warm detuned string/arp voice."""
    t = np.arange(n, dtype=np.float64) / SR
    sig = np.zeros(n, dtype=np.float64)
    for detune in (0.997, 1.003):
        f = freq * detune
        ph = 2.0 * np.pi * f * t
        for h, amp in ((1, 1.0), (2, 0.45), (3, 0.22), (4, 0.10)):
            if f * h < SR * 0.4:
                sig += amp * np.sin(h * ph)
    return sig / 3.2


def synth_bass(freq: float, n: int) -> np.ndarray:
    """Punchy picked synth-bass with tight harmonic attack."""
    t = np.arange(n, dtype=np.float64) / SR
    ph = 2.0 * np.pi * freq * t
    pluck = np.exp(-t / 0.085)
    sig = (
        1.0 * np.sin(ph)
        + (0.55 + 0.35 * pluck) * np.sin(2.0 * ph)
        + (0.28 * pluck) * np.sin(3.0 * ph)
        + (0.14 * pluck) * np.sin(4.0 * ph)
    )
    return sig / 1.8


def adsr(n: int, atk_s: float = 0.008, dec_s: float = 0.12, sus: float = 0.72, rel_s: float = 0.035) -> np.ndarray:
    env = np.full(n, sus, dtype=np.float64)
    a = min(n, max(1, int(atk_s * SR)))
    d = min(n - a, max(1, int(dec_s * SR)))
    r = min(n, max(1, int(rel_s * SR)))
    env[:a] = np.linspace(0.0, 1.0, a)
    if d > 0:
        env[a:a + d] = np.linspace(1.0, sus, d)
    env[n - r:] *= np.linspace(1.0, 0.0, r)
    return env


def synth_kick(n: int) -> np.ndarray:
    t = np.arange(n, dtype=np.float64) / SR
    f = 145.0 * np.exp(-t / 0.032) + 46.0
    ph = 2.0 * np.pi * np.cumsum(f) / SR
    click = np.exp(-t / 0.005) * np.sin(2.0 * np.pi * 1200.0 * t) * 0.25
    return (np.sin(ph) * np.exp(-t / 0.11) + click)


def synth_snare(n: int, rng: np.random.Generator) -> np.ndarray:
    t = np.arange(n, dtype=np.float64) / SR
    body = np.sin(2.0 * np.pi * (195.0 * np.exp(-t / 0.03) + 125.0) * t) * np.exp(-t / 0.065) * 0.65
    noise = rng.standard_normal(n)
    # Simple 1-pole high-pass + low-pass for crisp snare rattle without harsh hiss
    hp = np.diff(noise, prepend=0.0)
    lp = np.convolve(hp, np.ones(4) / 4.0, mode='same')
    return body + lp * np.exp(-t / 0.095) * 0.42


def synth_hat(n: int, rng: np.random.Generator, open_hat: bool = False) -> np.ndarray:
    t = np.arange(n, dtype=np.float64) / SR
    noise = rng.standard_normal(n)
    hp = np.diff(np.diff(noise, prepend=0.0), prepend=0.0)
    decay = 0.095 if open_hat else 0.028
    return hp * np.exp(-t / decay) * 0.12


# 16-bar heroic JRPG battle progression in A minor / E Phrygian (4 beats per bar = 64 beats)
CHORDS = {
    'Am': ('A2', ['A3', 'C4', 'E4', 'A4']),
    'F':  ('F2', ['F3', 'A3', 'C4', 'F4']),
    'G':  ('G2', ['G3', 'B3', 'D4', 'G4']),
    'E7': ('E2', ['E3', 'G#3', 'B3', 'E4']),
    'Dm': ('D2', ['D3', 'F3', 'A3', 'D4']),
    'C':  ('C2', ['C3', 'E3', 'G3', 'C4']),
    'Em': ('E2', ['E3', 'G3', 'B3', 'E4']),
}

PROGRESSION = [
    # Section A: Urgent heroic riff
    'Am', 'F', 'G', 'E7',
    'Am', 'Dm', 'F', 'E7',
    # Section B: Soaring chorus climb & turnaround
    'F', 'G', 'Am', 'C',
    'Dm', 'Am', 'F', 'E7',
]

# 16 bars x 4 beats = 64 beats
MELODY = [
    # Bar 1-4 (A section phrase 1)
    [('A4', 0.5), ('C5', 0.5), ('E5', 1.0), ('D5', 0.5), ('C5', 0.5), ('B4', 1.0)],
    [('A4', 0.5), ('C5', 0.5), ('F5', 1.5), ('E5', 0.5), ('C5', 1.0)],
    [('D5', 0.5), ('E5', 0.5), ('G5', 1.5), ('F5', 0.5), ('D5', 1.0)],
    [('E5', 1.5), ('D5', 0.5), ('B4', 1.0), ('G#4', 1.0)],
    # Bar 5-8 (A section phrase 2 - higher peak)
    [('A4', 0.5), ('C5', 0.5), ('E5', 1.0), ('G5', 0.5), ('F5', 0.5), ('E5', 1.0)],
    [('F5', 1.0), ('E5', 0.5), ('D5', 0.5), ('A5', 1.5), ('F5', 0.5)],
    [('A5', 1.0), ('G5', 0.5), ('F5', 0.5), ('E5', 1.0), ('C5', 1.0)],
    [('E5', 2.0), ('G#5', 1.0), ('E5', 1.0)],
    # Bar 9-12 (B section soaring climb)
    [('A5', 1.5), ('G5', 0.5), ('F5', 1.0), ('C5', 1.0)],
    [('B5', 1.5), ('A5', 0.5), ('G5', 1.0), ('D5', 1.0)],
    [('C6', 1.0), ('B5', 0.5), ('A5', 0.5), ('E5', 1.0), ('A5', 1.0)],
    [('G5', 1.5), ('E5', 0.5), ('C5', 1.0), ('E5', 1.0)],
    # Bar 13-16 (Dramatic resolution back to A minor)
    [('F5', 1.0), ('A5', 0.5), ('G5', 0.5), ('F5', 1.0), ('D5', 1.0)],
    [('E5', 1.0), ('C5', 0.5), ('E5', 0.5), ('A5', 1.5), ('E5', 0.5)],
    [('F5', 0.5), ('G5', 0.5), ('A5', 1.0), ('G5', 0.5), ('F5', 0.5), ('D5', 1.0)],
    [('E5', 1.5), ('D5', 0.5), ('B4', 0.5), ('G#4', 0.5), ('E4', 1.0)],
]


def render_battle_mp3(out_mp3: Path) -> None:
    rng = np.random.default_rng(42)
    total_beats = len(PROGRESSION) * 4
    total_samples = int(round(total_beats * SPB * SR))
    left = np.zeros(total_samples, dtype=np.float64)
    right = np.zeros(total_samples, dtype=np.float64)

    def add_stereo(start_beat: float, sig: np.ndarray, gain: float, pan: float = 0.0) -> None:
        i0 = int(round(start_beat * SPB * SR))
        n = len(sig)
        # Wrap seamlessly around loop boundary so there is zero click on repeat
        idx = (i0 + np.arange(n)) % total_samples
        gl = gain * math.cos((pan + 1.0) * math.pi / 4.0)
        gr = gain * math.sin((pan + 1.0) * math.pi / 4.0)
        left[idx] += sig * gl
        right[idx] += sig * gr

    # 1. Lead melody + subtle stereo harmony
    for bar, notes in enumerate(MELODY):
        t = bar * 4.0
        for note, dur in notes:
            if note:
                n = max(1, int(round(dur * 0.92 * SPB * SR)))
                f = midi_to_hz(note)
                sig = bandlimited_lead(f, n) * adsr(n, 0.008, 0.09, 0.78, 0.03)
                add_stereo(t, sig, 0.34, pan=-0.12)
                # Subtle octave-down body for punch
                sub = bandlimited_strings(f * 0.5, n) * adsr(n, 0.015, 0.12, 0.65, 0.04)
                add_stereo(t, sub, 0.12, pan=0.18)
            t += dur
        assert abs(t - (bar + 1) * 4.0) < 1e-6, f"Bar {bar + 1} beat sum mismatch: {t}"

    # 2. Galloping bass + driving 16th-note baroque string arpeggios + drums
    kick_len = int(0.18 * SR)
    snare_len = int(0.16 * SR)
    hat_len = int(0.06 * SR)
    open_hat_len = int(0.14 * SR)

    for bar, chord_name in enumerate(PROGRESSION):
        root, arp_notes = CHORDS[chord_name]
        root_hz = midi_to_hz(root)
        t0 = bar * 4.0

        # Galloping 8th/16th power-metal bassline
        bass_pattern = [
            (0.0, 0.45, 1.0), (0.5, 0.22, 1.0), (0.75, 0.22, 1.0),
            (1.0, 0.45, 2.0), (1.5, 0.45, 1.0),
            (2.0, 0.45, 1.0), (2.5, 0.22, 1.0), (2.75, 0.22, 1.0),
            (3.0, 0.45, 1.5), (3.5, 0.45, 2.0),
        ]
        for off, dur, mult in bass_pattern:
            n = max(1, int(round(dur * SPB * SR)))
            sig = synth_bass(root_hz * mult, n) * adsr(n, 0.004, 0.07, 0.68, 0.02)
            add_stereo(t0 + off, sig, 0.36, pan=0.0)

        # Driving 8th-note arpeggio chords panned slightly right & left
        arp_seq = [arp_notes[0], arp_notes[1], arp_notes[2], arp_notes[3],
                   arp_notes[2], arp_notes[1], arp_notes[3], arp_notes[2]]
        for idx, anote in enumerate(arp_seq):
            n = max(1, int(round(0.46 * SPB * SR)))
            sig = bandlimited_strings(midi_to_hz(anote), n) * adsr(n, 0.008, 0.08, 0.55, 0.03)
            add_stereo(t0 + idx * 0.5, sig, 0.14, pan=0.35 if idx % 2 == 0 else -0.30)

        # Drums: Kick on 1, 2.5, 3; Snare on 2, 4; Hi-hat on every 8th (+ fill on bar 8 & 16)
        for k_off in (0.0, 2.0, 2.5):
            add_stereo(t0 + k_off, synth_kick(kick_len), 0.44, pan=0.0)
        for s_off in (1.0, 3.0):
            add_stereo(t0 + s_off, synth_snare(snare_len, rng), 0.36, pan=0.05)
        if bar in (7, 15):
            for fill_off in (3.25, 3.5, 3.75):
                add_stereo(t0 + fill_off, synth_snare(int(0.11 * SR), rng), 0.30, pan=-0.05)
        for h_idx in range(8):
            is_open = (h_idx == 7)
            h_sig = synth_hat(open_hat_len if is_open else hat_len, rng, open_hat=is_open)
            add_stereo(t0 + h_idx * 0.5, h_sig, 0.20, pan=-0.22)

    # Subtle stereo room delay (18 ms + 37 ms) for lush SNES/orchestral width
    d1 = int(0.018 * SR)
    d2 = int(0.037 * SR)
    wet_l = left + 0.14 * np.roll(right, d1) + 0.08 * np.roll(left, d2)
    wet_r = right + 0.14 * np.roll(left, d1) + 0.08 * np.roll(right, d2)

    # Soft limiter & normalize to -1.5 dBFS
    stereo = np.stack([wet_l, wet_r], axis=1)
    peak = np.max(np.abs(stereo))
    if peak > 1e-9:
        stereo = stereo / peak * 0.88
    stereo = np.tanh(stereo * 1.08) / math.tanh(1.08) * 0.88
    pcm = np.clip(stereo * 32767.0, -32768, 32767).astype(np.int16)

    with tempfile.NamedTemporaryFile(suffix='.wav', delete=False) as tf:
        wav_path = Path(tf.name)
    try:
        with wave.open(str(wav_path), 'wb') as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(SR)
            wf.writeframes(pcm.tobytes())
        subprocess.run(
            ['ffmpeg', '-y', '-i', str(wav_path), '-b:a', '192k', '-ar', str(SR), '-ac', '2', str(out_mp3)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    finally:
        wav_path.unlink(missing_ok=True)


if __name__ == '__main__':
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else Path('games/fantasy-light-warriors/assets/music/16_-_battle_scene.mp3')
    render_battle_mp3(target)
    print(f'Rendered seamless 16-bar battle theme -> {target} ({target.stat().st_size} bytes)')
