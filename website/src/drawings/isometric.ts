/*
  Isometric line drawings, every point computed from world units. x runs to the lower right, y to the lower left, z up.
  A solid shows three faces: its top (lightest), its left (+y) and its right (+x, darkest). Colours are roles, as CSS
  classes (src/styles/home.css, .iso): top, left, right, edge, etch. Paint back to front.
*/
export type Point = [number, number];
export type World = [number, number, number];
export interface Box {
  x: number;
  y: number;
  z: number;
  w: number;
  d: number;
  h: number;
  /** Corner radius, seen from above. */
  r?: number;
}

const COS = Math.cos(Math.PI / 6);
const n = (v: number) => String(Math.round(v * 100) / 100);

/** Unscaled screen position. */
const flat = ([x, y, z]: World): Point => [(x - y) * COS, (x + y) / 2 - z];

/** The projection that puts `boxes` in the middle of a frame, `scale` pixels to a unit. The scale is baked in: strokes keep their width. */
export function createIso(boxes: Box[], frame: { width: number; height: number; scale: number; front?: "left" | "right" }) {
  const { front = "left" } = frame;
  const corners = boxes.flatMap(({ x, y, z, w, d, h }) =>
    [x, x + w].flatMap((a) => [y, y + d].flatMap((b) => [z, z + h].map((c) => flat([a, b, c])))),
  );
  const mid = (i: 0 | 1) => (Math.min(...corners.map((p) => p[i])) + Math.max(...corners.map((p) => p[i]))) / 2;
  const [ox, oy] = [frame.width / 2 - mid(0) * frame.scale, frame.height / 2 - mid(1) * frame.scale];
  const iso = (p: World): Point => {
    const [a, b] = flat(p);
    return [ox + a * frame.scale, oy + b * frame.scale];
  };
  const line = (points: World[]) => points.map((p, i) => `${i ? "L" : "M"}${iso(p).map(n).join(" ")}`).join("");
  const shape = (points: World[]) => `${line(points)}Z`;

  /** A rounded rectangle lying flat, from its far corner round by the right, the near and the left corner. */
  function outline({ x, y, w, d, r = 0 }: Omit<Box, "z" | "h">, z: number): World[] {
    if (!r) return [[x, y, z], [x + w, y, z], [x + w, y + d, z], [x, y + d, z]];
    const at: [number, number, number][] = [[x + r, y + r, 180], [x + w - r, y + r, 270], [x + w - r, y + d - r, 0], [x + r, y + d - r, 90]];
    return at.flatMap(([cx, cy, from]) =>
      Array.from({ length: 9 }, (_, i): World => {
        const a = ((from + i * 11.25) * Math.PI) / 180;
        return [cx + r * Math.cos(a), cy + r * Math.sin(a), z];
      }),
    );
  }

  /** The faces of a solid, as SVG. `tone` adds a class, for a part that means something. */
  function slab(box: Box, tone = ""): string {
    const top = outline(box, box.z + box.h);
    const low = outline(box, box.z);
    // Corners in order: far, right, near, left. A side runs between the middles of two corners.
    const per = top.length / 4;
    const middle = (corner: number) => corner * per + Math.floor(per / 2);
    const side = (from: number, to: number) => shape([...top.slice(from, to + 1), ...low.slice(from, to + 1).reverse()]);
    const [right, near, left] = [middle(1), middle(2), middle(3)];
    return `<g class="${tone}"><path class="left" d="${side(near, left)}"/><path class="right" d="${side(right, near)}"/><path class="edge" d="${side(right, left)}"/><path class="top edge" d="${shape(top)}"/></g>`;
  }

  /** An open box with walls `wall` thick, rounded like a slab. `inside` is what stands in it: keep that clear of the walls, and below the front ones. */
  function tray(box: Box, wall: number, inside: string): string {
    const { x, y, z, w, d, h, r = 0 } = box;
    const rim = z + h;
    const inner = { x: x + wall, y: y + wall, w: w - wall * 2, d: d - wall * 2, r: Math.max(r - wall, 2) };
    const [out, low, top, floor] = [outline({ ...box, r: r || 2 }, rim), outline({ ...box, r: r || 2 }, z), outline(inner, rim), outline(inner, z)];
    const middle = (corner: number) => corner * 9 + 4;
    const front = (p: World[], from = 1, to = 3) => p.slice(middle(from), middle(to) + 1);
    const back = (p: World[]) => [...p.slice(middle(3)), ...p.slice(0, middle(1) + 1)];
    const farLeft = (p: World[]) => [...p.slice(middle(3)), ...p.slice(0, middle(0) + 1)];
    const farRight = (p: World[]) => p.slice(middle(0), middle(1) + 1);
    const band = (a: World[], b: World[]) => shape([...a, ...[...b].reverse()]);
    return [
      `<path class="left" d="${shape(floor)}"/>`,
      `<path class="right" d="${band(farLeft(top), farLeft(floor))}"/><path class="left" d="${band(farRight(top), farRight(floor))}"/>`,
      `<path class="top" d="${band(back(out), back(top))}"/><path class="edge" d="${line(back(out))}${line(back(top))}"/>`,
      inside,
      `<path class="left" d="${band(front(out, 2, 3), front(low, 2, 3))}"/><path class="right" d="${band(front(out, 1, 2), front(low, 1, 2))}"/>`,
      `<path class="top" d="${band(front(out), front(top))}"/><path class="edge" d="${band(front(out), front(low))}${line(front(top))}"/>`,
    ].join("");
  }

  /** For an SVG `transform`: lays a drawing in world units flat on the level `z`, its foot towards the front of the drawing: a front on the left reads down to the right, one on the right reads up to the right. The front is set once for a drawing, so its signs, icons and lines of text all have the same way up. */
  function onTop([x, y, z]: World): string {
    const o = iso([x, y, z]);
    const u = iso(front === "left" ? [x + 1, y, z] : [x, y - 1, z]);
    const v = iso(front === "left" ? [x, y + 1, z] : [x + 1, y, z]);
    return `matrix(${[u[0] - o[0], u[1] - o[1], v[0] - o[0], v[1] - o[1], o[0], o[1]].map((k) => String(Math.round(k * 1e4) / 1e4)).join(" ")})`;
  }

  /** The same for an upright side: "left" faces +y and reads along x, "right" faces +x and reads towards the far corner. Down is down. */
  function onSide([x, y, z]: World, side: "left" | "right" = "left"): string {
    const o = iso([x, y, z]);
    const u = iso(side === "left" ? [x + 1, y, z] : [x, y - 1, z]);
    const v = iso([x, y, z - 1]);
    return `matrix(${[u[0] - o[0], u[1] - o[1], v[0] - o[0], v[1] - o[1], o[0], o[1]].map((k) => String(Math.round(k * 1e4) / 1e4)).join(" ")})`;
  }

  /** A standing cylinder: x and y are its middle. */
  function cylinder({ x, y, z, r, h }: { x: number; y: number; z: number; r: number; h: number }, tone = ""): string {
    // From the right outermost point round the front to the left one.
    const arc = (from: number, to: number, level: number): World[] =>
      Array.from({ length: 25 }, (_, i) => {
        const a = ((from + ((to - from) * i) / 24) * Math.PI) / 180;
        return [x + r * Math.cos(a), y + r * Math.sin(a), level];
      });
    const side = (from: number, to: number) => shape([...arc(from, to, z + h), ...arc(from, to, z).reverse()]);
    return `<g class="${tone}"><path class="left" d="${side(45, 135)}"/><path class="right" d="${side(-45, 45)}"/><path class="edge" d="${side(-45, 135)}"/><path class="top edge" d="${shape([...arc(0, 180, z + h), ...arc(180, 360, z + h)])}"/></g>`;
  }

  return { iso, line, shape, outline, slab, tray, cylinder, onTop, onSide };
}
