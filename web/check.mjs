// check.mjs: open the examples in headless Chromium and use them a little.
//
//   node web/check.mjs DIRECTORY FILE     which "just test-web" does, with all it needs
//
// FILE is the same page in one file.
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
let page = await browser.newPage({ viewport: { width: 960, height: 800 } });
let failed = 0;
const check = (what, right, got = "") => {
  console.log((right ? "ok    " : "FAILED ") + what + (right ? "" : ": " + got));
  if (!right) failed++;
};
const evaluate = (lisp) => page.evaluate((text) => window.raclette.evaluate(text), lisp);
const message = () => page.evaluate(() => (document.querySelector("#message").hidden ? "" : document.querySelector("#message").textContent));

// The events of all frames from now on are kept, for HAPPENED to tell of.
const watch = () => evaluate(`(progn (defparameter cl-user::*seen* '())
  (let ((step *web-step*))
    (setf *web-step* (lambda () (prog1 (funcall step) (setf cl-user::*seen* (append cl-user::*seen* (input-events (win-input *open*)))))))))`);
const happened = () =>
  evaluate("(mapcar (lambda (event) (subseq event 0 2)) (remove :mouse-move cl-user::*seen* :key #'first))");
const held = "(input-buttons-down (win-input *open*))";

// How many pixels of the page are not as the one in its corner.
async function lit() {
  const picture = (await page.screenshot()).toString("base64");
  return page.evaluate(async (picture) => {
    const image = new Image();
    image.src = "data:image/png;base64," + picture;
    await image.decode();
    const canvas = Object.assign(document.createElement("canvas"), { width: image.width, height: image.height });
    const context = canvas.getContext("2d");
    context.drawImage(image, 0, 0);
    const pixels = context.getImageData(0, 0, image.width, image.height).data;
    let count = 0;
    for (let i = 0; i < pixels.length; i += 4)
      if (pixels[i] !== pixels[0] || pixels[i + 1] !== pixels[1] || pixels[i + 2] !== pixels[2]) count++;
    return count;
  }, picture);
}

async function openExample(name) {
  await page.goto(`http://127.0.0.1:${server.address().port}/?example=${name}`);
  await page.waitForFunction(() => window.raclette || document.querySelector("#message").textContent !== "Loading…");
  await page.waitForTimeout(500);
}

for (const name of ["hello", "shapes", "bricks", "paint", "space", "shader", "widgets", "tasks", "page", "sounds", "signals"]) {
  await openExample(name);
  // A machine that is busy with other checks may need more than that for a few frames.
  await page.waitForFunction(() => !window.raclette || window.raclette.times.frames > 3, null, { timeout: 20000 }).catch(() => {});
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
await page.mouse.click(300, 300);
await evaluate(`(progn (defvar cl-user::*blocks* 0)
  (play-sound (make-sound-stream (lambda () (incf cl-user::*blocks*) (make-array 512 :initial-element 0.01)) :rate 22050)))`);
await watch();
await page.evaluate(() => {
  const canvas = document.querySelector("canvas");
  window.raclette.key("left", true);
  for (const type of ["keydown", "keyup"])
    canvas.dispatchEvent(new KeyboardEvent(type, { key: type === "keydown" ? "Ø" : "ø", code: "Semicolon", bubbles: true }));
  canvas.dispatchEvent(new PointerEvent("pointermove",
                                        { pointerType: "touch", isPrimary: true, clientX: 50, clientY: 90, bubbles: true }));
});
await page.waitForTimeout(1000);
const blocks = Number(await evaluate("cl-user::*blocks*"));
check("a stream is played as fast as it is heard", blocks > 25 && blocks < 80, blocks);
const seen = await happened();
check("keys come from the page, and by what is printed on them",
      seen.includes("(:KEY-DOWN :LEFT)") && seen.includes("(:KEY-DOWN :Ø)") && seen.includes("(:KEY-UP :Ø)"), seen);
const kind = await evaluate("(input-pointer (win-input *open*))");
check("a finger is not a mouse", kind === ":TOUCH", kind);

// A browser says pointerdown only for the first of two buttons, and pointerup only for the last.
await page.mouse.move(200, 200);
for (const [button, down] of [["left", true], ["right", true], ["left", false], ["right", false]]) {
  await (down ? page.mouse.down({ button }) : page.mouse.up({ button }));
  await page.waitForTimeout(100);
}
const pressed = (await happened()).replace(/\s+/g, " ");
check("a second button is heard of while the first is down",
      /MOUSE-DOWN :LEFT.*MOUSE-DOWN :RIGHT.*MOUSE-UP :LEFT.*MOUSE-UP :RIGHT/.test(pressed) && (await evaluate(held)) === "NIL",
      pressed);

const error = await evaluate("(car 1)");
check("an error is a condition, not a crash", error.startsWith("error:"), error);
const marked = await evaluate(`(let* ((id (raclette.ui::make-id (make-hash-table))) (inside (raclette.ui::make-id "a" id)))
  (list (typep id 'fixnum) (minusp id) (typep inside 'fixnum) (minusp inside) (/= id inside)
        (= inside (- (logand inside raclette.ui::+id-mask+) raclette.ui::+id-mask+ 1))))`);
check("the id of an object is below zero, and so are those inside it", marked === "(T T T T T T)", marked);

// Either of the two stacks may run out first: see "A page has two stacks" in design.md.
const depth = "(list (si::bds-top) (si::frs-top) (si::ihs-top))";
const shallow = await evaluate(depth);
const deep = await evaluate("(labels ((f (n) (1+ (f (1+ n))))) (f 0))").catch((error) => String(error));
const then = await evaluate(depth);
check("endless recursion is a condition or an exception, and leaves nothing behind",
      (deep.startsWith("error: C-STACK overflow") || deep.includes("call stack size")) && then === shallow,
      [deep, shallow, then].join(" "));
const id = await evaluate(`(let ((id (raclette.ui::make-id "pane" 12345)))
  (list raclette.ui::+id-mask+ (typep id 'fixnum) (<= 0 id raclette.ui::+id-mask+)))`);
check("an id is as large as a fixnum of the page", id === "(536870911 T T)", id);await evaluate("(raclette:call-in-window #'raclette:close-window)");
await page.waitForTimeout(300);
check("the window closes", (await message()) === "The window was closed.", await message());

// Fingers, on a screen that has them.
await page.close();
page = await browser.newPage({ viewport: { width: 960, height: 800 }, hasTouch: true });
await openExample("paint");
await watch();
const screen = await page.context().newCDPSession(page);
const touch = async (type, ...points) => {
  await screen.send("Input.dispatchTouchEvent", { type, touchPoints: points.map(([x, y], id) => ({ x, y, id })) });
  await page.waitForTimeout(150);
};
const fingers = "(list (length (input-fingers (win-input *open*))) (round (input-mouse-x (win-input *open*))))";
await touch("touchStart", [200, 300]);
const one = await evaluate(`(list ${fingers} ${held} (input-pointer (win-input *open*)))`);
await touch("touchStart", [200, 300], [400, 300]);
await touch("touchMove", [200, 300], [500, 300]);
const two = await evaluate(`(list ${fingers} ${held})`);
const pinched = Number(await evaluate("(reduce #'+ (remove :wheel cl-user::*seen* :key #'first :test-not #'eq) :key #'third)"));
await touch("touchEnd");
const none = await evaluate(`(list ${fingers} ${held})`);
check("the first finger is the mouse, and the second is only a finger",
      one === "((1 200) (:LEFT) :TOUCH)" && two === "((2 200) (:LEFT))" && none.startsWith("((0 ") && none.endsWith("NIL)"),
      [one, two, none].join(" "));
check("two fingers that go apart turn the wheel", pinched > 2.5 && pinched < 3.3, pinched);

// The browser takes the graphics card away, and gives it back.
await openExample("widgets");
const drawn = await lit();
const frames = await page.evaluate(() => {
  window.card = document.querySelector("canvas").getContext("webgl2").getExtension("WEBGL_lose_context");
  window.card.loseContext();
  return window.raclette.times.frames;
});
await page.waitForTimeout(300);
const back = await page.evaluate(() => { try { window.card.restoreContext(); return ""; } catch (error) { return String(error); } });
await page.waitForTimeout(800);
const again = await lit(), later = await page.evaluate(() => window.raclette.times.frames);
check("a graphics card that was lost is drawn on again",
      back === "" && (await message()) === "" && later > frames + 3 && drawn > 10000 && Math.abs(again - drawn) < drawn / 50,
      [back, await message(), frames, later, drawn, again].join(" "));

await page.goto("file://" + process.argv[3] + "/index.html");
await page.waitForFunction(() => window.raclette || document.querySelector("#message").textContent !== "Loading…");
await page.waitForTimeout(500);
const alone = await page.evaluate(() => window.raclette?.times.frames ?? 0);
check("a page in one file opens from the disk", alone > 3 && (await message()) === "", alone + (await message()));

await browser.close();
server.close();
process.exit(failed ? 1 : 0);
