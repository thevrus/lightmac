/*
  Draws the share picture (public/og.png, 1200 × 630): the site's sky and clouds, the app's furry face, one line.
  Run it only to change the picture:  node scripts/make-og.mjs
*/
import { chromium } from "@playwright/test";
import { readFile } from "node:fs/promises";

const here = (path) => new URL(path, import.meta.url).pathname;
const data = async (path, type) => `url(data:${type};base64,${(await readFile(here(path))).toString("base64")})`;
const inter = await data("../src/fonts/inter-latin.woff2", "font/woff2");
const grain = await data("../public/backdrop/grain.png", "image/png");
const left = await data("../public/sky/left.webp", "image/webp");
const right = await data("../public/sky/right.webp", "image/webp");
// The app's own sheet of plush parts: the ball, two eyes and the smile.
const fur = await data("../../Sources/ClmApp/Resources/PlushFur.png", "image/png");

const page = `<!doctype html><meta charset=utf-8><style>
@font-face{font-family:Inter;src:${inter};font-weight:100 900}
*{margin:0;box-sizing:border-box}
body{width:1200px;height:630px;overflow:hidden;position:relative;font-family:Inter;color:#17191c;text-align:center;
background:linear-gradient(#eef6fe,#d3e6fa 45%,#a9cdf0 100%)}
.grain{position:absolute;inset:0;background:${grain};opacity:.06}
h1{position:absolute;top:66px;width:100%;font-size:87px;line-height:1.02;font-weight:600;letter-spacing:-.028em}
p{position:absolute;top:176px;width:100%;font-size:36px;font-weight:500;letter-spacing:-.01em;color:#34465a}
.cloud{position:absolute;background-size:100% auto;background-repeat:no-repeat;height:900px}
.face{position:absolute;left:600px;top:536px;transform:scale(1.24);width:0;height:0}
.face div{position:absolute;background-image:${fur}}
.ball{left:-240px;top:-240px;width:480px;height:480px;background-position:-17px -16px;filter:brightness(1.07)}
.l{left:-96px;top:-118px;width:80px;height:126px;background-position:-514px -4px}
.r{left:16px;top:-118px;width:80px;height:126px;background-position:-605px -4px}
.m{left:-60px;top:14px;width:120px;height:52px;background-position:-6px -512px}
</style><div class=grain></div>
<div class=cloud style="left:-160px;top:296px;width:530px;background-image:${left}"></div>
<div class=cloud style="right:-176px;top:260px;width:570px;background-image:${right}"></div>
<h1>Every clean can be undone</h1><p>LightMac, the free Mac cleaner</p>
<div class=face><div class=ball></div><div class=l></div><div class=r></div><div class=m></div></div>`;

const browser = await chromium.launch();
const tab = await browser.newPage({ viewport: { width: 1200, height: 630 } });
await tab.setContent(page, { waitUntil: "load" });
await tab.evaluate(() => document.fonts.ready);
await tab.screenshot({ path: here("../public/og.png") });
await browser.close();
