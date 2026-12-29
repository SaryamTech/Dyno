(() => {
  let enabled = false;
  let lastActivity = 0;

  function mediaElement() {
    return Array.from(document.querySelectorAll("video,audio"))
      .filter(element => !element.ended && (element.readyState > 0 || element.currentTime > 0))
      .sort((left, right) => Number(!right.paused) - Number(!left.paused) ||
        Number(!right.muted && right.volume > 0) - Number(!left.muted && left.volume > 0))[0];
  }

  function report() {
    if (!enabled) return;
    const element = mediaElement();
    let track = null;
    if (element) {
      const metadata = navigator.mediaSession?.metadata;
      track = {
        title: String(metadata?.title || document.querySelector("h1.ytd-watch-metadata yt-formatted-string")?.textContent?.trim() || document.title || "Browser media").slice(0, 1024),
        author: String(metadata?.artist || document.querySelector("#owner #channel-name a")?.textContent?.trim() || location.hostname).slice(0, 512),
        paused: element.paused,
        position: Number.isFinite(element.currentTime) ? Math.max(0, element.currentTime) : 0,
        duration: Number.isFinite(element.duration) && element.duration > 0 ? element.duration : null,
        url: location.href.slice(0, 4096)
      };
    }
    browser.runtime.sendMessage({ type: "dyno-report", track, activity: lastActivity,
      audible: !!element && !element.muted && element.volume > 0 }).catch(() => {});
  }

  browser.runtime.onMessage.addListener(async message => {
    if (message.type === "dyno-enabled") {
      enabled = message.enabled === true;
      report();
      return;
    }
    if (message.type !== "dyno-command" || !enabled) return;
    const element = mediaElement();
    if (!element) return { error: "This tab no longer has playable audio or video." };
    try {
      switch (message.action) {
        case "toggle":
          if (element.paused) await element.play(); else element.pause();
          break;
        case "back": element.currentTime = Math.max(0, element.currentTime - 10); break;
        case "seek":
          if (!Number.isFinite(message.position) || !Number.isFinite(element.duration)) throw new Error("Seeking is unavailable for this stream.");
          element.currentTime = Math.max(0, Math.min(element.duration, message.position));
          break;
        case "next": {
          const next = document.querySelector('.ytp-next-button, [data-testid="control-button-skip-forward"], button[aria-label="Next track"], button[aria-label="Next"]');
          if (!next || next.disabled) throw new Error("This page does not expose a next-track control.");
          next.click();
          break;
        }
        default: throw new Error("Unsupported media command.");
      }
      lastActivity = Date.now();
      report();
      return { ok: true };
    } catch (error) { return { error: String(error.message).slice(0, 512) }; }
  });

  document.addEventListener("play", () => { lastActivity = Date.now(); report(); }, true);
  document.addEventListener("pause", report, true);
  document.addEventListener("ended", report, true);
  setInterval(report, 1000);
  browser.runtime.sendMessage({ type: "dyno-ready" }).then(message => {
    enabled = message?.enabled === true;
    report();
  }).catch(() => {});
})();
