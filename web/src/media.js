// Pause media that starts by itself. A video the person started or resumed is left alone.
import { gesture, recentGesture } from "./util.js";

export const media = { stopAutoplay: false, blocked: false };
const allowed = new WeakMap(); // element -> source the person started

function near(el) {
  const target = gesture.target;
  if (!(target instanceof Node)) return false;
  let node = el;
  for (let i = 0; node && i < 4; i++, node = node.parentElement) {
    if (node === document.body || node === document.documentElement) return false;
    if (node.contains(target)) return true;
  }
  return false;
}

function userStarted(el) {
  if (allowed.has(el) && allowed.get(el) === el.currentSrc) return true;
  // A tap on the player itself may start playback late, after a fetch.
  if (recentGesture(1000) || (recentGesture(5000) && near(el))) {
    allowed.set(el, el.currentSrc);
    return true;
  }
  return false;
}

export function onPlay(event) {
  const el = event.target;
  if (!(el instanceof HTMLMediaElement)) return;
  if (media.blocked) return el.pause();
  if (!media.stopAutoplay || userStarted(el)) return;
  el.pause();
}

export function pauseAll() {
  document.querySelectorAll("video,audio").forEach((el) => el.pause());
}

export function stripAutoplay(root) {
  if (!media.stopAutoplay || !root || !root.querySelectorAll) return;
  if (root.matches?.("video[autoplay],audio[autoplay]")) root.removeAttribute("autoplay");
  root.querySelectorAll("video[autoplay],audio[autoplay]").forEach((el) => el.removeAttribute("autoplay"));
}

export function setStopAutoplay(on) {
  media.stopAutoplay = on;
  if (!on) return;
  stripAutoplay(document);
  document.querySelectorAll("video,audio").forEach((el) => {
    if (!el.paused && !userStarted(el)) el.pause();
  });
}
