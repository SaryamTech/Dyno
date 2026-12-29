let port = null;
let enabled = false;
let sessionID = crypto.randomUUID();
let selected = null;
let acknowledgementID = null;
let commandError = null;
const reports = new Map();
const handled = new Set();

function chooseMedia(now = Date.now()) {
  for (const [key, report] of reports) {
    if (now - report.receivedAt > 3500) reports.delete(key);
  }
  return Array.from(reports.values()).sort((left, right) =>
    Number(left.track.paused) - Number(right.track.paused) ||
    Number(right.audible) - Number(left.audible) || right.activity - left.activity)[0] || null;
}

async function broadcastEnabled() {
  const tabs = await browser.tabs.query({});
  await Promise.all(tabs.map(tab => browser.tabs.sendMessage(tab.id,
    { type: "dyno-enabled", enabled }).catch(() => {})));
}

function sendPoll() {
  if (!port) return;
  selected = enabled ? chooseMedia() : null;
  port.postMessage({ sessionID, track: selected?.track || null, acknowledgementID, commandError });
}

async function receiveReply(reply) {
  if (enabled !== (reply.enabled === true)) {
    enabled = reply.enabled === true;
    if (!enabled) reports.clear();
    await broadcastEnabled();
  }
  const command = reply.command;
  if (!enabled || !command || command.sessionID !== sessionID || handled.has(command.id)) return;
  handled.add(command.id);
  if (handled.size > 64) handled.delete(handled.values().next().value);
  try {
    if (!selected) throw new Error("No active media tab is available.");
    const result = await browser.tabs.sendMessage(selected.tabID,
      { type: "dyno-command", action: command.action, position: command.position }, { frameId: selected.frameID });
    if (!result?.ok) throw new Error(result?.error || "The media tab did not respond.");
    commandError = null;
  } catch (error) { commandError = String(error.message).slice(0, 512); }
  acknowledgementID = command.id;
  sendPoll();
}

function connect() {
  try {
    sessionID = crypto.randomUUID();
    acknowledgementID = null;
    commandError = null;
    handled.clear();
    port = browser.runtime.connectNative("com.dynoapp.media");
    port.onMessage.addListener(reply => receiveReply(reply).catch(() => {}));
    port.onDisconnect.addListener(() => {
      port = null;
      enabled = false;
      reports.clear();
      broadcastEnabled().catch(() => {});
    });
  } catch { port = null; }
}

browser.runtime.onMessage.addListener((message, sender) => {
  if (message.type === "dyno-ready") return Promise.resolve({ enabled });
  if (!enabled || message.type !== "dyno-report" || !sender.tab || !/^https?:/.test(sender.url || "")) return;
  const key = `${sender.tab.id}:${sender.frameId || 0}`;
  if (!message.track) { reports.delete(key); return; }
  reports.set(key, { track: message.track, tabID: sender.tab.id, frameID: sender.frameId || 0,
    activity: Number.isFinite(message.activity) ? message.activity : 0,
    audible: message.audible === true, receivedAt: Date.now() });
});

browser.tabs.onRemoved.addListener(tabID => {
  for (const [key, report] of reports) if (report.tabID === tabID) reports.delete(key);
});

setInterval(() => {
  if (!port) connect();
  try { sendPoll(); } catch { port = null; enabled = false; }
}, 1000);
