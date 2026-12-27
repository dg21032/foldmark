// A copy of the page holding only what is visibly rendered. Used for paid articles and as the text fallback.

const SKIP = /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|IFRAME|OBJECT|EMBED|SVG|CANVAS|FORM|INPUT|BUTTON|SELECT|TEXTAREA|VIDEO|AUDIO|DIALOG)$/i;
const ATTRS = ["href", "src", "alt", "title", "class", "id", "lang", "colspan", "rowspan", "datetime"];

function transparent(color) {
  // rgba(r, g, b, 0), or the slash form with zero alpha.
  return color === "transparent" || /^rgba\([^)]*,\s*0\)$|\/\s*0%?\)$/.test(color);
}

// `walls` are removed; a large positioned wall also hides everything from its top edge down.
export function visibleClone(root, out, { walls = [], skipSelector = null } = {}) {
  const docWidth = Math.max(document.documentElement.clientWidth, innerWidth);
  let cutoff = Infinity;
  for (const wall of walls) {
    for (let el = wall; el && el !== document.body; el = el.parentElement) {
      const position = getComputedStyle(el).position;
      if (position !== "fixed" && position !== "sticky" && position !== "absolute") continue;
      const r = el.getBoundingClientRect();
      if (r.width * r.height > innerWidth * innerHeight * 0.25) cutoff = Math.min(cutoff, r.top + scrollY);
    }
  }
  const range = document.createRange();
  const htmlClips = getComputedStyle(document.documentElement).overflowY !== "visible";

  const inside = (r, clips) => {
    if (r.width <= 1 || r.height <= 1) return false;
    const x = r.left + r.width / 2;
    const y = r.top + r.height / 2;
    if (x + scrollX < 0 || x + scrollX > docWidth || y + scrollY < 0 || y + scrollY >= cutoff) return false;
    return clips.every((c) => x >= c.left - 1 && x <= c.right + 1 && y >= c.top && y <= c.bottom);
  };

  const visibleText = (node, clips) => {
    const data = node.data;
    if (!data.trim()) return data;
    range.selectNodeContents(node);
    const rects = [...range.getClientRects()].filter((r) => r.width > 0);
    if (!rects.length) return "";
    const shown = rects.filter((r) => inside(r, clips)).length;
    if (shown === rects.length) return data;
    if (!shown) return "";
    // Partly truncated: keep word by word.
    let text = "";
    for (const match of data.matchAll(/\S+\s*/g)) {
      range.setStart(node, match.index);
      range.setEnd(node, match.index + match[0].trimEnd().length);
      const r = range.getClientRects()[0];
      if (r && inside(r, clips)) text += match[0];
    }
    return text;
  };

  const walk = (el, target, clips, depth) => {
    if (depth > 200) return;
    const style = getComputedStyle(el);
    if (
      style.display === "none" ||
      style.opacity === "0" ||
      style.contentVisibility === "hidden" ||
      (style.clipPath !== "none" && style.clipPath !== "inset(0px)") ||
      (style.position !== "static" && /^rect\(/.test(style.clip)) ||
      /blur\(/.test(style.filter)
    ) {
      return;
    }
    let box = clips;
    const clipper =
      el !== document.documentElement && (el !== document.body || htmlClips) &&
      [style.overflowX, style.overflowY].some((v) => v === "hidden" || v === "clip");
    if (clipper && style.display !== "contents") box = [...clips, el.getBoundingClientRect()];
    const textShown = style.visibility === "visible" && !transparent(style.color) && parseFloat(style.fontSize) > 1;
    for (const child of el.childNodes) {
      if (child.nodeType === 3) {
        if (!textShown) continue;
        const text = visibleText(child, box);
        if (text) target.append(out.createTextNode(text));
      } else if (child.nodeType === 1) {
        if (SKIP.test(child.nodeName) || child.hasAttribute("data-foldmark-ui") || walls.includes(child)) continue;
        if (skipSelector && child.matches(skipSelector)) continue;
        if (child.localName === "img") {
          const r = child.getBoundingClientRect();
          if (!inside(r, box) || getComputedStyle(child).visibility !== "visible" || getComputedStyle(child).opacity === "0") continue;
        }
        let copy;
        try {
          copy = out.createElement(child.localName);
        } catch (error) {
          copy = out.createElement("div");
        }
        for (const name of ATTRS) {
          if (child.hasAttribute(name)) copy.setAttribute(name, child.getAttribute(name));
        }
        walk(child, copy, box, depth + 1);
        if (copy.childNodes.length || /^(img|br|hr)$/.test(copy.localName)) target.append(copy);
      }
    }
  };

  const target = out.createElement("div");
  const clips = [];
  for (let el = root.parentElement; el && el !== document.documentElement; el = el.parentElement) {
    const s = getComputedStyle(el);
    if (s.display === "none" || s.opacity === "0") return target;
    if ((el !== document.body || htmlClips) && /hidden|clip/.test(s.overflowX + s.overflowY)) clips.push(el.getBoundingClientRect());
  }
  walk(root, target, clips, 0);
  return target;
}
