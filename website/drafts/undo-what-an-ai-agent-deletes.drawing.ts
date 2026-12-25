// DRAFT: the drawing for undo-what-an-ai-agent-deletes.md. To publish, paste it into src/drawings/articles.ts (it uses
// that file's scene, sign and SIGN) and add `"undo-what-an-ai-agent-deletes": takeBack` to DRAWINGS.

/** A folder is out of its place, and one button puts it back. */
function takeBack(): string {
  const base: Box = { x: 0, y: 0, z: 0, w: 176, d: 128, h: 8, r: 12 };
  const s = scene({ ...base, h: 76 });
  const [W, D] = [62, 16];
  const outline: [number, number][] = [[0, 0], [0, 64], [24, 64], [30, 56], [W, 56], [W, 0]];
  const [gx, gy, gz]: World = [16, 20, 8];
  const rim = (depth: number) => s.shape(outline.map(([x, z]): World => [gx + x, gy + depth, gz + z]));
  const across = outline.map(([x, z]) => s.line([[gx + x, gy, gz + z], [gx + x, gy + D, gz + z]])).join("");
  const button: World = [88, 88, 8];
  return [
    s.slab(base),
    `<path class="ghost" d="${rim(0)}${across}${rim(D)}"/>`,
    s.plate(outline, [98, 20, 8], D),
    s.hang([98 + W / 2, 20 + D, 8 + 28], sign("code", "edge", "scale(1.4)")),
    s.lay(button, `<circle class="etch" r="33"/>`),
    s.cylinder({ x: button[0], y: button[1], z: 8, r: 25, h: 10 }, "hot"),
    s.lay([button[0], button[1], 18], `<path class="knobline" d="M-5 -13L-12 -6L-5 1M-12 -6H4A8 8 0 0 1 4 10H-6"/>`),
  ].join("");
}
