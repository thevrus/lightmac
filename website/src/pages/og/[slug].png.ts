import type { APIRoute, GetStaticPaths } from "astro";
import sharp from "sharp";
import { FRAME, articleDrawing } from "../../drawings/articles";
import { localeEntries, entryLocale } from "../../i18n/paths";
import css from "../../styles/drawings.css?raw";

/** An article's share image (1200 x 630): its drawing on the drawing's own ground. No words, so every language uses it. */
export const getStaticPaths: GetStaticPaths = async () =>
  (await localeEntries("articles", "en")).map((a) => ({ params: { slug: entryLocale(a.id).slug } }));

/** The SVG renderer has no CSS variables, so the black set in drawings.css is written out, once plain and once for `.hot`. */
const block = (selector: string) => css.slice(css.indexOf(`${selector} {`)).match(/\{([^}]*)\}/)![1];
const roles = Object.fromEntries([...block(":where(.drawing)").matchAll(/--([\w-]+):\s*(#\w+)/g)].map((m) => [m[1], m[2]]));
const paint = (role: string, scope = "", color = roles[role]) => `${scope}.${role}{fill:${color}}`;
const line = (role: string, scope = "", color = roles[role]) => `${scope}.${role}{stroke:${color}}`;
const faces = ["top", "left", "right"];
const style = [
  "path,rect,circle{fill:none;stroke-width:1.25;stroke-linecap:round;stroke-linejoin:round}",
  ...faces.map((f) => paint(f)),
  line("edge"),
  line("etch"),
  paint("mark"),
  `.ghost{stroke:${roles.edge};stroke-dasharray:3 4}`,
  ".both .edge{stroke-dasharray:3 4}",
  ...faces.map((f) => paint(f, ".hot ", roles[`hot-${f}`])),
  line("edge", ".hot ", roles["hot-edge"]),
  paint("knob"),
  `.knobline{stroke:${roles.knob};stroke-width:2.5}`,
].join("");

export const GET: APIRoute = async ({ params }) => {
  const [width, height] = [1200, 630];
  const wide = (FRAME.height * width) / height;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="${(FRAME.width - wide) / 2} 0 ${wide} ${FRAME.height}"><style>${style}</style>${articleDrawing(params.slug!)}</svg>`;
  const png = await sharp(Buffer.from(svg)).flatten({ background: roles.ground }).png({ palette: true }).toBuffer();
  return new Response(new Uint8Array(png), { headers: { "Content-Type": "image/png" } });
};
