"""
Builds waypoint-demo.mp4 from a recording (frames/, marks.json) and the narration (audio/).

Waits for Claude are sped up 8x (never below 1.6 s); everything else plays in real time.
Each beat's narration starts with its beat. Output: 1920x1080, 30 fps, H.264 + AAC.

Usage: .venv/bin/python assemble.py
"""

import json
import subprocess
from pathlib import Path

import numpy as np
import soundfile as sf

HERE = Path(__file__).resolve().parent
RATE = 24_000
SPEEDUP = 8
MIN_WAIT = 1.6
LEAD_IN = 0.3
AUDIO_DELAY = 0.15
OUT = HERE / 'waypoint-demo.mp4'


def compressed(length):
    return length if length <= MIN_WAIT else max(MIN_WAIT, length / SPEEDUP)


def timeline(t0, waits):
    """Real time -> video time, with each wait squeezed to its compressed length."""
    def at(t):
        saved = 0.0
        for a, b in waits:
            length = b - a
            if t >= b:
                saved += length - compressed(length)
            elif t > a:
                saved += (t - a) * (1 - compressed(length) / length)
        return t - t0 + LEAD_IN - saved
    return at


def main():
    marks = json.loads((HERE / 'marks.json').read_text())
    frames = json.loads((HERE / 'frames' / 'index.json').read_text())
    t0 = marks['beats'][0]['start']
    at = timeline(t0, sorted(marks['waits']))
    end = at(marks['end'])

    shown = [(max(0.0, at(t)), name) for t, name in frames if at(t) < end]
    first = max((i for i, (t, _) in enumerate(shown) if t <= 0.0), default=0)
    shown = shown[first:]
    lines = []
    for (t, name), (t_next, _) in zip(shown, shown[1:] + [(end, None)]):
        lines += [f"file 'frames/{name}'", f'duration {max(t_next - t, 0.001):.4f}']
    lines.append(f"file 'frames/{shown[-1][1]}'")
    (HERE / 'frames.txt').write_text('\n'.join(lines) + '\n')

    audio = np.zeros(int((end + 1) * RATE), dtype=np.float32)
    for beat in marks['beats']:
        clip, _ = sf.read(HERE / 'audio' / f"{beat['id']}.wav", dtype='float32')
        start = int((at(beat['start']) + AUDIO_DELAY) * RATE)
        audio[start:start + len(clip)] += clip[:len(audio) - start]
    sf.write(HERE / 'narration.wav', audio, RATE)

    fade = end - 0.8
    subprocess.run([
        'ffmpeg', '-y', '-loglevel', 'error',
        '-f', 'concat', '-safe', '0', '-i', str(HERE / 'frames.txt'),
        '-i', str(HERE / 'narration.wav'),
        '-vf', 'scale=1920:1080:force_original_aspect_ratio=decrease,'
               'pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=white,fps=30,'
               f'fade=t=in:st=0:d=0.4,fade=t=out:st={fade:.2f}:d=0.8,format=yuv420p',
        '-af', f'loudnorm=I=-16:TP=-1.5:LRA=11,afade=t=out:st={fade:.2f}:d=0.8',
        '-t', f'{end:.2f}', '-c:v', 'libx264', '-preset', 'slow', '-crf', '18',
        '-c:a', 'aac', '-b:a', '160k', '-ar', '48000', '-movflags', '+faststart', str(OUT),
    ], check=True)
    waits = ', '.join(f'{b - a:.1f}->{compressed(b - a):.1f}' for a, b in marks['waits'])
    print(f'{OUT.name}: {end:.1f} s, waits {waits}')


if __name__ == '__main__':
    main()
