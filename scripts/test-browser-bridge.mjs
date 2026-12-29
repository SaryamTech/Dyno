import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync, statSync, rmSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import vm from "node:vm";

let cases = 0;
function check(name, test) {
  return Promise.resolve().then(test).then(() => { cases++; console.log(`PASS ${name}`); });
}

function frame(message) {
  const payload = Buffer.from(JSON.stringify(message));
  const header = Buffer.alloc(4);
  header.writeUInt32LE(payload.length);
  return Buffer.concat([header, payload]);
}
function decodeFrames(buffer) {
  const messages = [];
  for (let offset = 0; offset < buffer.length;) {
    const size = buffer.readUInt32LE(offset);
    assert.ok(size > 0 && offset + 4 + size <= buffer.length);
    messages.push(JSON.parse(buffer.subarray(offset + 4, offset + 4 + size)));
    offset += size + 4;
  }
  return messages;
}

const directory = mkdtempSync(join(tmpdir(), "dyno-bridge-test-"));
const helper = resolve(process.argv[2] || ".build/tests-native/DynoMediaHost");
const track = { title: "Test audio", author: "Fixture", paused: false, position: 20, duration: 120, url: "https://example.test/audio" };
function runHost(input) {
  return spawnSync(helper, [], { input, env: { ...process.env, DYNO_BRIDGE_DIRECTORY: directory }, maxBuffer: 262144, timeout: 5000 });
}

try {
  await check("native host stays disabled without an app heartbeat", () => {
    const result = runHost(frame({ sessionID: "test", track }));
    assert.equal(result.status, 0, result.stderr.toString());
    assert.deepEqual(decodeFrames(result.stdout), [{ enabled: false }]);
    assert.equal(existsSync(join(directory, "snapshot.json")), false);
  });

  await check("native host round-trips media and acknowledges commands", () => {
    const now = Date.now() / 1000;
    writeFileSync(join(directory, "enabled.json"), JSON.stringify(now));
    writeFileSync(join(directory, "command.json"), JSON.stringify({ id: "command1", sessionID: "test", action: "toggle", createdAt: now }));
    const result = runHost(Buffer.concat([
      frame({ sessionID: "test", track }),
      frame({ sessionID: "test", track: { ...track, paused: true }, acknowledgementID: "command1" })
    ]));
    assert.equal(result.status, 0, result.stderr.toString());
    const replies = decodeFrames(result.stdout);
    assert.equal(replies[0].command.id, "command1");
    assert.equal(replies[1].command, undefined);
    const snapshot = JSON.parse(readFileSync(join(directory, "snapshot.json")));
    assert.equal(snapshot.track.paused, true);
    assert.equal(snapshot.acknowledgementID, "command1");
    assert.equal(statSync(join(directory, "snapshot.json")).mode & 0o777, 0o600);
    assert.equal(statSync(directory).mode & 0o777, 0o700);
    assert.equal(existsSync(join(directory, "command.json")), false);
  });

  await check("expired heartbeats cannot publish media", () => {
    writeFileSync(join(directory, "enabled.json"), JSON.stringify(Date.now() / 1000 - 60));
    const before = readFileSync(join(directory, "snapshot.json"), "utf8");
    const result = runHost(frame({ sessionID: "test", track: { ...track, title: "Must not publish" } }));
    assert.equal(decodeFrames(result.stdout)[0].enabled, false);
    assert.equal(readFileSync(join(directory, "snapshot.json"), "utf8"), before);
  });

  await check("commands do not cross browser sessions", () => {
    const now = Date.now() / 1000;
    writeFileSync(join(directory, "enabled.json"), JSON.stringify(now));
    writeFileSync(join(directory, "command.json"), JSON.stringify({ id: "old", sessionID: "another-session", action: "toggle", createdAt: now }));
    const result = runHost(frame({ sessionID: "test", track }));
    assert.equal(decodeFrames(result.stdout)[0].command, undefined);
  });

  await check("expired commands are never delivered", () => {
    const now = Date.now() / 1000;
    writeFileSync(join(directory, "enabled.json"), JSON.stringify(now));
    writeFileSync(join(directory, "command.json"), JSON.stringify({ id: "expired", sessionID: "test", action: "toggle", createdAt: now - 10 }));
    const result = runHost(frame({ sessionID: "test", track }));
    assert.equal(decodeFrames(result.stdout)[0].command, undefined);
  });

  await check("host rejects oversized and truncated native frames", () => {
    const oversized = Buffer.alloc(4);
    oversized.writeUInt32LE(131073);
    assert.equal(runHost(oversized).status, 1);
    assert.equal(runHost(Buffer.from([5, 0, 0, 0, 123])).status, 1);
    assert.equal(runHost(frame({ sessionID: "test", track: { ...track, duration: "not a number" } })).status, 1);
  });

  const reports = [];
  let listener;
  const audio = { readyState: 4, ended: false, currentTime: 20, duration: 120, paused: false, muted: false, volume: 1,
    pause() { this.paused = true; }, async play() { this.paused = false; } };
  const video = { ...audio, paused: true };
  const context = vm.createContext({
    browser: { runtime: {
      onMessage: { addListener(callback) { listener = callback; } },
      sendMessage(message) { reports.push(message); return Promise.resolve({ enabled: false }); }
    } },
    document: { title: "Audio fixture", querySelectorAll: () => [video, audio], querySelector: () => null, addEventListener() {} },
    navigator: { mediaSession: { metadata: { title: "Audio title", artist: "Audio artist" } } },
    location: { hostname: "example.test", href: "https://example.test/audio" },
    setInterval() {}, Date, Number, String, Array, Math, Error
  });
  vm.runInContext(readFileSync("browser-extension/content.js", "utf8"), context);
  await Promise.resolve();

  await check("content script does not inspect media before opt-in", () => {
    assert.equal(reports.filter(message => message.type === "dyno-report").length, 0);
  });
  await check("content script reports playing HTML audio over paused video", async () => {
    await listener({ type: "dyno-enabled", enabled: true });
    const report = reports.at(-1);
    assert.equal(report.track.title, "Audio title");
    assert.equal(report.track.author, "Audio artist");
    assert.equal(report.track.paused, false);
  });
  await check("content controls toggle, rewind and clamp seeking", async () => {
    assert.equal((await listener({ type: "dyno-command", action: "toggle" })).ok, true);
    assert.equal(audio.paused, true);
    video.readyState = 0;
    video.currentTime = 0;
    await listener({ type: "dyno-command", action: "toggle" });
    assert.equal(audio.paused, false);
    await listener({ type: "dyno-command", action: "back" });
    assert.equal(audio.currentTime, 10);
    await listener({ type: "dyno-command", action: "seek", position: 999 });
    assert.equal(audio.currentTime, 120);
    assert.match((await listener({ type: "dyno-command", action: "next" })).error, /next-track/);
    assert.match((await listener({ type: "dyno-command", action: "seek", position: Infinity })).error, /Seeking/);
  });

  let backgroundListener;
  const sentCommands = [];
  const nativeMessages = [];
  const background = vm.createContext({
    crypto: { randomUUID: () => "session-fixture" },
    browser: {
      runtime: {
        onMessage: { addListener(callback) { backgroundListener = callback; } },
        connectNative: () => ({ onMessage: { addListener() {} }, onDisconnect: { addListener() {} }, postMessage(message) { nativeMessages.push(message); } })
      },
      tabs: { query: async () => [], onRemoved: { addListener() {} },
        async sendMessage(tabID, message, options) { sentCommands.push({ tabID, message, options }); return { ok: true }; } }
    }, setInterval() {}, Date, Map, Set, Promise, Array, Number, String, Error
  });
  vm.runInContext(readFileSync("browser-extension/background.js", "utf8"), background);
  await check("background chooses playing source and routes commands to its frame once", async () => {
    background.connect();
    await background.receiveReply({ enabled: true });
    backgroundListener({ type: "dyno-report", track: { ...track, paused: true }, activity: 300, audible: true }, { tab: { id: 1 }, frameId: 0, url: track.url });
    backgroundListener({ type: "dyno-report", track, activity: 200, audible: true }, { tab: { id: 2 }, frameId: 7, url: track.url });
    assert.equal(background.chooseMedia().tabID, 2);
    background.sendPoll();
    const reply = { enabled: true, command: { id: "route", sessionID: "session-fixture", action: "toggle" } };
    await background.receiveReply(reply);
    await background.receiveReply(reply);
    assert.equal(sentCommands.length, 1);
    assert.equal(sentCommands[0].tabID, 2);
    assert.equal(sentCommands[0].options.frameId, 7);
    assert.equal(nativeMessages.at(-1).acknowledgementID, "route");
    await background.receiveReply({ enabled: false });
    assert.equal(background.chooseMedia(), null);
  });
  console.log(`Executed ${cases} browser bridge integration cases.`);
} finally { rmSync(directory, { recursive: true, force: true }); }
