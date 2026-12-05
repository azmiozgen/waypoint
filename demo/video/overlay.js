// Recording-only overlay, injected by record.py into the recording browser (never into
// the app): a visible cursor, click ripples, highlight boxes, a "waiting for Claude"
// counter, a caption chip and smooth scrolling. Lives under <html>, outside <body>, so
// LiveView patches never touch it.
(() => {
  const css = `
    #rec-cursor { position: fixed; left: 0; top: 0; z-index: 2147483647; pointer-events: none;
      transform: translate(-100px, -100px); filter: drop-shadow(0 1px 2px rgba(0,0,0,.35)); }
    .rec-ripple { position: fixed; width: 46px; height: 46px; margin: -23px 0 0 -23px;
      border-radius: 50%; border: 3px solid rgba(249,115,22,.95); pointer-events: none;
      z-index: 2147483646; animation: rec-ripple .6s ease-out forwards; }
    @keyframes rec-ripple { from { transform: scale(.25); opacity: 1 }
      to { transform: scale(1.5); opacity: 0 } }
    .rec-spot { position: absolute; border: 3px solid #f97316; border-radius: 14px;
      box-shadow: 0 0 0 7px rgba(249,115,22,.16); pointer-events: none;
      z-index: 2147483645; opacity: 0; transition: opacity .35s ease; }
    #rec-pill, #rec-chip { position: fixed; z-index: 2147483647; pointer-events: none;
      color: #fff; font: 600 16px/1.2 ui-sans-serif, system-ui, sans-serif;
      background: rgba(17,24,39,.9); display: none; }
    #rec-pill { left: 50%; bottom: 30px; transform: translateX(-50%); padding: 11px 18px;
      border-radius: 999px; }
    #rec-chip { left: 22px; bottom: 22px; padding: 10px 15px; border-radius: 10px; }
  `;

  const install = () => {
    if (document.getElementById('rec-cursor')) return;
    const root = document.documentElement;
    const style = document.createElement('style');
    style.textContent = css;
    root.appendChild(style);

    const cursor = document.createElement('div');
    cursor.id = 'rec-cursor';
    cursor.innerHTML = '<svg width="30" height="30" viewBox="0 0 30 30">' +
      '<path d="M5 3 L5 24 L10.5 18.8 L14.2 27 L18 25.3 L14.4 17.2 L22 17.2 Z" ' +
      'fill="#111827" stroke="#fff" stroke-width="1.8" stroke-linejoin="round"/></svg>';
    root.appendChild(cursor);

    for (const id of ['rec-pill', 'rec-chip']) {
      const el = document.createElement('div');
      el.id = id;
      root.appendChild(el);
    }

    document.addEventListener('mousemove', (e) => {
      cursor.style.transform = `translate(${e.clientX - 5}px, ${e.clientY - 3}px)`;
    }, true);
    document.addEventListener('mousedown', (e) => window.__recRipple(e.clientX, e.clientY), true);
  };

  window.__recRipple = (x, y) => {
    const ripple = document.createElement('div');
    ripple.className = 'rec-ripple';
    ripple.style.left = `${x}px`;
    ripple.style.top = `${y}px`;
    document.documentElement.appendChild(ripple);
    setTimeout(() => ripple.remove(), 700);
  };

  window.__recSpot = (el, ms, pad) => {
    const r = el.getBoundingClientRect();
    const spot = document.createElement('div');
    spot.className = 'rec-spot';
    Object.assign(spot.style, {
      left: `${r.left + scrollX - pad}px`, top: `${r.top + scrollY - pad}px`,
      width: `${r.width + 2 * pad}px`, height: `${r.height + 2 * pad}px`,
    });
    document.documentElement.appendChild(spot);
    requestAnimationFrame(() => { spot.style.opacity = '1'; });
    setTimeout(() => { spot.style.opacity = '0'; }, ms);
    setTimeout(() => spot.remove(), ms + 500);
    return true;
  };

  let waitTimer = null;
  window.__recWait = (sinceMs) => {
    const pill = document.getElementById('rec-pill');
    clearInterval(waitTimer);
    if (sinceMs === null) { pill.style.display = 'none'; return; }
    const tick = () => {
      const s = Math.max(0, Math.round((Date.now() - sinceMs) / 1000));
      pill.textContent = `Waiting for Claude · ${s} s (sped up)`;
    };
    tick();
    pill.style.display = 'block';
    waitTimer = setInterval(tick, 100);
  };

  window.__recChip = (text) => {
    const chip = document.getElementById('rec-chip');
    chip.textContent = text || '';
    chip.style.display = text ? 'block' : 'none';
  };

  window.__recScroll = (y, ms) => new Promise((resolve) => {
    const max = document.documentElement.scrollHeight - innerHeight;
    const from = scrollY;
    const to = Math.max(0, Math.min(max, y));
    const t0 = performance.now();
    const step = (now) => {
      const t = Math.min(1, (now - t0) / ms);
      const e = t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
      scrollTo(0, from + (to - from) * e);
      if (t < 1) requestAnimationFrame(step); else resolve();
    };
    requestAnimationFrame(step);
  });

  window.__recScrollToEl = (el, offset, ms) =>
    window.__recScroll(el.getBoundingClientRect().top + scrollY - offset, ms);

  window.__recScrollTo = (selector, offset, ms) => {
    const el = document.querySelector(selector);
    return el ? window.__recScrollToEl(el, offset, ms) : Promise.resolve();
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', install);
  } else {
    install();
  }
})();
