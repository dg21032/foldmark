// Builds a selector that should survive a reload: prefer ids and labels, avoid generated names.
import { clean } from "./util.js";

const FORBIDDEN = /^(html|body|main)$/;
const SEMANTIC = /^(aside|nav|header|footer|section|article|figure|dialog|form|table|ul|ol)$/;

export function looksGenerated(name) {
  return (
    !name ||
    name.length > 40 ||
    /\d{3,}|[a-f0-9]{7,}|^(:|ember|react|radix|headlessui)|__|^(css|sc|jsx)-|^_/i.test(name) ||
    (/\d/.test(name) && /[a-z][A-Z]|[A-Z][a-z]+[A-Z]/.test(name)) ||
    /^[a-z]{1,2}[A-Z0-9]/.test(name)
  );
}

const quote = (value) => `"${value.replace(/["\\]/g, "\\$&").replace(/\n/g, "\\a ")}"`;

function count(selector) {
  try {
    return document.querySelectorAll(selector).length;
  } catch (error) {
    return Infinity;
  }
}

function own(el) {
  const tag = CSS.escape(el.localName);
  const out = [];
  if (el.id && !looksGenerated(el.id)) out.push(`#${CSS.escape(el.id)}`);
  for (const attr of ["data-testid", "data-test-id", "data-e2e", "aria-label", "role"]) {
    const value = el.getAttribute(attr);
    if (value && value.length <= 80) out.push(`${tag}[${attr}=${quote(value)}]`);
  }
  if (el.localName.includes("-") || SEMANTIC.test(el.localName)) out.push(tag);
  const classes = [...el.classList].filter((c) => !looksGenerated(c)).slice(0, 2);
  if (classes.length) out.push(tag + classes.map((c) => `.${CSS.escape(c)}`).join(""));
  return out;
}

function nth(el) {
  let n = 1;
  for (let s = el.previousElementSibling; s; s = s.previousElementSibling) if (s.localName === el.localName) n++;
  return `${CSS.escape(el.localName)}:nth-of-type(${n})`;
}

export function selectorFor(el) {
  if (!el || el.nodeType !== 1 || FORBIDDEN.test(el.localName)) return null;
  for (const selector of own(el)) {
    // Generic selectors must be unique; labelled ones may repeat a few times.
    const limit = /^#|\[(data-|aria-)/.test(selector) ? 5 : 1;
    if (count(selector) <= limit) return selector;
  }
  // Path from the nearest recognisable ancestor.
  let path = nth(el);
  for (let parent = el.parentElement, depth = 0; parent && depth < 8; parent = parent.parentElement, depth++) {
    const anchor = FORBIDDEN.test(parent.localName) ? parent.localName : own(parent).find((s) => count(s) === 1);
    if (anchor) {
      const selector = `${anchor} > ${path}`;
      if (count(selector) === 1) return selector;
    }
    if (parent.localName === "body") break;
    path = `${nth(parent)} > ${path}`;
  }
  return count(path) <= 3 ? path : null;
}

// A selector matching this element alone and not depending on its position, or null.
export function uniqueSelectorFor(el) {
  if (!el || el.nodeType !== 1 || FORBIDDEN.test(el.localName)) return null;
  const mine = own(el);
  const direct = mine.find((s) => count(s) === 1);
  if (direct) return direct;
  for (let parent = el.parentElement, depth = 0; parent && depth < 8; parent = parent.parentElement, depth++) {
    if (FORBIDDEN.test(parent.localName)) break;
    const anchor = own(parent).find((s) => count(s) === 1);
    if (!anchor) continue;
    for (const s of [...mine, CSS.escape(el.localName)]) {
      if (count(`${anchor} ${s}`) === 1) return `${anchor} ${s}`;
    }
  }
  return null;
}

export function labelFor(el) {
  const heading = el.querySelector("h1,h2,h3,h4,[role=heading]");
  const text = clean(el.getAttribute("aria-label") || heading?.textContent || el.innerText);
  return (text || el.localName).slice(0, 48);
}
