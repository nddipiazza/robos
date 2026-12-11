"""Render a composed MIDI theme into produced music with MusicGen-melody (CPU).

The chip render of the MIDI is the melody (chroma) condition; the text prompt sets style.
"""
import sys
import time
import numpy as np
import soundfile as sf
import torch
from transformers import AutoProcessor, MusicgenMelodyForConditionalGeneration

PROMPTS = {
    'hero-road': ('heroic orchestral fantasy adventure march, 1980s japanese RPG overworld theme, '
                  'bright brass fanfare melody, snare drum march, pizzicato strings, timpani, '
                  'warm hall reverb, high quality studio recording'),
    'crystal-plains': ('sweeping orchestral fantasy RPG overworld theme, flowing harp arpeggios, '
                       'soaring flute and violin melody, french horns, light percussion, '
                       'adventurous and hopeful, cinematic, high quality studio recording'),
}

MODEL = 'facebook/musicgen-melody'


def main(workdir, slugs, seconds):
    torch.set_num_threads(max(1, torch.get_num_threads()))
    proc = AutoProcessor.from_pretrained(MODEL)
    model = MusicgenMelodyForConditionalGeneration.from_pretrained(MODEL, torch_dtype=torch.float32)
    model.eval()
    sr = model.config.audio_encoder.sampling_rate
    for slug in slugs:
        cond, csr = sf.read(f'{workdir}/{slug}-chip.wav', dtype='float32')
        if cond.ndim > 1:
            cond = cond.mean(1)
        cond = cond[: int(csr * seconds)]
        inputs = proc(audio=cond, sampling_rate=csr, text=[PROMPTS[slug]], padding=True, return_tensors='pt')
        tokens = int(seconds * model.config.audio_encoder.frame_rate)
        torch.manual_seed(7)
        t0 = time.time()
        with torch.inference_mode():
            audio = model.generate(**inputs, do_sample=True, guidance_scale=3.0, max_new_tokens=tokens)
        wav = audio[0, 0].cpu().numpy()
        wav = wav / max(1e-9, np.abs(wav).max()) * 0.95
        sf.write(f'{workdir}/{slug}-ai.wav', wav, sr)
        print(f'{slug}: {len(wav) / sr:.1f}s generated in {time.time() - t0:.0f}s', flush=True)


if __name__ == '__main__':
    workdir = sys.argv[1]
    slugs = sys.argv[2].split(',') if len(sys.argv) > 2 else list(PROMPTS)
    seconds = float(sys.argv[3]) if len(sys.argv) > 3 else 30.0
    main(workdir, slugs, seconds)
