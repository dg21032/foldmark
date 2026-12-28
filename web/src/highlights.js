// Text-quote anchoring over a whitespace-normalised index of the page, painted with the Highlight API.
import { adopt, makeSheet, post, safe } from "./util.js";

const COLORS = ["yellow", "green", "blue", "pink"];
const RGB = { yellow: "255,210,0", green: "60,200,90", blue: "60,150,255", pink: "255,90,160" };
const BLOCKS = "address,article,aside,blockquote,body,caption,dd,details,dialog,div,dl,dt,figcaption,figure,footer,h1,h2,h3,h4,h5,h6,header,li,main,nav,ol,p,pre,section,summary,table,td,th,tr,ul";
const IGNORE = "script,style,noscript,template,textarea,select,[data-foldmark-ui]";
const CONTEXT = 32;

let items = [];
let found = []; // { id, range }
let sheet = null;
let timer = null;
let firstChange = 0;

function buildIndex() {
  const chars = [];
  const nodes = [];
  const at = []; // [node index, offset] per character
  if (!document.body) return { text: "", nodes, at };
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT, {
    acceptNode(node) {
      if (node.nodeType === 3) return NodeFilter.FILTER_ACCEPT;
      if (node.matches(IGNORE)) return NodeFilter.FILTER_REJECT;
      if (node.localName === "br") return NodeFilter.FILTER_ACCEPT;
      return node.checkVisibility() || getComputedStyle(node).display === "contents"
        ? NodeFilter.FILTER_SKIP
        : NodeFilter.FILTER_REJECT;
    },
  });
  let space = false;
  let block = null;
  for (let node = walker.nextNode(); node; node = walker.nextNode()) {
    if (node.nodeType === 1) {
      space = true;
      continue;
    }
    const parentBlock = node.parentElement?.closest(BLOCKS);
    if (parentBlock !== block) space = true;
    block = parentBlock;
    const n = nodes.push(node) - 1;
    const data = node.data;
    for (let i = 0; i < data.length; i++) {
      const c = data[i];
      if (c === "\u00ad" || c === "\u200b") continue;
      if (/\s/.test(c)) {
        space = true;
        continue;
      }
      if (space && chars.length) {
        chars.push(" ");
        at.push([n, i]);
      }
      space = false;
      chars.push(c);
      at.push([n, i]);
    }
  }
  return { text: chars.join(""), nodes, at };
}

const normalise = (s) => String(s ?? "").replace(/[\u00ad\u200b]/g, "").replace(/\s+/g, " ");

function commonSuffix(a, b) {
  let n = 0;
  while (n < a.length && n < b.length && a[a.length - 1 - n] === b[b.length - 1 - n]) n++;
  return n;
}

function commonPrefix(a, b) {
  let n = 0;
  while (n < a.length && n < b.length && a[n] === b[n]) n++;
  return n;
}

function best(text, exact, prefix, suffix) {
  let winner = null;
  let top = -1;
  for (let i = text.indexOf(exact); i >= 0; i = text.indexOf(exact, i + 1)) {
    const end = i + exact.length;
    const score =
      commonSuffix(text.slice(Math.max(0, i - prefix.length), i), prefix) +
      commonPrefix(text.slice(end, end + suffix.length), suffix);
    if (score > top) {
      top = score;
      winner = [i, end];
    }
  }
  return winner;
}

function locate(index, anchor) {
  const exact = normalise(anchor?.exact).trim();
  if (!exact) return null;
  const prefix = normalise(anchor.prefix);
  const suffix = normalise(anchor.suffix);
  let span = best(index.text, exact, prefix, suffix);
  if (!span) {
    // Ignore spacing altogether: block boundaries and markup changes move spaces around.
    const map = [];
    let compact = "";
    for (let i = 0; i < index.text.length; i++) {
      if (index.text[i] !== " ") {
        compact += index.text[i];
        map.push(i);
      }
    }
    const strip = (s) => s.replace(/ /g, "");
    const hit = best(compact, strip(exact), strip(prefix), strip(suffix));
    if (!hit) return null;
    span = [map[hit[0]], map[hit[1] - 1] + 1];
  }
  const [startNode, startOffset] = index.at[span[0]];
  const [endNode, endOffset] = index.at[span[1] - 1];
  const range = document.createRange();
  range.setStart(index.nodes[startNode], startOffset);
  range.setEnd(index.nodes[endNode], endOffset + 1);
  return range;
}

function paint() {
  if (!window.CSS?.highlights) return;
  for (const color of COLORS) {
    const ranges = found.filter((f) => f.color === color).map((f) => f.range);
    if (ranges.length) CSS.highlights.set(`foldmark-${color}`, new Highlight(...ranges));
    else CSS.highlights.delete(`foldmark-${color}`);
  }
}

function apply() {
  const missing = [];
  found = [];
  const index = items.length ? buildIndex() : null;
  for (const item of items) {
    const range = locate(index, item.anchor);
    if (range) found.push({ id: item.id, range, color: COLORS.includes(item.color) ? item.color : "yellow" });
    else missing.push(item.id);
  }
  paint();
  return missing;
}

export const highlights = {
  selectionAnchor: safe(() => {
    const selection = getSelection();
    if (!selection || !selection.rangeCount || selection.isCollapsed) return null;
    const range = selection.getRangeAt(0);
    const index = buildIndex();
    const compare = (i, extra) => {
      const [n, offset] = index.at[i];
      return range.comparePoint(index.nodes[n], offset + extra);
    };
    // Characters are in document order, so both ends can be found by bisection.
    const first = (test) => {
      let lo = 0;
      let hi = index.at.length;
      while (lo < hi) {
        const mid = (lo + hi) >> 1;
        if (test(mid)) hi = mid;
        else lo = mid + 1;
      }
      return lo;
    };
    let start = first((i) => compare(i, 0) >= 0);
    let end = first((i) => compare(i, 1) > 0);
    while (start < end && index.text[start] === " ") start++;
    while (end > start && index.text[end - 1] === " ") end--;
    if (start >= end) return null;
    return {
      exact: index.text.slice(start, end),
      prefix: index.text.slice(Math.max(0, start - CONTEXT), start),
      suffix: index.text.slice(end, end + CONTEXT),
    };
  }),

  render(next) {
    try {
      items = Array.isArray(next) ? next : [];
      sheet ||= makeSheet(
        COLORS.map((c) => `::highlight(foldmark-${c}){background-color:rgba(${RGB[c]},.38)}`).join("") +
          "@media (prefers-color-scheme:dark){" +
          COLORS.map((c) => `::highlight(foldmark-${c}){background-color:rgba(${RGB[c]},.32)}`).join("") +
          "}",
      );
      adopt(sheet);
      return apply();
    } catch (error) {
      return items.map((item) => item?.id);
    }
  },

  // The highlights in page order, each with the nearest heading above it.
  places() {
    try {
      const ordered = [...found].sort((a, b) => a.range.compareBoundaryPoints(Range.START_TO_START, b.range));
      if (!ordered.length) return [];
      const headings = [...document.querySelectorAll("h1,h2,h3,h4")].filter(
        (h) => !h.closest(IGNORE) && h.checkVisibility() && normalise(h.textContent).trim(),
      );
      let next = 0;
      let heading = null;
      return ordered.map(({ id, range }) => {
        while (next < headings.length && range.comparePoint(headings[next], 0) < 0) heading = headings[next++];
        return { id, heading: heading ? normalise(heading.textContent).trim().slice(0, 120) : null };
      });
    } catch (error) {
      return [];
    }
  },

  scrollTo: (id) => {
    try {
      const hit = found.find((f) => f.id === id);
      if (!hit || !hit.range.startContainer.isConnected) return false;
      hit.range.startContainer.parentElement.scrollIntoView({ block: "center" });
      const rect = hit.range.getBoundingClientRect();
      if (rect.top < 0 || rect.bottom > innerHeight) window.scrollBy(0, rect.top - innerHeight / 2);
      return true;
    } catch (error) {
      return false;
    }
  },

  // Re-anchor after the page changes, debounced but never put off for more than 3 s.
  changed() {
    if (!items.length) return;
    adopt(sheet);
    const now = performance.now();
    if (timer) clearTimeout(timer);
    else firstChange = now;
    timer = setTimeout(safe(() => {
      timer = null;
      apply();
    }), Math.max(0, Math.min(500, firstChange + 3000 - now)));
  },

  tapped(event) {
    if (!found.length) return;
    if (event.target.closest?.("a[href],button,input,select,textarea,label,summary,[role=button],[role=link]")) return;
    if (!getSelection()?.isCollapsed) return;
    const { clientX: x, clientY: y } = event;
    const hit = found.find((f) =>
      [...f.range.getClientRects()].some((r) => x >= r.left && x <= r.right && y >= r.top && y <= r.bottom),
    );
    if (hit) post({ type: "highlightTapped", id: hit.id });
  },
};
