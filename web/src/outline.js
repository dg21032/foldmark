// The visible blocks of the page, for "hide the thing about X".
import { clean, isHTML, isRendered } from "./util.js";
import { labelFor, uniqueSelectorFor } from "./selector.js";
import { findWalls, pageAccess } from "./access.js";
import { refusedForOutline } from "./refuse.js";

const CANDIDATES = "header,nav,aside,footer,section,article,form,figure,ul,ol,table,dialog,[role],[aria-label],[data-testid],div,li";

export function outline() {
  const out = [];
  if (!isHTML() || !document.body) return out;
  const walls = findWalls();
  if (pageAccess(walls) === "paid") return out;
  const half = clean(document.body.innerText).length / 2;
  const chosen = [];
  const seen = new Set();
  const all = [...document.body.querySelectorAll("*")].slice(0, 8000);
  for (const el of all) {
    if (out.length >= 40) break;
    if (!el.localName.includes("-") && !el.matches(CANDIDATES)) continue;
    if (el.localName === "main" || el.getAttribute("role") === "main" || el.hasAttribute("data-foldmark-ui")) continue;
    const r = el.getBoundingClientRect();
    if (r.height < 40 || r.width < innerWidth * 0.3 || !isRendered(el)) continue;
    // Skip wrappers that hold most of the page, and near-duplicates of a chosen ancestor.
    if (r.height > innerHeight * 2.5 && el.children.length) continue;
    if (chosen.some(([c, cr]) => c.contains(el) && r.height > cr.height * 0.7)) continue;
    const full = clean(el.innerText);
    const text = full.slice(0, 120);
    if (!text || full.length > half || refusedForOutline(el, walls)) continue;
    const selector = uniqueSelectorFor(el);
    if (!selector || seen.has(selector)) continue;
    seen.add(selector);
    chosen.push([el, r]);
    out.push({ selector, label: labelFor(el), text });
  }
  return out;
}
