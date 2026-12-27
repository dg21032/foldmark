import { expect, paragraphs, test } from "./helpers.js";

const box = (id, inner, style = "bottom:0;left:0;right:0;height:220px") =>
  `<div id="${id}" style="position:fixed;z-index:9999;background:#fff;${style}">${inner}</div>`;
const full = "inset:0";
const rules = { cleanOverlays: true };
const locked = "<style>html,body{overflow:hidden}</style>";
const overflow = (page) => page.evaluate(() => getComputedStyle(document.body).overflowY);

test("cookie banner and its backdrop go, scrolling returns, nothing is clicked", async ({ page, open }) => {
  await open(
    `${locked}<main>${paragraphs(20)}</main><div id="dim" style="position:fixed;inset:0;z-index:999;background:#0008"></div>` +
      box("c", `<p>We use cookies. Manage your consent.</p><button onclick="window.clicked=1">Accept all</button>`),
    { rules },
  );
  await expect(page.locator("#c")).toBeHidden();
  await expect(page.locator("#dim")).toBeHidden();
  await expect.poll(() => overflow(page)).toBe("auto");
  expect(await page.evaluate(() => window.clicked)).toBeUndefined();
  await page.evaluate(() => Foldmark.rules.set({ hide: [], hideContaining: [], blockPaths: [], stopAutoplay: false, endInfiniteScroll: false, cleanOverlays: false }));
  await expect(page.locator("#c")).toBeVisible();
  expect(await overflow(page)).toBe("hidden");
});

test("newsletter, app prompt and a late modal dialog are removed", async ({ page, open }) => {
  await open(
    `<main>${paragraphs(10)}</main>` +
      box("n", "Subscribe to our newsletter <input type=email>", "top:20%;left:10px;right:10px;height:200px") +
      box("a", "This looks better if you open in the app <a href=/app>Open</a>", "top:0;left:0;right:0;height:80px") +
      "<dialog id=d>We value your privacy and use cookies</dialog>",
    { rules },
  );
  await expect(page.locator("#n")).toBeHidden();
  await expect(page.locator("#a")).toBeHidden();
  await page.evaluate(() => d.showModal());
  await expect.poll(() => page.evaluate(() => d.open)).toBe(false);
});

for (const [name, inner] of [
  ["paywall", "Subscribe to continue reading this article. <a href=/s>Subscribe</a>"],
  ["subscribe offer", "Enjoying our cookies coverage? Subscribe today."],
  ["login dialog", "Log in to manage cookies <input type=password>"],
  ["password field without words", "cookie jar <input type=password>"],
  ["age gate", "Are you over 18? We use cookies."],
  ["payment", "Checkout: card number. Cookie settings <input autocomplete=cc-number>"],
  ["captcha", "Verify you are human. Cookies required."],
]) {
  test(`kept: ${name}`, async ({ page, open }) => {
    await open(`${locked}<main>${paragraphs(5)}</main>${box("k", inner, full)}`, { rules });
    await page.waitForTimeout(800);
    await expect(page.locator("#k")).toBeVisible();
    expect(await overflow(page)).toBe("hidden");
  });
}

test("a dialog the person opened is kept", async ({ page, open }) => {
  await open(`<button id=b>Cookie settings</button><main>${paragraphs(5)}</main><div id=slot></div>`, { rules });
  await page.evaluate((html) => (b.onclick = () => (slot.innerHTML = html)), box("u", "Cookie preferences"));
  await page.click("#b");
  await page.waitForTimeout(2000);
  await expect(page.locator("#u")).toBeVisible();
});

test("paid articles: no cleanup at all, even when declared late", async ({ page, open }) => {
  await open(`${locked}<main>${paragraphs(5)}</main>${box("c", "We use cookies")}`, { rules });
  await expect(page.locator("#c")).toBeHidden();
  await page.evaluate(() =>
    document.body.insertAdjacentHTML("beforeend", '<script type="application/ld+json">{"@graph":[{"isAccessibleForFree":"False"}]}</script>'),
  );
  await expect(page.locator("#c")).toBeVisible();
  expect(await overflow(page)).toBe("hidden");
});

test("sticky site header with an app link stays", async ({ page, open }) => {
  await open(`<header style="position:sticky;top:0;z-index:100;height:80px"><nav><a href=/>Home</a> Get the app</nav></header>${paragraphs(9)}`, { rules });
  await page.waitForTimeout(700);
  await expect(page.locator("header")).toBeVisible();
});

const shadow = (inner) => `<main>${paragraphs(10)}</main><div id="host"></div>
<script>host.attachShadow({ mode: "open" }).innerHTML = '<style>p{color:red}</style><div id="b" style="position:fixed;z-index:9999;left:0;right:0;bottom:0;height:240px;background:#fff">${inner}</div>';</script>`;

test("a consent popup inside an open shadow root goes, and comes back when cleanup is off", async ({ page, open }) => {
  await open(shadow("<p>We use cookies. Manage your consent.</p><button>Accept</button>"), { rules });
  await expect(page.locator("#b")).toBeHidden();
  await page.evaluate(() => Foldmark.rules.set({ hide: [], hideContaining: [], blockPaths: [], cleanOverlays: false }));
  await expect(page.locator("#b")).toBeVisible();
});

test("kept: a log-in inside a shadow root", async ({ page, open }) => {
  await open(shadow("<p>Log in to manage cookies</p><input type=password>"), { rules });
  await page.waitForTimeout(800);
  await expect(page.locator("#b")).toBeVisible();
});

for (const wall of [
  "Jetzt abonnieren und weiterlesen.",
  "Cet article est réservé aux abonnés.",
  "Suscríbete para seguir leyendo.",
  "Abbonati per continuare a leggere.",
  "Assine para continuar lendo.",
  "Log in om verder te lezen.",
  "Zaloguj się, aby czytać dalej.",
  "Logga in för att läsa vidare.",
]) {
  test(`paid: ${wall}`, async ({ page, open }) => {
    await open(`<main>${paragraphs(3)}<div><p>${wall}</p><a href="/s">OK</a></div></main>`);
    expect(await page.evaluate(() => Foldmark.page.extract().access)).toBe("paid");
  });
}

test("an 'Open TikTok' style prompt goes, a log-in dialog that also mentions the app stays", async ({ page, open }) => {
  const prompt = (id, inner) => box(id, inner, "top:30%;left:20px;right:20px;height:260px");
  await open(
    `<main>${paragraphs(10)}</main>` +
      prompt("t", "<b>NASA is on TikTok</b><p>Discover more trending creators on the app.</p><button>Open TikTok</button><button>Not now</button>"),
    { rules },
  );
  await expect(page.locator("#t")).toBeHidden();
  await open(
    `<main>${paragraphs(10)}</main>` +
      prompt("l", "<p>There's more to do in the app.</p><button>Open Threads</button><button>Continue with Instagram</button>"),
    { rules },
  );
  await page.waitForTimeout(1200);
  await expect(page.locator("#l")).toBeVisible();
});
