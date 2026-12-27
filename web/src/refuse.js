// Things that are never offered for hiding: subscription walls, log-ins and payment fields.
import { findWalls, PAYWALL_TEXT } from "./access.js";
import { deepHas, deepText } from "./util.js";

const FIELDS =
  'input[type=password],input[autocomplete$="-password"],input[autocomplete^="cc-"],input[name*="card" i],input[autocomplete="one-time-code"],iframe[src*="stripe" i]';
const LOGIN =
  /\b(log|sign)[ -]?(in|on)\b|password|anmelden|einloggen|se connecter|connexion|iniciar sesi[oó]n|inicia sesi[oó]n|accedi\b|inloggen|iniciar sess[aã]o|zaloguj|logga in|log ind|logg inn/i;
const SUBSCRIBE = /subscri|paywall|continue reading|keep reading|abonn|suscri|abbonat|assinant|assine|prenumer|subskry/i;
const WALL_WORDS = /subscription|subscribers?\b|paywall|continue reading|keep reading/i;
const NEWSLETTER = /newsletter|in your inbox|email updates/i;
const OVERLAY = 'dialog,[role=dialog],[role=alertdialog],[aria-modal="true"]';

function guardedText(text) {
  if (PAYWALL_TEXT.test(text) || LOGIN.test(text)) return true;
  // A newsletter box says "subscribe" too, and is fair to hide.
  return SUBSCRIBE.test(text) && (!NEWSLETTER.test(text) || WALL_WORDS.test(text));
}

const touchesWall = (el, walls) => walls.some((wall) => el.contains(wall) || wall.contains(el));

// Is `el` part of a dialog or fixed layer that asks for money or a log-in?
function inGuardedOverlay(el) {
  for (let node = el; node && node !== document.body && node !== document.documentElement; node = node.parentElement) {
    if (node.matches("header,nav")) continue;
    if (!node.matches(OVERLAY) && getComputedStyle(node).position !== "fixed") continue;
    if (deepHas(node, FIELDS) || guardedText(deepText(node))) return true;
  }
  return false;
}

// Strict, for blocks chosen by the model: any log-in or subscribe wording rules a block out.
export function refusedForOutline(el, walls) {
  return deepHas(el, FIELDS) || touchesWall(el, walls) || guardedText(deepText(el)) || inGuardedOverlay(el);
}

// For a tap: walls, log-in dialogs and payment fields.
export function refusedForPicker(el, walls = findWalls()) {
  if (deepHas(el, FIELDS) || touchesWall(el, walls) || inGuardedOverlay(el)) return true;
  const text = deepText(el);
  return text.length < 600 && PAYWALL_TEXT.test(text);
}
