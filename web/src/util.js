// Shared helpers. Everything here must be safe at document start, on any kind of document.

export function safe(fn) {
  return function (...args) {
    try {
      return fn.apply(this, args);
    } catch (error) {
      // Never throw into the page.
      return undefined;
    }
  };
}

export function isHTML() {
  const type = document.contentType;
  return type === "text/html" || type === "application/xhtml+xml";
}

export function post(message) {
  try {
    window.webkit.messageHandlers.foldmark.postMessage(message);
  } catch (error) {
    // No bridge (tests, previews).
  }
}

export function adopt(sheet) {
  try {
    if (sheet && !document.adoptedStyleSheets.includes(sheet)) {
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
    }
  } catch (error) {
    // Some documents refuse adopted sheets.
  }
}

export function makeSheet(css) {
  try {
    const sheet = new CSSStyleSheet();
    if (css) sheet.replaceSync(css);
    return sheet;
  } catch (error) {
    return null;
  }
}

// At most one run per `gap` ms, aligned to an animation frame.
export function throttle(fn, gap = 250) {
  let pending = false;
  let last = 0;
  const run = safe(() => {
    pending = false;
    last = performance.now();
    fn();
  });
  return () => {
    if (pending) return;
    pending = true;
    const wait = Math.max(0, last + gap - performance.now());
    setTimeout(() => (document.visibilityState === "visible" ? requestAnimationFrame(run) : run()), wait);
  };
}

const subscribers = [];
let observer = null;

// One observer for the whole bundle. Observing `document` works before <html> exists.
export function onMutation(fn) {
  subscribers.push(safe(fn));
  if (observer) return;
  observer = new MutationObserver((records) => subscribers.forEach((s) => s(records)));
  observer.observe(document, {
    subtree: true,
    childList: true,
    characterData: true,
    attributes: true,
    attributeFilter: ["class", "style", "open", "hidden", "autoplay", "aria-selected"],
  });
}

export const gesture = { time: -1e9, target: null };

export function recentGesture(ms = 1000) {
  return performance.now() - gesture.time < ms;
}

export function clean(text) {
  return (text || "").replace(/\s+/g, " ").trim();
}

export function isRendered(el) {
  if (!el.getClientRects().length) return false;
  return el.checkVisibility ? el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) : true;
}

// A closed shadow host for our own UI, so page CSS can't restyle it.
export function shadowHost(css) {
  const host = document.createElement("div");
  host.setAttribute("data-foldmark-ui", "");
  const root = host.attachShadow({ mode: "closed" });
  const sheet = makeSheet(css);
  if (sheet) root.adoptedStyleSheets = [sheet];
  return { host, root };
}

// Open shadow roots under and including `el`.
export function shadowRoots(el, depth = 0, out = []) {
  if (depth > 3) return out;
  const nodes = [el, ...el.querySelectorAll("*")];
  for (let i = 0; i < nodes.length && i < 3000; i++) {
    const root = nodes[i].shadowRoot;
    if (!root) continue;
    out.push(root);
    for (const child of root.children) shadowRoots(child, depth + 1, out);
  }
  return out;
}

const UNSHOWN = /^(style|script|template|noscript)$/;

// Rendered text including what sits in open shadow roots.
export function deepText(el) {
  const parts = [el.innerText];
  for (const root of shadowRoots(el)) {
    for (const child of root.children) if (!UNSHOWN.test(child.localName)) parts.push(child.innerText);
  }
  return clean(parts.join(" "));
}

export function deepHas(el, selector) {
  if (el.matches(selector) || el.querySelector(selector)) return true;
  return shadowRoots(el).some((root) => root.querySelector(selector));
}
