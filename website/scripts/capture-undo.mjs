/*
  The Undo capture on the home page (Intro.astro), from the real app in demo mode (made-up data, nothing is read or
  moved). The app draws its own window (CLM_PNG), so this needs no Screen Recording permission; pages with a floating
  bottom bar come out empty that way, and scripts/capture-app.sh takes those.
    APP_DIR=<folder with a debug ClmApp, its .bundle folders and Sparkle.framework> node scripts/capture-undo.mjs
*/
import { spawn } from "node:child_process";
import { mkdtemp, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import sharp from "sharp";

const file = new URL("../public/app/undone.webp", import.meta.url).pathname;
const png = join(await mkdtemp(join(tmpdir(), "undo-")), "undone.png");
// It stands on a painted ground, where captures stay light.
const app = spawn(join(process.env.APP_DIR, "ClmApp"), {
  env: { ...process.env, CLM_DEMO: "undone", CLM_APPEARANCE: "light", CLM_SIZE: "1180x760", CLM_BEHIND: "1", CLM_PNG: png },
  stdio: ["ignore", "pipe", "ignore"],
});
await new Promise((done, fail) => {
  const late = setTimeout(() => fail(new Error("the app never showed its window")), 20000);
  const end = (then) => () => (clearTimeout(late), then());
  app.on("error", fail);
  app.on("exit", end(() => fail(new Error("the app stopped"))));
  app.stdout.on("data", (text) => String(text).includes("CLM_WINDOW") && end(done)());
}).finally(() => (app.removeAllListeners("exit"), app.kill()));
await sharp(png).webp({ quality: 86 }).toFile(file);
console.log(file, (await stat(file)).size);
