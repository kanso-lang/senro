// What the page script does to a list when its rows change. The app in
// spec/browser/keyed draws the same songs twice: in `.placed`, whose rows
// carry no key and are matched by their place, and in `.keyed`, whose rows
// say `key=`. Each step opens the page with other songs and prints how many
// changes the browser was asked for in each list: a node added or taken
// away, an attribute set or a text set. A move is two, the row taken from
// one place and put in the other. Then it prints where a row's own state
// went. Run as:
//
//   node spec/browser/keyed.mjs <port> <browser>
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const playwright = require("playwright");
const [port, kind] = process.argv.slice(2);
const browser = await playwright[kind].launch();
const page = await browser.newPage();
page.on("pageerror", (e) => console.log(`page error: ${e.message}`));

const at = (songs) => `http://127.0.0.1:${port}/?songs=${songs.join(".")}`;
const many = (from, to) =>
  Array.from({ length: to - from + 1 }, (_, i) => `s${from + i}`);

// The songs as a link on the page asks for them, once both lists show them.
// Each address is a new one, which the page script puts in the address bar
// as it draws the answer, so a page whose songs are the same is waited for
// as well.
let asked = 0;
const listed = async (songs) => {
  const href = `${at(songs)}&asked=${++asked}`;
  await page.evaluate((href) => {
    window.changes = { placed: 0, keyed: 0 };
    const a = document.createElement("a");
    a.href = href;
    document.documentElement.append(a);
    a.click();
    a.remove();
  }, href);
  await page.waitForFunction((href) => location.href === href, href);
  await page.waitForFunction((want) => ["placed", "keyed"].every((l) =>
    [...document.querySelectorAll(`.${l} > li > span`)]
      .map((s) => s.textContent).join(".") === want),
  songs.join("."), { timeout: 5000 });
};

const opened = async (songs) => {
  await page.goto(at(songs));
  await page.waitForSelector("html.senro-ready .keyed > li");
  await page.evaluate(() => {
    window.changes = { placed: 0, keyed: 0 };
    const seen = (list, r) => {
      const nodes = r.addedNodes.length + r.removedNodes.length;
      window.changes[list] += r.type === "childList" ? nodes : 1;
    };
    for (const list of ["placed", "keyed"]) {
      new MutationObserver((rs) => rs.forEach((r) => seen(list, r))).observe(
        document.querySelector(`.${list}`),
        { attributes: true, characterData: true, childList: true, subtree: true });
    }
  });
};

const twenty = many(1, 20);
const changed = async (step, songs) => {
  await opened(twenty);
  await listed(songs);
  const n = await page.evaluate(() => window.changes);
  console.log(`${step}: ${n.placed} by place, ${n.keyed} by key`);
};

await changed("the same songs", twenty);
await changed("one added at the top", ["s0", ...twenty]);
await changed("one added at the end", [...twenty, "s21"]);
await changed("the first taken away", many(2, 20));
await changed("the last moved to the top", ["s20", ...many(1, 19)]);
await changed("the first moved to the end", [...many(2, 20), "s1"]);
await changed("the third and the ninth exchanged",
  ["s1", "s2", "s9", ...many(4, 8), "s3", ...many(10, 20)]);
await changed("the order reversed", [...twenty].reverse());
await changed("no song kept", many(31, 50));
await changed("one song twice", ["s1", "s1", ...many(2, 20)]);

// The second song is clicked twice and its field typed in, and then a song
// is added above it. Its count and what was typed are the song's own. The
// last pass is a browser with no `moveBefore`, as Safari is.
const without = "keyed without moveBefore";
for (const pass of ["placed", "keyed", without]) {
  const list = pass.split(" ")[0];
  if (pass === without) {
    await page.addInitScript(() => { delete Element.prototype.moveBefore; });
  }
  await opened(["s1", "s2", "s3"]);
  const row = `.${list} > li:nth-child(2)`;
  for (const n of ["1", "2"]) {
    await page.click(`${row} .more`);
    await page.waitForFunction(([r, n]) =>
      document.querySelector(`${r} .more`).textContent === n, [row, n]);
  }
  await page.click(`${row} input`);
  await page.keyboard.type("loud");
  await page.evaluate(() => document.activeElement.setSelectionRange(1, 3));
  const told = async (step) => {
    const said = await page.evaluate((list) => {
      const name = (n) => n.closest("li").querySelector("span").textContent;
      const at = document.activeElement;
      const counted = [...document.querySelectorAll(`.${list} .more`)]
        .find((b) => b.textContent === "2");
      const picked = at.value === undefined ? ""
        : at.value.slice(at.selectionStart, at.selectionEnd);
      return `counted twice ${counted ? name(counted) : "nothing"}, ` +
        `typing in ${at.closest("li") ? name(at) : "nothing"}, ` +
        `"${at.value}" with "${picked}" picked`;
    }, list);
    console.log(`${pass}, ${step}: ${said}`);
  };
  await listed(["s0", "s1", "s2", "s3"]);
  await told("one added above");
  await listed(["s2", "s0", "s1", "s3"]);
  await told("then moved to the top");
  // A row a visit brought keeps its clicks as one that was there does.
  await listed(["s2", "s0", "s1", "s3", "s4"]);
  const last = `.${list} > li:nth-child(5)`;
  await page.click(`${last} .more`);
  await page.waitForFunction((r) =>
    document.querySelector(`${r} .more`).textContent === "1", last);
  await listed(["s2", "s0", "s3", "s1", "s4"]);
  console.log(`${pass}, s4 brought by a visit and clicked: ` +
    `${await page.textContent(`${last} .more`)}`);
}
await browser.close();
