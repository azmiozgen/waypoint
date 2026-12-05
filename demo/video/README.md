# Demo video

The submission video is a scripted screen recording of Waypoint running against live
Claude: a script drives the browser, a local text-to-speech model reads the narration, and
ffmpeg puts them together. Nothing on screen is mocked. The only edit is that waits for
Claude are sped up 8x, and an on-screen counter says so.

| Step | File | What it does |
|---|---|---|
| Narration | `narration.json` | The voice-over, split into beats (one or two sentences per action). |
| Voice | `tts.py` | Renders each beat with [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) (Apache-2.0), voice `af_heart`, on the CPU. |
| Recording | `record.py`, `overlay.js` | Playwright drives Chrome at 1920x1080 and captures frames over the DevTools screencast. Each beat lasts at least as long as its audio. `overlay.js` (injected into the recording browser only, never the app) draws the cursor, click ripples, highlights, captions and the wait counter. |
| Edit | `assemble.py` | Retimes the frames (Claude waits 8x faster, never under 1.6 s), lays each beat's audio at its start, normalises loudness, encodes H.264 + AAC. |
| Check | `check_narration.py` | Transcribes the result with Whisper and diffs it against the script, to catch mispronounced words. |

## Making it again

```sh
# 1. A clean app with the key (from the repo root)
mix ecto.reset
ANTHROPIC_API_KEY=... mix phx.server

# 2. The tools (once)
cd demo/video
uv venv .venv && uv pip install -p .venv/bin/python torch --index-url https://download.pytorch.org/whl/cpu
uv pip install -p .venv/bin/python -r requirements.txt
pip install playwright        # for record.py; it uses the installed Google Chrome

# 3. Voice, recording, edit, check
.venv/bin/python tts.py
python3 record.py
.venv/bin/python assemble.py
.venv/bin/python check_narration.py
```

Claude's answers differ between takes, so the coach may need a follow-up question; the
recorder asks one when the first reply proposes no change. The final take ran 2:52.
