// check.mjs: open the examples in headless Chromium and use them a little.
//
//   node web/check.mjs DIRECTORY         which "just test-web" does, with all it needs
import { createRequire } from "node:module";
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { join, extname } from "node:path";
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT_MODULE ?? "playwright");

const directory = process.argv[2];
const types = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm" };
const server = createServer((request, response) => {
  const path = new URL(request.url, "http://x").pathname;
  try {
    const body = readFileSync(join(directory, path === "/" ? "index.html" : path));
    response.writeHead(200, { "content-type": types[extname(path)] ?? "text/html" });
    response.end(body);
  } catch { response.writeHead(404); response.end(); }
});
await new Promise((done) => server.listen(0, "127.0.0.1", done));

// Mesa draws, on the processor: see the check "web" in flake.nix.
const browser = await chromium.launch({ args: ["--use-gl=angle", "--use-angle=gl-egl", "--ignore-gpu-blocklist"] });
const page = await browser.newPage({ viewport: { width: 960, height: 800 } });
let failed = 0;
const check = (what, right, got = "") => {
  console.log((right ? "ok    " : "FAILED ") + what + (right ? "" : ": " + got));
  if (!right) failed++;
};
const evaluate = (lisp) => page.evaluate((text) => window.raclette.evaluate(text), lisp);
const message = () => page.evaluate(() => (document.querySelector("#message").hidden ? "" : document.querySelector("#message").textContent));

async function openExample(name) {
  await page.goto(`http://127.0.0.1:${server.address().port}/?example=${name}`);
  await page.waitForFunction(() => window.raclette || document.querySelector("#message").textContent !== "Loading…");
  await page.waitForTimeout(500);
}

for (const name of ["hello", "shapes", "bricks", "paint", "space", "shader", "widgets", "tasks", "page", "sounds", "signals"]) {
  await openExample(name);
  const times = await page.evaluate(() => window.raclette.times);
  const said = await message();
  check(`${name} draws, ${(times.total / times.frames).toFixed(1)} ms a frame`, said === "" && times.frames > 3, said);
}

await openExample("bricks");
await page.keyboard.press("Space");
await page.waitForTimeout(300);
const state = await evaluate("(raclette-examples.bricks::game-state raclette-examples.bricks::*game*)");
check("a key begins the game", state === ":PLAYING", state);

await openExample("tasks");
await page.mouse.click(400, 773);
await page.keyboard.type("Milk", { delay: 20 });
await page.evaluate(() => {
  for (const key of " æøå") document.querySelector("canvas").dispatchEvent(new KeyboardEvent("keydown", { key, code: "", bubbles: true }));
});
await page.waitForTimeout(200);         // else Ctrl is down in the frame that gets the letters
await page.keyboard.down("Control");
await page.evaluate(() => {
  const data = new DataTransfer();
  data.setData("text/plain", ' "pasted" 日');
  document.querySelector("canvas").dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true }));
});
await page.waitForTimeout(100);
await page.keyboard.up("Control");
await page.keyboard.press("Enter");
await page.waitForTimeout(200);
const last = "(raclette-examples.tasks::task-title (car (last raclette-examples.tasks::*tasks*)))";
const typed = await evaluate(last);
check("text is typed and pasted", typed === '"Milk æøå \\"pasted\\" 日"', typed);

await evaluate("(raclette-examples.tasks::save-tasks)");
await page.waitForTimeout(800);
await openExample("tasks");
const kept = await evaluate(`(progn (raclette-examples.tasks::load-tasks) ${last})`);
check("what is saved is there the next time", kept === typed, kept);

await openExample("hello");
const error = await evaluate("(car 1)");
check("an error is a condition, not a crash", error.startsWith("error:"), error);
await evaluate("(raclette:call-in-window #'raclette:close-window)");
await page.waitForTimeout(300);
check("the window closes", (await message()) === "The window was closed.", await message());

await browser.close();
server.close();
process.exit(failed ? 1 : 0);
