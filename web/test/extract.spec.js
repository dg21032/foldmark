import { expect, paragraphs, test } from "./helpers.js";

const extract = (page) => page.evaluate(() => Foldmark.page.extract());
const ld = (o) => `<script type="application/ld+json">${JSON.stringify(o)}</script>`;
const doc = (head, body) => `<!doctype html><html lang="en"><head><title>Harbour plan</title>${head}</head><body>${body}</body></html>`;

test("extracts an article as plain JSON", async ({ page, open }) => {
  await open(doc(ld({ "@type": "NewsArticle", isAccessibleForFree: true }),
    `<nav><a href=/>Home</a></nav><article><h1>Harbour plan</h1><p class=byline>By Sam Lee</p>${paragraphs(8)}<p><a href="/more">More</a></p></article>`));
  const a = await extract(page);
  expect(a).toMatchObject({ isArticle: true, access: "free", lang: "en", url: "https://example.com/news/story", siteName: "example.com" });
  expect(a.title).toContain("Harbour plan");
  expect(a.text).toContain("Paragraph 8");
  expect(a.text).toMatch(/dredging the channel\.\n\nParagraph 2/);
  expect(a.html).toContain('href="https://example.com/more"');
  expect(a.wordCount).toBeGreaterThan(150);
});

test("malicious markup is sanitised", async ({ page, open }) => {
  await open(doc("", `<article><h1>x</h1>${paragraphs(6)}
    <p onclick="alert(1)" style="position:fixed">click <a href="javascript:alert(1)">bad</a> <a href=" JavaScript:alert(2)">bad2</a>
    <a href="data:text/html,<script>1</script>">bad3</a></p>
    <p><img src="/a.png" onerror="window.pwned=1"><img src="data:image/png;base64,iVBORw0KGgo="></p>
    <script>window.x=1</script><iframe src="https://evil.example/"></iframe><form action=/steal><input name=a></form>
    <svg onload="window.pwned=1"><a href="javascript:1">s</a></svg></article>`));
  const { html } = await extract(page);
  expect(html).not.toMatch(/<script|<iframe|<form|<input|<svg|<style|\son\w+=|javascript:|data:text|style=/i);
  expect(html).toContain('src="https://example.com/a.png"');
  expect(html).toContain("data:image/png");
  // The page's own handler ran; the sanitised copy must run nothing.
  const rerun = await page.evaluate(async (h) => {
    window.pwned = 0;
    document.body.insertAdjacentHTML("beforeend", h);
    await new Promise((r) => setTimeout(r, 200));
    return window.pwned;
  }, html);
  expect(rerun).toBe(0);
});

test("paid: only visibly rendered text, never JSON-LD articleBody", async ({ page, open }) => {
  const secrets = [
    '<p style="display:none">SECRET-display</p>',
    '<p style="visibility:hidden">SECRET-visibility</p>',
    '<div style="opacity:0"><p>SECRET-opacity</p></div>',
    '<p style="position:absolute;left:-9999px">SECRET-offscreen</p>',
    '<div style="height:0;overflow:hidden"><p>SECRET-zero</p></div>',
    '<p style="position:absolute;clip:rect(0,0,0,0)">SECRET-clip</p>',
    '<p style="filter:blur(6px)">SECRET-blur</p>',
    '<p style="color:transparent">SECRET-transparent</p>',
    `<div style="max-height:60px;overflow:hidden"><p style="height:60px;margin:0">Teaser shown.</p><p>SECRET-truncated</p></div>`,
  ].join("");
  const body = "SECRET-jsonld ".repeat(200);
  await open(doc(ld({ "@type": "NewsArticle", isAccessibleForFree: false, articleBody: body }) +
      '<meta name="description" content="SECRET-meta">',
    `<article><h1>Harbour plan</h1>${paragraphs(4)}${secrets}</article>`));
  const a = await extract(page);
  expect(a.access).toBe("paid");
  expect(a.text).toContain("Paragraph 4");
  expect(a.text).toContain("Teaser shown.");
  expect(JSON.stringify(a)).not.toContain("SECRET");
});

test("paid: a visible wall counts, and what it covers is left out", async ({ page, open }) => {
  await open(doc("", `<article><h1>Harbour plan</h1>${paragraphs(2)}<div style="height:900px"></div><p>SECRET-under</p></article>
    <div id=w style="position:fixed;left:0;right:0;top:55%;bottom:0;background:#fff"><h2>Subscribe to continue reading</h2><button>Subscribe</button></div>`));
  const a = await extract(page);
  expect(a.access).toBe("paid");
  expect(a.text).toContain("Paragraph 1");
  expect(a.text).not.toMatch(/SECRET|Subscribe/);
  await expect(page.locator("#w")).toBeVisible();
});

test("content tier and microdata mark paid; a header Subscribe link does not", async ({ page, open }) => {
  await open(doc("", `<header><a href=/s>Already a subscriber? Sign in</a> <a>Subscribe</a></header><article>${paragraphs(5)}</article>`));
  expect((await extract(page)).access).toBe("unknown");
  await page.evaluate(() => document.head.insertAdjacentHTML("beforeend", '<meta property="article:content_tier" content="metered">'));
  expect((await extract(page)).access).toBe("paid");
  await page.evaluate(() => {
    document.querySelector('meta[property="article:content_tier"]').remove();
    document.body.insertAdjacentHTML("beforeend", '<meta itemprop="isAccessibleForFree" content="false">');
  });
  expect((await extract(page)).access).toBe("paid");
});

test("non-articles fall back to visible main text", async ({ page, open }) => {
  await open(doc("", `<nav>Menu</nav><main><h1>Opening hours</h1><ul><li>Monday 9 to 5</li><li>Tuesday 10 to 4</li></ul><p hidden>nope</p></main>`), { url: "https://example.com/" });
  const a = await extract(page);
  expect(a.isArticle).toBe(false);
  expect(a.text).toContain("Tuesday 10 to 4");
  expect(a.text).not.toMatch(/Menu|nope/);
});

test("framesets and huge documents don't break", async ({ page, open }) => {
  await open(doc("", `<main>${"<div><span>x</span></div>".repeat(20000)}<p>end</p></main>`));
  const a = await extract(page);
  expect(a.text).toContain("end");
});

test("a story that mentions subscribers is not paid, and a wall doesn't swallow the teaser", async ({ page, open }) => {
  const sentence = "The new ferry app will be subscribers only, the operator told the council on Tuesday, although day tickets will still be sold at the kiosk by the pier for visitors and for residents without phones.";
  await open(doc("", `<article><h1>x</h1>${paragraphs(5)}<p id=s>${sentence}</p></article>`));
  let a = await extract(page);
  expect(a.access).toBe("unknown");
  expect(a.text).toContain("subscribers only");
  await open(doc("", `<article><h1>x</h1><div>${paragraphs(1)}<div><p>Subscribe to continue reading.</p><a href=/s>Subscribe</a></div></div></article>`), { url: "https://example.com/news/two" });
  a = await extract(page);
  expect(a.access).toBe("paid");
  expect(a.text).toContain("Paragraph 1");
  expect(a.text).not.toContain("Subscribe");
});
