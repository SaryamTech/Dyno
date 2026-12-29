"use strict";
var api = require("@launcher/api"), path = require("node:path"), data = require("./data.json");
module.exports = { __esModule: true, default: async (launch) => {
  const results = {};
  const check = async (name, work) => { try { results[name] = (await work()) === true ? "ok" : "wrong"; } catch (error) { results[name] = String(error.message); } };
  await check("arguments", () => launch.arguments.city === "Pune");
  await check("preferences", () => api.getPreferenceValues().word === "given");
  await check("url", () => { const url = new URL("/b?x=1&y=a%20b#end", "https://user@example.com:8080/a"); url.searchParams.set("x", "2"); return url.href === "https://user@example.com:8080/b?x=2&y=a+b#end" && url.origin === "https://example.com:8080"; });
  await check("badURL", () => { try { new URL("nowhere"); return false; } catch (error) { return error instanceof TypeError; } });
  await check("text", () => new TextDecoder().decode(new TextEncoder().encode("Grüße 👋")) === "Grüße 👋");
  await check("base64", () => btoa("Dyno!") === "RHlubyE=" && atob("RHlubyE=") === "Dyno!");
  await check("timers", async () => { const seen = []; const repeat = setInterval(() => seen.push("tick"), 20); await new Promise((done) => setTimeout(done, 130)); clearInterval(repeat); const count = seen.length; await new Promise((done) => setTimeout(done, 60)); return count >= 2 && seen.length === count; });
  await check("cancelledTimer", async () => { let ran = false; clearTimeout(setTimeout(() => { ran = true; }, 10)); await new Promise((done) => setTimeout(done, 40)); return !ran; });
  await check("path", () => path.join("a", "..", "b", "c.txt") === "b/c.txt" && path.extname("x/y.tar.gz") === ".gz");
  await check("json", () => data.answer === 42);
  await check("cache", () => { const cache = new api.Cache({ namespace: "probe" }); cache.set("a", "1"); const had = cache.get("a") === "1" && !cache.isEmpty; cache.clear(); return had && cache.isEmpty && cache.get("a") === undefined; });
  await check("storage", async () => { await api.LocalStorage.setItem("n", 7); return (await api.LocalStorage.getItem("n")) === 7 && (await api.LocalStorage.getItem("none")) === undefined; });
  await check("abort", async () => { const stop = new AbortController(); stop.abort(); try { await fetch("https://example.com", { signal: stop.signal }); return false; } catch (error) { return error.name === "AbortError"; } });
  await check("fetch", async () => {
    const response = await fetch(launch.arguments.address, { method: "POST", headers: { "Content-Type": "application/json", "X-Word": "given" }, body: JSON.stringify({ stream: true }) });
    return response.ok && response.headers.get("content-type") === "text/event-stream" && (await response.json()).answer === 42;
  });
  await check("localFile", async () => { try { await fetch("file:///etc/hosts"); return false; } catch (error) { return /http/.test(error.message); } });
  await check("outside", () => { try { require("../../secret"); return false; } catch { return true; } });
  await check("uuid", () => /^[0-9a-f-]{36}$/.test(crypto.randomUUID()));
  await check("unsupported", () => { try { api.AI.ask("x"); return false; } catch (error) { return error.message === "AI.ask is not available in Dyno."; } });
  await api.LocalStorage.setItem("results", JSON.stringify(results));
} };
