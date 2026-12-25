import type { Box } from "./isometric";
import { FILE, PAGE, PLATE, TRAY, chip, row, scene } from "./kit";

/* The three drawings of the trust section (src/components/Trust.astro). */

/** Files go down to the Trash, and come back up. */
export function week(): string {
  const low: Box = { ...PLATE, x: 0, y: 0, z: 0, w: PAGE, d: PAGE };
  const high: Box = { ...low, z: 118 };
  const s = scene([low, high]);
  const half = (low.h + high.z) / 2;
  return [
    s.slab(low, "goes"),
    s.lay([PAGE / 2, PAGE / 2, low.h], `<rect class="sign" x="-24" y="-26" width="48" height="10" rx="5"/><path class="sign" d="M-19 -11h38l-4 32a7 7 0 0 1-7 6h-16a7 7 0 0 1-7-6z"/>`, "goes"),
    s.drops(high, low.h, "goes"),
    s.arrows([22, PAGE - 10, half], true, "goes"),
    s.arrows([PAGE - 10, 22, half], false, "safe"),
    s.slab(high),
    s.lay([0, PAGE, high.z + high.h], [30, 62, 94].map((y, i) => row(18, y, [58, 46, 53][i], [38, 30, 36][i])).join("")),
  ].join("");
}

/** Your files are the locked page; only what lies under it can go. */
export function limits(labels: string[]): string {
  const page = (z: number): Box => ({ ...PLATE, x: 0, y: 0, z, w: PAGE, d: PAGE });
  const [low, mid, top] = [page(0), page(54), page(108)];
  const s = scene([low, mid, top], 110);
  const cells = Array.from({ length: 25 }, (_, n) => chip((n % 5) * 22 + 10.5, Math.floor(n / 5) * 22 + 10.5, (Math.floor(n / 5) * 3 + (n % 5) * 4) % 7 < 3 ? "goes" : ""));
  const lines = Array.from({ length: 8 }, (_, i) => `<path class="etch" d="M14 ${i * 14 + 13}h${[86, 70, 94, 62, 90, 74, 96, 66][i]}"/>`);
  // Names stand beside the right corner of their page.
  const name = (text: string, b: Box) => {
    const [x, y] = s.iso([b.x + b.w, b.y, b.z + b.h / 2]);
    return `<text x="${x + 10}" y="${y + 5}">${text}</text>`;
  };
  return [
    s.slab(low),
    s.lay([0, PAGE, low.z + low.h], lines.join("")),
    s.slab(mid),
    s.lay([0, PAGE, mid.z + mid.h], cells.join("")),
    s.slab(top, "safe"),
    s.lay([PAGE / 2, PAGE / 2, top.z + top.h], `<path class="signline" d="M-13 -4v-9a13 13 0 0 1 26 0v9"/><rect class="sign" x="-21" y="-5" width="42" height="32" rx="7"/><circle class="hole" cy="8" r="4.5"/><path class="holeline" d="M0 9v8"/>`, "safe"),
    ...[top, mid, low].map((b, i) => name(labels[i], b)),
  ].join("");
}

/** A tray full of files, with a line round it that none of them crosses. */
export function inside(): string {
  const S = 150;
  const around = 24;
  const tray: Box = { x: 0, y: 0, z: 0, w: S, d: S, h: TRAY.h, r: TRAY.r };
  const fence: Box = { x: -around, y: -around, z: 0, w: S + around * 2, d: S + around * 2, h: 0, r: PLATE.r + around };
  const s = scene([tray, fence]);
  // Four by four, painted from the far corner to the near one; the taller ones stand at the back.
  const files = [41, 36, 40, 30, 38, 30, 34, 24, 42, 28, 36, 26, 28, 34, 24, 28]
    .map((h, i): Box => ({ ...FILE, x: 13 + Math.floor(i / 4) * 33, y: 13 + (i % 4) * 33, z: 0, h }))
    .sort((a, b) => a.x + a.y - (b.x + b.y))
    .map((b) => s.slab(b));
  const border = s.outline(fence, 0);
  return [
    s.dots([...border, border[0]], "safe"),
    s.tray(tray, TRAY.wall, files.join("")),
    // The machine's front, on the side the other drawings read from.
    s.hang([S, S, tray.h], `${chip(16, 9.5, "safe")}<path class="edge" d="M42 11v12M51 11v12M60 11v12M69 11v12"/>`, "right"),
  ].join("");
}
