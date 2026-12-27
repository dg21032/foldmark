import { expect, messages, test } from "./helpers.js";

const html = `<main style="margin:0">
<div class="css-1x9ab3f" data-testid="promo" style="height:100px"><h3>Hot takes</h3><a href="/x" id="ember1234"><span>read</span></a></div>
<section style="height:100px">Alpha <a href="/y">link</a></section>
<div style="height:100px"><p>one</p></div><div style="height:100px"><p>two</p></div><aside style="height:100px">Related</aside></main>
<script>window.hits = 0; for (const t of ["click","pointerdown","mousedown"]) document.addEventListener(t, () => hits++, true);</script>`;

test("tap picks a block without the page seeing it", async ({ page, open }) => {
  await open(html);
  await page.evaluate(() => Foldmark.picker.start());
  await page.click("span");
  const [picked] = await messages(page, "elementPicked");
  expect(picked).toEqual({ type: "elementPicked", selector: 'div[data-testid="promo"]', label: "Hot takes" });
  expect(await page.evaluate(() => [hits, location.pathname, document.querySelectorAll("[data-foldmark-ui]").length])).toEqual([0, "/news/story", 0]);
  await page.click("section", { position: { x: 5, y: 80 } });
  expect(await page.evaluate(() => hits)).toBeGreaterThan(0);
});

test("generated names are avoided and selectors are unique", async ({ page, open }) => {
  await open(html);
  await page.evaluate(() => Foldmark.picker.start());
  await page.getByText("two").click();
  const [{ selector }] = await messages(page, "elementPicked");
  expect(selector).not.toMatch(/css-|ember|^(html|body|main)$/);
  expect(await page.locator(selector).count()).toBe(1);
  await expect(page.locator(selector)).toHaveText("two");
});

test("cancel", async ({ page, open }) => {
  await open(html);
  await page.evaluate(() => Foldmark.picker.start());
  await page.mouse.click(195, 700 - 45);
  expect(await messages(page, "pickerCancelled")).toHaveLength(1);
  expect(await messages(page, "elementPicked")).toHaveLength(0);
});

test("outline lists visible blocks with working selectors", async ({ page, open }) => {
  await open(html);
  const blocks = await page.evaluate(() => Foldmark.page.outline());
  expect(blocks.length).toBeGreaterThanOrEqual(3);
  expect(blocks.length).toBeLessThanOrEqual(40);
  for (const b of blocks) {
    expect(await page.locator(b.selector).count()).toBe(1);
    expect(b.selector).not.toContain(":nth");
    expect(b.text.length).toBeLessThanOrEqual(120);
    expect(b.label).toBeTruthy();
  }
});

const guarded = `<main><aside id="side" style="height:100px">Related stories</aside>
<section id="news" style="height:100px">Get our newsletter. Subscribe for email updates.</section>
<section id="login" style="height:100px">Sign in <input type="password"></section>
<section id="card" style="height:100px">Pay <input autocomplete="cc-number"></section>
<section id="offer" style="height:100px">Subscribe today for unlimited access</section>
<div id="modal" role="dialog" style="height:100px"><div id="inner" style="height:60px">Log in to your account</div></div></main>`;

test("outline leaves out log-ins, payment fields, subscribe offers and most of the page", async ({ page, open }) => {
  await open(guarded);
  const selectors = await page.evaluate(() => Foldmark.page.outline().map((b) => b.selector));
  expect(selectors.sort()).toEqual(["#news", "#side"]);
  await open(`<main><div id="all" style="height:200px">${"word ".repeat(200)}</div><aside id="s" style="height:100px">side</aside></main>`);
  expect(await page.evaluate(() => Foldmark.page.outline().map((b) => b.selector))).toEqual(["#s"]);
});

test("the picker refuses log-in dialogs and payment fields", async ({ page, open }) => {
  await open(guarded);
  await page.evaluate(() => Foldmark.picker.start());
  for (const id of ["#inner", "#login", "#card"]) await page.click(id, { position: { x: 5, y: 5 } });
  expect(await messages(page, "elementPicked")).toHaveLength(0);
  await page.click("#side", { position: { x: 5, y: 5 } });
  expect(await messages(page, "elementPicked")).toHaveLength(1);
});

test("nothing is picked or outlined on a paid page", async ({ page, open }) => {
  await open(`${guarded}<script type="application/ld+json">{"isAccessibleForFree":false}</script>`);
  expect(await page.evaluate(() => Foldmark.page.outline())).toEqual([]);
  await page.evaluate(() => Foldmark.picker.start());
  await page.click("#side", { position: { x: 5, y: 5 } });
  expect(await messages(page, "elementPicked")).toHaveLength(0);
});
