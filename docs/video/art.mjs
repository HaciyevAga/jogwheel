// Downloads the album covers and photos that the video shows, listed in art.json, into the folder art. They aren't kept in the repository:
//   node ~/ipod/docs/video/art.mjs
// All are from Wikimedia Commons, where https://commons.wikimedia.org/wiki/File:… tells who made them and why they are free. The photos are CC0.
// The covers are in the public domain, being too simple for copyright or too old. Names and logos on them can still be trademarks.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { setTimeout as wait } from "node:timers/promises";

const text = readFileSync(new URL("art.json", import.meta.url), "utf8"), { albums, photos } = JSON.parse(text);
const headers = { "User-Agent": "readme-video/1.0" };
async function get(url) {
  for (let tries = 0; ; tries++) {
    const answer = await fetch(url, { headers });
    if (answer.ok) return answer;
    if (tries === 4 || ![429, 503].includes(answer.status)) throw new Error(`${answer.status} for ${url}`);
    await wait(1000 * Math.min(60, Number(answer.headers.get("retry-after")) || 10));
  }
}
async function save(titles, width, path) {
  const found = await (await get(`https://commons.wikimedia.org/w/api.php?${new URLSearchParams({ action: "query", format: "json", formatversion: 2, prop: "imageinfo",
    iiprop: "url|extmetadata", iiextmetadatafilter: "LicenseShortName", iiurlwidth: width, titles: titles.join("|") })}`)).json();
  for (const [i, title] of titles.entries()) {
    const info = found.query.pages.find(page => page.title === title)?.imageinfo?.[0], license = info?.extmetadata.LicenseShortName?.value;
    if (!["CC0", "Public domain"].includes(license)) throw new Error(`${title} is ${license ?? "gone"}`);
    writeFileSync(path(i), Buffer.from(await (await get(info.thumburl)).arrayBuffer()));
    await wait(500);
  }
}
mkdirSync("art/covers", { recursive: true });
mkdirSync("art/photos", { recursive: true });
await save(albums.map(album => album.cover), 960, i => `art/covers/${i}.png`);
await save(photos, 1280, i => `art/photos/IMG_${1000 + i}.jpg`);
writeFileSync("art/art.json", text);
