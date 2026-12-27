// Applies a RuleConfig: hide rules, text rules, path blocks and the global switches.
import { adopt, makeSheet, onMutation, post, safe, throttle } from "./util.js";
import { media, pauseAll, setStopAutoplay, stripAutoplay } from "./media.js";
import { feed } from "./feed.js";
import { overlays } from "./overlays.js";

let config = { hide: [], hideContaining: [], blockPaths: [], stopAutoplay: false, endInfiniteScroll: false, cleanOverlays: false };
let hideSheet = null;
let textSheet = null;
let textRules = [];
let checked = new WeakMap(); // element -> textContent when last checked
let lastHref = location.href;
let reportedHref = null;

function buildHideSheet(selectors) {
  hideSheet ||= makeSheet();
  if (!hideSheet) return;
  while (hideSheet.cssRules.length) hideSheet.deleteRule(0);
  const probe = document.createDocumentFragment();
  for (const selector of selectors) {
    try {
      probe.querySelector(selector); // rejects anything that isn't a selector
      hideSheet.insertRule(`${selector}{display:none !important}`, hideSheet.cssRules.length);
    } catch (error) {
      // One bad selector must not disable the rest.
    }
  }
  adopt(hideSheet);
}

function compileTextRules(rules) {
  const out = [];
  for (const { scope, pattern } of rules) {
    try {
      document.createDocumentFragment().querySelector(scope);
      out.push({ scope, regex: new RegExp(pattern, "iu") });
    } catch (error) {
      // Skip the bad rule.
    }
  }
  return out;
}

function runTextRules() {
  if (!textRules.length) return;
  const matches = new Map(); // element -> regexes
  for (const { scope, regex } of textRules) {
    for (const el of document.querySelectorAll(scope)) {
      if (!matches.has(el)) matches.set(el, []);
      matches.get(el).push(regex);
    }
  }
  for (const [el, regexes] of matches) {
    const key = el.textContent;
    if (checked.get(el) === key) continue;
    checked.set(el, key);
    // innerText is only meaningful while shown, so un-hide before reading (also handles recycled nodes).
    el.removeAttribute("data-foldmark-text");
    const text = (el.innerText ?? key).trim();
    if (regexes.some((r) => r.test(text))) el.setAttribute("data-foldmark-text", "");
  }
}

const scheduleTextRules = throttle(runTextRules);

function checkPath() {
  const path = location.pathname + location.search;
  const rule = config.blockPaths.find(({ pattern }) => {
    try {
      return new RegExp(pattern).test(path);
    } catch (error) {
      return false;
    }
  });
  media.blocked = !!rule;
  if (!rule) {
    reportedHref = null;
    return;
  }
  pauseAll();
  if (reportedHref === location.href) return;
  reportedHref = location.href;
  post({ type: "pathBlocked", id: rule.id, path, redirectTo: rule.redirectTo ?? null });
}

export const checkURL = safe(() => {
  if (location.href === lastHref) return;
  const previous = lastHref.split("#")[0];
  lastHref = location.href;
  post({ type: "urlChanged", url: location.href });
  if (location.href.split("#")[0] !== previous) {
    feed.reset();
    overlays.reset();
    checked = new WeakMap();
  }
  checkPath();
  scheduleTextRules();
  overlays.changed();
});

export function start() {
  onMutation((records) => {
    adopt(hideSheet);
    adopt(textSheet);
    if (textRules.length) scheduleTextRules();
    if (media.stopAutoplay) {
      for (const record of records) {
        if (record.type === "attributes" && record.attributeName === "autoplay") stripAutoplay(record.target);
        record.addedNodes?.forEach(stripAutoplay);
      }
    }
    if (media.blocked) pauseAll();
    feed.mutated(records);
    overlays.changed();
  });
  addEventListener("popstate", checkURL);
  addEventListener("hashchange", checkURL);
  window.navigation?.addEventListener("currententrychange", checkURL);
  // pushState from the page isn't observable from an isolated world.
  setInterval(() => document.visibilityState === "visible" && checkURL(), 300);
}

export const rules = {
  set: safe((next) => {
    const list = (value) => (Array.isArray(value) ? value : []);
    config = {
      hide: list(next?.hide),
      hideContaining: list(next?.hideContaining),
      blockPaths: list(next?.blockPaths),
      stopAutoplay: !!next?.stopAutoplay,
      endInfiniteScroll: !!next?.endInfiniteScroll,
      cleanOverlays: !!next?.cleanOverlays,
    };
    buildHideSheet(config.hide);
    textSheet ||= makeSheet("[data-foldmark-text]{display:none !important}");
    adopt(textSheet);
    textRules = compileTextRules(config.hideContaining);
    checked = new WeakMap();
    document.querySelectorAll("[data-foldmark-text]").forEach((el) => el.removeAttribute("data-foldmark-text"));
    runTextRules();
    setStopAutoplay(config.stopAutoplay);
    feed.set(config.endInfiniteScroll);
    overlays.set(config.cleanOverlays);
    checkPath();
  }),
};
