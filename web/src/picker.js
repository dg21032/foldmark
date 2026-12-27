// Tap an element to hide it.
import { adopt, makeSheet, post, shadowHost } from "./util.js";
import { labelFor, selectorFor } from "./selector.js";
import { pageAccess } from "./access.js";
import { refusedForPicker } from "./refuse.js";

const CSS_TEXT =
  ".box{position:fixed;pointer-events:none;border:2px solid #2b4c9b;background:rgba(43,76,155,.18);border-radius:4px;display:none}" +
  "button{position:fixed;left:50%;transform:translateX(-50%);bottom:max(24px,env(safe-area-inset-bottom));pointer-events:auto;font:600 16px system-ui,sans-serif;padding:12px 24px;border-radius:999px;border:1px solid CanvasText;background:Canvas;color:CanvasText;color-scheme:light dark}";

let ui = null;
let cursorSheet = null;

// Grow tiny or inline targets to the block around them.
function blockFor(el) {
  if (el instanceof SVGElement) el = el.closest("svg").parentElement;
  while (el && el.parentElement && !/^(body|main)$/.test(el.parentElement.localName)) {
    const r = el.getBoundingClientRect();
    const inline = /^(inline|contents)$/.test(getComputedStyle(el).display);
    if (!inline && r.width >= 80 && r.height >= 40) break;
    el = el.parentElement;
  }
  return el;
}

function outlineAt(el) {
  const r = el.getBoundingClientRect();
  Object.assign(ui.box.style, { display: "block", left: `${r.left}px`, top: `${r.top}px`, width: `${r.width - 4}px`, height: `${r.height - 4}px` });
}

export const picker = {
  get active() {
    return !!ui;
  },
  start() {
    if (ui || !document.body) return;
    const { host, root } = shadowHost(CSS_TEXT);
    host.style.cssText = "position:fixed;inset:0;z-index:2147483647;pointer-events:none;display:block";
    const box = document.createElement("div");
    box.className = "box";
    const cancel = document.createElement("button");
    cancel.type = "button";
    cancel.textContent = "Cancel";
    root.append(box, cancel);
    document.documentElement.append(host);
    ui = { host, box, cancel };
    // iOS only sends clicks to elements that look clickable.
    cursorSheet ||= makeSheet("*{cursor:pointer !important}");
    adopt(cursorSheet);
  },
  stop() {
    if (!ui) return;
    ui.host.remove();
    ui = null;
    document.adoptedStyleSheets = document.adoptedStyleSheets.filter((s) => s !== cursorSheet);
  },
  // Called for every pointer, mouse, touch and click event while active.
  handle(event) {
    event.stopImmediatePropagation();
    if (!/^(touch|pointerup)/.test(event.type)) event.preventDefault();
    const onCancel = (() => {
      if (event.clientX === undefined) return false;
      const r = ui.cancel.getBoundingClientRect();
      return event.target === ui.host || (event.clientX >= r.left && event.clientX <= r.right && event.clientY >= r.top && event.clientY <= r.bottom);
    })();
    if (event.type === "click" && onCancel) {
      picker.stop();
      post({ type: "pickerCancelled" });
      return;
    }
    if (onCancel || !(event.target instanceof Element) || event.target === ui.host) return;
    if (event.type !== "click" && event.type !== "pointerdown") return;
    const el = blockFor(event.target);
    const selector = el && selectorFor(el);
    // Nothing is picked on paid pages, and walls and log-ins are never picked.
    if (!selector || pageAccess() === "paid" || refusedForPicker(el)) return;
    outlineAt(el);
    if (event.type !== "click" || !event.isTrusted) return;
    const label = labelFor(el);
    picker.stop();
    post({ type: "elementPicked", selector, label });
  },
};
