// Unreel content blocker. Injected at document start into the main frame.
// The native side prepends `window.__UNREEL_CONFIG__ = {...}` with the rules
// for the enabled features, so this file contains no site-specific logic.
(() => {
  "use strict";
  const cfg = window.__UNREEL_CONFIG__;
  if (!cfg || window.__unreelInstalled) return;
  window.__unreelInstalled = true;

  // Custom rules come from the user, so skip anything that doesn't compile
  // instead of letting one typo break the whole script.
  const compile = (pattern) => {
    try { return new RegExp(pattern); } catch (_) { return null; }
  };
  const blockPaths = cfg.blockPaths.map(compile).filter(Boolean);
  const redirects = cfg.redirects
    .map((r) => ({ from: compile(r.from), to: r.to }))
    .filter((r) => r.from);
  const exceptions = cfg.exceptions
    .map((e) => ({ path: compile(e.path), from: compile(e.from) }))
    .filter((e) => e.path && e.from);
  const textRules = cfg.hideIfText
    .map((r) => ({ selector: r.selector, within: r.within, text: compile(r.text) }))
    .filter((r) => r.text);

  const post = (message) => {
    try { window.webkit.messageHandlers.unreel.postMessage(message); } catch (_) {}
  };
  // Tell the app once the page shows real content (text or a large
  // picture that isn't hidden), so it can drop its loading screen without
  // waiting for every image and script to finish.
  if (cfg.debug) {
    try {
      new PerformanceObserver((list) => {
        for (const e of list.getEntries()) post({ type: "timing", name: e.name, t: Math.round(e.startTime) });
      }).observe({ type: "paint", buffered: true });
    } catch (_) {}
  }
  const painted = setInterval(() => {
    const body = document.body;
    if (!body) return;
    const text = (body.innerText || "").replace(/\s+/g, " ").trim().length;
    const media = text > 150 || [...document.querySelectorAll("img,video")].some((m) => {
      const r = m.getBoundingClientRect();
      return r.width * r.height > 20000 && r.top < innerHeight && r.bottom > 0;
    });
    if (media) {
      clearInterval(painted);
      post({ type: "painted" });
      if (cfg.debug) post({ type: "timing", name: "content", t: Math.round(performance.now()) });
    }
  }, 100);
  setTimeout(() => clearInterval(painted), 20000);

  const toURL = (href) => {
    try { return new URL(href, location.href); } catch (_) { return null; }
  };
  // Rules match the path plus query string, e.g. "/?variant=following".
  const targetOf = (url) => url.pathname + url.search;

  const redirectFor = (url) => {
    if (!url) return null;
    for (const r of redirects) {
      if (r.from.test(url.pathname)) return url.pathname.replace(r.from, r.to);
    }
    return null;
  };

  // A blocked page you were allowed into via an exception (e.g. a reel
  // opened from DMs). Only that exact page is allowed, not the next swipe.
  let allowedTarget = null;
  const isException = (target, fromTarget) =>
    exceptions.some((e) => e.path.test(target) && e.from.test(fromTarget));
  const isBlocked = (url) => {
    if (!url) return false;
    const target = targetOf(url);
    if (target === allowedTarget) return false;
    return blockPaths.some((re) => re.test(target));
  };

  // 1. Hide elements with CSS. Selectors match new content automatically,
  //    so infinite scroll is covered without watching the DOM. One rule per
  //    selector, so an invalid selector only drops itself.
  const installStyle = () => {
    if (document.getElementById("unreel-style")) return;
    const style = document.createElement("style");
    style.id = "unreel-style";
    (document.head || document.documentElement).appendChild(style);
    const sheet = style.sheet;
    const add = (rule) => {
      try { sheet.insertRule(rule, sheet.cssRules.length); } catch (_) {}
    };
    for (const selector of cfg.hideSelectors) add(`${selector} { display: none !important; }`);
    add("html { -webkit-tap-highlight-color: transparent; }");
    if (cfg.cleanupCSS) {
      // cleanupCSS may hold several rules; split on closing braces.
      cfg.cleanupCSS.split("}").filter((r) => r.trim()).forEach((r) => add(r + "}"));
    }
  };

  // Some pages (TikTok Studio's upload page) only work at desktop width.
  // There, lay the page out wide and let the phone scale it to fit.
  const wide = cfg.wideViewport && compile(cfg.wideViewport.path);
  // Pages can carry several viewport tags (the last wins), so rewrite them
  // all, keeping each one's own value to restore on other pages.
  const applyViewport = () => {
    if (!wide || !document.head) return;
    const want = wide.test(location.pathname);
    const content = `width=${cfg.wideViewport.width}, user-scalable=yes`;
    let metas = [...document.querySelectorAll("meta[name=viewport]")];
    if (want && !metas.length) {
      const meta = document.createElement("meta");
      meta.name = "viewport";
      document.head.appendChild(meta);
      metas = [meta];
    }
    for (const meta of metas) {
      const own = meta.getAttribute("data-unreel-own");
      if (want) {
        if (own === null) meta.setAttribute("data-unreel-own", meta.getAttribute("content") || "");
        if (meta.getAttribute("content") !== content) meta.setAttribute("content", content);
      } else if (own !== null) {
        meta.setAttribute("content", own || "width=device-width, initial-scale=1");
        meta.removeAttribute("data-unreel-own");
      }
    }
  };

  // Lets CSS rules target a page, e.g. html[data-unreel-path='/'] article.
  const markPath = () => {
    document.documentElement.setAttribute("data-unreel-path", location.pathname);
    applyViewport();
  };

  // 2. Hide elements by their text, for labels CSS can't see ("Sponsored").
  const scanText = () => {
    for (const rule of textRules) {
      let candidates;
      try { candidates = document.querySelectorAll(`${rule.selector}:not([data-unreel-hidden])`); } catch (_) { continue; }
      for (const el of candidates) {
        for (const label of el.querySelectorAll(rule.within)) {
          if (rule.text.test(label.textContent.trim())) {
            el.setAttribute("data-unreel-hidden", "");
            el.style.setProperty("display", "none", "important");
            break;
          }
        }
      }
    }
  };
  // 3. Flags: words on <html data-unreel-flags> that say what the page is
  //    showing (e.g. which feed tab is selected), so CSS rules can depend
  //    on things a selector alone can't see.
  const flagRules = (cfg.flags || [])
    .map((f) => ({ name: f.name, selector: f.selector, text: compile(f.text) }))
    .filter((f) => f.text);
  const updateFlags = () => {
    if (!flagRules.length) return;
    const on = [];
    for (const f of flagRules) {
      let els;
      try { els = document.querySelectorAll(f.selector); } catch (_) { continue; }
      for (const el of els) {
        if (f.text.test(el.textContent.trim())) { on.push(f.name); break; }
      }
    }
    const value = on.join(" ");
    if (document.documentElement.getAttribute("data-unreel-flags") !== value) {
      document.documentElement.setAttribute("data-unreel-flags", value);
    }
  };

  let scanQueued = false;
  const queueScan = () => {
    if (scanQueued || (!textRules.length && !flagRules.length)) return;
    scanQueued = true;
    setTimeout(() => { scanQueued = false; scanText(); updateFlags(); }, 120);
  };

  const install = () => {
    installStyle();
    markPath();
    updateFlags();
    queueScan();
  };
  install();
  document.addEventListener("DOMContentLoaded", install);
  // Some apps rebuild <head>; put the style back if it disappears. Also
  // rescan text rules as new posts load.
  new MutationObserver(() => {
    installStyle();
    applyViewport();
    queueScan();
  }).observe(document.documentElement, { childList: true, subtree: true });

  // A video hidden by a rule keeps playing its sound, so pause any video
  // that isn't rendered at all.
  const pauseHidden = () => {
    document.querySelectorAll("video").forEach((v) => {
      if (!v.paused && v.getClientRects().length === 0) {
        try { v.muted = true; v.pause(); } catch (_) {}
      }
    });
  };

  const stopMedia = () => {
    document.querySelectorAll("video, audio").forEach((m) => {
      try { m.pause(); } catch (_) {}
    });
  };

  // 4. Stop taps on blocked links before the site's router sees them.
  const onActivate = (event) => {
    const link = event.target && event.target.closest && event.target.closest("a[href]");
    if (!link) return;
    const url = toURL(link.getAttribute("href"));
    if (!url || url.host !== location.host) return;
    const target = redirectFor(url);
    if (target) {
      event.preventDefault();
      event.stopImmediatePropagation();
      location.assign(target);
      return;
    }
    if (isException(targetOf(url), targetOf(location))) {
      allowedTarget = targetOf(url);
      return;
    }
    if (isBlocked(url)) {
      event.preventDefault();
      event.stopImmediatePropagation();
      post({ type: "blocked", path: url.pathname });
    }
  };
  window.addEventListener("click", onActivate, true);

  // 5. Catch client-side route changes that don't come from a link tap
  //    (swipes, programmatic navigation, back/forward).
  let backAttempted = false;
  let lastHref = location.href;
  let lastTarget = targetOf(location);

  const guard = () => {
    const previous = lastTarget;
    lastHref = location.href;
    lastTarget = targetOf(location);
    markPath();
    updateFlags();
    if (cfg.debug) post({ type: "route", href: location.href, from: previous });

    const url = toURL(location.href);
    const target = redirectFor(url);
    if (target) {
      location.replace(target);
      return;
    }
    if (isException(lastTarget, previous)) allowedTarget = lastTarget;
    if (!isBlocked(url)) {
      backAttempted = false;
      return;
    }
    stopMedia();
    post({ type: "blocked", path: url.pathname });
    if (!backAttempted && history.length > 1) {
      backAttempted = true;
      history.back();
      // If going back landed somewhere blocked too, give up and go home.
      setTimeout(() => {
        if (isBlocked(toURL(location.href))) location.replace(cfg.homePath);
        backAttempted = false;
      }, 800);
    } else {
      location.replace(cfg.homePath);
    }
  };

  for (const method of ["pushState", "replaceState"]) {
    const original = history[method];
    history[method] = function (...args) {
      const result = original.apply(this, args);
      queueMicrotask(guard);
      return result;
    };
  }
  window.addEventListener("popstate", guard);
  // Safety net for routers that cache the original history functions.
  setInterval(() => {
    if (location.href !== lastHref) guard();
    updateFlags();
    pauseHidden();
  }, 400);
  guard();
})();
