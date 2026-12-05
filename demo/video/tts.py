"""
Renders each narration beat to audio/<id>.wav with Kokoro and writes audio/durations.json.

Usage: .venv/bin/python tts.py [beat_id ...]   (no ids: every beat)
"""

import json
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from kokoro import KPipeline

HERE = Path(__file__).resolve().parent
RATE = 24_000


def main():
    narration = json.loads((HERE / 'narration.json').read_text())
    out = HERE / 'audio'
    out.mkdir(exist_ok=True)
    pipeline = KPipeline(lang_code='a', repo_id='hexgrad/Kokoro-82M')
    only = set(sys.argv[1:])
    durations_file = out / 'durations.json'
    durations = json.loads(durations_file.read_text()) if only and durations_file.exists() else {}
    for beat in narration['beats']:
        if only and beat['id'] not in only:
            continue
        chunks = pipeline(beat['text'], voice=narration['voice'], speed=narration['speed'])
        audio = np.concatenate([chunk.audio.numpy() for chunk in chunks])
        sf.write(out / f"{beat['id']}.wav", audio, RATE)
        durations[beat['id']] = round(len(audio) / RATE, 3)
        print(f"{beat['id']}: {durations[beat['id']]} s", flush=True)
    durations_file.write_text(json.dumps(durations, indent=2) + '\n')
    print(f'total {sum(durations.values()):.1f} s')


if __name__ == '__main__':
    main()
