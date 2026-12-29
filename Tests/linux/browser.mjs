// Opens the settings window in a real Chromium and uses it like a person. Needs CHROME and Node 22 or later.
import { spawn, execFileSync } from "node:child_process"
import { readFileSync, writeFileSync } from "node:fs"
const app = process.argv[2], home = process.env.HOME, shots = process.env.SHOTS
const saved = () => JSON.parse(readFileSync(home + "/.config/lyric-captions/config.json"))
let bad = 0
const check = (what, ok, more = "") => { console.log((ok ? "PASS " : "FAIL ") + "window: " + what + (ok ? "" : ": " + JSON.stringify(more))); if (!ok) bad = 1 }
const wait = ms => new Promise(r => setTimeout(r, ms))
execFileSync(app, ["set", "island", "off"]); execFileSync(app, ["set", "y", "0.9"]); execFileSync(app, ["open"]); await wait(500)
const link = readFileSync(process.env.W_OPENED, "utf8").trim().split("\n").at(-1).match(/--app=(\S+)/)[1]
const chrome = spawn(process.env.CHROME, ["--headless=new", "--no-sandbox", "--disable-gpu", "--remote-debugging-port=9333", "--user-data-dir=" + home + "/chrome", "--window-size=680,860", "about:blank"], { stdio: "ignore" })
let tab
for (let i = 0; i < 60 && !tab; i++) { await wait(250); try { tab = (await (await fetch("http://127.0.0.1:9333/json")).json()).find(t => t.type === "page") } catch {} }
const ws = new WebSocket(tab.webSocketDebuggerUrl); await new Promise(r => ws.onopen = r)
let id = 0; const waiting = {}, errors = []
ws.onmessage = m => { const d = JSON.parse(m.data); if (d.id) waiting[d.id](d.result ?? d.error); if (d.method === "Runtime.exceptionThrown" || (d.method === "Log.entryAdded" && d.params.entry.level === "error")) errors.push(JSON.stringify(d.params).slice(0, 400)) }
const cdp = (method, params = {}) => new Promise(r => { waiting[++id] = r; ws.send(JSON.stringify({ id, method, params })) })
const js = async e => (await cdp("Runtime.evaluate", { expression: e, awaitPromise: true, returnByValue: true })).result?.value
const shot = async name => { if (shots) writeFileSync(`${shots}/${name}.png`, Buffer.from((await cdp("Page.captureScreenshot", { captureBeyondViewport: true })).data, "base64")) }
const spot = q => js(`(()=>{const e=document.querySelector(${JSON.stringify(q)});e.scrollIntoView({block:"center"});const r=e.getBoundingClientRect();return[r.x+r.width/2,r.y+r.height/2,r.width,r.height]})()`)
const mouse = (type, x, y) => cdp("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons: type === "mouseReleased" ? 0 : 1, clickCount: 1 })
const click = async q => { const [x, y] = await spot(q); await mouse("mousePressed", x, y); await mouse("mouseReleased", x, y); await wait(350) }
const drag = async (q, dx, dy) => { const [x, y] = await spot(q); await mouse("mousePressed", x, y); for (let i = 1; i <= 5; i++) await mouse("mouseMoved", x + dx * i / 5, y + dy * i / 5); await mouse("mouseReleased", x + dx, y + dy); await wait(350) }
for (const d of ["Runtime", "Log", "Page"]) await cdp(d + ".enable")
await cdp("Emulation.setDeviceMetricsOverride", { width: 680, height: 860, deviceScaleFactor: 1, mobile: false })
await cdp("Page.navigate", { url: link }); await wait(1800)
check("opens with the real settings", await js(`document.querySelector("[data-k=size]").value`) === String(saved().size))
check("the key leaves the address bar", await js("location.href.includes('#')") === false)
check("the font list is filled", await js(`document.querySelector("#font").options.length`) > 3)
execFileSync(app, ["set", "size", "64"]); await wait(1500); check("follows a change made elsewhere", await js(`document.querySelector("[data-k=size]").value`) === "64")
await drag("#stage", 0, -120); check("dragging the line moves it up", saved().y < 0.6, saved().y)
await drag("#stage", 60, 20); check("and to the side", saved().x > 0.55, saved().x)
await click("[data-island='1']"); check("switches to the island", saved().island === true && await js(`document.querySelector("#stage").offsetParent===null && document.querySelector("[data-k=island_title]").offsetParent!==null`))
await click("[data-k=island_title]"); await click("[data-k=island_buttons]"); check("title and buttons can be switched off", !saved().island_title && !saved().island_buttons)
await shot("island"); await click("[data-island='0']")
await click("[data-back=colour]"); check("adds a colour behind the words", saved().background === 0.6)
await js(`(async()=>{const c=document.createElement("canvas");c.width=300;c.height=400;const g=c.getContext("2d"),l=g.createLinearGradient(0,0,300,400);l.addColorStop(0,"#f59e0b");l.addColorStop(.5,"#be185d");l.addColorStop(1,"#1e3a8a");g.fillStyle=l;g.fillRect(0,0,300,400);const b=await new Promise(r=>c.toBlob(r,"image/png")),d=new DataTransfer();d.items.add(new File([b],"मेरी photo.png"));const i=document.querySelector("#picfile");i.files=d.files;i.dispatchEvent(new Event("change"))})()`); await wait(1800)
check("adds a picture and shows it", saved().background_picture.endsWith(".png") && await js(`document.querySelector("#pic").naturalWidth`) === 300)
await drag("#crop", 0, 60); check("dragging the frame chooses the part that shows", saved().picture_y > 0.6, saved().picture_y)
check("the frame stays on the picture", await js(`(()=>{const a=document.querySelector("#frame").getBoundingClientRect(),b=document.querySelector("#pic").getBoundingClientRect();return a.left>=b.left-1&&a.right<=b.right+1&&a.top>=b.top-1&&a.bottom<=b.bottom+1&&a.height>4})()`))
await click("[data-key=next]"); await cdp("Input.dispatchKeyEvent", { type: "keyDown", key: "ArrowRight", code: "ArrowRight", modifiers: 3 }); await wait(400)
check("records a new shortcut", saved().keys.next === "ctrl+alt+Right", saved().keys)
await click("[data-key=previous]"); await cdp("Input.dispatchKeyEvent", { type: "keyDown", key: "x", code: "KeyX" }); check("refuses a key without Ctrl or Alt", await js(`!document.querySelector("#say").hidden`) && saved().keys.previous === "ctrl+alt+b")
await js("document.activeElement.blur(); document.querySelector('#say').hidden=true; scrollTo(0,0)"); await shot("line")
await cdp("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: "dark" }] }); await shot("dark")
await cdp("Emulation.setDeviceMetricsOverride", { width: 380, height: 800, deviceScaleFactor: 1, mobile: false }); await js("scrollTo(0,0)"); check("fits a narrow window", await js("document.documentElement.scrollWidth<=380")); await shot("narrow")
await click("#reset"); await click("#reset"); check("resets the look, keeps the shortcuts", saved().size === 40 && saved().keys.next === "ctrl+alt+Right" && !saved().background_picture)
check("no errors in the page", errors.length === 0, errors)
await click("#quit"); await wait(900); check("quits the app and says so", await js(`!document.querySelector("#gone").hidden`)); await shot("gone")
chrome.kill(); execFileSync(app, ["open"]); await wait(500); process.exit(bad)
