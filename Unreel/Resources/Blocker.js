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

  // Lets CSS rules target a page, e.g. html[data-unreel-path='/'] article.
  const markPath = () => document.documentElement.setAttribute("data-unreel-path", location.pathname);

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
  let scanQueued = false;
  const queueScan = () => {
    if (scanQueued || !textRules.length) return;
    scanQueued = true;
    setTimeout(() => { scanQueued = false; scanText(); }, 250);
  };

  const install = () => {
    installStyle();
    markPath();
    queueScan();
  };
  install();
  document.addEventListener("DOMContentLoaded", install);
  // Some apps rebuild <head>; put the style back if it disappears. Also
  // rescan text rules as new posts load.
  new MutationObserver(() => {
    installStyle();
    queueScan();
  }).observe(document.documentElement, { childList: true, subtree: true });

  const stopMedia = () => {
    document.querySelectorAll("video, audio").forEach((m) => {
      try { m.pause(); } catch (_) {}
    });
  };

  // 3. Stop taps on blocked links before the site's router sees them.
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

  // 4. Catch client-side route changes that don't come from a link tap
  //    (swipes, programmatic navigation, back/forward).
  let backAttempted = false;
  let lastHref = location.href;
  let lastTarget = targetOf(location);

  const guard = () => {
    const previous = lastTarget;
    lastHref = location.href;
    lastTarget = targetOf(location);
    markPath();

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
  }, 400);
  guard();
})();
