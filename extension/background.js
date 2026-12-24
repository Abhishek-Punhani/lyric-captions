// Passes messages between the player's tab and the Lyric Captions app on this Mac. Nothing leaves
// the computer from here: the only address it can reach is 127.0.0.1.
const APP = "ws://127.0.0.1:47823/";
const players = new Map(); // port -> its latest state
let socket = null, retry = null, active = null;

const open = () => socket?.readyState === WebSocket.OPEN;

function connect() {
  if (socket || !players.size) return;
  clearTimeout(retry);
  const s = socket = new WebSocket(APP);
  s.onopen = () => { s.send('{"type":"hello"}'); const state = players.get(active); if (state) s.send(JSON.stringify(state)); active?.postMessage({ type: "refresh" }); };
  s.onmessage = (e) => {
    let m; try { m = JSON.parse(e.data); } catch { return; }
    if (["playpause", "next", "previous"].includes(m.press)) active?.postMessage({ press: m.press });
  };
  s.onclose = () => { if (socket === s) { socket = null; retry = setTimeout(connect, 3000); } };
}

function gone() { if (open()) socket.send(JSON.stringify({ type: "gone" })); }

chrome.runtime.onConnect.addListener((port) => {
  if (port.name !== "player") return;
  players.set(port, null);
  active ??= port;
  port.onMessage.addListener((state) => {
    players.set(port, state);
    // With two player tabs, follow the one that is playing.
    if (port !== active && state.playing && !players.get(active)?.playing) active = port;
    if (port === active && open()) socket.send(JSON.stringify(state));
    connect();
  });
  port.onDisconnect.addListener(() => {
    players.delete(port);
    if (port !== active) return;
    active = [...players.keys()][0] ?? null;
    if (active) active.postMessage({ type: "refresh" }); else { gone(); socket?.close(); }
  });
  connect();
});
