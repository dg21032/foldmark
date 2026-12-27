// Article extraction, after Firefox for iOS ReaderMode.js: parse a copy, run Readability, sanitize.
import { Readability, isProbablyReaderable } from "@mozilla/readability";
import DOMPurify from "dompurify";
import { clean, isHTML } from "./util.js";
import { findWalls, pageAccess } from "./access.js";
import { visibleClone } from "./visible.js";

const MAX_ELEMENTS = 30000;
const MAX_SOURCE = 3_000_000;
const BLOCK = /^(address|article|aside|blockquote|caption|dd|details|div|dl|dt|figcaption|figure|footer|h[1-6]|header|hr|li|main|nav|ol|p|pre|section|summary|table|tbody|td|th|thead|tr|ul)$/;
const CHROME = "nav,header,footer,aside,[role=navigation],[role=banner],[role=contentinfo],[aria-hidden=true]";

function meta(...names) {
  for (const name of names) {
    const el = document.querySelector(`meta[property="${name}" i],meta[name="${name}" i]`);
    const value = clean(el?.getAttribute("content"));
    if (value) return value;
  }
  return "";
}

function emptyDocument() {
  const doc = document.implementation.createHTMLDocument(document.title || "");
  const base = doc.createElement("base");
  base.href = document.baseURI;
  doc.head.append(base);
  return doc;
}

// Serialize and reparse, as Mozilla does, so Readability can't touch the live page.
function fullCopy() {
  if (document.getElementsByTagName("*").length > MAX_ELEMENTS) return null;
  const source = new XMLSerializer().serializeToString(document);
  // Parsing a <frameset> crashes WebKit (Mozilla bug 1489543).
  if (source.length > MAX_SOURCE || /<frameset[\s>]/i.test(source)) return null;
  const doc = new DOMParser().parseFromString(source, "text/html");
  if (!doc.querySelector("base[href]")) {
    const base = doc.createElement("base");
    base.href = document.baseURI;
    doc.head.prepend(base);
  }
  return doc;
}

// A document made only of visibly rendered content, with no scripts (so no JSON-LD articleBody).
function paidCopy(walls) {
  const doc = emptyDocument();
  for (const el of document.querySelectorAll("meta[property^='og:'],meta[name=author]")) {
    if (/description/i.test(el.getAttribute("property") || "")) continue;
    doc.head.append(doc.importNode(el, false));
  }
  if (document.body) doc.body.append(...visibleClone(document.body, doc, { walls }).childNodes);
  return doc;
}

function safeURL(value, image) {
  try {
    const url = new URL(value, document.baseURI);
    if (/^(https?|mailto|tel):$/.test(url.protocol)) return url.href;
    if (image && url.protocol === "data:" && /^data:image\//i.test(url.href)) return url.href;
  } catch (error) {
    // Unparseable: drop it.
  }
  return null;
}

export function sanitize(html) {
  const body = DOMPurify.sanitize(html, {
    RETURN_DOM: true,
    USE_PROFILES: { html: true },
    ALLOW_DATA_ATTR: false,
    FORBID_TAGS: ["style", "script", "iframe", "form", "input", "button", "select", "textarea", "svg", "math", "link", "meta", "base", "dialog", "template"],
    FORBID_ATTR: ["style", "srcset", "sizes", "action", "formaction", "background", "ping", "autoplay"],
  });
  for (const el of body.querySelectorAll("[href],[src],[poster],[cite]")) {
    for (const name of ["href", "src", "poster", "cite"]) {
      if (!el.hasAttribute(name)) continue;
      const image = name === "poster" || (name === "src" && el.localName === "img");
      const url = safeURL(el.getAttribute(name), image);
      if (url) el.setAttribute(name, url);
      else el.removeAttribute(name);
    }
  }
  return body;
}

export function plainText(root) {
  let out = "";
  const walk = (node, pre) => {
    for (const child of node.childNodes) {
      if (child.nodeType === 3) {
        out += pre ? child.data : child.data.replace(/\s+/g, " ");
      } else if (child.nodeType === 1) {
        const tag = child.localName;
        if (tag === "br") {
          out += "\n";
          continue;
        }
        const block = BLOCK.test(tag);
        if (block) out += "\n\n";
        walk(child, pre || tag === "pre");
        if (block) out += "\n\n";
      }
    }
  };
  walk(root, false);
  return out.replace(/[ \t]*\n[ \t]*/g, "\n").replace(/\n{3,}/g, "\n\n").replace(/ {2,}/g, " ").trim();
}

function countWords(text, lang) {
  try {
    let count = 0;
    for (const part of new Intl.Segmenter(lang || undefined, { granularity: "word" }).segment(text)) {
      if (part.isWordLike) count++;
    }
    return count;
  } catch (error) {
    return text.split(/\s+/).filter(Boolean).length;
  }
}

function emptyArticle() {
  return { url: location.href, title: clean(document.title), byline: "", siteName: "", lang: "", excerpt: "", text: "", html: "", wordCount: 0, isArticle: false, access: "unknown" };
}

export function extract() {
  const article = emptyArticle();
  if (!isHTML() || !document.body) return article;
  const walls = findWalls();
  article.access = pageAccess(walls);
  const paid = article.access === "paid";

  let parsed = null;
  let readable = false;
  try {
    const copy = paid ? paidCopy(walls) : fullCopy();
    if (copy) {
      readable = isProbablyReaderable(copy);
      parsed = new Readability(copy, { maxElemsToParse: MAX_ELEMENTS }).parse();
    }
  } catch (error) {
    parsed = null;
  }

  let body = parsed?.content ? sanitize(parsed.content) : null;
  let text = body ? plainText(body) : "";
  const path = location.pathname;
  article.isArticle = !!text && path !== "/" && (readable || (meta("og:type") === "article" && text.length > 300));

  const fallbackWanted = !article.isArticle || text.length < 200;
  if (fallbackWanted) {
    // Visible main text for pages that aren't articles.
    const root = document.querySelector("main,[role=main]") || document.body;
    const doc = emptyDocument();
    const fallback = sanitize(visibleClone(root, doc, { walls, skipSelector: CHROME }).innerHTML);
    const fallbackText = plainText(fallback);
    if (fallbackText && (!article.isArticle || fallbackText.length > text.length)) {
      body = fallback;
      text = fallbackText;
    }
  }

  article.title = clean(parsed?.title) || meta("og:title") || article.title;
  article.byline = clean(parsed?.byline) || meta("author");
  article.siteName = clean(parsed?.siteName) || meta("og:site_name") || location.hostname.replace(/^www\./, "");
  article.lang = parsed?.lang || document.documentElement.getAttribute("lang") || "";
  article.text = text;
  article.html = body ? body.innerHTML : "";
  // A paid page's metadata may carry hidden article text, so take the excerpt from what is shown.
  article.excerpt = paid ? text.split("\n\n")[0].slice(0, 300) : clean(parsed?.excerpt) || meta("og:description", "description");
  article.wordCount = countWords(text, article.lang);
  return article;
}
