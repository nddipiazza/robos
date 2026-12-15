#!/usr/bin/env python3
"""Procedural retro 8-bit / NES 2A03-style battle SFX for Fantasy: Light Warriors.

The synthesis code was written by Google Antigravity (agy, Gemini) from a prompt
describing each sound; RobOS assembled the chunks and added the writer. Every
sound is generated from oscillators and LFSR noise, so no samples are copied.

Usage:
    python3 tools/generate_battle_sfx.py assets/sfx
"""
import os
import sys
import wave
import numpy as np

SR = 22050
TARGET_DBFS = -3.0
FADE_IN_MS = 5.0
FADE_OUT_MS = 10.0
RNG = np.random.default_rng(7)


def _build_lfsr(tap: int, length: int, seed: int = 1) -> np.ndarray:
    """Precompute a 15-bit NES 2A03-style LFSR noise table."""
    reg = seed & 0x7FFF
    if reg == 0:
        reg = 1
    out = np.empty(length, dtype=np.float64)
    for i in range(length):
        out[i] = 1.0 if (reg & 1) else -1.0
        fb = (reg & 1) ^ ((reg >> tap) & 1)
        reg = (reg >> 1) | (fb << 14)
    out -= float(np.mean(out))
    peak = float(np.max(np.abs(out)))
    if peak > 1e-9:
        out /= peak
    return out


# 2A03 noise tables: long mode (32767-step white) and short mode (93-step metallic)
_LFSR_LONG = _build_lfsr(tap=1, length=32767, seed=1)
_LFSR_SHORT = _build_lfsr(tap=6, length=93, seed=0x5555)

_NOTE_SEMITONES = {
    "C": 0,
    "D": 2,
    "E": 4,
    "F": 5,
    "G": 7,
    "A": 9,
    "B": 11,
}


def n_samples(dur: float) -> int:
    return max(1, int(round(dur * SR)))


def time_axis(dur: float) -> np.ndarray:
    return np.arange(n_samples(dur), dtype=np.float64) / SR


def _as_array(val, n: int) -> np.ndarray:
    arr = np.asarray(val, dtype=np.float64)
    if arr.ndim == 0:
        return np.full(n, float(arr), dtype=np.float64)
    if len(arr) != n:
        x_old = np.linspace(0.0, 1.0, len(arr))
        x_new = np.linspace(0.0, 1.0, n)
        return np.interp(x_new, x_old, arr)
    return arr


def note_hz(name: str) -> float:
    base = _NOTE_SEMITONES[name[0].upper()]
    idx = 1
    if idx < len(name) and name[idx] in ("#", "b"):
        base += 1 if name[idx] == "#" else -1
        idx += 1
    octave = int(name[idx:])
    midi = (octave + 1) * 12 + base
    return 440.0 * (2.0 ** ((midi - 69.0) / 12.0))


def exp_sweep(f0: float, f1: float, dur: float) -> np.ndarray:
    n = n_samples(dur)
    return f0 * ((f1 / f0) ** np.linspace(0.0, 1.0, n))


def quantize_frames(arr: np.ndarray, fps: float = 60.0) -> np.ndarray:
    """Step a control curve at NES 60 Hz frame boundaries."""
    step = max(1, int(round(SR / fps)))
    n = len(arr)
    idx = (np.arange(n) // step) * step
    return arr[np.minimum(idx, n - 1)]


def pulse_wave(freq, dur: float, duty=0.5, phase0: float = 0.0) -> np.ndarray:
    """NES 2A03 pulse wave (zero-mean centered for arbitrary duty cycle)."""
    n = n_samples(dur)
    f = _as_array(freq, n)
    d = np.clip(_as_array(duty, n), 0.05, 0.95)
    phase = (phase0 + np.cumsum(f / SR)) % 1.0
    raw = np.where(phase < d, 1.0, -1.0)
    centered = raw - (2.0 * d - 1.0)
    scale = np.maximum(2.0 * d, 2.0 * (1.0 - d))
    return centered / np.maximum(scale, 1e-6)


def triangle_wave(freq, dur: float, phase0: float = 0.0) -> np.ndarray:
    """NES 2A03 4-bit (16-level) quantized triangle wave."""
    n = n_samples(dur)
    f = _as_array(freq, n)
    phase = (phase0 + np.cumsum(f / SR)) % 1.0
    tri01 = 1.0 - 2.0 * np.abs(phase - 0.5)
    q = np.floor(np.clip(tri01, 0.0, 0.999999) * 16.0)
    return (q / 7.5) - 1.0


def lfsr_noise(clock_hz, dur: float, short_mode: bool = False, offset: int = 0) -> np.ndarray:
    """Clocked NES 2A03 LFSR noise (long white or short metallic mode)."""
    n = n_samples(dur)
    clk = np.maximum(_as_array(clock_hz, n), 1.0)
    idx = np.floor(np.cumsum(clk / SR)).astype(np.int64) + int(offset)
    table = _LFSR_SHORT if short_mode else _LFSR_LONG
    return table[idx % len(table)]


def env_ad(dur: float, attack: float = 0.004, power: float = 1.6) -> np.ndarray:
    n = n_samples(dur)
    na = min(max(1, int(round(attack * SR))), max(1, n // 2))
    env = np.empty(n, dtype=np.float64)
    env[:na] = np.linspace(0.0, 1.0, na, endpoint=False)
    nd = n - na
    if nd > 0:
        env[na:] = (1.0 - np.linspace(0.0, 1.0, nd)) ** power
    return env


def env_adsr(
    dur: float,
    a: float = 0.005,
    d: float = 0.04,
    s: float = 0.65,
    r: float = 0.03,
) -> np.ndarray:
    n = n_samples(dur)
    na = int(round(a * SR))
    nd = int(round(d * SR))
    nr = int(round(r * SR))
    total_adr = na + nd + nr
    if total_adr > n and total_adr > 0:
        scale = n / float(total_adr)
        na = int(na * scale)
        nd = int(nd * scale)
        nr = n - na - nd
    ns = max(0, n - na - nd - nr)
    parts = []
    if na > 0:
        parts.append(np.linspace(0.0, 1.0, na, endpoint=False))
    if nd > 0:
        parts.append(np.linspace(1.0, s, nd, endpoint=False))
    if ns > 0:
        parts.append(np.full(ns, s, dtype=np.float64))
    if nr > 0:
        parts.append(np.linspace(s, 0.0, nr))
    if not parts:
        return np.ones(n, dtype=np.float64)
    env = np.concatenate(parts)
    if len(env) < n:
        env = np.pad(env, (0, n - len(env)))
    return env[:n]


def quantize_env_4bit(env: np.ndarray) -> np.ndarray:
    """Quantize an envelope to 16 discrete NES volume levels."""
    return np.round(np.clip(env, 0.0, 1.0) * 15.0) / 15.0


def fir_lowpass(sig: np.ndarray, cutoff_hz: float, taps: int = 41) -> np.ndarray:
    if len(sig) < 5:
        return sig.copy()
    taps = min(taps, len(sig) - 1) | 1
    fc = float(np.clip(cutoff_hz / SR, 1e-4, 0.49))
    m = taps // 2
    k = np.arange(-m, m + 1, dtype=np.float64)
    h = 2.0 * fc * np.sinc(2.0 * fc * k)
    h *= np.hamming(len(k))
    s = float(np.sum(h))
    if abs(s) > 1e-9:
        h /= s
    return np.convolve(sig, h, mode="same")


def fir_bandpass(
    sig: np.ndarray, low_hz: float, high_hz: float, taps: int = 51
) -> np.ndarray:
    if len(sig) < 7:
        return sig.copy()
    taps = min(taps, len(sig) - 1) | 1
    lo = float(np.clip(low_hz / SR, 1e-4, 0.47))
    hi = float(np.clip(high_hz / SR, lo + 2e-3, 0.49))
    m = taps // 2
    k = np.arange(-m, m + 1, dtype=np.float64)
    h = 2.0 * hi * np.sinc(2.0 * hi * k) - 2.0 * lo * np.sinc(2.0 * lo * k)
    h *= np.hamming(len(k))
    f_mid = 0.5 * (lo + hi)
    gain = float(np.abs(np.sum(h * np.exp(-2j * np.pi * f_mid * k))))
    if gain > 1e-6:
        h /= gain
    return np.convolve(sig, h, mode="same")


def bit_crush(sig: np.ndarray, bits: int = 4, downsample: int = 1) -> np.ndarray:
    out = sig.copy()
    if downsample > 1:
        n = len(out)
        idx = (np.arange(n) // downsample) * downsample
        out = out[np.minimum(idx, n - 1)]
    levels = float((1 << max(1, bits - 1)) - 0.5)
    peak = float(np.max(np.abs(out)))
    if peak > 1e-9:
        norm = out / peak
        out = np.round(norm * levels) / levels * peak
    return out


def mix_into(buf: np.ndarray, seg: np.ndarray, start_sec: float, gain: float = 1.0) -> None:
    i0 = int(round(start_sec * SR))
    if i0 >= len(buf) or i0 + len(seg) <= 0:
        return
    src_start = max(0, -i0)
    dst_start = max(0, i0)
    count = min(len(seg) - src_start, len(buf) - dst_start)
    if count > 0:
        buf[dst_start:dst_start + count] += seg[src_start:src_start + count] * gain


def vibrato_freq(
    base_hz: float,
    dur: float,
    rate_hz: float = 6.0,
    depth_cents: float = 18.0,
    delay: float = 0.08,
) -> np.ndarray:
    t = time_axis(dur)
    ramp = np.clip((t - delay) / max(0.05, delay), 0.0, 1.0)
    cents = depth_cents * ramp * np.sin(2.0 * np.pi * rate_hz * np.maximum(0.0, t - delay))
    return base_hz * (2.0 ** (cents / 1200.0))


def sfx_battle_start() -> np.ndarray:
    """Encounter 'swoosh + shatter' transition: rising noise sweep into descending pulse arpeggio (~0.9 s)."""
    dur = 0.90
    buf = np.zeros(n_samples(dur), dtype=np.float64)

    # 1. Rising noise swoosh (0.00 - 0.34 s)
    swoosh_dur = 0.34
    clk_up = quantize_frames(exp_sweep(1100.0, 14500.0, swoosh_dur), fps=60.0)
    swoosh = lfsr_noise(clk_up, swoosh_dur, short_mode=False, offset=int(RNG.integers(0, 1000)))
    swoosh = fir_bandpass(swoosh, 450.0, 6200.0)
    t_sw = time_axis(swoosh_dur) / swoosh_dur
    sw_env = (t_sw ** 1.4) * np.clip((1.0 - t_sw) * 8.0, 0.0, 1.0)
    mix_into(buf, swoosh * sw_env, 0.0, gain=0.72)

    # 2. Screen-shatter metallic flash (0.28 - 0.48 s)
    shatter_dur = 0.20
    shatter_clk = quantize_frames(exp_sweep(13000.0, 2200.0, shatter_dur), fps=60.0)
    shatter = (
        0.65 * lfsr_noise(shatter_clk, shatter_dur, short_mode=True, offset=7)
        + 0.35 * lfsr_noise(shatter_clk * 0.8, shatter_dur, short_mode=False, offset=91)
    )
    mix_into(buf, shatter * quantize_env_4bit(env_ad(shatter_dur, 0.002, 2.0)), 0.28, gain=0.75)

    # Punchy triangle drop marking the transition into battle
    tri_dur = 0.22
    tri = triangle_wave(quantize_frames(exp_sweep(240.0, 62.0, tri_dur), fps=60.0), tri_dur)
    mix_into(buf, tri * env_ad(tri_dur, 0.003, 1.4), 0.29, gain=0.55)

    # 3. Descending pulse arpeggio (0.30 - 0.88 s)
    arp_notes = [
        "E6", "D6", "B5", "Bb5", "A5", "G5",
        "E5", "D5", "B4", "A4", "G4", "E4",
    ]
    step_dt = 0.046
    for i, n_name in enumerate(arp_notes):
        t0 = 0.30 + i * step_dt
        ndur = 0.085 if i < len(arp_notes) - 1 else 0.14
        f0 = note_hz(n_name)
        f_curve = exp_sweep(f0, f0 * 0.985, ndur)
        env = quantize_env_4bit(env_ad(ndur, 0.002, 1.8))
        lead = pulse_wave(f_curve, ndur, duty=0.25) * env
        echo = pulse_wave(f_curve * 0.5, ndur, duty=0.125) * env
        fade_tail = 1.0 - 0.35 * (i / len(arp_notes))
        mix_into(buf, lead, t0, gain=0.62 * fade_tail)
        mix_into(buf, echo, t0 + 0.022, gain=0.26 * fade_tail)

    return buf


def sfx_battle_win() -> np.ndarray:
    """Short triumphant victory sting: bright major arpeggio on pulse + triangle bass (~1.2 s)."""
    dur = 1.20
    buf = np.zeros(n_samples(dur), dtype=np.float64)

    # Original heroic D-major fanfare lead (25% pulse)
    lead_events = [
        (0.000, 0.078, "D5", 0.25, False),
        (0.075, 0.078, "F#5", 0.25, False),
        (0.150, 0.078, "A5", 0.25, False),
        (0.225, 0.150, "D6", 0.25, False),
        (0.375, 0.088, "B5", 0.25, False),
        (0.460, 0.088, "C#6", 0.25, False),
        (0.545, 0.620, "D6", 0.25, True),
    ]
    for t0, ndur, n_name, duty, use_vib in lead_events:
        hz = note_hz(n_name)
        f = vibrato_freq(hz, ndur, rate_hz=6.5, depth_cents=15.0, delay=0.12) if use_vib else hz
        env = env_adsr(ndur, a=0.004, d=0.05, s=0.72, r=0.12 if use_vib else 0.02)
        mix_into(buf, pulse_wave(f, ndur, duty=duty) * env, t0, gain=0.52)

    # Harmony pulse channel (12.5% duty for crisp NES chordal sparkle)
    harm_events = [
        (0.000, 0.078, "A4"),
        (0.075, 0.078, "D5"),
        (0.150, 0.078, "F#5"),
        (0.225, 0.150, "A5"),
        (0.375, 0.088, "G5"),
        (0.460, 0.088, "A5"),
        (0.545, 0.600, "A5"),
    ]
    for t0, ndur, n_name in harm_events:
        hz = note_hz(n_name)
        env = env_adsr(ndur, a=0.004, d=0.05, s=0.62, r=0.14 if ndur > 0.3 else 0.02)
        mix_into(buf, pulse_wave(hz, ndur, duty=0.125) * env, t0, gain=0.30)

    # Fast major-triad sparkle arpeggio over the final held chord
    sparkle_notes = ["F#5", "A5", "D6", "F#6", "A5", "D6", "F#6", "A6"]
    for i, n_name in enumerate(sparkle_notes):
        t0 = 0.545 + i * 0.058
        ndur = 0.10
        seg = pulse_wave(note_hz(n_name), ndur, duty=0.125) * env_ad(ndur, 0.003, 2.1)
        mix_into(buf, seg, t0, gain=0.18 * (1.0 - 0.08 * i))

    # NES triangle bassline
    bass_events = [
        (0.000, 0.215, "D3"),
        (0.225, 0.145, "A3"),
        (0.375, 0.085, "G3"),
        (0.460, 0.085, "A3"),
        (0.545, 0.610, "D3"),
    ]
    for t0, ndur, n_name in bass_events:
        env = env_adsr(ndur, a=0.003, d=0.02, s=0.92, r=0.08 if ndur > 0.3 else 0.015)
        mix_into(buf, triangle_wave(note_hz(n_name), ndur) * env, t0, gain=0.58)

    return buf



def sfx_battle_escape() -> np.ndarray:
    """Quick scurrying footsteps fading away (~0.6 s)."""
    dur = 0.60
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    steps = 11
    for i in range(steps):
        t0 = i * 0.051
        fade = (1.0 - i / (steps + 1.0)) ** 1.35
        base = note_hz("G5" if i % 2 else "E5") * (1.0 + 0.025 * i)
        sdur = 0.036
        f = quantize_frames(exp_sweep(base, base * 1.45, sdur), fps=60.0)
        chirp = pulse_wave(f, sdur, duty=0.125) * quantize_env_4bit(env_ad(sdur, 0.002, 2.2))
        ndur = 0.028
        tap = lfsr_noise(5200.0 + 350.0 * (i % 2), ndur, short_mode=False, offset=17 * i)
        tap = fir_bandpass(tap, 900.0, 4800.0) * env_ad(ndur, 0.001, 2.5)
        thump = triangle_wave(exp_sweep(190.0, 95.0, 0.026), 0.026) * env_ad(0.026, 0.002, 2.0)
        mix_into(buf, chirp, t0, gain=0.40 * fade)
        mix_into(buf, tap, t0, gain=0.35 * fade)
        mix_into(buf, thump, t0, gain=0.25 * fade)
    return np.clip(buf, -1.0, 1.0)


def sfx_battle_defeat() -> np.ndarray:
    """Slow sad descending minor phrase (~1.6 s)."""
    dur = 1.60
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    lead = [
        (0.00, 0.28, "E5", False),
        (0.28, 0.28, "D5", False),
        (0.56, 0.28, "C5", False),
        (0.84, 0.22, "B4", False),
        (1.06, 0.52, "A4", True),
    ]
    for t0, ndur, name, vib in lead:
        hz = note_hz(name)
        f = vibrato_freq(hz, ndur, rate_hz=4.8, depth_cents=22.0, delay=0.10) if vib else hz
        env = env_adsr(ndur, a=0.012, d=0.08, s=0.62, r=0.18 if vib else 0.04)
        mix_into(buf, pulse_wave(f, ndur, duty=0.5) * env, t0, gain=0.40)
    harm = [(0.00, 0.28, "C5"), (0.28, 0.28, "B4"), (0.56, 0.28, "A4"), (0.84, 0.22, "G#4"), (1.06, 0.50, "E4")]
    for t0, ndur, name in harm:
        env = env_adsr(ndur, a=0.015, d=0.07, s=0.55, r=0.16 if ndur > 0.35 else 0.04)
        mix_into(buf, pulse_wave(note_hz(name), ndur, duty=0.25) * env, t0, gain=0.22)
    bass = [(0.00, 0.54, "A3"), (0.56, 0.27, "F3"), (0.84, 0.21, "E3"), (1.06, 0.52, "A2")]
    for t0, ndur, name in bass:
        env = env_adsr(ndur, a=0.008, d=0.04, s=0.85, r=0.14 if ndur > 0.35 else 0.03)
        mix_into(buf, triangle_wave(note_hz(name), ndur) * env, t0, gain=0.36)
    return np.clip(buf, -1.0, 1.0)


def sfx_sword_hit() -> np.ndarray:
    """Sharp slash + metallic noise impact (~0.18 s)."""
    dur = 0.18
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    sl_dur = 0.065
    sl_f = quantize_frames(exp_sweep(2600.0, 480.0, sl_dur), fps=60.0)
    slash = pulse_wave(sl_f, sl_dur, duty=0.125) * quantize_env_4bit(env_ad(sl_dur, 0.002, 1.9))
    mix_into(buf, slash, 0.0, gain=0.42)
    sw = lfsr_noise(exp_sweep(11000.0, 4200.0, 0.055), 0.055, short_mode=False, offset=13)
    mix_into(buf, fir_bandpass(sw, 1800.0, 7500.0) * env_ad(0.055, 0.002, 1.7), 0.0, gain=0.35)
    imp_dur = 0.135
    imp_clk = quantize_frames(exp_sweep(9800.0, 2600.0, imp_dur), fps=60.0)
    metal = lfsr_noise(imp_clk, imp_dur, short_mode=True, offset=5)
    crunch = fir_bandpass(lfsr_noise(imp_clk * 0.9, imp_dur, short_mode=False, offset=77), 900.0, 6500.0)
    imp_env = quantize_env_4bit(env_ad(imp_dur, 0.001, 2.3))
    mix_into(buf, (0.62 * metal + 0.38 * crunch) * imp_env, 0.042, gain=0.62)
    thump = triangle_wave(exp_sweep(220.0, 58.0, 0.075), 0.075) * env_ad(0.075, 0.001, 1.8)
    mix_into(buf, thump, 0.042, gain=0.45)
    return np.clip(buf, -1.0, 1.0)


def sfx_sword_miss() -> np.ndarray:
    """Airy whoosh with no impact (~0.20 s)."""
    dur = 0.20
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    t = time_axis(dur) / dur
    arc = np.sin(np.pi * t)
    clk = 1800.0 + 6200.0 * (arc ** 1.3)
    air = lfsr_noise(clk, dur, short_mode=False, offset=int(RNG.integers(0, 500)))
    air = fir_bandpass(air, 600.0, 3800.0)
    env = (arc ** 1.7) * (1.0 - 0.25 * t)
    mix_into(buf, air * env, 0.0, gain=0.78)
    soft_air = fir_lowpass(lfsr_noise(clk * 0.55, dur, short_mode=False, offset=311), 1600.0)
    mix_into(buf, soft_air * (arc ** 1.4), 0.0, gain=0.22)
    wind = triangle_wave(exp_sweep(380.0, 165.0, dur), dur) * (arc ** 2.0)
    mix_into(buf, wind, 0.0, gain=0.10)
    return np.clip(buf, -1.0, 1.0)


def sfx_enemy_attack() -> np.ndarray:
    """Low growl and lunge swoosh (~0.25 s)."""
    dur = 0.25
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    t = time_axis(dur)
    rasp = 1.0 + 0.14 * np.sin(2.0 * np.pi * 42.0 * t)
    f_growl = quantize_frames(exp_sweep(175.0, 74.0, dur) * rasp, fps=60.0)
    growl_env = env_adsr(dur, a=0.015, d=0.08, s=0.55, r=0.06)
    growl = pulse_wave(f_growl, dur, duty=0.25) * quantize_env_4bit(growl_env)
    sub = bit_crush(triangle_wave(exp_sweep(135.0, 54.0, dur), dur), bits=4) * growl_env
    mix_into(buf, growl, 0.0, gain=0.40)
    mix_into(buf, sub, 0.0, gain=0.38)
    l_dur = 0.20
    lt = time_axis(l_dur) / l_dur
    l_clk = 1400.0 + 4800.0 * (np.sin(np.pi * lt) ** 1.1)
    lunge = 0.55 * lfsr_noise(l_clk, l_dur, short_mode=False, offset=41)
    lunge += 0.45 * lfsr_noise(l_clk * 0.7, l_dur, short_mode=True, offset=19)
    lunge = fir_bandpass(lunge, 240.0, 2600.0) * (np.sin(np.pi * lt) ** 1.3)
    mix_into(buf, lunge, 0.035, gain=0.52)
    return np.clip(buf, -1.0, 1.0)


def sfx_party_hurt() -> np.ndarray:
    """Descending thud when the player takes damage (~0.25 s)."""
    dur = 0.25
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    t = time_axis(dur)
    wobble = 1.0 + 0.08 * np.sign(np.sin(2.0 * np.pi * 28.0 * t))
    f_sq = quantize_frames(exp_sweep(310.0, 72.0, dur) * wobble, fps=60.0)
    sq_env = quantize_env_4bit(env_ad(dur, 0.002, 1.7))
    mix_into(buf, pulse_wave(f_sq, dur, duty=0.5) * sq_env, 0.0, gain=0.44)
    th_dur = 0.19
    th_f = quantize_frames(exp_sweep(195.0, 46.0, th_dur), fps=60.0)
    thud = triangle_wave(th_f, th_dur) * env_ad(th_dur, 0.002, 1.4)
    mix_into(buf, thud, 0.0, gain=0.52)
    sm_dur = 0.095
    sm_clk = quantize_frames(exp_sweep(4200.0, 950.0, sm_dur), fps=60.0)
    smack = fir_lowpass(lfsr_noise(sm_clk, sm_dur, short_mode=False, offset=63), 1800.0)
    mix_into(buf, smack * quantize_env_4bit(env_ad(sm_dur, 0.001, 2.2)), 0.0, gain=0.45)
    return np.clip(buf, -1.0, 1.0)

def sfx_enemy_death() -> np.ndarray:
    """Crumbling descending noise dissolve as an enemy vanishes (~0.70 s)."""
    dur = 0.70
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    t = time_axis(dur)
    crumble = 0.55 + 0.45 * np.where(np.sin(2.0 * np.pi * 20.0 * t) >= 0.0, 1.0, 0.25)
    env = quantize_env_4bit(env_ad(dur, 0.005, 1.35) * crumble)
    clk = quantize_frames(exp_sweep(10500.0, 480.0, dur), fps=60.0)
    n_long = lfsr_noise(clk, dur, short_mode=False, offset=int(RNG.integers(0, 1000)))
    n_short = lfsr_noise(clk * 0.65, dur, short_mode=True, offset=19)
    mix_into(buf, fir_lowpass(n_long, 4200.0) * env, 0.0, gain=0.48)
    mix_into(buf, n_short * env, 0.0, gain=0.20)
    p_dur = 0.52
    p_freq = quantize_frames(exp_sweep(540.0, 68.0, p_dur) * (1.0 + 0.08 * np.sin(2.0 * np.pi * 32.0 * time_axis(p_dur))), fps=60.0)
    mix_into(buf, pulse_wave(p_freq, p_dur, duty=0.25) * quantize_env_4bit(env_ad(p_dur, 0.003, 1.7)), 0.0, gain=0.20)
    tri_freq = quantize_frames(exp_sweep(210.0, 48.0, 0.35), fps=60.0)
    mix_into(buf, triangle_wave(tri_freq, 0.35) * env_ad(0.35, 0.004, 1.5), 0.0, gain=0.24)
    return np.clip(buf, -1.0, 1.0)


def sfx_spell_cast() -> np.ndarray:
    """Rising shimmering sparkle for generic spell casting wind-up (~0.45 s)."""
    dur = 0.45
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    notes = ["C5", "G5", "D5", "A5", "E5", "B5", "G5", "D6", "A5", "E6", "B5", "G6", "C6", "A6"]
    step = 0.028
    for i, name in enumerate(notes):
        t0 = i * step
        ndur = 0.068
        f0 = note_hz(name)
        env = quantize_env_4bit(env_ad(ndur, 0.002, 2.0))
        ramp = 0.45 + 0.55 * (i / max(1, len(notes) - 1))
        mix_into(buf, pulse_wave(f0, ndur, duty=0.125) * env, t0, gain=0.38 * ramp)
        mix_into(buf, pulse_wave(f0 * 1.5, ndur * 0.75, duty=0.25) * env_ad(ndur * 0.75, 0.002, 2.2), t0 + 0.01, gain=0.16 * ramp)
    t = time_axis(dur)
    shimmer_env = quantize_env_4bit((t / dur) ** 1.2 * np.clip((1.0 - t / dur) * 9.0, 0.0, 1.0))
    clk = quantize_frames(exp_sweep(2800.0, 14000.0, dur), fps=60.0)
    air = fir_bandpass(lfsr_noise(clk, dur, short_mode=False, offset=int(RNG.integers(0, 1000))), 1800.0, 6800.0)
    mix_into(buf, air * shimmer_env, 0.0, gain=0.24)
    sweep = pulse_wave(quantize_frames(exp_sweep(440.0, 1760.0, dur), fps=60.0), dur, duty=0.25)
    mix_into(buf, sweep * shimmer_env, 0.0, gain=0.18)
    return np.clip(buf, -1.0, 1.0)


def sfx_spell_fire() -> np.ndarray:
    """Roaring crackling flame burst for fire magic (~0.50 s)."""
    dur = 0.50
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    t = time_axis(dur)
    u = t / dur
    roar_env = quantize_env_4bit(env_adsr(dur, a=0.035, d=0.10, s=0.72, r=0.18))
    flicker = 0.72 + 0.28 * np.sin(2.0 * np.pi * 17.0 * t + 0.6 * np.sin(2.0 * np.pi * 6.0 * t))
    clk = quantize_frames(2200.0 + 3800.0 * np.sin(np.pi * np.clip(u * 1.15, 0.0, 1.0)), fps=60.0)
    roar = fir_bandpass(lfsr_noise(clk, dur, short_mode=False, offset=int(RNG.integers(0, 1000))), 220.0, 2600.0)
    mix_into(buf, roar * roar_env * flicker, 0.0, gain=0.62)
    rumble_f = quantize_frames(exp_sweep(155.0, 58.0, dur) * (1.0 + 0.06 * np.sin(2.0 * np.pi * 24.0 * t)), fps=60.0)
    mix_into(buf, triangle_wave(rumble_f, dur) * roar_env, 0.0, gain=0.28)
    for _ in range(11):
        t0 = float(RNG.uniform(0.02, 0.40))
        cdur = float(RNG.uniform(0.018, 0.042))
        c_clk = float(RNG.uniform(6500.0, 14500.0))
        pop = lfsr_noise(c_clk, cdur, short_mode=bool(RNG.integers(0, 2)), offset=int(RNG.integers(0, 500)))
        pop = fir_bandpass(pop, 1800.0, 7200.0) * quantize_env_4bit(env_ad(cdur, 0.001, 2.4))
        mix_into(buf, pop, t0, gain=float(RNG.uniform(0.22, 0.42)))
    return np.clip(buf, -1.0, 1.0)


def sfx_spell_lit() -> np.ndarray:
    """Sharp electric zap crackle with bright jagged pulse for lightning (~0.40 s)."""
    dur = 0.40
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    t = time_axis(dur)
    n = len(t)
    zap_gate = np.where(np.sin(2.0 * np.pi * 42.0 * t) >= -0.2, 1.0, 0.15)
    env = quantize_env_4bit(env_ad(dur, 0.001, 1.65) * zap_gate)
    jitter = quantize_frames(RNG.uniform(0.65, 1.55, n), fps=60.0)
    p_freq = quantize_frames(exp_sweep(2400.0, 620.0, dur), fps=60.0) * jitter
    mix_into(buf, pulse_wave(p_freq, dur, duty=0.125) * env, 0.0, gain=0.45)
    mix_into(buf, pulse_wave(p_freq * 0.5, dur, duty=0.25) * env, 0.0, gain=0.22)
    crackle_clk = quantize_frames(exp_sweep(16500.0, 5200.0, dur) * jitter, fps=60.0)
    crackle = (
        0.55 * lfsr_noise(crackle_clk, dur, short_mode=True, offset=13)
        + 0.45 * lfsr_noise(crackle_clk, dur, short_mode=False, offset=int(RNG.integers(0, 1000)))
    )
    mix_into(buf, fir_bandpass(crackle, 1400.0, 9200.0) * env, 0.0, gain=0.48)
    snap_dur = 0.085
    snap = lfsr_noise(15000.0, snap_dur, short_mode=True, offset=41) * quantize_env_4bit(env_ad(snap_dur, 0.001, 2.5))
    mix_into(buf, snap, 0.13, gain=0.34)
    return np.clip(buf, -1.0, 1.0)


def sfx_spell_cure() -> np.ndarray:
    """Gentle ascending sparkle arpeggio healing chime (~0.70 s)."""
    dur = 0.70
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    notes = ["C5", "E5", "G5", "B5", "C6", "D6", "E6", "G6", "C7"]
    step = 0.052
    for i, name in enumerate(notes):
        t0 = i * step
        is_last = i == len(notes) - 1
        ndur = 0.27 if is_last else 0.16
        hz = note_hz(name)
        f = vibrato_freq(hz, ndur, rate_hz=6.0, depth_cents=12.0, delay=0.05) if is_last else hz
        env = env_ad(ndur, attack=0.008, power=1.9 if is_last else 2.2)
        mix_into(buf, pulse_wave(f, ndur, duty=0.5) * env, t0, gain=0.30 if is_last else 0.24)
        mix_into(buf, pulse_wave(hz * 2.0, ndur * 0.7, duty=0.125) * env_ad(ndur * 0.7, 0.005, 2.6), t0 + 0.012, gain=0.12)
    pad_dur = 0.62
    for name, t0, g in [("C4", 0.0, 0.22), ("G4", 0.12, 0.18), ("C5", 0.24, 0.16)]:
        pd = pad_dur - t0
        seg = triangle_wave(note_hz(name), pd) * env_adsr(pd, a=0.04, d=0.12, s=0.55, r=0.22)
        mix_into(buf, seg, t0, gain=g)
    return np.clip(buf, -1.0, 1.0)

def sfx_spell_buff() -> np.ndarray:
    """Protective buff: rising pulse glissando with warble and harmonic lock-in (~0.5 s)."""
    dur = 0.50
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    sw_dur = 0.44
    t = time_axis(sw_dur)
    warble = 2.0 ** ((55.0 * np.sin(2.0 * np.pi * 19.0 * t)) / 1200.0)
    f_main = quantize_frames(exp_sweep(note_hz("C4"), note_hz("C6"), sw_dur) * warble, fps=60.0)
    f_harm = quantize_frames(exp_sweep(note_hz("G4"), note_hz("G6"), sw_dur) * warble, fps=60.0)
    env = quantize_env_4bit(env_adsr(sw_dur, a=0.015, d=0.06, s=0.80, r=0.12))
    mix_into(buf, pulse_wave(f_main, sw_dur, duty=0.25) * env, 0.0, gain=0.48)
    mix_into(buf, pulse_wave(f_harm, sw_dur, duty=0.125) * env, 0.02, gain=0.26)
    tri_f = quantize_frames(exp_sweep(note_hz("C3"), note_hz("C5"), sw_dur), fps=60.0)
    mix_into(buf, triangle_wave(tri_f, sw_dur) * env_adsr(sw_dur, a=0.01, d=0.05, s=0.70, r=0.10), 0.0, gain=0.24)
    for n_name, gain in (("C6", 0.24), ("G5", 0.16)):
        c_dur = 0.16
        seg = pulse_wave(vibrato_freq(note_hz(n_name), c_dur, 9.0, 22.0, 0.02), c_dur, duty=0.25)
        mix_into(buf, seg * quantize_env_4bit(env_ad(c_dur, 0.004, 1.8)), 0.34, gain=gain)
    return np.clip(buf, -1.0, 1.0)


def sfx_spell_sleep() -> np.ndarray:
    """Lullaby spell: soft descending triangle notes with gentle vibrato (~0.8 s)."""
    dur = 0.80
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    notes = [
        (0.00, 0.26, "E5"),
        (0.17, 0.26, "D5"),
        (0.34, 0.26, "B4"),
        (0.50, 0.30, "G4"),
    ]
    for i, (t0, ndur, n_name) in enumerate(notes):
        hz = note_hz(n_name)
        f_vib = vibrato_freq(hz, ndur, rate_hz=5.5, depth_cents=28.0, delay=0.04)
        env = env_adsr(ndur, a=0.025, d=0.07, s=0.58, r=0.10)
        fade = 1.0 - 0.10 * i
        mix_into(buf, triangle_wave(f_vib, ndur) * env, t0, gain=0.62 * fade)
        echo = pulse_wave(f_vib * 2.0, ndur, duty=0.5) * env_ad(ndur, 0.02, 2.0)
        mix_into(buf, fir_lowpass(echo, 2000.0), t0 + 0.015, gain=0.14 * fade)
    return np.clip(fir_lowpass(buf, 3200.0), -1.0, 1.0)


def sfx_spell_harm() -> np.ndarray:
    """Holy anti-undead spell: bright bell chord with shimmering noise (~0.55 s)."""
    dur = 0.55
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    chord = [
        (0.000, "D5", 0.25, 0.24),
        (0.018, "A5", 0.125, 0.22),
        (0.036, "D6", 0.125, 0.22),
        (0.054, "F#6", 0.125, 0.20),
        (0.072, "A6", 0.125, 0.16),
    ]
    for t0, n_name, duty, gain in chord:
        ndur = dur - t0
        hz = note_hz(n_name)
        f = vibrato_freq(hz, ndur, rate_hz=11.0, depth_cents=14.0, delay=0.03)
        env = quantize_env_4bit(env_ad(ndur, attack=0.002, power=2.2))
        mix_into(buf, pulse_wave(f, ndur, duty=duty) * env, t0, gain=gain)
    shim_dur = 0.50
    t = time_axis(shim_dur)
    clk = quantize_frames(exp_sweep(12000.0, 5200.0, shim_dur), fps=60.0)
    shimmer = (
        0.55 * lfsr_noise(clk, shim_dur, short_mode=True, offset=int(RNG.integers(0, 93)))
        + 0.45 * lfsr_noise(clk * 1.15, shim_dur, short_mode=False, offset=int(RNG.integers(0, 1000)))
    )
    shimmer = fir_bandpass(shimmer, 3200.0, 9500.0)
    sh_env = (0.65 + 0.35 * np.sin(2.0 * np.pi * 22.0 * t)) * env_ad(shim_dur, 0.008, 1.9)
    mix_into(buf, shimmer * sh_env, 0.02, gain=0.38)
    return np.clip(buf, -1.0, 1.0)


def sfx_item_use() -> np.ndarray:
    """Potion/item use: quick bubbly rising gulp blips (~0.35 s)."""
    dur = 0.35
    buf = np.zeros(n_samples(dur), dtype=np.float64)
    blips = [
        (0.000, 0.072, 280.0, 620.0, 0.50, 0.55),
        (0.082, 0.075, 360.0, 820.0, 0.50, 0.60),
        (0.166, 0.082, 470.0, 1120.0, 0.25, 0.62),
        (0.255, 0.090, 740.0, 1520.0, 0.25, 0.52),
    ]
    for t0, bdur, f0, f1, duty, gain in blips:
        f = quantize_frames(exp_sweep(f0, f1, bdur), fps=60.0)
        env = quantize_env_4bit(env_ad(bdur, attack=0.004, power=1.7))
        seg = 0.62 * pulse_wave(f, bdur, duty=duty) + 0.38 * triangle_wave(f * 0.5, bdur)
        mix_into(buf, seg * env, t0, gain=gain)
        pop_dur = 0.024
        pop = fir_bandpass(lfsr_noise(6500.0, pop_dur, offset=int(RNG.integers(0, 500))), 1200.0, 3800.0)
        mix_into(buf, pop * env_ad(pop_dur, 0.002, 2.2), t0, gain=0.22)
    return np.clip(buf, -1.0, 1.0)


def sfx_menu_select() -> np.ndarray:
    """Menu cursor confirm/move: short crisp two-pitch pulse blip (~0.06 s)."""
    dur = 0.06
    n = n_samples(dur)
    split = n_samples(0.018)
    f = np.empty(n, dtype=np.float64)
    f[:split] = note_hz("A5")
    f[split:] = note_hz("E6")
    env = quantize_env_4bit(env_ad(dur, attack=0.001, power=1.4))
    sig = 0.72 * pulse_wave(f, dur, duty=0.25) + 0.28 * pulse_wave(f * 2.0, dur, duty=0.125)
    return np.clip(sig * env, -1.0, 1.0)



def finalize(sig: np.ndarray) -> np.ndarray:
    """Remove DC, apply short fades and normalize the peak to TARGET_DBFS."""
    sig = np.nan_to_num(np.asarray(sig, dtype=np.float64))
    sig = sig - float(np.mean(sig))
    n_in = min(len(sig), int(SR * FADE_IN_MS / 1000.0))
    n_out = min(len(sig), int(SR * FADE_OUT_MS / 1000.0))
    if n_in > 0:
        sig[:n_in] *= np.linspace(0.0, 1.0, n_in)
    if n_out > 0:
        sig[-n_out:] *= np.linspace(1.0, 0.0, n_out)
    peak = float(np.max(np.abs(sig))) if len(sig) else 0.0
    if peak > 1e-9:
        sig *= (10.0 ** (TARGET_DBFS / 20.0)) / peak
    return sig


def write_wav(path: str, sig: np.ndarray) -> None:
    pcm = np.clip(np.round(sig * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


SOUNDS = {
    name[len("sfx_"):]: fn
    for name, fn in sorted(globals().items())
    if name.startswith("sfx_") and callable(fn)
}


def main() -> None:
    if len(sys.argv) != 2:
        print(__doc__.strip())
        sys.exit(2)
    out_dir = sys.argv[1]
    os.makedirs(out_dir, exist_ok=True)
    for name, fn in SOUNDS.items():
        path = os.path.join(out_dir, name + ".wav")
        sig = finalize(fn())
        write_wav(path, sig)
        print("%-16s %.2fs  %s" % (name, len(sig) / SR, path))


if __name__ == "__main__":
    main()
