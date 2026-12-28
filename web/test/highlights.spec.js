import { expect, messages, test } from "./helpers.js";

const html = `<article style="font:18px serif">
<p id="one">The ferry leaves at noon. Bring a coat.</p>
<p id="two">The return ferry leaves at noon too, <em>weather</em>   permitting and
<a href="#x">tickets</a> allowing.</p><p style="display:none">hidden ferry leaves</p></article>`;
const render = (page, items) => page.evaluate((i) => Foldmark.highlights.render(i), items);
const selected = (page) =>
  page.evaluate(() => [...CSS.highlights.entries()].flatMap(([name, h]) => [...h].map((r) => [name, r.toString().replace(/\s+/g, " "), r.startContainer.parentElement?.closest("p")?.id])));

test("repeats are told apart and matches span nodes", async ({ page, open }) => {
  await open(html);
  const missing = await render(page, [
    { id: "a", color: "yellow", anchor: { exact: "ferry leaves at noon", prefix: "The return ", suffix: " too," } },
    { id: "b", color: "green", anchor: { exact: "weather permitting and tickets", prefix: "", suffix: "" } },
    { id: "c", color: "pink", anchor: { exact: "coat.The return", prefix: "", suffix: "" } },
    { id: "d", color: "blue", anchor: { exact: "not on this page", prefix: "", suffix: "" } },
  ]);
  expect(missing).toEqual(["d"]);
  expect(await selected(page)).toEqual(
    expect.arrayContaining([
      ["foldmark-yellow", "ferry leaves at noon", "two"],
      ["foldmark-green", "weather permitting and tickets", "two"],
      ["foldmark-pink", "coat. The return", "one"],
    ]),
  );
});

test("selectionAnchor round-trips", async ({ page, open }) => {
  await open(html);
  const anchor = await page.evaluate(() => {
    const text = document.querySelector("#two").firstChild;
    const range = document.createRange();
    range.setStart(text, text.data.indexOf("ferry"));
    range.setEnd(document.querySelector("em").firstChild, 7);
    getSelection().removeAllRanges();
    getSelection().addRange(range);
    return Foldmark.highlights.selectionAnchor();
  });
  expect(anchor.exact).toBe("ferry leaves at noon too, weather");
  expect(anchor.prefix.endsWith("The return ")).toBe(true);
  expect(anchor.prefix.length).toBeLessThanOrEqual(32);
  expect(await render(page, [{ id: "r", color: "blue", anchor }])).toEqual([]);
  expect(await selected(page)).toEqual([["foldmark-blue", "ferry leaves at noon too, weather", "two"]]);
});

test("tap posts, scrollTo works, and content changes re-anchor", async ({ page, open }) => {
  await open(html);
  await render(page, [{ id: "a", color: "yellow", anchor: { exact: "Bring a coat", prefix: "", suffix: "" } }, { id: "l", color: "blue", anchor: { exact: "tickets", prefix: "", suffix: "" } }]);
  const point = () => page.evaluate(() => {
    const r = [...CSS.highlights.get("foldmark-yellow")][0].getBoundingClientRect();
    return [r.x + r.width / 2, r.y + r.height / 2];
  });
  await page.mouse.click(...(await point()));
  await page.click("a");
  expect(await messages(page, "highlightTapped")).toEqual([{ type: "highlightTapped", id: "a" }]);
  expect(await page.evaluate(() => [Foldmark.highlights.scrollTo("a"), Foldmark.highlights.scrollTo("zz")])).toEqual([true, false]);
  await page.evaluate(() => (one.innerHTML = "Rewritten. <b>Bring</b> a coat."));
  await expect.poll(async () => (await selected(page)).find((s) => s[0] === "foldmark-yellow")?.[1]).toBe("Bring a coat");
});

test("places follow the page and name the heading above", async ({ page, open }) => {
  await open(`<h1>Harbour</h1><p>First words here.</p><h2>The  <b>ferry</b></h2><p>Second words here.</p>
    <h2 style="display:none">Hidden</h2><p>Third words here.</p>`);
  await render(page, [
    { id: "c", color: "pink", anchor: { exact: "Third words", prefix: "", suffix: "" } },
    { id: "a", color: "pink", anchor: { exact: "First words", prefix: "", suffix: "" } },
    { id: "x", color: "pink", anchor: { exact: "nowhere", prefix: "", suffix: "" } },
    { id: "b", color: "pink", anchor: { exact: "Second words", prefix: "", suffix: "" } },
  ]);
  expect(await page.evaluate(() => Foldmark.highlights.places())).toEqual([
    { id: "a", heading: "Harbour" },
    { id: "b", heading: "The ferry" },
    { id: "c", heading: "The ferry" },
  ]);
});
