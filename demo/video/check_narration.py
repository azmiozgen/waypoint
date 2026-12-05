"""
Transcribes the finished video's soundtrack with Whisper and diffs it against
narration.json, to catch words the text-to-speech voice gets wrong.

Usage: .venv/bin/python check_narration.py
"""

import difflib
import json
import re
import subprocess
from pathlib import Path

import soundfile as sf
from faster_whisper import WhisperModel

HERE = Path(__file__).resolve().parent


def words(text):
    return re.sub(r'[^a-z0-9 ]', '', text.lower().replace('-', ' ')).split()


def main():
    wav = HERE / 'check.wav'
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-i', str(HERE / 'waypoint-demo.mp4'),
                    '-vn', '-ac', '1', '-ar', '16000', str(wav)], check=True)
    audio, _ = sf.read(wav, dtype='float32')
    model = WhisperModel('small.en', device='cpu', compute_type='int8')
    heard = ' '.join(segment.text.strip() for segment in model.transcribe(audio, beam_size=5)[0])
    narration = json.loads((HERE / 'narration.json').read_text())
    script = ' '.join(beat['text'] for beat in narration['beats'])
    expected, actual = words(script), words(heard)
    matcher = difflib.SequenceMatcher(None, expected, actual)
    print(f'word match {matcher.ratio():.3f}')
    for op, i1, i2, j1, j2 in matcher.get_opcodes():
        if op != 'equal':
            print(f"{op}: {' '.join(expected[i1:i2])!r} -> {' '.join(actual[j1:j2])!r}")


if __name__ == '__main__':
    main()
