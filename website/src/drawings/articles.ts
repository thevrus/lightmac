import { createIso, type Box, type World } from "./isometric";

/*
  One drawing per article, by file name. The rules that keep them one set (README.md, "Article drawings"):
  - one frame and one scale, so an 8-unit part is the same size everywhere;
  - grey only; colours are roles in src/styles/drawings.css, which holds a black and a white set;
  - one thing is `hot` (the ink): what the article is about. Dashed is what is not really there;
  - no words in the drawing: it is the same in twelve languages.
*/
export const FRAME = { width: 480, height: 320 };
const SCALE = 1.2;

const scene = (...boxes: Box[]) => {
  const k = createIso(boxes, { ...FRAME, scale: SCALE });
  /** Flat detail, in world units from `at`. */
  const lay = (at: World, svg: string) => `<g transform="${k.onTop(at)}">${svg}</g>`;
  const hang = (at: World, svg: string, side: "left" | "right" = "left") => `<g transform="${k.onSide(at, side)}">${svg}</g>`;
  const drop = (x: number, y: number, from: number, to: number) => `<path class="ghost" d="${k.line([[x, y, from], [x, y, to]])}"/>`;
  /** An upright plate, `d` deep, cut to an outline of [x, z] points that starts at the bottom left and runs up and over to the right. */
  const plate = (points: [number, number][], [x, y, z]: World, d: number, tone = "") => {
    const at = ([px, pz]: [number, number], depth: number): World => [x + px, y + depth, z + pz];
    const rims = points.map((p, i) => {
      const q = points[(i + 1) % points.length];
      const face = q[0] > p[0] ? "top" : q[1] < p[1] ? "right" : "";
      return face && `<path class="${face} edge" d="${k.shape([at(p, 0), at(q, 0), at(q, d), at(p, d)])}"/>`;
    });
    return `<g class="${tone}">${rims.join("")}<path class="left edge" d="${k.shape(points.map((p) => at(p, d)))}"/></g>`;
  };
  return { ...k, lay, hang, drop, plate };
};

/** Signs, in a 24-unit square around 0,0. */
const SIGN = {
  page: "M-8 -11H3L8 -6V11H-8ZM3 -11V-6H8M-4 0H4M-4 5H4",
  code: "M-6 -6L-12 0L-6 6M6 -6L12 0L6 6M2.5 -8L-2.5 8",
  lock: "M-8 -1H8V10H-8ZM-5 -1V-5A5 5 0 0 1 5 -5V-1",
};
/** A sign on a face. On the ink it is drawn in the knob's colour. */
const sign = (name: keyof typeof SIGN, kind: "edge" | "knobline", at = "") => `<path class="${kind}" d="${SIGN[name]}"${at && ` transform="${at}"`}/>`;

const etch = (d: string) => `<path class="etch" d="${d}"/>`;
const repeat = (count: number, draw: (i: number) => string) => Array.from({ length: count }, (_, i) => draw(i)).join("");

/** A gauge that reads low. Five segments for Apple's five reasons; the one that is lit is the full disk. */
function fiveReasons(): string {
  const foot: Box = { x: 0, y: 0, z: 0, w: 176, d: 62, h: 9, r: 9 };
  const panel: Box = { x: 8, y: 20, z: 9, w: 160, d: 18, h: 112, r: 5 };
  const s = scene(foot, panel);
  const [cx, cy] = [80, 88];
  const point = (r: number, degrees: number) => {
    const a = (degrees * Math.PI) / 180;
    return `${(cx + r * Math.cos(a)).toFixed(2)} ${(cy + r * Math.sin(a)).toFixed(2)}`;
  };
  const segment = (i: number) => {
    const [from, to] = [180 + i * 36 + 2, 180 + (i + 1) * 36 - 2];
    return `<path class="${i === 0 ? "hot top edge" : "right edge"}" d="M${point(66, from)}A66 66 0 0 1 ${point(66, to)}L${point(46, to)}A46 46 0 0 0 ${point(46, from)}Z"/>`;
  };
  return [
    s.slab(foot),
    s.slab(panel),
    s.hang([8, 38, 121], [
      repeat(5, segment),
      `<path class="hot top edge" d="M${point(40, 198)}L${point(5, 108)}L${point(5, 288)}Z"/>`,
      `<circle class="top edge" cx="${cx}" cy="${cy}" r="9"/>`,
    ].join("")),
  ].join("");
}

/** A laptop showing what opens with it; two of the three are on. */
function startsWithMac(): string {
  const deck: Box = { x: 0, y: 0, z: 0, w: 150, d: 100, h: 7, r: 8 };
  const lid: Box = { x: 0, y: 0, z: 7, w: 150, d: 5, h: 90, r: 2 };
  const s = scene(deck, lid);
  const row = (i: number) => {
    const y = 14 + i * 23;
    const on = i === 0 || i === 2;
    const pill = `<rect class="${on ? "hot top edge" : "mark"}" x="105" y="${y}" width="28" height="15" rx="7.5"/><circle class="knob" cx="${on ? 125.5 : 112.5}" cy="${y + 7.5}" r="4.5"/>`;
    return `<rect class="mark" x="16" y="${y}" width="15" height="15" rx="4"/>${etch(`M40 ${y + 7.5}h${[44, 32, 50][i]}`)}${pill}`;
  };
  const keys = repeat(33, (i) => `<rect class="mark" x="${13 + (i % 11) * 11.4}" y="${18 + Math.floor(i / 11) * 12}" width="9" height="9" rx="2"/>`);
  return [
    s.slab(deck),
    s.lay([0, 0, 7], `${keys}<rect class="etch" x="50" y="60" width="50" height="30" rx="4"/>`),
    s.slab(lid),
    s.hang([0, 5, 97], `<rect class="etch" x="6" y="6" width="138" height="77" rx="4"/>${repeat(3, row)}`),
  ].join("");
}

/** The storage bar with its last box opened: all kinds of parts, and nothing that says what they are. */
function systemData(): string {
  const S = 90;
  const box: Box = { x: 0, y: 0, z: 0, w: S, d: S, h: 32, r: 6 };
  const lid: Box = { ...box, z: 114, h: 8 };
  const rows = [[96, 32], [134, 18]].map(([x, w]): Box => ({ x, y: 0, z: 0, w, d: S, h: 32, r: 4 }));
  const s = scene(box, lid, ...rows);
  const [a, b, floor] = [6, S - 6, 20];
  const inset = 6 - 6 * Math.SQRT1_2;
  const lift = (x: number, y: number) => s.drop(x, y, 114, 32);
  return [
    lift(inset, S - inset),
    lift(S - inset, inset),
    s.slab(box),
    `<path class="left edge" d="${s.shape([[a, a, 32], [b, a, 32], [b, b, 32], [a, b, 32]])}"/>`,
    `<path class="right edge" d="${s.shape([[a, a, 32], [a, b, 32], [a, b - 12, floor], [a, a, floor]])}"/>`,
    `<path class="etch" d="${s.line([[a, a, floor], [b - 12, a, floor]])}"/>`,
    // Far to near, all at least a wall's height from the near walls, so nothing has to be cut.
    s.slab({ x: 13, y: 13, z: floor, w: 24, d: 22, h: 18, r: 3 }),
    s.cylinder({ x: 57, y: 24, z: floor, r: 12, h: 14 }),
    s.lay([57, 24, floor + 14], `<circle class="etch" r="7"/>`),
    repeat(4, (i) => s.slab({ x: 12, y: 42, z: floor + i * 5, w: 24, d: 28, h: 3, r: 2 })),
    s.slab({ x: 43, y: 43, z: floor, w: 28, d: 28, h: 13, r: 7 }),
    s.lay([57, 57, floor + 13], `<circle class="etch" r="8"/>`),
    ...rows.map((r) => s.slab(r)),
    lift(S - inset, S - inset),
    s.slab(lid, "hot"),
  ].join("");
}

/** Three folders of code: one is back, one is growing back, and one is locked, because it would not come back. */
function comesBack(): string {
  const base: Box = { x: 0, y: 0, z: 0, w: 254, d: 52, h: 8, r: 9 };
  const s = scene({ ...base, h: 72 });
  const [W, D] = [62, 16];
  const outline: [number, number][] = [[0, 0], [0, 64], [24, 64], [30, 56], [W, 56], [W, 0]];
  const at = (i: number): World => [14 + i * 82, 18, 8];
  const front = (i: number, svg: string) => s.hang([at(i)[0] + W / 2, 18 + D, 8 + 28], svg);
  const [gx, gy, gz] = at(1);
  const dashed = (depth: number) => s.line([[0, 20], ...outline.slice(1, 5), [W, 20]].map(([x, z]): World => [gx + x, gy + depth, gz + z]));
  const across = outline.slice(1, 5).map(([x, z]) => s.line([[gx + x, gy, gz + z], [gx + x, gy + D, gz + z]])).join("");
  return [
    s.slab(base),
    s.plate(outline, at(0), D),
    front(0, sign("code", "edge", "scale(1.4)")),
    s.slab({ x: gx, y: gy, z: gz, w: W, d: D, h: 20 }),
    `<path class="ghost" d="${dashed(D)}${across}${dashed(0)}"/>`,
    s.plate(outline, at(2), D, "hot"),
    front(2, sign("lock", "knobline", "scale(1.4)")),
  ].join("");
}

/** The deleted files are in the Trash, and the Trash is on the disk: every light on the disk is still lit. */
function threeReadings(): string {
  const disk: Box = { x: 0, y: 0, z: 0, w: 156, d: 116, h: 26, r: 12 };
  const [X, Y, LOW, HIGH] = [78, 58, 26, 104];
  const s = scene(disk, { x: X - 34, y: Y - 34, z: LOW, w: 68, d: 68, h: HIGH - LOW + 14 });
  const round = (r: number, z: number, from: number, to: number) =>
    Array.from({ length: 25 }, (_, i): World => {
      const a = ((from + ((to - from) * i) / 24) * Math.PI) / 180;
      return [X + r * Math.cos(a), Y + r * Math.sin(a), z];
    });
  const [R, r] = [42, 33];
  const side = (from: number, to: number) => s.shape([...round(R, HIGH, from, to), ...round(r, LOW, from, to).reverse()]);
  const rib = (a: number) => s.line([round(R - 1, HIGH - 12, a, a)[0], round(r + 1, LOW + 8, a, a)[0]]);
  const page = (x: number, y: number, top: number) => s.slab({ x, y, z: 70, w: 32, d: 4, h: top - 70, r: 1 }) + s.hang([x, y + 4, top], etch("M6 8H26M6 14H20"));
  return [
    s.slab(disk),
    s.hang([0, 116, 26], repeat(8, (i) => `<rect class="mark" x="${16 + i * 16}" y="9" width="11" height="8" rx="2"/>`)),
    `<g class="hot"><path class="right edge" d="${s.shape(round(R, HIGH, 0, 360))}"/></g>`,
    page(68, 34, 128),
    page(52, 52, 132),
    page(76, 66, 120),
    `<g class="hot"><path class="left" d="${side(45, 135)}"/><path class="right" d="${side(-45, 45)}"/><path class="edge" d="${side(-45, 135)}"/></g>`,
    `<path class="etch" d="${[-15, 10, 32, 58, 80, 105].map(rib).join("")}"/>`,
  ].join("");
}

/** A safe for what stays, with loose files outside it. */
function neverDelete(): string {
  const safe: Box = { x: 0, y: 0, z: 6, w: 104, d: 84, h: 104, r: 6 };
  const s = scene({ ...safe, z: 0, h: 110 }, { x: 122, y: 0, z: 0, w: 40, d: 84, h: 10 });
  const foot = (x: number, y: number) => s.slab({ x, y, z: 0, w: 14, d: 14, h: 6, r: 2 });
  const door = `<rect class="top edge" x="11" y="11" width="82" height="82" rx="5"/><rect class="etch" x="17" y="17" width="70" height="70" rx="3"/>`;
  const dial = `<circle class="etch" cx="48" cy="50" r="24"/><circle class="hot top edge" cx="48" cy="50" r="17"/><path class="knobline" d="M48 50v-11"/><path class="edge" d="M80 38v24"/>`;
  return [
    foot(84, 6),
    foot(6, 64),
    foot(84, 64),
    s.slab(safe),
    s.hang([0, 84, 110], door + dial),
    s.slab({ x: 126, y: 4, z: 0, w: 26, d: 26, h: 10, r: 4 }),
    s.slab({ x: 134, y: 40, z: 0, w: 20, d: 20, h: 7, r: 4 }),
    s.slab({ x: 122, y: 68, z: 0, w: 16, d: 16, h: 12, r: 4 }),
  ].join("");
}

/** The app lifts out of its place; the small parts around it stay. */
function staysBehind(): string {
  const base: Box = { x: 0, y: 0, z: 0, w: 148, d: 148, h: 9, r: 12 };
  const app: Box = { x: 38, y: 38, z: 88, w: 72, d: 72, h: 15, r: 17 };
  const s = scene(base, app);
  const inset = 17 - 17 * Math.SQRT1_2;
  const at = (x: number, y: number) => s.drop(x, y, 88, 9);
  return [
    s.slab(base),
    `<path class="right edge" d="${s.shape(s.outline(app, 9))}"/>`,
    at(38 + inset, 110 - inset),
    at(110 - inset, 38 + inset),
    at(110 - inset, 110 - inset),
    s.slab({ x: 118, y: 14, z: 9, w: 18, d: 18, h: 12, r: 4 }, "hot"),
    s.slab({ x: 14, y: 118, z: 9, w: 18, d: 18, h: 8, r: 4 }, "hot"),
    s.cylinder({ x: 126, y: 72, z: 9, r: 8, h: 8 }, "hot"),
    s.slab({ x: 58, y: 119, z: 9, w: 34, d: 16, h: 5, r: 4 }, "hot"),
    s.slab({ x: 116, y: 116, z: 9, w: 18, d: 18, h: 16, r: 4 }, "hot"),
    s.slab(app),
    s.lay([74, 74, 103], `<circle class="etch" r="20"/><circle class="etch" r="8"/>`),
  ].join("");
}

/** Three places AI files live: a worktree checkout, the model store (hot, the largest), and chat transcripts. */
function aiTools(): string {
  const base: Box = { x: 0, y: 0, z: 0, w: 240, d: 64, h: 8, r: 9 };
  const s = scene({ ...base, h: 62 });
  const [W, D] = [62, 30];
  const at = (i: number): World => [14 + i * 78, 17, 8];
  const front = (i: number, h: number, svg: string) => s.hang([at(i)[0] + W / 2, 17 + D, 8 + h / 2], svg);
  return [
    s.slab(base),
    s.slab({ x: at(0)[0], y: 17, z: 8, w: W, d: D, h: 30, r: 4 }),
    front(0, 30, sign("code", "edge", "scale(1.2)")),
    s.cylinder({ x: at(1)[0] + W / 2, y: 17 + D / 2, z: 8, r: 17, h: 46 }, "hot"),
    s.lay([at(1)[0] + W / 2, 17 + D / 2, 54], `<circle class="etch" r="9"/>`),
    s.slab({ x: at(2)[0], y: 17, z: 8, w: W, d: D, h: 24, r: 4 }),
    s.lay([at(2)[0] + W / 2, 17 + D / 2, 32], sign("page", "edge", "scale(1.1)")),
  ].join("");
}

/** Five apps side by side on one shelf, each a different size; one of them is ours. */
function compared(): string {
  const shelf: Box = { x: 0, y: 0, z: 0, w: 250, d: 60, h: 8, r: 9 };
  const heights = [58, 34, 42, 26, 50];
  const s = scene({ ...shelf, h: 66 });
  const [W, D] = [34, 34];
  const at = (i: number) => 14 + i * 47;
  return [
    s.slab(shelf),
    ...heights.map((h, i) => {
      const box: Box = { x: at(i), y: 13, z: 8, w: W, d: D, h, r: 8 };
      return s.slab(box, i === heights.length - 1 ? "hot" : "") + s.lay([at(i) + W / 2, 13 + D / 2, 8 + h], `<circle class="etch" r="8"/>`);
    }),
  ].join("");
}

const DRAWINGS: Record<string, () => string> = {
  "mac-cleaners-compared": compared,
  "a-full-disk-is-only-one-reason-a-mac-is-slow": fiveReasons,
  "what-starts-with-your-mac-besides-apple": startsWithMac,
  "what-system-data-on-your-mac-is-made-of": systemData,
  "what-developer-files-on-a-mac-come-back": comesBack,
  "why-mac-storage-numbers-disagree": threeReadings,
  "what-a-mac-cleaner-must-never-delete": neverDelete,
  "what-remains-after-you-delete-a-mac-app": staysBehind,
  "where-ai-tools-store-files-on-a-mac": aiTools,
};

export function articleDrawing(slug: string): string {
  const draw = DRAWINGS[slug];
  if (!draw) throw new Error(`No drawing for the article "${slug}": add one to src/drawings/articles.ts (README.md, "Article drawings").`);
  return draw();
}
