import { bundle, config, expect, features, messages, setRules, stub, test } from "./helpers.js";

test("hide rules apply one by one, and can be replaced", async ({ page, open }) => {
  await open(`<div class="a">A</div><div class="b">B</div>`, { rules: { hide: [".a", "div[[", "x{}body{color:red}", ".b"] } });
  await expect(page.locator(".a")).toBeHidden();
  await expect(page.locator(".b")).toBeHidden();
  await page.evaluate(() => document.body.insertAdjacentHTML("beforeend", '<p class="a">later</p>'));
  await expect(page.locator("p.a")).toBeHidden();
  await setRules(page, { hide: [".b"] });
  await expect(page.locator("div.a")).toBeVisible();
  await expect(page.locator(".b")).toBeHidden();
});

test("hideContaining follows recycled nodes and config changes", async ({ page, open }) => {
  const rules = { hideContaining: [{ scope: "article", pattern: "suggested for you" }] };
  await open(`<article id="a">Suggested <b>for you</b></article><article id="b">A friend's post</article>`, { rules });
  await expect(page.locator("#a")).toBeHidden();
  await expect(page.locator("#b")).toBeVisible();
  await page.evaluate(() => {
    document.querySelector("#a").textContent = "Now a normal post";
    document.querySelector("#b").textContent = "Suggested for you";
  });
  await expect(page.locator("#a")).toBeVisible();
  await expect(page.locator("#b")).toBeHidden();
  await page.evaluate(() => document.body.insertAdjacentHTML("beforeend", '<article id="c">SUGGESTED FOR YOU</article>'));
  await expect(page.locator("#c")).toBeHidden();
  await setRules(page, {});
  await expect(page.locator("#b")).toBeVisible();
});

test("blocked paths are reported on set and on SPA navigation", async ({ page, open }) => {
  const rules = { blockPaths: [{ id: "youtube.shorts", pattern: "^/shorts(/|$)", redirectTo: null }] };
  await open(`<video></video><p>hi</p>`, { url: "https://m.youtube.com/watch?v=1", rules });
  expect(await messages(page, "pathBlocked")).toEqual([]);
  await page.evaluate(() => history.pushState({}, "", "/shorts/abc"));
  await expect.poll(() => messages(page, "pathBlocked")).toEqual([
    { type: "pathBlocked", id: "youtube.shorts", path: "/shorts/abc", redirectTo: null },
  ]);
  await setRules(page, rules);
  await page.waitForTimeout(400);
  expect(await messages(page, "pathBlocked")).toHaveLength(1);
  await page.evaluate(() => history.back());
  await expect.poll(async () => (await messages(page, "urlChanged")).map((m) => m.url)).toEqual([
    "https://m.youtube.com/shorts/abc",
    "https://m.youtube.com/watch?v=1",
  ]);
  await page.evaluate(() => history.pushState({}, "", "/shorts/def"));
  await expect.poll(() => messages(page, "pathBlocked")).toHaveLength(2);
});

test("blocked on first load, with redirect", async ({ page, open }) => {
  await open("<p>feed</p>", {
    url: "https://www.threads.com/",
    rules: { blockPaths: features.sites.find((s) => s.id === "threads").features[0].blockPaths.map((b) => ({ id: "threads.forYou", ...b })) },
  });
  expect((await messages(page, "pathBlocked"))[0]).toMatchObject({ path: "/", redirectTo: "/following" });
});

test("works in an isolated world, invisible to the page", async ({ browserName, page }) => {
  test.skip(browserName !== "chromium", "Uses the Chrome DevTools protocol");
  const cdp = await page.context().newCDPSession(page);
  await cdp.send("Page.enable");
  const contexts = [];
  cdp.on("Runtime.executionContextCreated", (e) => contexts.push(e.context));
  cdp.on("Runtime.executionContextsCleared", () => (contexts.length = 0));
  await cdp.send("Runtime.enable");
  await cdp.send("Page.addScriptToEvaluateOnNewDocument", { source: stub + bundle, worldName: "Foldmark" });
  await page.route("**/*", (route) =>
    route.fulfill({
      contentType: "text/html",
      headers: { "content-security-policy": "default-src 'self'; script-src 'unsafe-inline'; require-trusted-types-for 'script'" },
      body: `<div class="ad">ad</div><article><h1>T</h1><p id="p">${"Harbour ferries, parking and dredging were discussed. ".repeat(20)}</p></article>
             <script>window.pageSaw = typeof Foldmark;</script>`,
    }),
  );
  await page.goto("https://example.com/a");
  const world = contexts.find((c) => c.name === "Foldmark");
  const run = async (expression) => {
    const r = await cdp.send("Runtime.evaluate", { expression, contextId: world.id, returnByValue: true });
    expect(r.exceptionDetails).toBeUndefined();
    return r.result.value;
  };
  await run(`Foldmark.rules.set(${JSON.stringify(config({ hide: [".ad"], blockPaths: [{ id: "x", pattern: "^/blocked", redirectTo: null }] }))})`);
  await expect(page.locator(".ad")).toBeHidden();
  const article = await run("Foldmark.page.extract()");
  expect(article.text).toContain("Harbour ferries");
  expect(await run(`Foldmark.highlights.render([{id:"1",color:"blue",anchor:{exact:"dredging",prefix:"",suffix:""}}])`)).toEqual([]);
  expect(await run("CSS.highlights.get('foldmark-blue').size")).toBe(1);
  // pushState in the page's world is still noticed.
  await page.evaluate(() => history.pushState({}, "", "/blocked"));
  await expect.poll(() => run("window.__messages.map(m => m.type)")).toEqual(["urlChanged", "pathBlocked"]);
  expect(await page.evaluate(() => [window.pageSaw, typeof window.Foldmark])).toEqual(["undefined", "undefined"]);
});

test("injected twice, without a bridge, on odd documents", async ({ page }) => {
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await page.addInitScript({ content: bundle });
  await page.addInitScript({ content: bundle });
  const exercise = () =>
    page.evaluate((c) => {
      Foldmark.rules.set(c);
      const out = [Foldmark.page.extract().isArticle, Foldmark.page.outline().length, Foldmark.highlights.selectionAnchor()];
      Foldmark.highlights.render([]);
      Foldmark.picker.start();
      Foldmark.picker.stop();
      return out;
    }, config({ hide: [".a"], stopAutoplay: true, cleanOverlays: true, endInfiniteScroll: true, blockPaths: [{ id: "a", pattern: "blank", redirectTo: null }] }));
  await page.goto("about:blank");
  expect(await exercise()).toEqual([false, 0, null]);
  const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64");
  await page.route("**/i.png", (r) => r.fulfill({ contentType: "image/png", body: png }));
  await page.goto("https://example.com/i.png");
  expect(await exercise()).toEqual([false, 0, null]);
  await page.route("**/x.xhtml", (r) =>
    r.fulfill({ contentType: "application/xhtml+xml", body: '<html xmlns="http://www.w3.org/1999/xhtml"><body><p class="a">x</p><p>y</p></body></html>' }),
  );
  await page.goto("https://example.com/x.xhtml");
  await exercise();
  await expect(page.locator(".a")).toBeHidden();
  expect(errors).toEqual([]);
});

test("config injected at document start, before <html> content exists", async ({ page, open }) => {
  const rules = config({ hide: [".ad"], hideContaining: [{ scope: "article", pattern: "promoted" }], stopAutoplay: true, endInfiniteScroll: true, cleanOverlays: true });
  await page.addInitScript({ content: `Foldmark.rules.set(${JSON.stringify(rules)})` });
  await open(`<div class="ad">ad</div><article>Promoted</article><video autoplay></video>
    <div id="c" style="position:fixed;bottom:0;left:0;right:0;height:200px;z-index:99">We use cookies</div><p>text</p>`);
  for (const selector of [".ad", "article", "#c"]) await expect(page.locator(selector)).toBeHidden();
  expect(await page.locator("video").getAttribute("autoplay")).toBeNull();
});
