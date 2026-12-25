/*
  Paints the backdrops behind the app pictures (public/backdrop/*.webp): folds of light like silk, one palette each,
  with fine grain so nothing bands. A shader in a headless browser draws them; run it only to change a palette:
    node scripts/make-backdrops.mjs
*/
import { chromium } from "@playwright/test";
import sharp from "sharp";
import { mkdir } from "node:fs/promises";

const OUT = new URL("../public/backdrop/", import.meta.url).pathname;
// name: seed, then four colours from shade to light.
const SETS = {
  space: [11.7, "#1d4fd1", "#5b9df2", "#a9d3fb", "#f2dfe8"],
  apps: [23.4, "#d8432f", "#f98a5b", "#fdbb8b", "#fbd7e4"],
  status: [51.2, "#5a35c4", "#9b7cf0", "#e3a6e8", "#ffd6cf"],
};
const FRAG = `precision highp float;uniform vec2 r;uniform float s;uniform vec3 a,b,c,d;
float h(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float n(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*f*(f*(f*6.-15.)+10.);return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);}
float m(vec2 p){return n(p)*.62+n(p*1.9+7.)*.28+n(p*3.3+3.)*.10;}
void main(){vec2 u=gl_FragCoord.xy/r.y;vec2 p=u*.8+s;
vec2 w=vec2(m(p),m(p+vec2(5.2,1.3)));vec2 v=vec2(m(p*.8+1.7*w+1.7),m(p*.8+1.7*w+8.3));
float t=m(p*.7+1.9*v);t=smoothstep(.22,.78,t);
float fold=sin((u.x*.9+u.y*1.4+v.x*3.6+w.y*1.5)*4.2+s);
float g=s*.7;float sweep=dot(gl_FragCoord.xy/r-.5,vec2(cos(g),sin(g)))*1.05;
t=clamp(.5+sweep+(t-.5)*.62+fold*.10,0.,1.);
vec3 k=t<.33?mix(a,b,t/.33):t<.68?mix(b,c,(t-.33)/.35):mix(c,d,(t-.68)/.32);
k+=pow(max(fold,0.),5.)*.07;
k+=(h(gl_FragCoord.xy+s)-.5)*.055;gl_FragColor=vec4(k,1.);}`;

await mkdir(OUT, { recursive: true });
const browser = await chromium.launch();
const page = await browser.newPage();
for (const [name, [seed, ...hex]] of Object.entries(SETS)) {
  const url = await page.evaluate(
    ({ FRAG, seed, hex }) => {
      const c = Object.assign(document.createElement("canvas"), { width: 1500, height: 1150 });
      const g = c.getContext("webgl", { preserveDrawingBuffer: true });
      const prog = g.createProgram();
      for (const [type, src] of [[g.VERTEX_SHADER, "attribute vec2 p;void main(){gl_Position=vec4(p,0,1);}"], [g.FRAGMENT_SHADER, FRAG]]) {
        const sh = g.createShader(type);
        g.shaderSource(sh, src);
        g.compileShader(sh);
        if (!g.getShaderParameter(sh, g.COMPILE_STATUS)) throw new Error(g.getShaderInfoLog(sh));
        g.attachShader(prog, sh);
      }
      g.linkProgram(prog);
      g.useProgram(prog);
      g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer());
      g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), g.STATIC_DRAW);
      g.enableVertexAttribArray(0);
      g.bindAttribLocation(prog, 0, "p");
      g.vertexAttribPointer(g.getAttribLocation(prog, "p"), 2, g.FLOAT, false, 0, 0);
      g.uniform2f(g.getUniformLocation(prog, "r"), 1500, 1150);
      g.uniform1f(g.getUniformLocation(prog, "s"), seed);
      hex.forEach((x, i) => g.uniform3f(g.getUniformLocation(prog, "abcd"[i]), ...[1, 3, 5].map((o) => parseInt(x.slice(o, o + 2), 16) / 255)));
      g.drawArrays(g.TRIANGLES, 0, 3);
      return c.toDataURL("image/png");
    },
    { FRAG, seed, hex },
  );
  const info = await sharp(Buffer.from(url.split(",")[1], "base64")).webp({ quality: 72 }).toFile(`${OUT}${name}.webp`);
  console.log(name, Math.round(info.size / 1024), "KB");
}
await browser.close();

// The grain: one grey tile laid over every ground with `overlay`, where mid grey changes nothing. Fixed seed, so a rerun gives the same file.
const SIDE = 384;
let seed = 7;
const random = () => ((seed = (seed * 48271) % 2147483647) / 2147483647);
const grain = Buffer.from(Array.from({ length: SIDE * SIDE }, () => {
  const bell = Math.sqrt(-2 * Math.log(random())) * Math.cos(2 * Math.PI * random());
  return Math.max(0, Math.min(255, Math.round(128 + bell * 21)));
}));
await sharp(grain, { raw: { width: SIDE, height: SIDE, channels: 1 } }).png({ palette: true, colours: 16, compressionLevel: 9 }).toFile(`${OUT}grain.png`);
