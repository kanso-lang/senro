// A browser whose engine crashes on an app's module still shows the page.
//
// An iPhone's Safari would not keep a shirabe page open: the page's process
// died, Safari loaded the page again, it died again, and the
// visitor read "A problem repeatedly occurred". Here the page's process is
// ended while the module is on its way, as a crash in it would end it, and
// the same address is opened again. The second load has to show the finished
// page and leave the module alone. Leaving a page before its module has
// come is no crash, so the page opened after that still gets the module.
//
//   node spec/browser/crashed.mjs <port>
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const at = (path) => `http://127.0.0.1:${process.argv[2]}${path}`;
const browser = await chromium.launch();

// A page, whose modules never arrive when `held` says so.
async function opened(context, held) {
  const page = await context.newPage();
  if (held) await page.route("**/senro/*.wasm", () => {});
  return page;
}

const kind = (html) => (html.includes('id="senro-first"') ? "layout and data" : "the finished page");
const heading = (page) => page.evaluate(() => document.querySelector("h1")?.textContent ?? "no heading");
const ready = (page) => page.evaluate(() => document.documentElement.classList.contains("senro-ready"));
const module = async (page) => {
  await page.waitForTimeout(700);
  return (await ready(page)) ? "loaded" : "left alone";
};

const context = await browser.newContext();
// The modules are fetched once and kept, so a later page has them at hand
// and only its own choice keeps it from loading them.
const kept = await opened(context, false);
await kept.goto(at("/"));
await kept.waitForSelector("html.senro-ready", { state: "attached" });
await kept.evaluate(() => caches.delete("senro"));
await kept.close();

const first = await opened(context, true);
console.log(`opened: ${kind(await (await first.goto(at("/"))).text())}`);
await first.waitForTimeout(300);
const died = first.waitForEvent("crash");
const { processInfo } = await (await browser.newBrowserCDPSession()).send("SystemInfo.getProcessInfo");
for (const p of processInfo) if (p.type === "renderer") process.kill(p.id, "SIGKILL");
await died;
console.log("its process died while the module was on its way");

const again = await opened(context, false);
const resent = kind(await (await again.goto(at("/"))).text());
console.log(`opened again: ${resent}, heading: ${await heading(again)}, module: ${await module(again)}`);

const next = await opened(context, false);
await next.goto(at("/session/new"));
console.log(`another page: heading: ${await heading(next)}, module: ${await module(next)}`);

const calm = await browser.newContext();
const left = await opened(calm, true);
await left.goto(at("/"));
await left.waitForTimeout(300);
await left.goto("about:blank");
const later = await opened(calm, false);
const third = kind(await (await later.goto(at("/"))).text());
console.log(`after leaving a page early: ${third}, module: ${await module(later)}`);
await browser.close();
