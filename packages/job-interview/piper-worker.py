#!/usr/bin/env python3
import json
import os
import struct
import sys
import urllib.request

# Reserve stdout exclusivamente for binary framing; route any C/library stdout noise to stderr.
out_stream = os.fdopen(os.dup(1), 'wb', buffering=0)
os.dup2(2, 1)

VOICE_NAME = 'en_US-ryan-medium'
HF_BASE = 'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/ryan/medium'


def resolve_model(cache_root):
    candidates = [
        os.path.expanduser(f'~/.local/share/piper/voices/{VOICE_NAME}/{VOICE_NAME}.onnx'),
        os.path.join(cache_root, 'piper', f'{VOICE_NAME}.onnx'),
    ]
    for path in candidates:
        if os.path.isfile(path) and os.path.isfile(path + '.json'):
            return path

    target_dir = os.path.join(cache_root, 'piper')
    os.makedirs(target_dir, exist_ok=True)
    onnx_path = os.path.join(target_dir, f'{VOICE_NAME}.onnx')
    json_path = onnx_path + '.json'
    try:
        for url_name, dest in [(f'{VOICE_NAME}.onnx', onnx_path), (f'{VOICE_NAME}.onnx.json', json_path)]:
            tmp = dest + '.part'
            urllib.request.urlretrieve(f'{HF_BASE}/{url_name}', tmp)
            os.replace(tmp, dest)
        return onnx_path
    except Exception:
        fallback = os.path.expanduser('~/.local/share/piper/voices/en_US-lessac-medium/en_US-lessac-medium.onnx')
        if os.path.isfile(fallback) and os.path.isfile(fallback + '.json'):
            return fallback
        raise


def send_packet(header, payload=b''):
    header_bytes = json.dumps(header).encode('utf-8')
    out_stream.write(struct.pack('<I', len(header_bytes)))
    out_stream.write(header_bytes)
    if payload:
        out_stream.write(payload)


def main():
    cache_root = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser('~/.config/robos/speech-models')
    from piper import PiperVoice

    voice = None

    def get_voice():
        nonlocal voice
        if voice is None:
            model_path = resolve_model(cache_root)
            voice = PiperVoice.load(model_path)
            for _ in voice.synthesize('Hi.'):
                pass
        return voice

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except Exception:
            continue
        req_id = req.get('id')
        req_type = req.get('type')
        try:
            v = get_voice()
            if req_type == 'warm':
                send_packet({'id': req_id, 'byteLength': 0})
                continue
            text = (req.get('text') or '').strip()
            chunks = [chunk.audio_float_array.astype('<f4', copy=False).tobytes() for chunk in v.synthesize(text)]
            if chunks:
                chunks.append(b'\x00' * (int(v.config.sample_rate * 0.08) * 4))
            payload = b''.join(chunks)
            send_packet({
                'id': req_id,
                'sampleRate': int(v.config.sample_rate),
                'byteLength': len(payload),
            }, payload)
        except Exception as err:
            send_packet({'id': req_id, 'error': str(err)[:400], 'byteLength': 0})


if __name__ == '__main__':
    main()
