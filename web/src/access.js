// Is this a paid article? Foldmark never defeats a paywall, so when in doubt the answer is "paid".
import { clean, isRendered } from "./util.js";

export const PAYWALL_TEXT = new RegExp(
  [
    "(subscribe|sign ?up|sign ?in|log ?in|register|create (a |an )?(free )?account|become a (member|subscriber))[^.!?\\n]{0,40}\\bto (continue|keep|read|unlock|access)",
    "to (continue|keep) reading[^.!?\\n]{0,60}(subscri|log ?in|sign ?in|register)",
    "already (a )?(subscriber|member)\\b",
    "(this|the full) (article|story|content) is (only )?(available |reserved )?(to|for|exclusively for) [^.\\n]{0,20}(subscribers|members)",
    "subscribers?[- ]only",
    "you(['’]ve| have) (reached|used|read) [^.\\n]{0,40}(article|story|stories)",
    "unlock (this|the full) (article|story)",
    "\\b\\d+ free (article|story|stories)s? (left|remaining)",
    // German
    "(abonnieren|anmelden|registrieren|einloggen)[^.!?\\n]{0,40}(weiter ?zu ?lesen|weiterzulesen|weiterlesen)",
    "abonnieren,? um (weiter|den)",
    "weiterlesen mit [^.!?\\n]{0,20}abo",
    "(nur|exklusiv) für abonnent",
    // French
    "(abonnez|connectez|inscrivez)-vous (pour|afin de) (continuer|lire|accéder|poursuivre)",
    "réservée? (aux|à nos) abonnés",
    "la suite (de cet article )?est réservée",
    "déjà abonnée? ?\\?",
    // Spanish
    "(suscr[ií]bete|inicia sesi[oó]n|reg[ií]strate)[^.!?\\n]{0,30}para (seguir|continuar|leer)",
    "(s[oó]lo|exclusivo) (para )?suscriptores",
    "ya (eres|es) suscriptor",
    // Italian
    "(abbonati|accedi|registrati)[^.!?\\n]{0,30}per (continuare|leggere)",
    "(riservat[oi]|solo) (agli|per gli) abbonati",
    "sei già abbonato",
    // Portuguese
    "(assine|cadastre-se|inicie sess[aã]o|faça login)[^.!?\\n]{0,30}para (continuar|ler)",
    "(exclusivo|só) para assinantes",
    "já é assinante",
    // Dutch
    "(abonneer|log in|registreer)[^.!?\\n]{0,30}om (verder|door) te lezen",
    "alleen voor abonnees",
    // Polish
    "(zaloguj|wykup|subskryb|zaprenumeruj)[^.!?\\n]{0,40}(aby|żeby) (czytać|przeczytać)",
    "tylko dla (prenumeratorów|subskrybentów)",
    // Swedish, Danish, Norwegian
    "(prenumerera|logga in)[^.!?\\n]{0,30}för att (läsa|fortsätta)",
    "(endast|bara) för prenumeranter",
    "kun for abonnenter",
  ].join("|"),
  "i",
);

const HINTS =
  '[class*="paywall" i],[id*="paywall" i],[data-testid*="paywall" i],[class*="subscribe-wall" i],[class*="regwall" i],.tp-modal';
const CHROME = "header,nav,footer,[role=navigation],[role=banner],[role=contentinfo]";

function declaredFlags() {
  let paid = false;
  let free = false;
  const read = (value) => {
    const s = String(value).trim().toLowerCase();
    if (s === "false") paid = true;
    if (s === "true") free = true;
  };
  const walk = (node, depth) => {
    if (!node || typeof node !== "object" || depth > 12) return;
    if (!Array.isArray(node) && "isAccessibleForFree" in node) read(node.isAccessibleForFree);
    for (const value of Object.values(node)) walk(value, depth + 1);
  };
  for (const script of document.querySelectorAll('script[type="application/ld+json" i]')) {
    const source = script.textContent || "";
    try {
      walk(JSON.parse(source), 0);
    } catch (error) {
      // Broken JSON-LD still counts when it clearly says so.
      if (/"isAccessibleForFree"\s*:\s*"?false/i.test(source)) paid = true;
    }
  }
  for (const el of document.querySelectorAll('[itemprop="isAccessibleForFree"]')) {
    read(el.getAttribute("content") ?? el.textContent);
  }
  const tier = document.querySelector('meta[property="article:content_tier" i],meta[name="article:content_tier" i]');
  if (tier) {
    const value = (tier.getAttribute("content") || "").trim().toLowerCase();
    if (value === "locked" || value === "metered") paid = true;
    if (value === "free") free = true;
  }
  return { paid, free };
}

// Don't let a wall swallow the teaser next to it.
function hasProse(container, match) {
  return [...container.querySelectorAll("p")].some((p) => !p.contains(match) && !match.contains(p) && p.textContent.length > 100);
}

// Visible subscribe / log-in walls.
export function findWalls() {
  const body = document.body;
  if (!body) return [];
  const walls = new Set();
  for (const el of body.querySelectorAll(HINTS)) {
    const text = clean(el.textContent);
    if (text.length > 1200 || !/subscri|log ?in|sign ?in|register|member|abonn|suscri|abbonat|assin|prenum/i.test(text)) continue;
    if (!el.closest(CHROME) && isRendered(el)) walls.add(el);
  }
  // Match on block text, so phrases split by links and <b> still match.
  const blocks = body.querySelectorAll("p,div,section,aside,h1,h2,h3,h4,span,dialog");
  for (let i = 0; i < blocks.length && i < 20000; i++) {
    const el = blocks[i];
    const raw = el.textContent;
    if (raw.length > 600 || raw.length < 8 || !PAYWALL_TEXT.test(clean(raw))) continue;
    if (el.closest(CHROME) || !isRendered(el)) continue;
    // A container of story text and a wall: the wall is one of its children, matched on its own.
    if ([...el.querySelectorAll("p")].some((p) => p.textContent.length > 100 && !PAYWALL_TEXT.test(clean(p.textContent)))) continue;
    // A sentence in the story that merely mentions subscribers is not a wall: walls are terse or offer a way in.
    if (clean(raw).length > 160 && !el.querySelector("a[href],button,input")) continue;
    let wall = el;
    while (wall.parentElement && wall.parentElement !== body && wall.parentElement.textContent.length <= 600 && !hasProse(wall.parentElement, el)) {
      wall = wall.parentElement;
    }
    walls.add(wall);
  }
  return [...walls].filter((w) => ![...walls].some((other) => other !== w && other.contains(w)));
}

export function pageAccess(walls) {
  const flags = declaredFlags();
  if (flags.paid || (walls || findWalls()).length) return "paid";
  return flags.free ? "free" : "unknown";
}
