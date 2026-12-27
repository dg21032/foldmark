import { readFileSync } from "node:fs";
import { expect, test as base } from "@playwright/test";

export const bundle = readFileSync(new URL("../../App/Resources/foldmark.js", import.meta.url), "utf8");
export const features = JSON.parse(
  readFileSync(new URL("../../FoldCore/Sources/FoldCore/Resources/features.json", import.meta.url), "utf8"),
);
export const stub = `window.__messages = [];
window.webkit = { messageHandlers: { foldmark: { postMessage: (m) => window.__messages.push(m) } } };`;
export const config = (extra = {}) => ({
  hide: [], hideContaining: [], blockPaths: [], stopAutoplay: false, endInfiniteScroll: false, cleanOverlays: false, ...extra,
});

export const test = base.extend({
  // Serves `html` at `url` and injects the bundle at document start (main world).
  open: async ({ page }, use) => {
    const errors = [];
    page.on("pageerror", (e) => errors.push(e.message));
    await page.addInitScript({ content: stub });
    await page.addInitScript({ content: bundle });
    await use(async (html, { url = "https://example.com/news/story", rules, type = "text/html; charset=utf-8" } = {}) => {
      await page.route("**/*", (route) =>
        route.request().resourceType() === "document"
          ? route.fulfill({ contentType: type, body: "\ufeff" + html }) // the mark keeps WebKit on UTF-8
          : route.fulfill({ status: 404, body: "" }),
      );
      await page.goto(url);
      if (rules) await setRules(page, rules);
    });
    expect(errors, "no errors thrown into the page").toEqual([]);
  },
});

export const setRules = (page, rules) => page.evaluate((c) => Foldmark.rules.set(c), config(rules));
export const messages = (page, type) => page.evaluate((t) => window.__messages.filter((m) => m.type === t), type);
export { expect };

export const paragraph = (i) =>
  `<p>Paragraph ${i}: The council met on Tuesday to discuss the harbour plan, and several residents spoke about ferries, parking, and the cost of dredging the channel.</p>`;
export const paragraphs = (n, from = 1) => Array.from({ length: n }, (_, i) => paragraph(i + from)).join("");
