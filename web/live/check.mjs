// Loads public pages, signed out, and reports which feature rules match them.
// Usage: node live/check.mjs [output folder]. A page that asks for a human check is recorded and left alone.
import { mkdirSync, readFileSync } from "node:fs";
import { devices, webkit } from "@playwright/test";

const out = process.argv[2] ?? "live-results";
mkdirSync(out, { recursive: true });
const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const bundle = read("../../App/Resources/foldmark.js");
const { sites } = JSON.parse(read("../../FoldCore/Sources/FoldCore/Resources/features.json"));

// Reddit, X, Instagram and Facebook turn signed-out automated visits away, so they are not visited.
const pages = [
  ["youtube-home", "https://m.youtube.com/"],
  ["youtube-search", "https://m.youtube.com/results?search_query=sourdough+bread"],
  ["youtube-watch", "https://m.youtube.com/watch?v=aqz-KE-bpKQ"],
  ["youtube-channel", "https://m.youtube.com/@NASA"],
  ["tiktok-profile", "https://www.tiktok.com/@nasa"],
  ["twitch-home", "https://m.twitch.tv/"],
  ["pinterest-home", "https://www.pinterest.com/"],
  ["threads-profile", "https://www.threads.com/@nasa"],
  ["linkedin-company", "https://www.linkedin.com/company/nasa/"],
];

const browser = await webkit.launch();
for (const [name, url] of pages) {
  const host = new URL(url).hostname;
  const site = sites.find((s) => s.hosts.some((h) => host === h || host.endsWith("." + h)));
  const context = await browser.newContext({ ...devices["iPhone 15"], locale: "en-US" });
  const page = await context.newPage();
  console.log(`\n=== ${name} ${url}`);
  try {
    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 45000 });
    await page.waitForTimeout(8000);
    await page.mouse.wheel(0, 1200).catch(() => {});
    await page.waitForTimeout(3000);
    console.log("landed:", page.url(), "| title:", await page.title());
    const report = await page.evaluate((features) => {
      const visible = (e) => e.checkVisibility() && e.getBoundingClientRect().height > 0;
      const tally = (values) => Object.entries(values.reduce((m, v) => ({ ...m, [v]: (m[v] ?? 0) + 1 }), {}))
        .sort((a, b) => b[1] - a[1]).slice(0, 45).map(([k, n]) => `${k}:${n}`).join(" ");
      const all = [...document.querySelectorAll("*")];
      const attribute = (n) => tally(all.filter((e) => e.hasAttribute(n)).map((e) => e.getAttribute(n).slice(0, 40)));
      return {
        text: document.body.innerText.slice(0, 200).replace(/\s+/g, " "),
        matches: features.flatMap((f) => [
          ...f.hide.map((s) => { const m = [...document.querySelectorAll(s)]; return [f.id, s, m.length, m.filter(visible).length]; }),
          ...f.hideContaining.map((r) => {
            const m = [...document.querySelectorAll(r.scope)].filter((e) => new RegExp(r.pattern, "iu").test(e.innerText ?? ""));
            return [f.id, `${r.scope} ~ ${r.pattern}`, m.length, m.filter(visible).length];
          }),
        ]),
        elements: tally(all.map((e) => e.localName).filter((n) => n.includes("-"))),
        "data-testid": attribute("data-testid"), "data-test-id": attribute("data-test-id"), "data-e2e": attribute("data-e2e"),
        "data-a-target": attribute("data-a-target"), "tab-identifier": attribute("tab-identifier"),
        "section-identifier": attribute("section-identifier"), pagetype: attribute("pagetype"), routename: attribute("routename"),
        headings: [...document.querySelectorAll("h1,h2,h3")].filter(visible).slice(0, 8).map((h) => {
          const chain = [];
          for (let e = h; e && e !== document.body && chain.length < 7; e = e.parentElement) chain.push(e.localName + (e.id ? "#" + e.id : "") + (e.getAttribute("role") ? `[role=${e.getAttribute("role")}]` : "") + `(${e.children.length})`);
          return `"${h.innerText.slice(0, 40)}" ${chain.join(" < ")}`;
        }).join("\n    "),
        landmarks: tally(all.filter((e) => e.matches("section[aria-label],aside[aria-label],nav[aria-label],[role=region][aria-label]")).map((e) => `${e.localName}[${e.getAttribute("aria-label").slice(0, 40)}]`)),
        links: tally([...document.links].filter((a) => a.origin === location.origin).map((a) => "/" + a.pathname.split("/")[1])),
      };
    }, site.features);
    console.log("text:", report.text);
    for (const [id, rule, total, shown] of report.matches) console.log(`  ${shown ? "HIT " : total ? "hid " : "miss"} ${id} ${total}/${shown} ${rule}`);
    for (const key of Object.keys(report).slice(2)) if (report[key]) console.log(`  ${key}: ${report[key]}`);
    await page.screenshot({ path: `${out}/${name}-before.png` });
    const on = site.features.filter((f) => f.defaultBanned);
    await page.evaluate(bundle);
    await page.evaluate((c) => Foldmark.rules.set(c), {
      hide: on.flatMap((f) => f.hide), hideContaining: on.flatMap((f) => f.hideContaining), blockPaths: [],
      stopAutoplay: true, endInfiniteScroll: true, cleanOverlays: true,
    });
    await page.waitForTimeout(2500);
    console.log("  removed overlays:", await page.evaluate(() => [...document.querySelectorAll("[data-foldmark-overlay]")].map((e) => e.textContent.slice(0, 80).replace(/\s+/g, " "))));
    console.log("  overlays left:", await page.evaluate(() => {
      const top = (y) => document.elementsFromPoint(innerWidth / 2, innerHeight * y).flatMap((e) => { const c = getComputedStyle(e); return c.position === "fixed" ? [`${e.localName} z${c.zIndex} "${e.innerText.slice(0, 160).replace(/\s+/g, " ")}"`] : []; });
      return [...new Set([...top(0.5), ...top(0.9)])].slice(0, 5);
    }));
    await page.screenshot({ path: `${out}/${name}-after.png` });
  } catch (error) {
    console.log("could not check:", String(error).split("\n")[0]);
  }
  await context.close();
}
await browser.close();
