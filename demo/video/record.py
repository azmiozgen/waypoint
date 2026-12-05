"""
Records the Waypoint demo against the running dev server, with live Claude.

Drives Chrome with Playwright, captures frames over the DevTools screencast (1920x1080),
and paces each narration beat to its audio length. Waits for Claude are marked so the
editor can speed them up; an on-screen counter shows the real seconds while it does.

Writes frames/*.jpg, frames/index.json and marks.json next to this file.

Usage: python3 record.py
"""

import asyncio
import base64
import json
import shutil
import time
from pathlib import Path

from playwright.async_api import async_playwright

HERE = Path(__file__).resolve().parent
BASE = 'http://127.0.0.1:4000'
VIEW = {'width': 1600, 'height': 900}
SCALE = 1.2
GAP = 0.3
OVERLAY = (HERE / 'overlay.js').read_text()


class Recorder:
    def __init__(self, page, durations):
        self.page = page
        self.durations = durations
        self.beats = []
        self.waits = []
        self.frames = []
        self.mouse = (VIEW['width'] / 2, VIEW['height'] / 2)
        self.frame_dir = HERE / 'frames'

    # Capture

    async def start_capture(self):
        if self.frame_dir.exists():
            shutil.rmtree(self.frame_dir)
        self.frame_dir.mkdir()
        self.cdp = await self.page.context.new_cdp_session(self.page)
        self.cdp.on('Page.screencastFrame', self.on_frame)
        await self.cdp.send('Page.startScreencast', {
            'format': 'jpeg', 'quality': 92, 'maxWidth': 1920, 'maxHeight': 1080,
            'everyNthFrame': 1,
        })

    def on_frame(self, params):
        name = f'{len(self.frames):06d}.jpg'
        (self.frame_dir / name).write_bytes(base64.b64decode(params['data']))
        self.frames.append([params['metadata']['timestamp'], name])
        asyncio.ensure_future(
            self.cdp.send('Page.screencastFrameAck', {'sessionId': params['sessionId']}))

    async def stop_capture(self):
        await self.cdp.send('Page.stopScreencast')
        (self.frame_dir / 'index.json').write_text(json.dumps(self.frames))
        marks = {'beats': self.beats, 'waits': self.waits, 'end': time.time()}
        (HERE / 'marks.json').write_text(json.dumps(marks, indent=1))

    # Pacing

    async def beat(self, beat_id, actions=None):
        start = time.time()
        if actions:
            await actions()
        audio = self.durations[beat_id]
        while time.time() - start - self.waited_since(start) < audio + GAP:
            await asyncio.sleep(0.05)
        self.beats.append({'id': beat_id, 'start': start, 'end': time.time(), 'audio': audio})

    def waited_since(self, start):
        return sum(b - a for a, b in self.waits if a >= start)

    async def claude_wait(self, condition, since):
        start = time.time()
        await self.page.evaluate('ms => window.__recWait(ms)', since * 1000)
        await condition()
        await self.page.evaluate('() => window.__recWait(null)')
        await asyncio.sleep(0.4)
        self.waits.append([start, time.time()])

    async def pause(self, seconds):
        await asyncio.sleep(seconds)

    # Page helpers

    async def connected(self):
        await self.page.wait_for_selector('[data-phx-main].phx-connected')

    async def chip(self, text):
        await self.page.evaluate('t => window.__recChip(t)', text)

    async def scroll_to(self, selector, offset=90):
        await self.page.evaluate(
            '([s, o]) => window.__recScrollTo(s, o, 900)', [selector, offset])
        await asyncio.sleep(1.0)

    async def scroll_top(self):
        await self.page.evaluate('() => window.__recScroll(0, 900)')
        await asyncio.sleep(1.0)

    async def spot(self, selector, seconds=2.2, pad=8, last=False):
        locator = self.page.locator(selector)
        locator = locator.last if last else locator.first
        await locator.evaluate(
            '(el, [ms, p]) => window.__recSpot(el, ms, p)', [int(seconds * 1000), pad])

    async def box(self, locator):
        box = await locator.bounding_box()
        if box is None or box['y'] < 70 or box['y'] + box['height'] > VIEW['height'] - 70:
            await locator.evaluate(
                'el => window.__recScrollToEl(el, (window.innerHeight - el.offsetHeight) / 2, 800)')
            await asyncio.sleep(0.9)
            box = await locator.bounding_box()
        return box

    async def move_to(self, selector, seconds=0.45):
        box = await self.box(self.page.locator(selector).first)
        target = (box['x'] + box['width'] / 2, box['y'] + box['height'] / 2)
        steps = max(8, int(seconds * 60))
        (x0, y0), (x1, y1) = self.mouse, target
        for i in range(1, steps + 1):
            t = i / steps
            e = t * t * (3 - 2 * t)
            await self.page.mouse.move(x0 + (x1 - x0) * e, y0 + (y1 - y0) * e)
            await asyncio.sleep(seconds / steps)
        self.mouse = target

    async def click(self, selector):
        await self.move_to(selector)
        await asyncio.sleep(0.15)
        await self.page.mouse.down()
        await self.page.mouse.up()
        await asyncio.sleep(0.3)

    async def type(self, selector, text):
        await self.click(selector)
        await self.page.keyboard.type(text, delay=35)

    async def choose(self, selector, value):
        await self.move_to(selector)
        x, y = self.mouse
        await self.page.evaluate('([x, y]) => window.__recRipple(x, y)', [x, y])
        await self.page.locator(selector).select_option(value)
        await asyncio.sleep(0.4)

    async def coach_messages(self):
        return await self.page.locator('#coach-messages li[id^="coach-message-"]').count()

    async def coach_reply(self, count):
        await self.page.wait_for_function(
            'n => document.querySelectorAll(\'#coach-messages li[id^="coach-message-"]\')'
            '.length >= n', arg=count, timeout=90_000)

    async def ask_coach(self, message):
        before = await self.coach_messages()
        await self.type('#coach-form input[type="text"]', message)
        await self.page.keyboard.press('Enter')
        return before + 2


async def demo(rec):
    page = rec.page
    await page.goto(BASE + '/')
    await rec.connected()
    await rec.start_capture()
    await rec.pause(0.8)

    async def intro():
        await rec.pause(rec.durations['intro'] - 2.5)
        await rec.move_to('#load-demo', seconds=1.2)

    await rec.beat('intro', intro)

    clicked = time.time()
    await rec.click('#load-demo')
    await page.wait_for_url('**/profiles/*')
    await rec.connected()
    profile_id = page.url.rstrip('/').split('/')[-1]
    await rec.chip('Core 1 of 5 · Skill profile')

    async def profile():
        await rec.spot('#plan-header', 2.5)
        await rec.pause(1.6)
        await rec.scroll_to('#skills-panel', 80)
        await rec.spot('#skills-panel', 3)

    await rec.beat('profile', profile)

    async def goal():
        await rec.scroll_to('#goal-panel', 120)
        await rec.spot('#goal-panel p', 4)
        await rec.pause(4.5)
        await rec.spot('#interpret-goal', 3)
        await rec.move_to('#interpret-goal', 0.8)

    await rec.beat('goal', goal)
    await rec.claude_wait(
        lambda: page.wait_for_selector('#goal-outcome', timeout=90_000), clicked)
    interpreted = time.time()
    await rec.spot('#goal-outcome', 2)
    await rec.pause(0.8)
    await rec.chip('Core 2 of 5 · Gap analysis')

    async def gaps():
        await rec.scroll_to('#gap-panel', 80)
        await rec.spot('#gaps > li:nth-child(1)', 3)
        await rec.move_to('#gaps > li:nth-child(1)', 0.8)
        await rec.pause(3.5)
        quicker = '#gaps li:has-text("quicker")'
        await rec.spot(quicker, 4)
        await rec.move_to(quicker, 0.8)
        await rec.pause(4)
        prerequisite = '#gaps li:has-text("Needed for")'
        await rec.move_to(prerequisite, 0.8)
        await rec.spot(prerequisite, 3.5)

    await rec.beat('gaps', gaps)
    await rec.chip('Core 3 of 5 · Learning path')

    async def path():
        await rec.scroll_to('#path-panel', 80)
        await rec.spot('#steps', 5)
        await rec.move_to('#steps', 1.0)

    await rec.beat('path', path)
    await rec.claude_wait(
        lambda: page.wait_for_selector('#tailor-outcome', timeout=90_000), interpreted)

    async def tailored():
        await rec.scroll_to('#next-step', 90)
        await rec.spot('#next-step', 5)

    await rec.beat('tailored', tailored)
    await rec.chip('Core 4 of 5 · Progress check')

    async def done():
        await rec.click('#complete-next')
        await rec.pause(0.8)
        await rec.scroll_top()
        await rec.spot('#progress', 3.5)

    await rec.beat('done', done)

    async def add():
        await rec.scroll_to('#requirement-form', 300)
        await rec.type('#requirement-form input[type="text"]', 'Kubernetes')
        await rec.choose('#requirement-form select', '2')
        await rec.click('#requirement-form button')

    await rec.beat('add', add)
    await rec.chip('Extension · Target date and pace')

    async def changed():
        await rec.scroll_top()
        await rec.spot('#change-summary', 6)
        await rec.pause(6.5)
        await rec.spot('#pace', 5)
        await rec.move_to('#keep-date', 1.0)

    await rec.beat('changed', changed)

    async def on_track():
        await rec.click('#keep-date')
        await rec.spot('#pace', 2)

    await rec.beat('on_track', on_track)
    await rec.chip('Core 5 of 5 · Agent feature: a coach')

    async def coach_ask():
        await page.evaluate('() => document.querySelector("#flash-info")?.click()')
        await rec.scroll_to('#coach-panel', 120)
        rec.expected = await rec.ask_coach(
            'Can I start with Phoenix instead of Elixir? Elixir syntax looks dull.')

    asked = time.time()
    await rec.beat('coach_ask', coach_ask)
    await rec.claude_wait(lambda: rec.coach_reply(rec.expected), asked)
    if await page.locator('#coach-proposals button').count() == 0:
        asked = time.time()
        expected = await rec.ask_coach('OK, then put Phoenix first.')
        await rec.claude_wait(lambda: rec.coach_reply(expected), asked)

    async def coach_reply():
        await rec.scroll_to('#coach-panel', 60)
        await rec.spot('#coach-messages li[id^="coach-message-"]', 4.5, last=True)
        await rec.pause(5)
        await rec.spot('#coach-proposals', 3)
        await rec.move_to('#coach-proposals button', 0.8)

    await rec.beat('coach_reply', coach_reply)

    async def coach_applied():
        phoenix = page.locator('#coach-proposals button', has_text='Phoenix')
        selector = '#coach-proposals button'
        if await phoenix.count() > 0:
            selector = '#coach-proposals button:has-text("Phoenix")'
        await rec.click(selector)
        await rec.pause(0.6)
        await rec.scroll_top()
        await rec.spot('#change-summary', 4)

    await rec.beat('coach_applied', coach_applied)
    await rec.chip('When Claude fails')

    async def outage():
        await rec.scroll_to('#agent-panel', 380)
        await rec.spot('#agent-runs', 4)
        await rec.pause(4.5)
        await rec.choose('#fault', 'server_error')

    await rec.beat('outage', outage)

    async def offline():
        await rec.scroll_to('#coach-panel', 60)
        expected = await rec.ask_coach('Skip JavaScript please')
        await rec.coach_reply(expected)
        await rec.pause(0.5)
        await rec.scroll_to('#coach-panel', 60)
        await rec.spot('#coach-messages li[id^="coach-message-"]', 4, last=True)

    await rec.beat('offline', offline)

    async def hang():
        await rec.scroll_to('#agent-panel', 380)
        await rec.choose('#fault', 'timeout')
        await rec.scroll_to('#goal-panel', 120)
        await rec.click('#interpret-goal')
        await page.wait_for_function(
            '() => !document.querySelector("#interpret-goal").disabled', timeout=30_000)
        await rec.pause(0.4)
        await rec.spot('#goal-outcome', 4)

    await rec.beat('hang', hang)

    async def log():
        await rec.pause(1.0)
        await rec.scroll_to('#agent-panel', 380)
        await rec.spot('#agent-runs', 4)

    await rec.beat('log', log)
    await rec.chip(None)

    async def outro():
        await rec.choose('#fault', 'none')
        await rec.pause(0.8)
        await page.goto(f'{BASE}/api/profiles/{profile_id}/path')
        await rec.pause(0.5)
        await rec.chip('JSON API · GET /api/profiles/:id/path')
        # What Chrome's own Pretty-print checkbox does; it sits in a closed shadow root.
        await page.evaluate(
            '() => { const pre = document.querySelector("pre"); if (!pre) return;'
            ' pre.textContent = JSON.stringify(JSON.parse(pre.textContent), null, 2);'
            ' pre.style.fontSize = "15px" }')

    await rec.beat('outro', outro)
    await rec.pause(1.0)


async def main():
    durations = json.loads((HERE / 'audio' / 'durations.json').read_text())
    async with async_playwright() as p:
        browser = await p.chromium.launch(channel='chrome', headless=True)
        context = await browser.new_context(viewport=VIEW, device_scale_factor=SCALE,
                                            color_scheme='light')
        await context.add_init_script(OVERLAY)
        page = await context.new_page()
        rec = Recorder(page, durations)
        try:
            await demo(rec)
        finally:
            await rec.stop_capture()
            await page.screenshot(path=str(HERE / 'last.png'))
            await browser.close()
    print(f'{len(rec.frames)} frames, {len(rec.beats)} beats, {len(rec.waits)} waits')


if __name__ == '__main__':
    asyncio.run(main())
