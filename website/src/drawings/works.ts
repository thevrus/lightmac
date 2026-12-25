import type { Box } from "./isometric";
import { BLOCK, BUTTON, PLATE, row, scene } from "./kit";

/* The three drawings of "Works with your AI" (src/components/WorksWith.astro). App icons are the real ones, lying on their blocks. */

/** Three assistants reach LightMac's plan. Nothing moves before the green yes on it. */
export function ask(agents: string[]): string {
  const plan: Box = { ...PLATE, x: 0, y: 92, z: 0, w: 180, d: 100 };
  const blocks = agents.map((_, i): Box => ({ ...BLOCK, x: i * 64, y: 0, z: 0 }));
  const s = scene([plan, ...blocks]);
  const yes: Box = { ...BUTTON, x: 126, y: 122, z: plan.h };
  return [
    ...blocks.map((b) => s.dots([[b.x + b.w / 2, b.d, 0], [b.x + b.w / 2, plan.y, 0]], "goes")),
    ...blocks.map((b, i) => s.app(b, agents[i])),
    s.slab(plan),
    // A page, read from its left corner: three lines of the plan, then the yes at its foot.
    s.lay([0, plan.y + plan.d, plan.h], [26, 56, 86].map((y, i) => row(14, y, [44, 34, 40][i], [28, 22, 26][i], "goes")).join("")),
    s.slab(yes, "safe"),
    s.lay([yes.x + 20, yes.y + 20, yes.z + yes.h], `<path class="signline" d="M-9.5 -3l2 6.5 17-7"/>`, "safe"),
  ].join("");
}

/** A tray of apps, and one more on its way down to its place. */
export function store(icons: string[]): string {
  const gap = 8;
  const step = BLOCK.w + gap;
  const base: Box = { ...PLATE, x: 0, y: 0, z: 0, w: step * 3 + gap, d: step * 3 + gap };
  const place = (i: number): Box => ({ ...BLOCK, x: gap + (i % 3) * step, y: gap + Math.floor(i / 3) * step, z: base.h });
  const coming = { ...place(0), z: base.h + 66 };
  const s = scene([base, coming]);
  // Back to front: every block stands clear of the ones behind it.
  const rest = icons
    .slice(1)
    .map((icon, i) => ({ icon, box: place(i + 1) }))
    .sort((a, b) => a.box.x + a.box.y - (b.box.x + b.box.y))
    .map(({ icon, box }) => s.app(box, icon));
  return [
    s.slab(base),
    `<g class="goes"><path class="top edge" d="${s.shape(s.outline(place(0), base.h))}"/></g>`,
    s.drops(coming, base.h, "goes"),
    ...rest,
    s.app(coming, icons[0]),
  ].join("");
}

/** What each AI tool keeps, in piles. The blue sheets are the old ones, picked to go; the last pile's tool is already gone. */
export function piles(icons: string[]): string {
  const gap = 22;
  const step = BLOCK.w + gap;
  const base: Box = { ...PLATE, x: 0, y: 0, z: 0, w: step * 2 + gap, d: step * 2 + gap };
  // Sheets in the pile, and how many of them, from the bottom, go.
  const all = [
    { x: 0, y: 0, count: 7, go: 5 },
    { x: 1, y: 0, count: 5, go: 3 },
    { x: 0, y: 1, count: 4, go: 2 },
    { x: 1, y: 1, count: 2, go: 2 },
  ];
  const sheet = (x: number, y: number, k: number): Box => ({ ...BLOCK, x: gap + x * step, y: gap + y * step, z: base.h + k * BLOCK.h });
  const s = scene([base, sheet(0, 0, 6)]);
  return [
    s.slab(base),
    ...all.flatMap(({ x, y, count, go }, i) =>
      Array.from({ length: count }, (_, k) => {
        const tone = k < go ? "goes" : "";
        return k === count - 1 && icons[i] ? s.app(sheet(x, y, k), icons[i], tone) : s.slab(sheet(x, y, k), tone);
      }),
    ),
  ].join("");
}
