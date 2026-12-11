"""Original 16-bar overworld themes (not transcriptions) -> .mid + 8-bit chip render .wav.

The chip render is the melody conditioning input for MusicGen-melody (generate.py).
"""
import sys
import numpy as np
import mido
import soundfile as sf

SR = 32000
NOTE = {'C': 0, 'C#': 1, 'Db': 1, 'D': 2, 'D#': 3, 'Eb': 3, 'E': 4, 'F': 5, 'F#': 6, 'Gb': 6,
        'G': 7, 'G#': 8, 'Ab': 8, 'A': 9, 'A#': 10, 'Bb': 10, 'B': 11}


def midi(n):
    name, octave = n[:-1], int(n[-1])
    return 12 * (octave + 1) + NOTE[name]


CHORDS = {
    'Eb': ['Eb', 'G', 'Bb'], 'Ab': ['Ab', 'C', 'Eb'], 'Bb': ['Bb', 'D', 'F'], 'Cm': ['C', 'Eb', 'G'],
    'F7': ['F', 'A', 'Eb'], 'Gm': ['G', 'Bb', 'D'],
    'D': ['D', 'F#', 'A'], 'Bm': ['B', 'D', 'F#'], 'G': ['G', 'B', 'D'], 'A': ['A', 'C#', 'E'],
    'F#m': ['F#', 'A', 'C#'],
}

SONGS = {
    'hero-road': {
        'title': "Hero's Road (Quest: Warrior Dragon overworld, original)",
        'bpm': 120, 'style': 'march',
        'chords': ['Eb', 'Ab', 'Bb', 'Eb', 'Cm', 'Ab', 'F7', 'Bb', 'Eb', 'Gm', 'Ab', 'Eb', 'Ab', 'Bb', 'Eb', 'Eb'],
        'melody': [
            [('Bb4', 1), ('Eb5', 1.5), ('F5', .5), ('G5', 1)], [('Ab5', 2), ('G5', 1), ('F5', 1)],
            [('F5', 1.5), ('D5', .5), ('Bb4', 2)], [('Eb5', 3), (None, 1)],
            [('G5', 1), ('C6', 1.5), ('Bb5', .5), ('G5', 1)], [('Ab5', 1), ('C6', 1), ('Eb5', 2)],
            [('F5', 1), ('A5', 1), ('C6', 1), ('Eb6', 1)], [('D6', 3), (None, 1)],
            [('Eb6', 1.5), ('D6', .5), ('Bb5', 1), ('G5', 1)], [('Bb5', 1.5), ('G5', .5), ('D5', 2)],
            [('C6', 1), ('Bb5', 1), ('Ab5', 1), ('C5', 1)], [('G5', 3), (None, 1)],
            [('Ab5', 1), ('C6', 1), ('Eb6', 1.5), ('D6', .5)], [('C6', 1), ('Bb5', 1), ('Ab5', 1), ('F5', 1)],
            [('Eb5', 1), ('G5', 1), ('Bb5', 1), ('D6', 1)], [('Eb6', 3), (None, 1)],
        ],
    },
    'crystal-plains': {
        'title': 'Crystal Plains (Fantasy: Light Warriors overworld, original)',
        'bpm': 126, 'style': 'arpeggio',
        'chords': ['D', 'Bm', 'G', 'A', 'D', 'F#m', 'G', 'A', 'Bm', 'G', 'D', 'A', 'G', 'A', 'D', 'D'],
        'melody': [
            [('F#5', 2), ('A5', 1), ('D6', 1)], [('C#6', 1.5), ('B5', .5), ('F#5', 2)],
            [('G5', 1), ('B5', 1), ('D6', 1), ('E6', 1)], [('C#6', 3), ('A5', 1)],
            [('D6', 1.5), ('E6', .5), ('F#6', 1), ('D6', 1)], [('C#6', 2), ('A5', 1), ('F#5', 1)],
            [('G5', 1), ('A5', 1), ('B5', 1), ('D6', 1)], [('E6', 4)],
            [('F#6', 1.5), ('E6', .5), ('D6', 1), ('B5', 1)], [('D6', 1), ('B5', 1), ('G5', 2)],
            [('A5', 1), ('F#5', 1), ('D5', 1), ('F#5', 1)], [('E5', 3), ('A5', 1)],
            [('B5', 1), ('D6', 1), ('G6', 1.5), ('F#6', .5)], [('E6', 1), ('C#6', 1), ('A5', 1), ('E6', 1)],
            [('D6', 2), ('A5', 1), ('F#5', 1)], [('D6', 3), (None, 1)],
        ],
    },
}


def events(song):
    """Return per-voice lists of (start_beat, dur_beats, midi_pitch, velocity)."""
    lead, harm, bass = [], [], []
    for bar, (notes, chord) in enumerate(zip(song['melody'], song['chords'])):
        t0 = bar * 4
        t = t0
        for n, d in notes:
            if n:
                lead.append((t, d * 0.95, midi(n), 100))
            t += d
        assert abs(t - t0 - 4) < 1e-6, f"bar {bar + 1} is {t - t0} beats"
        tones = CHORDS[chord]
        root = midi(tones[0] + '2')
        fifth = midi(tones[2] + '2')
        while fifth <= root:
            fifth += 12
        if song['style'] == 'march':
            for b, p in enumerate([root, fifth, root, fifth]):
                bass.append((t0 + b, 0.8, p, 95))
            stab = [midi(x + '4') for x in tones]
            for b in (1, 3):
                for p in stab:
                    harm.append((t0 + b + .0, 0.45, p, 70))
        else:
            for b in (0, 2):
                bass.append((t0 + b, 1.9, root, 90))
            arp = [midi(x + '4') for x in tones]
            arp = arp + [arp[0] + 12, arp[2], arp[1], arp[0], arp[1]]
            for i, p in enumerate(arp):
                harm.append((t0 + i * .5, 0.45, p, 65))
    return {'lead': lead, 'harm': harm, 'bass': bass}


def write_mid(song, voices, path):
    mf = mido.MidiFile(ticks_per_beat=480)
    programs = {'lead': 80, 'harm': 81, 'bass': 38}  # GM square lead, saw lead, synth bass
    for ch, (name, evs) in enumerate(voices.items()):
        tr = mido.MidiTrack()
        mf.tracks.append(tr)
        tr.append(mido.MetaMessage('track_name', name=name, time=0))
        if ch == 0:
            tr.append(mido.MetaMessage('set_tempo', tempo=mido.bpm2tempo(song['bpm']), time=0))
        tr.append(mido.Message('program_change', channel=ch, program=programs[name], time=0))
        msgs = []
        for s, d, p, v in evs:
            msgs.append((round(s * 480), 1, p, v))
            msgs.append((round((s + d) * 480), 0, p, 0))
        msgs.sort(key=lambda m: (m[0], m[1]))
        last = 0
        for tick, on, p, v in msgs:
            tr.append(mido.Message('note_on' if on else 'note_off', channel=ch, note=p, velocity=v, time=tick - last))
            last = tick
    mf.save(path)


def osc(kind, f, n):
    t = np.arange(n) / SR
    ph = (f * t) % 1.0
    if kind == 'pulse':
        return np.where(ph < 0.25, 1.0, -1.0)
    if kind == 'square':
        return np.where(ph < 0.5, 1.0, -1.0)
    return 4 * np.abs(ph - 0.5) - 1  # triangle


def render(song, voices, path, loops=2):
    spb = 60.0 / song['bpm']
    total_beats = 16 * 4 * loops
    out = np.zeros(int(total_beats * spb * SR) + SR)
    kinds = {'lead': ('pulse', .22), 'harm': ('square', .07), 'bass': ('tri', .35)}
    for loop in range(loops):
        for name, evs in voices.items():
            kind, gain = kinds[name]
            for s, d, p, v in evs:
                i0 = int((s + loop * 64) * spb * SR)
                n = int(d * spb * SR)
                f = 440.0 * 2 ** ((p - 69) / 12)
                env = np.minimum(1, np.arange(n) / (0.005 * SR)) * np.exp(-np.arange(n) / (SR * (0.9 if name == 'lead' else 0.4)))
                out[i0:i0 + n] += osc(kind, f, n) * env * gain * v / 100
    out /= max(1e-9, np.abs(out).max()) / 0.9
    sf.write(path, out.astype(np.float32), SR)


if __name__ == '__main__':
    outdir = sys.argv[1] if len(sys.argv) > 1 else '.'
    for slug, song in SONGS.items():
        v = events(song)
        write_mid(song, v, f'{outdir}/{slug}.mid')
        render(song, v, f'{outdir}/{slug}-chip.wav')
        print('wrote', slug, song['title'])
