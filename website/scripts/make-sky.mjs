/*
  Makes the two clouds of the home page's sky (public/sky/left.webp, right.webp).
  Each is one whole cumulus tower from a single CC0 photograph, never pieces put together: only the sky around it is
  taken away and its greys are turned to the shade our blue would give. The sky behind them is CSS (.sky in home.css).
  Run it only to change the clouds:  node scripts/make-sky.mjs [a saved copy of the photograph]
*/
import sharp from "sharp";
import { mkdir, readFile } from "node:fs/promises";

// https://www.rawpixel.com/image/6039137/photo-image-background-cloud-public-domain (CC0)
const SOURCE = "https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvZnJjbG91ZHNfY2xvdWRzX2Zvcm1fY2xvdWRfMC1pbWFnZS1reWJkeTczNi5qcGc.jpg";
const OUT = new URL("../public/sky/", import.meta.url).pathname;
const SCALE = 2;
const SHADE = [172, 202, 240];
/** The photograph's own sky, as light: what an edge pixel is mixed with. */
const SKY = 88;
// Each tower's part of the photograph: from and to, as shares of its width, and its top, as a share of the height.
// The inner edge ends behind the app's window.
const TOWERS = { left: [0, 0.53, 0.26], right: [0.415, 1, 0.1] };

const smooth = (a, b, x) => {
  const t = Math.min(1, Math.max(0, (x - a) / (b - a)));
  return t * t * (3 - 2 * t);
};

const photo = process.argv[2] ? await readFile(process.argv[2]) : Buffer.from(await (await fetch(SOURCE)).arrayBuffer());
const { width, height } = await sharp(photo).metadata();
await mkdir(OUT, { recursive: true });
for (const [name, [from, to, top]] of Object.entries(TOWERS)) {
  const left = Math.round(from * width);
  const y0 = Math.round(top * height);
  const cut = { left, top: y0, width: Math.round(to * width) - left, height: height - y0 };
  const w = Math.round(cut.width * SCALE);
  const h = Math.round(cut.height * SCALE);
  const data = await sharp(photo).extract(cut).resize(w, h, { kernel: "lanczos3" }).sharpen({ sigma: 1.4, m1: 0.4, m2: 1.6 }).removeAlpha().raw().toBuffer();
  const out = Buffer.alloc(w * h * 4);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const i = y * w + x;
      const [r, g, b] = [data[i * 3], data[i * 3 + 1], data[i * 3 + 2]];
      const solid = smooth(0.5, 0.84, r / Math.max(1, b));
      // The other tower's side of the picture fades out.
      let inner = name === "left" ? smooth(0, 0.1, 1 - x / w) : smooth(0, 0.1, x / w);
      // The right tower leans over the left one at the top: that corner is not the left tower's.
      if (name === "left") inner *= 1 - smooth(0.418, 0.43, (left + x / SCALE) / width) * (1 - smooth(0.585, 0.615, (y0 + y / SCALE) / height));
      const seen = 0.3 * r + 0.59 * g + 0.11 * b;
      const light = smooth(104, 216, solid > 0.05 ? (seen - (1 - solid) * SKY) / solid : 216);
      for (let c = 0; c < 3; c++) out[i * 4 + c] = SHADE[c] + (255 - SHADE[c]) * light;
      out[i * 4 + 3] = 255 * solid * inner;
    }
  }
  const info = await sharp(out, { raw: { width: w, height: h, channels: 4 } }).webp({ quality: 74, alphaQuality: 85, effort: 6 }).toFile(`${OUT}${name}.webp`);
  console.log(name, `${w} × ${h}`, `${Math.round(info.size / 1024)} KB`);
}
