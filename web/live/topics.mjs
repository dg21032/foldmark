// What real pages say about where they belong, as an iPhone sees them.
import { readFileSync } from "node:fs";
import { devices, webkit } from "@playwright/test";

const bundle = readFileSync(new URL("../../App/Resources/foldmark.js", import.meta.url), "utf8");
const pages = process.argv.length > 2 ? process.argv.slice(2) : [
  "https://en.wikipedia.org/wiki/Barn_owl", "https://en.wikipedia.org/wiki/Snowy_owl", "https://en.wikipedia.org/wiki/House_sparrow",
  "https://en.wikipedia.org/wiki/Bird_migration", "https://en.wikipedia.org/wiki/Sourdough", "https://en.wikipedia.org/wiki/Baguette",
  "https://en.wikipedia.org/wiki/Swift_(programming_language)", "https://en.wikipedia.org/wiki/Rust_(programming_language)",
  "https://developer.mozilla.org/en-US/docs/Web/CSS/grid", "https://www.bbc.com/news", "https://docs.python.org/3/library/json.html",
];
const browser = await webkit.launch();
for (const url of pages) {
  const context = await browser.newContext({ ...devices["iPhone 15"], locale: "en-US" });
  const page = await context.newPage();
  try {
    await page.goto(url, { waitUntil: "domcontentloaded", timeout: 30000 });
    await page.waitForTimeout(1500);
    await page.evaluate(bundle);
    console.log(`\n${page.url()}\n  ${JSON.stringify(await page.evaluate(() => Foldmark.page.topics()))}`);
  } catch (error) {
    console.log(`\n${url}\n  failed: ${error.message.split("\n")[0]}`);
  }
  await context.close();
}
await browser.close();
