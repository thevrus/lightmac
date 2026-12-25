import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";

/**
  A picture in public/ with its content in its address. Browsers keep these files for hours, and FeatureFilm draws over
  the app pictures: under one fixed name, a returning visitor saw the new light drawing over the old dark picture.
*/
export function stamped(path: `/${string}`): string {
  const hash = createHash("sha256").update(readFileSync(join(process.cwd(), "public", path))).digest("hex");
  return `${path}?v=${hash.slice(0, 8)}`;
}
