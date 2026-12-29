// Dyno's own compatibility layer for launcher extensions. It runs inside JavaScriptCore, before the extension's code.
// The native side provides one object, `native`, with: call(name, json, id), callSync(name, json), timer(id, ms, repeats), clearTimer(id), compile(source, file).
(function (global, native, environment) {
  "use strict";

  // ---------------------------------------------------------------- Talking to the app
  let nextCall = 1;
  const waiting = new Map();
  const call = (name, args = {}) => new Promise((resolve, reject) => {
    const id = nextCall++;
    waiting.set(id, { resolve, reject });
    native.call(name, JSON.stringify(args), id);
  });
  const callSync = (name, args = {}) => {
    const answer = JSON.parse(native.callSync(name, JSON.stringify(args)));
    if (answer.error) throw new Error(answer.error);
    return answer.value;
  };
  const unsupported = (what) => new Error(`${what} is not available in Dyno.`);
  const describe = (value) => value instanceof Error ? value.message || String(value) : typeof value === "string" ? value : (() => { try { return JSON.stringify(value); } catch { return String(value); } })();
  const fail = (error) => native.call("failed", JSON.stringify({ message: describe(error) }), 0);

  // ---------------------------------------------------------------- What a browser or Node would provide
  const timers = new Map();
  let nextTimer = 1;
  const addTimer = (handler, delay, repeats, args) => {
    const id = nextTimer++;
    timers.set(id, { run: () => handler(...args), repeats });
    native.timer(id, Math.max(repeats ? 10 : 0, Number(delay) || 0), repeats);
    return id;
  };
  global.setTimeout = (handler, delay, ...args) => addTimer(handler, delay, false, args);
  global.setInterval = (handler, delay, ...args) => addTimer(handler, delay, true, args);
  global.setImmediate = (handler, ...args) => addTimer(handler, 0, false, args);
  global.clearTimeout = global.clearInterval = global.clearImmediate = (id) => { if (timers.delete(id)) native.clearTimer(id); };
  global.queueMicrotask = (work) => { Promise.resolve().then(work).catch(fail); };
  const print = () => {};
  global.console = { log: print, info: print, warn: print, error: print, debug: print, trace: print };
  global.process = { env: { NODE_ENV: "production" }, platform: "darwin", arch: "arm64", version: "v20.0.0", versions: {}, argv: [], cwd: () => "/", nextTick: (work, ...args) => global.queueMicrotask(() => work(...args)), on() {}, exit() { throw unsupported("process.exit"); } };
  global.global = global;
  global.self = global;
  global.structuredClone = (value) => value === undefined ? undefined : JSON.parse(JSON.stringify(value));

  const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  const encodeBase64 = (bytes) => {
    let text = "";
    for (let i = 0; i < bytes.length; i += 3) {
      const n = (bytes[i] << 16) | ((bytes[i + 1] ?? 0) << 8) | (bytes[i + 2] ?? 0);
      text += alphabet[n >> 18] + alphabet[(n >> 12) & 63] + (i + 1 < bytes.length ? alphabet[(n >> 6) & 63] : "=") + (i + 2 < bytes.length ? alphabet[n & 63] : "=");
    }
    return text;
  };
  const decodeBase64 = (text) => {
    const clean = text.replace(/[^A-Za-z0-9+/]/g, "");
    const bytes = new Uint8Array(Math.floor((clean.length * 3) / 4));
    let held = 0, bits = 0, at = 0;
    for (const letter of clean) {
      held = (held << 6) | alphabet.indexOf(letter);
      bits += 6;
      if (bits >= 8) { bits -= 8; bytes[at++] = (held >> bits) & 255; }
    }
    return bytes;
  };
  global.TextEncoder = class { encode(text = "") { const escaped = unescape(encodeURIComponent(String(text))); return Uint8Array.from(escaped, (letter) => letter.charCodeAt(0)); } };
  global.TextDecoder = class {
    decode(input) {
      if (!input) return "";
      const bytes = input instanceof Uint8Array ? input : new Uint8Array(input.buffer ?? input);
      let text = "";
      for (let i = 0; i < bytes.length; i += 8192) text += String.fromCharCode(...bytes.subarray(i, i + 8192));
      try { return decodeURIComponent(escape(text)); } catch { return text; }
    }
  };
  global.btoa = (text) => encodeBase64(Uint8Array.from(String(text), (letter) => letter.charCodeAt(0)));
  global.atob = (text) => { let result = ""; for (const byte of decodeBase64(String(text))) result += String.fromCharCode(byte); return result; };
  global.crypto = { randomUUID: () => callSync("uuid") };

  class URLSearchParams {
    constructor(init = "") {
      this.pairs = [];
      if (typeof init === "string") {
        for (const part of init.replace(/^\?/, "").split("&")) {
          if (!part) continue;
          const at = part.indexOf("=");
          const read = (text) => { const plain = text.replace(/\+/g, " "); try { return decodeURIComponent(plain); } catch { return plain; } };
          this.pairs.push(at < 0 ? [read(part), ""] : [read(part.slice(0, at)), read(part.slice(at + 1))]);
        }
      } else {
        const entries = typeof init[Symbol.iterator] === "function" ? init : Object.entries(init);
        for (const [name, value] of entries) this.pairs.push([String(name), String(value)]);
      }
    }
    changed() { this.owner?.(this.toString()); }
    append(name, value) { this.pairs.push([String(name), String(value)]); this.changed(); }
    delete(name) { this.pairs = this.pairs.filter((pair) => pair[0] !== name); this.changed(); }
    get(name) { return this.pairs.find((pair) => pair[0] === name)?.[1] ?? null; }
    getAll(name) { return this.pairs.filter((pair) => pair[0] === name).map((pair) => pair[1]); }
    has(name) { return this.pairs.some((pair) => pair[0] === name); }
    set(name, value) {
      const at = this.pairs.findIndex((pair) => pair[0] === name);
      if (at < 0) this.pairs.push([name, String(value)]);
      else { this.pairs[at] = [name, String(value)]; this.pairs = this.pairs.filter((pair, i) => i <= at || pair[0] !== name); }
      this.changed();
    }
    sort() { this.pairs.sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0)); this.changed(); }
    forEach(work) { for (const [name, value] of this.pairs) work(value, name, this); }
    keys() { return this.pairs.map((pair) => pair[0])[Symbol.iterator](); }
    values() { return this.pairs.map((pair) => pair[1])[Symbol.iterator](); }
    entries() { return this.pairs[Symbol.iterator](); }
    [Symbol.iterator]() { return this.entries(); }
    toString() { const write = (text) => encodeURIComponent(text).replace(/%20/g, "+"); return this.pairs.map(([name, value]) => `${write(name)}=${write(value)}`).join("&"); }
  }
  class URL {
    constructor(address, base) {
      const parts = callSync("url", { address: String(address), base: base === undefined ? null : String(base) });
      if (!parts) throw new TypeError(`Invalid URL: ${address}`);
      Object.assign(this, parts);
      this.searchParams = new URLSearchParams(this.search);
      this.searchParams.owner = (text) => { this.search = text ? `?${text}` : ""; };
    }
    get host() { return this.port ? `${this.hostname}:${this.port}` : this.hostname; }
    get origin() { return `${this.protocol}//${this.host}`; }
    get href() { const user = this.username ? `${this.username}${this.password ? `:${this.password}` : ""}@` : ""; return `${this.protocol}${this.hostname ? "//" : ""}${user}${this.host}${this.pathname}${this.search}${this.hash}`; }
    toString() { return this.href; }
    toJSON() { return this.href; }
    static canParse(address, base) { try { new URL(address, base); return true; } catch { return false; } }
  }
  global.URL = URL;
  global.URLSearchParams = URLSearchParams;

  class AbortSignal {
    constructor() { this.aborted = false; this.listeners = []; }
    addEventListener(kind, work) { if (kind === "abort") this.listeners.push(work); }
    removeEventListener(kind, work) { this.listeners = this.listeners.filter((item) => item !== work); }
    throwIfAborted() { if (this.aborted) throw this.reason; }
  }
  global.AbortSignal = AbortSignal;
  global.AbortController = class {
    constructor() { this.signal = new AbortSignal(); }
    abort(reason) {
      if (this.signal.aborted) return;
      this.signal.aborted = true;
      this.signal.reason = reason ?? Object.assign(new Error("This operation was aborted"), { name: "AbortError" });
      for (const work of this.signal.listeners) work({ type: "abort" });
      this.signal.onabort?.({ type: "abort" });
    }
  };
  class Headers {
    constructor(init = {}) { this.map = new Map(); for (const [name, value] of init instanceof Headers ? init.map : Array.isArray(init) ? init : Object.entries(init ?? {})) this.map.set(String(name).toLowerCase(), String(value)); }
    get(name) { return this.map.get(String(name).toLowerCase()) ?? null; }
    has(name) { return this.map.has(String(name).toLowerCase()); }
    set(name, value) { this.map.set(String(name).toLowerCase(), String(value)); }
    append(name, value) { const old = this.get(name); this.set(name, old === null ? value : `${old}, ${value}`); }
    delete(name) { this.map.delete(String(name).toLowerCase()); }
    forEach(work) { this.map.forEach((value, name) => work(value, name, this)); }
    entries() { return this.map.entries(); }
    keys() { return this.map.keys(); }
    values() { return this.map.values(); }
    [Symbol.iterator]() { return this.map.entries(); }
  }
  class Response {
    constructor(answer) { this.status = answer.status; this.statusText = answer.statusText; this.ok = answer.status >= 200 && answer.status < 300; this.url = answer.url; this.headers = new Headers(answer.headers); this.data = answer.body; this.bodyUsed = false; }
    async bytes() { this.bodyUsed = true; return decodeBase64(this.data); }
    async arrayBuffer() { return (await this.bytes()).buffer; }
    async text() { return new TextDecoder().decode(await this.bytes()); }
    async json() { return JSON.parse(await this.text()); }
    clone() { return Object.assign(Object.create(Response.prototype), this); }
  }
  global.Headers = Headers;
  global.fetch = async (input, init = {}) => {
    init.signal?.throwIfAborted();
    const headers = new Headers(init.headers);
    let body = init.body ?? null;
    if (body instanceof URLSearchParams) { if (!headers.has("content-type")) headers.set("content-type", "application/x-www-form-urlencoded"); body = body.toString(); }
    const encoded = body === null ? null : encodeBase64(typeof body === "string" ? new TextEncoder().encode(body) : new Uint8Array(body.buffer ?? body));
    const request = call("fetch", { url: String(input?.url ?? input), method: init.method ?? "GET", headers: Object.fromEntries(headers.map), body: encoded });
    if (!init.signal) return new Response(await request);
    return new Response(await Promise.race([request, new Promise((_, reject) => init.signal.addEventListener("abort", () => reject(init.signal.reason)))]));
  };

  // ---------------------------------------------------------------- Components and hooks
  const elementMark = Symbol.for("react.element");
  const Fragment = Symbol.for("react.fragment");
  const makeElement = (type, props, key) => ({ $$typeof: elementMark, type, props, key: key === undefined || key === null ? null : String(key) });
  const jsx = (type, props, key) => makeElement(type, props ?? {}, key);
  const createElement = (type, props, ...children) => {
    const { key, ...rest } = props ?? {};
    if (children.length) rest.children = children.length === 1 ? children[0] : children;
    return makeElement(type, rest, key);
  };
  const isValidElement = (value) => value?.$$typeof === elementMark;

  let current = null; // the component being drawn
  let hookIndex = 0;
  const roots = [];
  let flushing = false;
  let scheduled = false;
  let streak = 0;

  const hook = (create) => {
    if (!current) throw new Error("Hooks can only be used while a component is being drawn.");
    const hooks = current.hooks;
    if (hookIndex >= hooks.length) hooks.push(create());
    return hooks[hookIndex++];
  };
  const same = (a, b) => a && b && a.length === b.length && a.every((value, i) => Object.is(value, b[i]));
  const schedule = () => {
    if (scheduled) return;
    scheduled = true;
    Promise.resolve().then(flush).catch(fail);
  };
  const useReducer = (reducer, initial, init) => {
    const instance = current;
    const state = hook(() => {
      const own = { value: init ? init(initial) : initial };
      own.dispatch = (action) => {
        const next = own.reducer(own.value, action);
        if (Object.is(next, own.value)) return;
        own.value = next;
        if (!instance.gone) schedule();
      };
      return own;
    });
    state.reducer = reducer;
    return [state.value, state.dispatch];
  };
  const useState = (initial) => useReducer((old, next) => (typeof next === "function" ? next(old) : next), undefined, () => (typeof initial === "function" ? initial() : initial));
  const useRef = (initial) => hook(() => ({ current: initial }));
  const useMemo = (work, needs) => {
    const memo = hook(() => ({}));
    if (!("value" in memo) || !same(memo.needs, needs)) { memo.value = work(); memo.needs = needs; }
    return memo.value;
  };
  const useCallback = (work, needs) => useMemo(() => work, needs);
  const useEffect = (work, needs) => {
    const effect = hook(() => ({ effect: true }));
    if (!needs || !same(effect.needs, needs)) { effect.pending = work; effect.needs = needs; }
  };
  const createContext = (fallback) => {
    const context = { fallback };
    context.Provider = { provides: context };
    context.Consumer = ({ children }) => children(useContext(context));
    return context;
  };
  const useContext = (context) => {
    if (!current) throw new Error("Hooks can only be used while a component is being drawn.");
    return current.context.has(context) ? current.context.get(context) : context.fallback;
  };
  let nextIdentifier = 1;
  const useId = () => hook(() => ({ id: `:d${nextIdentifier++}:` })).id;
  const useSyncExternalStore = (subscribe, read) => {
    const [, again] = useReducer((n) => n + 1, 0);
    const value = read();
    useEffect(() => subscribe(again), [subscribe]);
    return value;
  };
  const Children = {
    toArray: (children) => [children].flat(Infinity).filter((child) => child !== null && child !== undefined && typeof child !== "boolean"),
    map: (children, work) => Children.toArray(children).map(work),
    forEach: (children, work) => Children.toArray(children).forEach(work),
    count: (children) => Children.toArray(children).length,
    only: (children) => { if (!isValidElement(children)) throw new Error("Expected one element."); return children; },
  };
  class Component { constructor() { throw unsupported("The class component"); } }
  const React = {
    Fragment, Children, Component, PureComponent: Component, createElement, createContext, isValidElement,
    cloneElement: (element, props, ...children) => { const { key, ...rest } = props ?? {}; const merged = { ...element.props, ...rest }; if (children.length) merged.children = children.length === 1 ? children[0] : children; return makeElement(element.type, merged, key ?? element.key); },
    memo: (type) => ({ wraps: type }), forwardRef: (render) => ({ wraps: (props) => render(props, props.ref ?? null) }), lazy: () => { throw unsupported("React.lazy"); },
    StrictMode: Fragment, Suspense: Fragment,
    useState, useReducer, useRef, useMemo, useCallback, useEffect, useLayoutEffect: useEffect, useInsertionEffect: useEffect, useContext, useId, useSyncExternalStore,
    useImperativeHandle: (ref, create, needs) => useEffect(() => { if (typeof ref === "function") ref(create()); else if (ref) ref.current = create(); }, needs),
    useTransition: () => [false, (work) => work()], startTransition: (work) => work(), useDeferredValue: (value) => value, useDebugValue() {},
    version: "18.0.0 (Dyno)",
  };
  React.default = React;

  const remove = (instance) => {
    if (!instance) return;
    instance.gone = true;
    for (const own of instance.hooks ?? []) if (own.effect && typeof own.cleanup === "function") { try { own.cleanup(); } catch (error) { fail(error); } }
    for (const child of instance.children) remove(child);
  };
  // Brings the drawn tree in line with a new element. State stays with an instance while its type, key and place stay the same.
  const reconcile = (old, element, context) => {
    if (element === null || element === undefined || typeof element === "boolean") { remove(old); return null; }
    if (typeof element === "string" || typeof element === "number") { remove(old); return { type: "#text", text: String(element), children: [], key: null }; }
    if (Array.isArray(element) || typeof element[Symbol.iterator] === "function") element = makeElement(Fragment, { children: [...element] }, null);
    if (!isValidElement(element)) throw new Error("A component returned something that cannot be drawn.");
    let instance = old;
    if (!old || old.type !== element.type || old.key !== element.key) { remove(old); instance = { type: element.type, key: element.key, hooks: [], children: [] }; }
    let type = element.type;
    while (type?.wraps) type = type.wraps;
    instance.props = element.props;
    instance.context = context;
    let content;
    if (typeof type === "function") {
      const outerInstance = current, outerIndex = hookIndex;
      current = instance;
      hookIndex = 0;
      try { content = [type(element.props)]; } finally { current = outerInstance; hookIndex = outerIndex; }
    } else if (type?.provides) {
      instance.context = new Map(context).set(type.provides, element.props.value);
      content = element.props.children;
    } else content = element.props.children;
    if (typeof type === "string" && typeof content === "function") content = null;
    const wanted = Array.isArray(content) ? content : content === undefined ? [] : [content];
    const keyed = new Map();
    instance.children.forEach((child, i) => { if (child) keyed.set(child.key ?? `#${i}`, child); });
    const next = wanted.map((child, i) => {
      const name = child?.key ?? `#${i}`;
      const match = keyed.get(name);
      keyed.delete(name);
      return reconcile(match, child, instance.context);
    });
    for (const left of keyed.values()) remove(left);
    instance.children = next;
    return instance;
  };
  const runEffects = (instance) => {
    if (!instance) return;
    for (const child of instance.children) runEffects(child);
    for (const own of instance.hooks ?? []) {
      if (!own.effect || !own.pending) continue;
      const work = own.pending;
      own.pending = null;
      if (typeof own.cleanup === "function") own.cleanup();
      own.cleanup = work();
    }
  };

  // Turns the drawn tree into plain data. Functions become numbers the app can call back.
  const plain = (value, root) => {
    if (typeof value === "function") { const id = root.nextFunction++; root.functions.set(id, value); return { $function: id }; }
    if (value === null || value === undefined || typeof value !== "object") return typeof value === "bigint" ? String(value) : value;
    if (value instanceof Date) return { $date: value.getTime() };
    if (isValidElement(value)) return undefined;
    if (Array.isArray(value)) return value.map((item) => plain(item, root));
    const result = {};
    for (const [name, item] of Object.entries(value)) if (name !== "children") result[name] = plain(item, root);
    return result;
  };
  const write = (instance, root, into) => {
    if (!instance) return into;
    if (instance.type === "#text") into.push({ type: "#text", text: instance.text });
    else if (typeof instance.type === "string") into.push({ type: instance.type, props: plain(instance.props, root), children: instance.children.reduce((list, child) => write(child, root, list), []) });
    else for (const child of instance.children) write(child, root, into);
    return into;
  };
  const drawRoot = (root) => {
    root.instance = reconcile(root.instance, root.element, new Map());
    // The app may still call a function of an earlier drawing: someone can press Return before the newest one has arrived.
    root.drawings.push(root.nextFunction);
    if (root.drawings.length > 20) { root.drawings.shift(); for (const id of root.functions.keys()) { if (id >= root.drawings[0]) break; root.functions.delete(id); } }
    native.call("draw", JSON.stringify({ root: root.id, tree: write(root.instance, root, []) }), 0);
  };
  function flush() {
    scheduled = false;
    if (flushing) return schedule();
    if (++streak > 200) { streak = 0; throw new Error("The extension keeps drawing itself without end."); }
    global.setTimeout(() => { streak = 0; }, 0);
    flushing = true;
    try {
      for (const root of [...roots]) drawRoot(root);
      for (const root of [...roots]) runEffects(root.instance);
    } finally { flushing = false; }
  }
  let nextRoot = 1;
  const pushRoot = (element) => {
    const root = { id: nextRoot++, element, functions: new Map(), nextFunction: 1, drawings: [], instance: null };
    roots.push(root);
    native.call("push", JSON.stringify({ root: root.id }), 0);
    schedule();
  };
  const popRoot = (id) => {
    const at = roots.findIndex((root) => root.id === id);
    if (at < 0) return;
    for (const root of roots.splice(at)) remove(root.instance);
  };

  // ---------------------------------------------------------------- The extension API
  const host = (name) => (props) => {
    // Elements passed as properties are drawn as named children, so components inside them work as well.
    const slots = [];
    const rest = {};
    for (const [key, value] of Object.entries(props)) {
      if (key === "children") continue;
      if (isValidElement(value) || (Array.isArray(value) && value.some(isValidElement))) slots.push(makeElement("slot", { name: key, children: value }, `slot:${key}`));
      else rest[key] = value;
    }
    return makeElement(name, { ...rest, children: [...slots, props.children] }, null);
  };
  const group = (name, members) => Object.assign(host(name), members);

  const Alert = { ActionStyle: { Default: "default", Cancel: "cancel", Destructive: "destructive" } };
  const PopToRootType = { Default: "default", Immediate: "immediate", Suspended: "suspended" };
  const Clipboard = {
    copy: (content) => call("copy", { content: typeof content === "object" ? content.text ?? content.file ?? "" : String(content) }),
    paste: (content) => call("paste", { content: typeof content === "object" ? content.text ?? "" : String(content) }),
    readText: () => call("readClipboard"),
    read: async () => ({ text: (await call("readClipboard")) ?? "" }),
    clear: () => call("copy", { content: "" }),
  };
  const LocalStorage = {
    getItem: async (key) => (await call("storageGet", { key })) ?? undefined,
    setItem: (key, value) => call("storageSet", { key, value }),
    removeItem: (key) => call("storageRemove", { key }),
    allItems: () => call("storageAll"),
    clear: () => call("storageClear"),
  };
  class Cache {
    constructor(options = {}) { this.prefix = `cache:${options.namespace ?? ""}:`; this.listeners = new Set(); }
    get(key) { return callSync("cacheGet", { key: this.prefix + key }) ?? undefined; }
    has(key) { return this.get(key) !== undefined; }
    set(key, value) { callSync("cacheSet", { key: this.prefix + key, value: String(value) }); this.listeners.forEach((work) => work(key, value)); }
    remove(key) { const had = this.has(key); callSync("cacheSet", { key: this.prefix + key, value: null }); this.listeners.forEach((work) => work(key, undefined)); return had; }
    clear() { callSync("cacheClear", { prefix: this.prefix }); this.listeners.forEach((work) => work(undefined, undefined)); }
    get isEmpty() { return callSync("cacheIsEmpty", { prefix: this.prefix }); }
    subscribe(work) { this.listeners.add(work); return () => this.listeners.delete(work); }
  }
  class Toast {
    constructor(options) { Object.assign(this, options); this.style ??= Toast.Style.Success; }
    async show() { await call("toast", { title: this.title ?? "", message: this.message ?? "", style: this.style }); }
    async hide() { await call("hideToast"); }
  }
  Toast.Style = { Success: "SUCCESS", Failure: "FAILURE", Animated: "ANIMATED" };
  // Changing the title, message or style of a toast that is on screen updates it.
  const showToast = async (options, title, message) => {
    const values = typeof options === "object" ? { ...options } : { style: options, title, message };
    const toast = new Toast(values);
    await toast.show();
    return new Proxy(toast, { set(target, name, value) { target[name] = value; if (["title", "message", "style"].includes(name)) target.show().catch(fail); return true; } });
  };
  const closeMainWindow = () => call("close");
  const popToRoot = () => call("popToRoot");
  const showHUD = (title) => call("hud", { title });
  const open = (target, application) => call("open", { target: String(target), application: typeof application === "object" ? application?.bundleId ?? application?.path ?? null : application ?? null });
  const confirmAlert = async (options) => {
    const yes = await call("confirm", { title: options.title, message: options.message ?? "", button: options.primaryAction?.title ?? "Confirm", destructive: options.primaryAction?.style === "destructive" });
    await (yes ? options.primaryAction?.onAction?.() : options.dismissAction?.onAction?.());
    return yes;
  };
  const navigation = { push: (element) => pushRoot(element), pop: () => { if (roots.length > 1) { const root = roots[roots.length - 1]; popRoot(root.id); native.call("pop", JSON.stringify({ root: root.id }), 0); } else return popToRoot(); } };
  const useNavigation = () => navigation;

  const run = (props, fallback, icon, work) => makeElement("Action", { title: props.title ?? fallback, icon: props.icon ?? icon, shortcut: props.shortcut, style: props.style, onAction: work, children: [] }, null);
  const Action = Object.assign((props) => run(props, "Run", undefined, () => props.onAction?.()), {
    Style: { Regular: "regular", Destructive: "destructive" },
    CopyToClipboard: (props) => run(props, "Copy to Clipboard", "doc.on.doc", async () => { await Clipboard.copy(props.content); await props.onCopy?.(props.content); await showHUD("Copied"); }),
    Paste: (props) => run(props, "Paste", "doc.on.clipboard", async () => { await props.onPaste?.(props.content); await Clipboard.paste(props.content); }),
    Open: (props) => run(props, "Open", "arrow.up.forward.app", async () => { await open(props.target, props.application); await props.onOpen?.(props.target); await closeMainWindow(); }),
    OpenInBrowser: (props) => run(props, "Open in Browser", "safari", async () => { await open(props.url); await props.onOpen?.(props.url); await closeMainWindow(); }),
    ShowInFinder: (props) => run(props, "Show in Finder", "folder", async () => { await call("showInFinder", { path: String(props.path) }); await props.onShow?.(props.path); await closeMainWindow(); }),
    Push: (props) => run(props, "Open", "chevron.right", () => { props.onPush?.(); navigation.push(props.target); }),
    SubmitForm: (props) => makeElement("Action", { title: props.title ?? "Submit", icon: props.icon ?? "checkmark", shortcut: props.shortcut, style: props.style, submits: true, onAction: (values) => props.onSubmit?.(values), children: [] }, null),
  });
  const ActionPanel = group("ActionPanel", { Section: host("ActionPanel.Section"), Submenu: host("ActionPanel.Submenu") });
  ActionPanel.Item = Action;

  const metadata = group("Metadata", { Label: host("Metadata.Label"), Link: host("Metadata.Link"), Separator: host("Metadata.Separator"), TagList: group("Metadata.TagList", { Item: host("Metadata.Tag") }) });
  const dropdown = (name) => group(name, { Item: host("Dropdown.Item"), Section: host("Dropdown.Section") });
  const List = group("List", { Item: group("Item", { Detail: group("Detail", { Metadata: metadata }) }), Section: host("Section"), EmptyView: host("EmptyView"), Dropdown: dropdown("Dropdown") });
  List.Item.Accessory = {};
  const Grid = group("Grid", { Item: host("Item"), Section: host("Section"), EmptyView: host("EmptyView"), Dropdown: dropdown("Dropdown"), Fit: { Contain: "contain", Fill: "fill" }, Inset: { Small: "small", Medium: "medium", Large: "large", Zero: "zero" }, ItemSize: { Small: "small", Medium: "medium", Large: "large" } });
  const Detail = group("Detail", { Metadata: metadata });
  const Form = group("Form", { TextField: host("Field.line"), PasswordField: host("Field.secret"), TextArea: host("Field.text"), Checkbox: host("Field.toggle"), Dropdown: dropdown("Field.choice"), DatePicker: host("Field.date"), Description: host("Field.note"), Separator: host("Field.separator") });
  Form.DatePicker.Type = { Date: "date", DateTime: "date_time" };

  // Icons and colours are passed on by name. The app maps the ones it knows and shows a neutral symbol for the rest.
  const Icon = new Proxy({}, { get: (_, name) => (typeof name === "string" ? `icon:${name}` : undefined) });
  const Color = Object.fromEntries(["Blue", "Green", "Magenta", "Orange", "Purple", "Red", "Yellow", "PrimaryText", "SecondaryText"].map((name) => [name, `color:${name}`]));
  const Keyboard = { Shortcut: { Common: { Copy: { modifiers: ["cmd", "shift"], key: "c" }, Open: { modifiers: ["cmd"], key: "o" }, Refresh: { modifiers: ["cmd"], key: "r" }, Edit: { modifiers: ["cmd"], key: "e" }, New: { modifiers: ["cmd"], key: "n" }, Remove: { modifiers: ["ctrl"], key: "x" }, Pin: { modifiers: ["cmd", "shift"], key: "p" } } } };

  const refuse = (name) => () => { throw unsupported(name); };
  const api = {
    List, Grid, Detail, Form, Action, ActionPanel, Alert, Icon, Color, Keyboard, Toast, Clipboard, LocalStorage, Cache, PopToRootType,
    Image: { Mask: { Circle: "circle", RoundedRectangle: "roundedRectangle" } }, LaunchType: { UserInitiated: "userInitiated", Background: "background" },
    showToast, showHUD, open, confirmAlert, closeMainWindow, popToRoot, useNavigation,
    showInFinder: (path) => call("showInFinder", { path: String(path) }), trash: refuse("trash"),
    getSelectedText: () => call("selectedText"), getFrontmostApplication: () => call("frontmostApplication"), getApplications: () => call("applications"),
    getPreferenceValues: () => ({ ...environment.preferences }), openExtensionPreferences: () => call("openPreferences"), openCommandPreferences: () => call("openPreferences"),
    environment: { extensionName: environment.extension, commandName: environment.command, commandMode: environment.mode, assetsPath: "assets", supportPath: "", isDevelopment: false, appearance: environment.appearance, theme: environment.appearance, textSize: "medium", launchType: "userInitiated", canAccess: () => false },
    updateCommandMetadata: async () => {}, launchCommand: refuse("launchCommand"), AI: { ask: refuse("AI.ask") }, OAuth: new Proxy({}, { get: (_, name) => (typeof name === "string" ? refuse("OAuth") : undefined) }), MenuBarExtra: refuse("MenuBarExtra"),
  };
  api.copyTextToClipboard = Clipboard.copy;

  // Helpers with the names extensions know from the utilities package, written for Dyno.
  const usePromise = (work, args = [], options = {}) => {
    const [state, setState] = useState({ data: options.initialData, error: undefined, isLoading: options.execute !== false });
    const latest = useRef({ run: 0 });
    latest.current.work = work;
    latest.current.args = args;
    latest.current.options = options;
    const revalidate = useCallback(async () => {
      const own = ++latest.current.run;
      const { work, args, options } = latest.current;
      setState((old) => ({ ...old, isLoading: true, error: undefined, data: options.keepPreviousData === false ? undefined : old.data }));
      try {
        const data = await work(...args);
        if (own === latest.current.run) { setState({ data, error: undefined, isLoading: false }); options.onData?.(data); }
        return data;
      } catch (error) {
        if (own !== latest.current.run) return;
        setState((old) => ({ ...old, error, isLoading: false }));
        if (options.onError) options.onError(error); else await showToast({ style: Toast.Style.Failure, title: options.failureToastOptions?.title ?? "Could not load", message: describe(error) });
      }
    }, []);
    useEffect(() => { if (options.execute !== false) revalidate(); return () => { latest.current.run++; }; }, [JSON.stringify(args), options.execute !== false]);
    const mutate = useCallback(async (update, settings = {}) => {
      if (settings.optimisticUpdate) setState((old) => ({ ...old, data: settings.optimisticUpdate(old.data) }));
      try { const result = await update; if (settings.shouldRevalidateAfter !== false) revalidate(); return result; } catch (error) { revalidate(); throw error; }
    }, []);
    return { ...state, revalidate, mutate };
  };
  const cachedState = new Cache({ namespace: "state" });
  const useCachedState = (key, initial, options) => {
    const name = `${options?.cacheNamespace ?? ""}:${key}`;
    const [value, setValue] = useState(() => { const saved = cachedState.get(name); try { return saved === undefined ? initial : JSON.parse(saved); } catch { return initial; } });
    const latest = useRef(value);
    latest.current = value;
    const update = useCallback((next) => { const result = typeof next === "function" ? next(latest.current) : next; latest.current = result; cachedState.set(name, JSON.stringify(result) ?? "null"); setValue(() => result); }, [name]);
    return [value, update];
  };
  const useCachedPromise = (work, args = [], options = {}) => {
    const name = `promise:${JSON.stringify(args)}:${String(work).slice(0, 200)}`;
    const [saved, save] = useCachedState(name, options.initialData);
    return usePromise(work, args, { ...options, initialData: saved, onData: (data) => { save(data); options.onData?.(data); } });
  };
  const useFetch = (address, options = {}) => {
    const { parseResponse, mapResult, initialData, execute, onData, onError, keepPreviousData, failureToastOptions, ...request } = options;
    const url = typeof address === "function" ? address({ page: 0 }) : String(address);
    return useCachedPromise(async (url) => {
      const response = await fetch(url, request);
      if (!parseResponse && !response.ok) throw new Error(`The server answered with ${response.status}`);
      const result = parseResponse ? await parseResponse(response) : /json/.test(response.headers.get("content-type") ?? "") ? await response.json() : await response.text();
      return mapResult ? mapResult(result).data : result;
    }, [url], { initialData, execute, onData, onError, keepPreviousData, failureToastOptions });
  };
  const useLocalStorage = (key, initial) => {
    const { data, isLoading, mutate } = usePromise(async (name) => { const text = await LocalStorage.getItem(name); return text === undefined ? initial : JSON.parse(text); }, [key]);
    return { value: data, isLoading, setValue: (value) => mutate(LocalStorage.setItem(key, JSON.stringify(value)), { optimisticUpdate: () => value }), removeValue: () => mutate(LocalStorage.removeItem(key), { optimisticUpdate: () => initial }) };
  };
  const useForm = ({ onSubmit, initialValues = {}, validation = {} }) => {
    const [values, setValues] = useState(initialValues);
    const [errors, setErrors] = useState({});
    const check = (name, value) => { const rule = validation[name]; return rule === "required" ? (value === undefined || value === null || value === "" ? "Required" : undefined) : rule?.(value); };
    const setValue = (name, value) => { setValues((old) => ({ ...old, [name]: typeof value === "function" ? value(old[name]) : value })); setErrors((old) => ({ ...old, [name]: undefined })); };
    const itemProps = new Proxy({}, { get: (_, name) => ({ id: name, value: values[name], error: errors[name], onChange: (value) => setValue(name, value) }) });
    const handleSubmit = async (sent) => {
      const all = { ...values, ...sent };
      const found = Object.fromEntries(Object.keys(validation).map((name) => [name, check(name, all[name])]).filter((pair) => pair[1]));
      setErrors(found);
      if (Object.keys(found).length) return false;
      return onSubmit(all);
    };
    return { handleSubmit, itemProps, values, setValue, setValidationError: (name, text) => setErrors((old) => ({ ...old, [name]: text })), reset: (next = initialValues) => { setValues(next); setErrors({}); }, focus() {} };
  };
  const utilities = {
    usePromise, useCachedPromise, useCachedState, useFetch, useLocalStorage, useForm, FormValidation: { Required: "required" },
    getFavicon: (address) => { try { return `https://${new URL(String(address)).hostname}/favicon.ico`; } catch { return Icon.Globe; } },
    showFailureToast: (error, options = {}) => showToast({ style: Toast.Style.Failure, title: options.title ?? "Something went wrong", message: describe(error) }),
    runAppleScript: refuse("runAppleScript"), useExec: refuse("useExec"), useSQL: refuse("useSQL"), executeSQL: refuse("executeSQL"), OAuthService: refuse("OAuthService"),
  };

  // ---------------------------------------------------------------- Modules
  const path = (() => {
    const normal = (text) => { const out = []; for (const part of text.split("/")) { if (part === "..") out.pop(); else if (part && part !== ".") out.push(part); } return (text.startsWith("/") ? "/" : "") + out.join("/"); };
    const basename = (text, suffix = "") => { const name = text.split("/").filter(Boolean).pop() ?? ""; return suffix && name.endsWith(suffix) ? name.slice(0, -suffix.length) : name; };
    const extname = (text) => { const name = basename(text), at = name.lastIndexOf("."); return at > 0 ? name.slice(at) : ""; };
    return { sep: "/", normalize: normal, join: (...parts) => normal(parts.filter(Boolean).join("/")) || ".", resolve: (...parts) => normal(`/${parts.join("/")}`), basename, extname, dirname: (text) => normal(text.split("/").slice(0, -1).join("/") || (text.startsWith("/") ? "/" : ".")), isAbsolute: (text) => text.startsWith("/") };
  })();
  // Bundles often name Node modules they hardly use. Loading one is fine; using it says what is missing.
  const missing = (name) => { const stub = new Proxy(function () {}, { get: (_, part) => (part === "__esModule" ? false : part === "default" ? stub : part === "prototype" ? {} : typeof part === "symbol" || part === "then" ? undefined : refuse(`${name}.${part}`)), apply() { throw unsupported(`The module “${name}”`); }, construct() { throw unsupported(`The module “${name}”`); } }); return stub; };
  const builtin = { react: React, "react/jsx-runtime": { jsx, jsxs: jsx, Fragment }, "react/jsx-dev-runtime": { jsxDEV: jsx, Fragment }, path, "node-fetch": Object.assign((...args) => fetch(...args), { default: (...args) => fetch(...args) }), "cross-fetch": { fetch: (...args) => fetch(...args) } };
  const nodeModules = new Set(["fs", "fs/promises", "child_process", "os", "util", "url", "crypto", "http", "https", "net", "tls", "zlib", "stream", "events", "buffer", "assert", "querystring", "string_decoder", "worker_threads", "async_hooks", "timers", "timers/promises", "process", "tty", "dns", "readline", "vm", "module", "perf_hooks", "constants", "punycode", "stream/web", "util/types", "react-dom", "react-reconciler"]);
  const loaded = new Map();
  const load = (file) => {
    if (loaded.has(file)) return loaded.get(file).exports;
    const source = callSync("module", { path: file });
    const module = { exports: {} };
    loaded.set(file, module);
    if (file.endsWith(".json")) { module.exports = JSON.parse(source); return module.exports; }
    const folder = path.dirname(file);
    const wrapped = native.compile(source, file);
    wrapped.call(module.exports, module, module.exports, (name) => requireFrom(folder, name), `/${folder}`, `/${file}`);
    return module.exports;
  };
  // Extensions name the launcher they were written for: “@dyno/api”, or another name in front of the same two modules.
  const shared = { api, utils: utilities };
  const requireFrom = (folder, name) => {
    const plainName = name.replace(/^node:/, ""), scoped = /^@[a-z0-9-]+\/(api|utils)$/.exec(plainName);
    if (scoped) return shared[scoped[1]];
    if (plainName in builtin) return builtin[plainName];
    if (name.startsWith(".")) return load(callSync("resolve", { path: path.join(folder, name) }));
    if (nodeModules.has(plainName)) return missing(plainName);
    throw new Error(`The module “${name}” is not part of the extension and not available in Dyno.`);
  };

  // ---------------------------------------------------------------- Entry points for the app
  return {
    async start(file, launch) {
      const module = load(file);
      const command = module?.default ?? module;
      const unwrapped = command?.wraps ?? command;
      if (typeof unwrapped !== "function") throw new Error("The command has no default export that can be run.");
      if (environment.mode === "no-view") { await unwrapped(launch); return; }
      pushRoot(makeElement(command, launch, null));
    },
    settle(id, text) {
      const entry = waiting.get(id);
      if (!entry) return;
      waiting.delete(id);
      const answer = JSON.parse(text);
      if (answer.error) entry.reject(new Error(answer.error)); else entry.resolve(answer.value ?? undefined);
    },
    timer(id) {
      const entry = timers.get(id);
      if (!entry) return;
      if (!entry.repeats) timers.delete(id);
      try { entry.run(); } catch (error) { fail(error); }
    },
    invoke(rootID, id, text) {
      const root = roots.find((item) => item.id === rootID);
      const work = root?.functions.get(id);
      if (!work) return;
      const args = JSON.parse(text).map((value) => (value && typeof value === "object" && "$date" in value ? new Date(value.$date) : value));
      if (args[0] && typeof args[0] === "object") for (const [name, value] of Object.entries(args[0])) if (value && typeof value === "object" && "$date" in value) args[0][name] = new Date(value.$date);
      Promise.resolve().then(() => work(...args)).catch(fail);
    },
    popped(id) { popRoot(id); },
    stop() { while (roots.length) remove(roots.pop().instance); timers.clear(); },
  };
})
