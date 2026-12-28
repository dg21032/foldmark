// Where a page says it belongs, broad to specific. Read from the page only, so nothing is looked up.
import { clean, isHTML } from "./util.js";

const HOME = /^(home|homepage|start|main page|index)$/i;
const PLUMBING = /article|page|wiki|stub|cs1|short description|dates|webarchive|template|commons|identifier|speciesbox|taxonbar|redirect|coordinates|hcard|infobox|sources|protected|links|errors|containing|use .* english/i;
const same = (a, b) => clean(a).toLowerCase() === clean(b).toLowerCase();
const tidy = (names) => names.map((n) => clean(n).slice(0, 60)).filter((n, i, all) => n && !HOME.test(n) && (!i || !same(n, all[i - 1])));

// Infobox classification, as on Wikipedia. The links carry everyday names: Aves goes to /wiki/Bird.
function classification() {
  const rows = [...document.querySelectorAll("table.infobox.biota tr")];
  const ranks = /^(kingdom|phylum|class|order|family|genus):?$/i;
  return rows.flatMap((row) => {
    const [rank, value] = row.children;
    if (!value || !ranks.test(clean(rank.textContent))) return [];
    const path = value.querySelector("a[href]")?.pathname?.split("/wiki/")[1];
    if (!path) return [clean(value.textContent)];
    try {
      return [decodeURIComponent(path).replace(/_/g, " ").replace(/ \(.*\)$/, "")];
    } catch {
      return [clean(value.textContent)];
    }
  });
}

function categories() {
  const linked = [...document.querySelectorAll("#mw-normal-catlinks li a")].map((a) => a.textContent);
  if (linked.length) return linked;
  // The mobile pages show none, but still name them for machines.
  return [...document.querySelectorAll('link[rel~="mw:PageProp/Category"][href*="Category:"]')].map((link) => {
    const name = link.getAttribute("href").split("Category:")[1].split("#")[0].replace(/_/g, " ");
    try {
      return decodeURIComponent(name);
    } catch {
      return name;
    }
  });
}

function* objects(value, depth = 0) {
  if (!value || typeof value !== "object" || depth > 5) return;
  yield value;
  for (const inner of Object.values(value)) yield* objects(inner, depth + 1);
}

function structured() {
  for (const script of document.querySelectorAll('script[type="application/ld+json"]')) {
    try {
      for (const item of objects(JSON.parse(script.textContent))) {
        if (![item["@type"]].flat().includes("BreadcrumbList") || !Array.isArray(item.itemListElement)) continue;
        const names = [...item.itemListElement]
          .sort((a, b) => (a.position ?? 0) - (b.position ?? 0))
          .map((e) => e?.name ?? e?.item?.name ?? "");
        if (names.some(Boolean)) return names;
      }
    } catch {
      // Broken metadata is common. Try the next block.
    }
  }
  return [];
}

function shown() {
  const trail = document.querySelector('nav[aria-label*="breadcrumb" i], [itemtype$="BreadcrumbList"], ol.breadcrumb, .breadcrumbs, .breadcrumb');
  if (!trail) return [];
  const items = [...trail.querySelectorAll("li")];
  return (items.length ? items : [...trail.querySelectorAll("a")]).map((e) => clean(e.textContent).replace(/^[\s/›»>]+|[\s/›»>]+$/g, ""));
}

export function topics() {
  if (!isHTML()) return { path: [], labels: [] };
  const title = clean(document.querySelector("h1")?.textContent || document.title);
  const notItself = (names) => tidy(names).filter((n) => !same(n, title));
  const kind = classification();
  const trail = kind.length ? kind : structured();
  const path = notItself(trail.length ? trail : shown());
  // The last crumb is often the page, worded a little differently.
  const last = path.at(-1);
  if (!kind.length && last && last.length > 12 && document.title.toLowerCase().startsWith(last.toLowerCase())) path.pop();
  return {
    path: path.slice(0, 6),
    labels: notItself(categories()).filter((n) => !PLUMBING.test(n))
      .filter((n, i, all) => all.indexOf(n) === i)
      .slice(0, 40),
  };
}
