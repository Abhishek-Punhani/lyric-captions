// Runs on the web player's page. Reads the song, the clock and the play button, and presses the
// page's own buttons when the app asks. It never reads the account, cookies or the lyrics view.
(() => {
  const el = (id) => document.querySelector(`[data-testid="${id}"]`);
  const text = (...ids) => { for (const id of ids) { const t = el(id)?.textContent.trim(); if (t) return t; } return ""; };
  const buttons = { playpause: "control-button-playpause", next: "control-button-skip-forward", previous: "control-button-skip-back" };

  // "3:07" or "1:02:03" to seconds.
  const seconds = (s) => /^\d+(:\d\d){1,2}$/.test(s) ? s.split(":").reduce((a, b) => a * 60 + Number(b), 0) : null;

  let playingLabel = null; // What the button says while music plays, in whatever language the page uses.
  let last = { second: null, at: 0 }, sent = "", port = null, stopped = false;

  function isPlaying() {
    const label = el(buttons.playpause)?.getAttribute("aria-label") ?? "";
    return playingLabel ? label === playingLabel : /pause/i.test(label);
  }

  function read() {
    const second = seconds(text("playback-position"));
    if (second === null) return null;
    const now = Date.now();
    // The clock moved on by one: music is playing, so this is the label that means "playing".
    if (last.second !== null && second === last.second + 1 && now - last.at < 2500) {
      playingLabel = el(buttons.playpause)?.getAttribute("aria-label") || playingLabel;
    }
    if (second !== last.second) last = { second, at: now };
    const meta = navigator.mediaSession?.metadata;
    const title = text("context-item-info-title") || meta?.title || "";
    const artist = text("context-item-info-artist", "context-item-info-subtitles") || meta?.artist || "";
    if (!title) return null;
    return { type: "state", title, artist, duration: seconds(text("playback-duration")) ?? 0, second, playing: isPlaying(), at: now };
  }

  function send(force) {
    if (stopped) return;
    const state = read();
    if (!state) return;
    const { at, ...rest } = state;
    const key = JSON.stringify(rest);
    if (!force && key === sent) return;
    sent = key;
    try { connect().postMessage(state); } catch { port = null; }
  }

  function connect() {
    if (port) return port;
    port = chrome.runtime.connect({ name: "player" });
    port.onMessage.addListener((m) => {
      if (m.type === "refresh") return send(true);
      const b = Object.hasOwn(buttons, m.press) ? el(buttons[m.press]) : null;
      if (b && !b.disabled) b.click();
    });
    port.onDisconnect.addListener(() => { port = null; if (!chrome.runtime?.id) stop(); });
    return port;
  }

  function stop() { stopped = true; observer.disconnect(); clearInterval(beat); } // The extension was updated or removed.

  let queued = false;
  const observer = new MutationObserver(() => {
    if (queued) return;
    queued = true;
    queueMicrotask(() => { queued = false; send(false); });
  });
  observer.observe(document.body, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ["aria-label"] });
  const beat = setInterval(() => (chrome.runtime?.id ? send(true) : stop()), 5000);
  send(true);
})();
