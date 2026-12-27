// Ends endless feeds after about six screens of appended posts.
import { adopt, gesture, makeSheet, post, safe, shadowHost, throttle } from "./util.js";

const SOCIAL =
  /(^|\.)(youtube\.com|instagram\.com|x\.com|twitter\.com|facebook\.com|tiktok\.com|reddit\.com|linkedin\.com|threads\.net|threads\.com|snapchat\.com|pinterest\.com|twitch\.tv|tumblr\.com|9gag\.com|imgur\.com|bsky\.app)$/;
const ITEM = /^(ARTICLE|LI|DIV|SECTION)$|-/;
const SCREENS = 6;

let enabled = false;
let lastScroll = -1e9;
let allowance = SCREENS;
let pending = [];
let totals = new Map(); // container -> appended pixels
let seen = new WeakSet();
let ended = null; // { container, bar }
let posted = false;
let sheet = null;

function isFeed(container, item) {
  if (container === document.documentElement || !ITEM.test(item.tagName)) return false;
  if (container.closest("[role=feed]")) return true;
  if (container.children.length < 6) return false;
  if (SOCIAL.test(location.hostname)) return true;
  // Elsewhere, require repeated cards: same tag, each with a link or media.
  const cards = [...container.children].filter(
    (c) => c.tagName === item.tagName && c.querySelector("a[href],img,video"),
  );
  return cards.length >= 6 && cards.length >= container.children.length * 0.6;
}

function hide(el) {
  el.setAttribute("data-foldmark-feed-end", "");
}

function end(container) {
  const { host, root } = shadowHost(
    "div{font:15px system-ui,sans-serif;display:flex;gap:12px;justify-content:center;align-items:center;flex-wrap:wrap;padding:24px 16px;color:CanvasText;background:Canvas;color-scheme:light dark}button{font:inherit;padding:8px 16px;border-radius:999px;border:1px solid;background:transparent;color:inherit}",
  );
  const bar = document.createElement("div");
  bar.setAttribute("role", "status");
  const label = document.createElement("span");
  label.textContent = "You've reached the end.";
  const button = document.createElement("button");
  button.type = "button";
  button.textContent = "Show more";
  button.addEventListener("click", safe((event) => {
    event.preventDefault();
    event.stopPropagation();
    if (event.isTrusted) more();
  }));
  bar.append(label, button);
  root.append(bar);
  host.style.cssText = "display:block;width:100%;clear:both";
  if (container === document.body) container.append(host);
  else container.after(host);
  ended = { container, host };
  if (!posted) {
    posted = true;
    post({ type: "feedEnded" });
  }
}

function more() {
  allowance = SCREENS;
  totals = new Map();
  ended?.host.remove();
  ended = null;
  document.querySelectorAll("[data-foldmark-feed-end]").forEach((el) => el.removeAttribute("data-foldmark-feed-end"));
}

const measure = throttle(() => {
  const items = pending;
  pending = [];
  if (!enabled || ended) return;
  for (const [container, item] of items) {
    if (ended) {
      if (ended.container === container) hide(item);
      continue;
    }
    if (!item.isConnected || !isFeed(container, item)) continue;
    const total = (totals.get(container) || 0) + item.offsetHeight;
    totals.set(container, total);
    if (total > allowance * innerHeight) end(container);
  }
});

export const feed = {
  set(on) {
    enabled = on;
    if (on) {
      sheet ||= makeSheet("[data-foldmark-feed-end]{display:none !important}");
      adopt(sheet);
    } else {
      more();
    }
  },
  reset() {
    more();
    posted = false;
    seen = new WeakSet();
  },
  scrolled() {
    lastScroll = performance.now();
  },
  mutated(records) {
    if (!enabled) return;
    adopt(sheet);
    // Only content that arrives while the person is scrolling counts.
    const scrolling = performance.now() - lastScroll < 4000 && performance.now() - gesture.time > 300;
    for (const record of records) {
      if (record.type !== "childList") continue;
      for (const node of record.addedNodes) {
        if (node.nodeType !== 1 || node.hasAttribute("data-foldmark-ui") || seen.has(node)) continue;
        seen.add(node);
        if (ended) {
          if (record.target === ended.container) hide(node);
        } else if (scrolling) {
          pending.push([record.target, node]);
        }
      }
    }
    if (pending.length) measure();
  },
};
