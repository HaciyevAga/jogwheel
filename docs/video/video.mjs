// Puts together the video of the README. Run it in the folder with the films, as described above ReadmePictures in ManualChecks.swift:
//   node ~/ipod/docs/video/video.mjs              makes jogwheel.mp4
//   node ~/ipod/docs/video/video.mjs 5 12.5 20    only pictures of these seconds, in the folder frames
import { execFileSync } from "node:child_process";
import { mkdirSync, readdirSync, readFileSync, rmSync } from "node:fs";
import { createRequire } from "node:module";
import { availableParallelism } from "node:os";
const { chromium } = createRequire(process.cwd() + "/")("playwright");

const FPS = 30, stills = process.argv.slice(2).map(Number), folder = process.cwd();
const ffmpeg = (...args) => execFileSync("ffmpeg", ["-v", "error", "-y", ...args.map(String)], { maxBuffer: 1 << 28 });

const films = { folder: `file://${folder}` };
for (const name of ["classic", "tall"]) {
  rmSync(name, { recursive: true, force: true });
  mkdirSync(name);
  ffmpeg("-i", `${name}.mp4`, "-vf", `fps=${FPS}`, "-q:v", 2, "-start_number", 0, `${name}/%04d.jpg`);
  films[name] = { scenes: JSON.parse(readFileSync(`${name}.json`, "utf8")), count: readdirSync(name).length };
}
// The Tall lies down in the first picture that has yellow, not blue, near the middle of the top edge.
films.tall.lies = ffmpeg("-i", "tall.mp4", "-vf", `fps=${FPS},crop=2:2:1040:60,scale=1:1`, "-f", "rawvideo", "-pix_fmt", "rgb24", "-").findIndex((value, i) => i % 3 === 0 && value > 180) / 3;
if (films.tall.lies < 0) throw new Error("The Tall never lies down in tall.mp4");

rmSync("frames", { recursive: true, force: true });
mkdirSync("frames");
async function open() {
  const browser = await chromium.launch(), page = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
  page.on("pageerror", error => { throw error; });
  await page.goto(new URL("video.html", import.meta.url).href);
  await page.evaluate(() => Promise.all([...document.fonts].map(font => font.load())));
  return { browser, page };
}
const probe = await open(), end = await probe.page.evaluate(() => END);
await probe.browser.close();
const queue = stills.length ? stills.map(s => Math.round(s * FPS)) : Array.from({ length: end * FPS }, (_, n) => n);
await Promise.all(Array.from({ length: Math.min(queue.length, Math.ceil(availableParallelism() / 2)) }, async () => {
  const { browser, page } = await open();
  while (queue.length) {
    const n = queue.shift();
    await page.evaluate(([t, films]) => show(t, films), [n / FPS, films]);
    await page.screenshot({ path: `frames/${String(n).padStart(5, "0")}.png` });
  }
  await browser.close();
}));
if (!stills.length) {
  ffmpeg("-framerate", FPS, "-i", "frames/%05d.png", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-colorspace", "bt709", "-color_primaries", "bt709",
    "-color_trc", "bt709", "-c:v", "libx264", "-crf", 21, "-preset", "slow", "-movflags", "+faststart", "jogwheel.mp4");
  rmSync("frames", { recursive: true });
}
