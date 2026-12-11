# AI music: original MIDI themes rendered with MusicGen-melody

Original game themes (not transcriptions of Dragon Warrior or Final Fantasy music) composed as MIDI, then rendered into produced audio by [MusicGen-melody](https://huggingface.co/facebook/musicgen-melody), with the MIDI's chip render as the melody condition.

| Theme | Game | Key / tempo | Files in `output/` |
|---|---|---|---|
| Hero's Road | Quest: Warrior Dragon overworld | E♭ major, 120 BPM, march | `hero-road.mid`, `hero-road-midi-preview.mp3`, `hero-road-ai.mp3` |
| Crystal Plains | Fantasy: Light Warriors overworld | D major, 126 BPM, arpeggios | `crystal-plains.mid`, `crystal-plains-midi-preview.mp3`, `crystal-plains-ai.mp3` |

The AI renders are 30 s and follow the MIDI: chroma key correlation 0.95–0.96, per-frame melody correlation 0.59–0.75.

## Reproduce

```bash
python3 -m venv /tmp/ai-music-venv
/tmp/ai-music-venv/bin/pip install torch torchaudio --index-url https://download.pytorch.org/whl/cpu
/tmp/ai-music-venv/bin/pip install transformers mido numpy scipy soundfile accelerate
cd scripts/games/ai-music/output
/tmp/ai-music-venv/bin/python ../compose.py .          # writes <slug>.mid and <slug>-chip.wav
OMP_NUM_THREADS=6 nice -n 19 /tmp/ai-music-venv/bin/python ../generate.py . hero-road,crystal-plains 30
ffmpeg -i hero-road-ai.wav -af "afade=t=out:st=27:d=3" -b:a 192k hero-road-ai.mp3
```

On an 8-core CPU with no GPU, a 30 s render takes about 25–30 minutes. Run it at `nice 19` so the desktop stays usable.

The `.mid` files use General MIDI programs 80 (square lead), 81 (saw lead) and 38 (synth bass) on three tracks (lead, harmony, bass), and can be edited in any DAW. Edit melodies, chords and prompts in `compose.py` (`SONGS`) and `generate.py` (`PROMPTS`).

These tracks are not wired into either game yet.
