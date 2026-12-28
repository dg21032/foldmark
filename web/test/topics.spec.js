import { expect, test } from "./helpers.js";

const topics = (page) => page.evaluate(() => Foldmark.page.topics());

test("classification uses the everyday names in its links", async ({ page, open }) => {
  await open(`<h1>Barn owl</h1><table class="infobox biota"><tr><td>Kingdom:</td><td><a href="/wiki/Animal">Animalia</a></td></tr>
    <tr><td>Class:</td><td><a href="/wiki/Bird">Aves</a></td></tr><tr><td>Order:</td><td><a href="/wiki/Owl">Strigiformes</a></td></tr>
    <tr><td>Species:</td><td>T. alba</td></tr></table>
    <link rel="mw:PageProp/Category" href="./Category:Articles_with_short_description"><link rel="mw:PageProp/Category" href="./Category:Birds_of_prey">
    <link rel="mw:PageProp/Category" href="./Category:Cosmopolitan_birds#x"><link rel="mw:PageProp/Category" href="./Category:Birds_of_prey">`, { url: "https://en.m.wikipedia.org/wiki/Barn_owl" });
  expect(await topics(page)).toEqual({ path: ["Animal", "Bird", "Owl"], labels: ["Birds of prey", "Cosmopolitan birds"] });
});

test("breadcrumbs come from metadata first, then the page", async ({ page, open }) => {
  await open(`<title>Rye loaf recipe | Oven</title><h1>Rye loaf</h1><script type="application/ld+json">{oops</script>
    <script type="application/ld+json">{"@graph":[{"@type":"BreadcrumbList","itemListElement":[
      {"position":2,"item":{"name":"Bread"}},{"position":1,"name":"Home"},{"position":3,"name":"Sourdough"},{"position":4,"name":"Rye loaf"}]}]}</script>`);
  expect((await topics(page)).path).toEqual(["Bread", "Sourdough"]);
  await open(`<h1>Grid</h1><nav aria-label="Breadcrumb"><ol><li><a href="/">Home</a></li><li>Web /</li><li>› CSS</li><li>Grid</li></ol></nav>`);
  expect((await topics(page)).path).toEqual(["Web", "CSS"]);
  await open("<h1>Plain</h1>");
  expect(await topics(page)).toEqual({ path: [], labels: [] });
});
