import { expect, messages, test } from "./helpers.js";

// A stream-backed video that plays without any network or codec.
const player = `<video id="v" muted playsinline width="300" height="160"></video><button id="b">Play</button>
<script>
  const canvas = document.createElement("canvas");
  const ctx = canvas.getContext("2d");
  setInterval(() => ctx.fillRect(0, 0, 9, 9), 50);
  v.srcObject = canvas.captureStream(20);
  b.onclick = () => v.play();
</script>`;

test("autoplay is paused, user-started playback is not", async ({ page, open }) => {
  await open(player, { rules: { stopAutoplay: true } });
  await page.evaluate(() => v.play().catch(() => {}));
  await expect.poll(() => page.evaluate(() => v.paused)).toBe(true);
  await page.click("#b");
  await page.waitForTimeout(1300);
  expect(await page.evaluate(() => v.paused)).toBe(false);
  // Resumed by script later: the person already chose this video.
  await page.evaluate(async () => {
    v.pause();
    await new Promise((r) => setTimeout(r, 100));
    await v.play();
  });
  await page.waitForTimeout(200);
  expect(await page.evaluate(() => v.paused)).toBe(false);
});

test("autoplay attribute is stripped from inserted video", async ({ page, open }) => {
  await open("<div id=d></div>", { rules: { stopAutoplay: true } });
  await page.evaluate(() => (d.innerHTML = "<video autoplay></video>"));
  await expect.poll(() => page.locator("video").getAttribute("autoplay")).toBeNull();
});

test("a blocked path pauses media", async ({ page, open }) => {
  await open(player, { url: "https://m.youtube.com/watch" });
  await page.click("#b");
  await page.evaluate(() => {
    Foldmark.rules.set({ hide: [], hideContaining: [], blockPaths: [{ id: "s", pattern: "^/watch", redirectTo: null }], stopAutoplay: false, endInfiniteScroll: false, cleanOverlays: false });
  });
  await expect.poll(() => page.evaluate(() => v.paused)).toBe(true);
});

const card = `<article style="height:400px"><a href="/p/1">A post</a></article>`;
const append = (page, n) =>
  page.evaluate(
    async ([html, count]) => {
      for (let i = 0; i < count; i++) {
        window.scrollBy(0, 500);
        window.dispatchEvent(new Event("scroll"));
        document.querySelector("#feed").insertAdjacentHTML("beforeend", html + html);
        await new Promise((r) => setTimeout(r, 120));
      }
    },
    [card, n],
  );

test("an endless feed ends, and Show more allows more", async ({ page, open }) => {
  await open(`<div id="feed">${card.repeat(8)}</div>`, { url: "https://www.instagram.com/", rules: { endInfiniteScroll: true } });
  await append(page, 3);
  expect(await messages(page, "feedEnded")).toHaveLength(0);
  await append(page, 12);
  await expect.poll(() => messages(page, "feedEnded")).toHaveLength(1);
  const visible = () => page.locator("article:visible").count();
  const stopped = await visible();
  await append(page, 3);
  expect(await visible()).toBe(stopped);
  const bar = page.locator("[data-foldmark-ui]");
  await expect(bar).toBeVisible();
  expect(await page.evaluate(() => document.querySelector("[data-foldmark-ui]").shadowRoot)).toBeNull();
  // The button lives in a closed shadow root, so tap it by position.
  await bar.scrollIntoViewIfNeeded();
  const box = await bar.boundingBox();
  for (let x = box.x + box.width / 2; x < box.x + box.width && (await bar.count()); x += 12) {
    await page.mouse.click(x, box.y + box.height / 2);
  }
  await expect(bar).toHaveCount(0);
  expect(await visible()).toBeGreaterThan(stopped);
  await append(page, 15);
  await expect(bar).toHaveCount(1);
  expect(await messages(page, "feedEnded")).toHaveLength(1);
});

test("a long static article is never cut", async ({ page, open }) => {
  await open(`<article id="feed">${"<p style='height:300px'>text <a href=/x>x</a></p>".repeat(60)}</article>`, { rules: { endInfiniteScroll: true } });
  for (let i = 0; i < 10; i++) await page.mouse.wheel(0, 1500);
  // Lazily appended paragraphs are not a feed either.
  await page.evaluate(async () => {
    for (let i = 0; i < 30; i++) {
      window.dispatchEvent(new Event("scroll"));
      document.querySelector("#feed").insertAdjacentHTML("beforeend", "<p style='height:300px'><a href=/y>more</a></p>");
      await new Promise((r) => setTimeout(r, 40));
    }
  });
  await page.waitForTimeout(500);
  expect(await messages(page, "feedEnded")).toHaveLength(0);
});
