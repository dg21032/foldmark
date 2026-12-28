import { expect, features, test } from "./helpers.js";

const all = features.sites.flatMap((s) => s.features.map((f) => ({ site: s, f })));

test("catalog shape, ids and notes", () => {
  expect(features.version).toBe(1);
  expect(features.global.map((g) => g.id)).toEqual(["global.autoplay", "global.infiniteScroll", "global.overlays"]);
  const ids = all.map((x) => x.f.id);
  expect(new Set(ids).size).toBe(ids.length);
  for (const { site, f } of all) {
    expect(f.id.startsWith(`${site.id}.`), f.id).toBe(true);
    expect(f.hide.length + f.hideContaining.length + f.blockPaths.length, f.id).toBeGreaterThan(0);
    for (const key of ["name", "detail", "defaultBanned"]) expect(f).toHaveProperty(key);
  }
  for (const site of features.sites) expect(site.note.split("\n")).toHaveLength(1);
});

test("patterns compile and redirects never loop", () => {
  for (const { site, f } of all) {
    for (const rule of f.hideContaining) new RegExp(rule.pattern, "iu");
    for (const { pattern, redirectTo } of f.blockPaths) {
      new RegExp(pattern);
      if (!redirectTo) continue;
      for (const other of site.features.flatMap((x) => x.blockPaths)) {
        expect(new RegExp(other.pattern).test(redirectTo), `${f.id} -> ${redirectTo} vs ${other.pattern}`).toBe(false);
      }
    }
  }
});

test("paths block feeds but not single shared items", () => {
  const blocked = (site, path) =>
    features.sites.find((s) => s.id === site).features.filter((f) => f.defaultBanned)
      .some((f) => f.blockPaths.some((b) => new RegExp(b.pattern).test(path)));
  for (const [site, path] of [["youtube", "/shorts/a"], ["tiktok", "/"], ["tiktok", "/foryou?lang=en"], ["tiktok", "/explore"], ["instagram", "/reels/"], ["instagram", "/reel/abc/"], ["instagram", "/someone/reel/abc/"], ["instagram", "/someone/reels/"], ["reddit", "/r/popular/"]]) {
    expect(blocked(site, path), `${site} ${path}`).toBe(true);
  }
  for (const [site, path] of [["youtube", "/"], ["youtube", "/watch?v=a"], ["tiktok", "/@u/video/1"], ["instagram", "/p/abc/"], ["instagram", "/reelsfan/"], ["reddit", "/r/allotments/"], ["x", "/home"]]) {
    expect(blocked(site, path), `${site} ${path}`).toBe(false);
  }
});

test("selectors parse in the browser", async ({ page }) => {
  const selectors = all.flatMap(({ f }) => [...f.hide, ...f.hideContaining.map((r) => r.scope)]);
  const bad = await page.evaluate((list) => list.filter((s) => {
    try { document.querySelector(s); return false; } catch { return true; }
  }), selectors);
  expect(bad).toEqual([]);
});

test("X: the timeline is hidden only while For You is selected", async ({ page, open }) => {
  const hide = features.sites.find((s) => s.id === "x").features[0].hide;
  await open(
    `<div data-testid="primaryColumn"><div data-testid="ScrollSnap-List" role="tablist">
      <div><a role="tab" aria-selected="true" id="fy">For you</a></div><div><a role="tab" aria-selected="false" id="fo">Following</a></div></div>
      <section role="region">posts</section></div>`,
    { url: "https://x.com/home", rules: { hide } },
  );
  await expect(page.locator("section")).toBeHidden();
  await page.evaluate(() => {
    fy.setAttribute("aria-selected", "false");
    fo.setAttribute("aria-selected", "true");
  });
  await expect(page.locator("section")).toBeVisible();
});

test("YouTube home keeps its search box, and a Shorts shelf goes with its header", async ({ page, open }) => {
  const on = features.sites.find((s) => s.id === "youtube").features.filter((f) => f.defaultBanned);
  await open(
    `<ytm-browse><div tab-identifier="FEwhat_to_watch"><button id=search>Search YouTube</button>
     <ytm-rich-item-renderer id=video>A video</ytm-rich-item-renderer></div></ytm-browse>
     <grid-shelf-view-model id=shelf><h2>Easy recipes</h2><ytm-shorts-lockup-view-model>Short</ytm-shorts-lockup-view-model></grid-shelf-view-model>
     <grid-shelf-view-model id=other><h2>Playlists</h2></grid-shelf-view-model>`,
    { url: "https://m.youtube.com/", rules: { hide: on.flatMap((f) => f.hide) } },
  );
  await expect(page.locator("#search")).toBeVisible();
  await expect(page.locator("#other")).toBeVisible();
  await expect(page.locator("#video")).toBeHidden();
  await expect(page.locator("#shelf")).toBeHidden();
});
