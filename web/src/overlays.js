// Removes cookie, newsletter and "open in app" overlays. Never clicks anything, never touches paywalls,
// log-ins, age gates, payment or captchas, and does nothing at all on paid articles.
import { adopt, clean, deepHas, deepText, makeSheet, recentGesture, shadowRoots, throttle } from "./util.js";
import { pageAccess, PAYWALL_TEXT } from "./access.js";

const NUISANCE =
  /cookie|consent|gdpr|we value your privacy|privacy (choices|preferences)|newsletter|in your inbox|email updates|(open|continue|view|see|read)( this| \w+)? (in|on) (the |our )?app\b|(get|download|install|use|try) (the|our) (\w+ )?app\b|\b(more|better|discover|watch)\b[^.!?]{0,60} (in|on) (the|our) app\b/i;
const NEWSLETTER = /newsletter|in your inbox|email updates/i;
const PROTECTED =
  /subscriber|subscription|paywall|continue reading|keep reading|\b(log|sign)[ -]?in\b|continue with (google|apple|facebook|instagram|email)|password|abonn|suscri|abbonat|verify your age|age verification|are you (over|at least|1[89]|21)\b|\b(18|21) ?(\+|years)|date of birth|card number|credit card|checkout|payment|captcha|not a robot|verify (that )?you(['’]re| are) (a )?human|security check/i;
const SENSITIVE =
  'input[type=password],input[autocomplete^="cc-"],input[name*="card" i],input[autocomplete="one-time-code"],iframe[src*="captcha" i],iframe[src*="challenges.cloudflare" i],iframe[src*="stripe" i],.g-recaptcha,.h-captcha,.cf-turnstile';

let enabled = false;
let sheet = null;
const skip = new WeakSet(); // opened by the person
const known = new WeakSet();
const hidden = new Set();
let unlockedScroll = false;
let checkedAt = -1e9;
let recheck = 0;

function area(el) {
  const r = el.getBoundingClientRect();
  const w = Math.max(0, Math.min(r.right, innerWidth) - Math.max(r.left, 0));
  const h = Math.max(0, Math.min(r.bottom, innerHeight) - Math.max(r.top, 0));
  return (w * h) / (innerWidth * innerHeight || 1);
}

function isDialog(el) {
  return el.matches('dialog[open],[role=dialog],[role=alertdialog],[aria-modal="true"]');
}

// Outermost fixed/sticky or dialog ancestors of whatever is on screen at a few points.
function candidates() {
  const found = new Set();
  const consider = (start) => {
    let best = null;
    for (let el = start; el && el !== document.body && el !== document.documentElement; el = el.parentElement) {
      const position = getComputedStyle(el).position;
      if (position === "fixed" || position === "sticky" || isDialog(el)) best = el;
    }
    if (best && !best.hasAttribute("data-foldmark-ui")) found.add(best);
  };
  for (const [x, y] of [[0.5, 0.03], [0.5, 0.2], [0.5, 0.35], [0.5, 0.5], [0.5, 0.65], [0.5, 0.8], [0.5, 0.97], [0.05, 0.95], [0.95, 0.5]]) {
    document.elementsFromPoint(innerWidth * x, innerHeight * y).slice(0, 4).forEach(consider);
  }
  document.querySelectorAll('dialog[open],[role=dialog],[role=alertdialog],[aria-modal="true"]').forEach(consider);
  // Consent tools often render inside an open shadow root, where the points above only see the host.
  const hosts = [...document.body.children, ...document.documentElement.children].filter((el) => el !== document.body);
  for (const host of new Set(hosts.flatMap((el) => [el, ...el.children]))) {
    if (!host.shadowRoot) continue;
    for (const root of shadowRoots(host)) [...root.querySelectorAll("*")].slice(0, 500).forEach(consider);
  }
  return [...found].filter((el) => area(el) > 0 && el.checkVisibility());
}

function isProtected(el, text) {
  if (deepHas(el, SENSITIVE)) return true;
  if (PROTECTED.test(text) || PAYWALL_TEXT.test(text)) return true;
  return /\bsubscribe\b/i.test(text) && !NEWSLETTER.test(text);
}

function isNuisance(el) {
  if (el.matches("header,nav,main,article") || deepHas(el, "main,article,nav,[role=navigation],[type=search]")) {
    return false;
  }
  const text = deepText(el);
  if (text.length > 4000 || !NUISANCE.test(text) || isProtected(el, text)) return false;
  const size = area(el);
  if (size < 0.04) return false;
  const z = parseInt(getComputedStyle(el).zIndex, 10) || 0;
  return isDialog(el) || z >= 10 || size >= 0.15;
}

function hide(el) {
  // A modal <dialog> keeps the page inert while hidden, so close it instead.
  if (el.matches("dialog:modal")) el.close();
  // The document's sheet doesn't reach into a shadow root.
  const root = el.getRootNode();
  if (root instanceof ShadowRoot && sheet && !root.adoptedStyleSheets.includes(sheet)) {
    root.adoptedStyleSheets = [...root.adoptedStyleSheets, sheet];
  }
  el.setAttribute("data-foldmark-overlay", "");
  hidden.add(el);
}

function unlockScroll(others) {
  if (!hidden.size || unlockedScroll) return;
  // Something else is still modal; the lock may be its.
  if (others.some((el) => !hidden.has(el) && (isDialog(el) || area(el) > 0.3))) return;
  const root = document.documentElement;
  const body = document.body;
  const b = getComputedStyle(body);
  const locked = [getComputedStyle(root), b].some((s) => s.overflowY === "hidden" || s.overflowY === "clip");
  const pinned = b.position === "fixed";
  if (!locked && !pinned) return;
  const offset = pinned ? -parseFloat(b.top) || 0 : 0;
  root.setAttribute("data-foldmark-unlock", pinned ? "pinned" : "scroll");
  unlockedScroll = true;
  if (offset > 0) scrollTo(0, offset);
}

function restore() {
  hidden.forEach((el) => el.removeAttribute("data-foldmark-overlay"));
  hidden.clear();
  document.documentElement?.removeAttribute("data-foldmark-unlock");
  unlockedScroll = false;
}

const scan = throttle(() => {
  if (!enabled || !document.body) return;
  const list = candidates();
  for (const el of list) {
    if (known.has(el)) continue;
    known.add(el);
    if (recentGesture(1500)) skip.add(el);
  }
  const nuisances = list.filter((el) => !skip.has(el) && !hidden.has(el) && isNuisance(el));
  if (!nuisances.length && !hidden.size) return;
  // Looking for a wall reads the whole page, so without new work do it at most every 2 s.
  clearTimeout(recheck);
  if (!nuisances.length && performance.now() - checkedAt < 2000) {
    recheck = setTimeout(scan, 2000);
    return;
  }
  checkedAt = performance.now();
  if (pageAccess() === "paid") return restore();
  nuisances.forEach(hide);
  if (!hidden.size) return;
  // Empty dimming layers left behind.
  for (const el of list) {
    if (!hidden.has(el) && !skip.has(el) && area(el) > 0.8 && !deepText(el) && !el.querySelector("img,video,canvas,iframe,input,button,svg")) {
      hide(el);
    }
  }
  unlockScroll(list);
});

export const overlays = {
  set(on) {
    enabled = on;
    if (!on) return restore();
    sheet ||= makeSheet(
      "[data-foldmark-overlay]{display:none !important}" +
        "html[data-foldmark-unlock],html[data-foldmark-unlock] body{overflow:auto !important}" +
        'html[data-foldmark-unlock="pinned"] body{position:static !important}',
    );
    adopt(sheet);
    scan();
    [500, 1500, 3500].forEach((ms) => setTimeout(scan, ms));
  },
  changed() {
    if (!enabled) return;
    adopt(sheet);
    scan();
  },
  reset() {
    restore();
  },
};
