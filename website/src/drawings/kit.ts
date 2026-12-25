import { createIso, type Box, type World } from "./isometric";

/*
  What the home page's six drawings share (works.ts, trust.ts), so they read as one set (README.md, "Home drawings").
  Take sizes from here; a drawing only says where things stand.
*/
export const FRAME = { width: 480, height: 400 };
const SCALE = 1.25;

/** What things stand on, and pages: corner radius and height. */
export const PLATE = { r: 12, h: 12 };
/** An app, a pile's sheet: every block with or without an icon is this one. */
export const BLOCK = { w: 52, d: 52, h: 14, r: 10 };
/** A square page, seen from above. */
export const PAGE = 124;
/** A button on a page. */
export const BUTTON = { w: 40, d: 40, h: 6, r: 10 };
/** An open box, and the files that stand in it (their heights differ). */
export const TRAY = { r: PLATE.r, h: 34, wall: 7 };
export const FILE = { w: 25, d: 25, r: 5 };
/** Small flat squares. */
const CHIP = 15;

/** Blue is what goes or moves, green is safe or a yes. Colours are in src/styles/home.css (.iso). */
export type Tone = "" | "goes" | "safe";

/** `aside` leaves room for names on the right. */
export function scene(boxes: Box[], aside = 0) {
  const k = createIso(boxes, { width: FRAME.width - aside, height: FRAME.height, scale: SCALE, front: "right" });
  const group = (transform: string, svg: string, tone: Tone = "") => `<g class="${tone}" transform="${transform}">${svg}</g>`;
  return {
    ...k,
    /** Flat detail, in world units from `at`. */
    lay: (at: World, svg: string, tone: Tone = "") => group(k.onTop(at), svg, tone),
    hang: (at: World, svg: string, side: "left" | "right", tone: Tone = "") => group(k.onSide(at, side), svg, tone),
    /** The one dotted line: a way something goes, or a border. */
    dots: (points: World[], tone: Tone) => `<path class="dots ${tone}" d="${k.line(points)}"/>`,
    /** Dotted lines down the two outer corners of a part that hangs above its place. */
    drops: ({ x, y, z, w, d, r = 0 }: Box, floor: number, tone: Tone) => {
      const i = r * (1 - Math.SQRT1_2);
      return ([[x + i, y + d - i], [x + w - i, y + i]] as const).map(([a, b]) => `<path class="dots ${tone}" d="${k.line([[a, b, z], [a, b, floor]])}"/>`).join("");
    },
    /** Three arrowheads, one over another, the middle one the strongest. They stand on the upright plane that faces the viewer, so both arms look alike. */
    arrows: ([x, y, z]: World, down: boolean, tone: Tone) => {
      const tip = down ? -2.5 : 2.5;
      return [-9, 0, 9]
        .map((up) => `<path class="way ${tone}${up ? " faint" : ""}" d="${k.line([[x - 3.5, y + 3.5, z + up - tip], [x, y, z + up + tip], [x + 3.5, y - 3.5, z + up - tip]])}"/>`)
        .join("");
    },
    /** A block with an app's icon on it. The icon files have an empty rim, so the picture is laid nearly as large as the face. */
    app: (box: Box, icon: string, tone: Tone = "") => {
      const s = box.w * 0.94;
      return k.slab(box, tone) + `<image href="/apps/${icon}.png" x="${-s / 2}" y="${-s / 2}" width="${s}" height="${s}" transform="${k.onTop([box.x + box.w / 2, box.y + box.d / 2, box.z + box.h])}"/>`;
    },
  };
}

export const chip = (x: number, y: number, tone: Tone = "") => `<rect class="chip ${tone}" x="${x}" y="${y}" width="${CHIP}" height="${CHIP}" rx="4"/>`;

/** A line of a list: a square and two lines of text. `y` is its middle. */
export const row = (x: number, y: number, long: number, short: number, tone: Tone = "") =>
  `${chip(x, y - CHIP / 2, tone)}<path class="etch" d="M${x + 25} ${y - 4}h${long}M${x + 25} ${y + 4}h${short}"/>`;
