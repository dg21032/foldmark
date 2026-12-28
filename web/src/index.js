// Entry point. Runs at document start in the "Foldmark" content world.
import { gesture, isHTML, onMutation, safe } from "./util.js";
import { rules, start } from "./rules.js";
import { extract } from "./extract.js";
import { highlights } from "./highlights.js";
import { picker } from "./picker.js";
import { outline } from "./outline.js";
import { onPlay } from "./media.js";
import { feed } from "./feed.js";
import { topics } from "./topics.js";

function install() {
  if (globalThis.Foldmark) return;
  const html = isHTML();
  const when = (fn, fallback) => (...args) => {
    try {
      return html ? fn(...args) : fallback;
    } catch (error) {
      return fallback;
    }
  };

  globalThis.Foldmark = Object.freeze({
    rules: { set: when(rules.set) },
    page: {
      extract: () => {
        try {
          return extract();
        } catch (error) {
          return { url: location.href, title: document.title, byline: "", siteName: "", lang: "", excerpt: "", text: "", html: "", wordCount: 0, isArticle: false, access: "unknown" };
        }
      },
      outline: when(outline, []),
      topics: when(topics, { path: [], labels: [] }),
    },
    highlights: {
      selectionAnchor: when(highlights.selectionAnchor, null),
      render: (items) => (html ? highlights.render(items) : (items || []).map((i) => i.id)),
      places: when(highlights.places, []),
      scrollTo: when(highlights.scrollTo, false),
    },
    picker: { start: when(() => picker.start()), stop: when(() => picker.stop()) },
  });
  if (!html) return;

  // Registered now, before any page script, so these run ahead of the page's own capture listeners.
  let down = null;
  // Touch listeners stay passive so they never delay scrolling.
  const listen = (type, fn) => addEventListener(type, safe(fn), { capture: true, passive: type.startsWith("touch") });
  for (const type of ["pointerdown", "pointerup", "mousedown", "mouseup", "touchstart", "touchend", "click", "dblclick", "keydown"]) {
    listen(type, (event) => {
      if (picker.active && type !== "keydown") return picker.handle(event);
      if (!event.isTrusted) return;
      if (type === "click" || type === "keydown" || type === "pointerup") {
        gesture.time = performance.now();
        gesture.target = event.target;
      }
      if (type === "pointerdown") down = { x: event.clientX, y: event.clientY, t: performance.now() };
      if (type === "pointerup" && down) {
        if (Math.hypot(event.clientX - down.x, event.clientY - down.y) < 10 && performance.now() - down.t < 500) {
          highlights.tapped(event);
        }
        down = null;
      }
    });
  }
  listen("play", onPlay);
  listen("playing", onPlay);
  listen("scroll", () => feed.scrolled());
  start();
  onMutation((records) => {
    if (records.some((r) => r.type !== "attributes")) highlights.changed();
  });
}

safe(install)();
