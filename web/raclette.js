// raclette.js: the page's side of raclette. It gives Lisp a canvas, events,
// the clipboard and sound, and calls it once for each frame of the screen.
//
//   import create from "./examples.js";       // what Emscripten made
//   import { open } from "./raclette.js";
//   await open(create, canvas, "MY-APP:MAIN", { onerror: (text) => ... });
//
// open gives back { module, times, evaluate, key }: key(name, down) presses and lets go of a key, for
// buttons in the page. The option files, as in { "/level.txt": text }, are there for the program to read.
//
// The canvas must have the id "raclette". It takes the size of the element it
// is in, or if the window is not resizable, the size the program asks for.

const signs = {
  "-": "minus", "=": "equals", "[": "left-bracket", "]": "right-bracket", "\\": "backslash", ";": "semicolon",
  "'": "apostrophe", "`": "grave", ",": "comma", ".": "period", "/": "slash", " ": "space",
};

const places = {
  Enter: "return", Escape: "escape", Backspace: "backspace", Tab: "tab", Space: "space", Minus: "minus",
  Equal: "equals", BracketLeft: "left-bracket", BracketRight: "right-bracket", Backslash: "backslash",
  Semicolon: "semicolon", Quote: "apostrophe", Backquote: "grave", Comma: "comma", Period: "period", Slash: "slash",
  CapsLock: "caps-lock", PrintScreen: "print-screen", ScrollLock: "scroll-lock", Pause: "pause", Insert: "insert",
  Home: "home", PageUp: "page-up", Delete: "delete", End: "end", PageDown: "page-down", ArrowRight: "right",
  ArrowLeft: "left", ArrowDown: "down", ArrowUp: "up", NumLock: "num-lock", NumpadDivide: "keypad-divide",
  NumpadMultiply: "keypad-multiply", NumpadSubtract: "keypad-minus", NumpadAdd: "keypad-plus",
  NumpadEnter: "keypad-enter", NumpadDecimal: "keypad-period", IntlBackslash: "less", ContextMenu: "menu",
  ControlLeft: "left-ctrl", ShiftLeft: "left-shift", AltLeft: "left-alt", MetaLeft: "left-super",
  ControlRight: "right-ctrl", ShiftRight: "right-shift", AltRight: "right-alt", MetaRight: "right-super",
};

const cursors = {
  default: "default", text: "text", wait: "wait", crosshair: "crosshair", pointer: "pointer", move: "move",
  "not-allowed": "not-allowed", "resize-x": "ew-resize", "resize-y": "ns-resize", "resize-nwse": "nwse-resize",
  "resize-nesw": "nesw-resize", none: "none",
};

const padButtons = ["south", "east", "west", "north", "left-shoulder", "right-shoulder", null, null, "back", "start",
  "left-stick", "right-stick", "up", "down", "left", "right", "guide"];
const padAxes = ["left-x", "left-y", "right-x", "right-y"];

// As KEY-NAME in sdl.lisp: letters, digits and signs by what is printed on the key, others by where they are.
function keyName(event) {
  const key = event.key;
  if (!event.code.startsWith("Numpad")) {
    if (/^[a-z0-9]$/i.test(key)) return key.toLowerCase();
    // Letters such as ø, but not on the row of digits, nor those that AltGr makes.
    if (/^\p{Script=Latin}$/u.test(key) && key.codePointAt(0) < 0x250 && !event.code.startsWith("Digit") &&
        !event.getModifierState("AltGraph")) return key.toLowerCase();
    if (signs[key]) return signs[key];
  }
  const code = event.code;
  if (/^(Key.|Digit.)$/.test(code)) return code.slice(-1).toLowerCase();
  if (/^Numpad\d$/.test(code)) return "keypad-" + code.slice(-1);
  if (/^F\d+$/.test(code)) return code.toLowerCase();
  return places[code];
}

const lispString = (text) => '"' + text.replace(/["\\]/g, "\\$&") + '"';
const number = (x) => (Number.isInteger(x) ? String(x) : x.toFixed(4)); // never 1e-7, which is read otherwise

export async function open(create, canvas, main,
                           { onerror = console.error, onclose = () => {}, files = {}, options = {} } = {}) {
  let events = [], running = false, size = null, density = 0, result = null, resizable = true;
  let audio = null, playedTo = 0;
  const pads = new Map();
  const abort = new AbortController();
  const tell = (...event) => events.push("(" + event.join(" ") + ")");
  const listen = (target, name, handler, more = {}) =>
    target.addEventListener(name, handler, { signal: abort.signal, ...more });

  const page = {
    open(title, width, height, stretch) {
      document.title = title;
      resizable = stretch;
      size = { width, height };
      running = true;
      measure(true);
    },
    close() { running = false; abort.abort(); audio?.close(); onclose(); },
    set(what, value) {
      switch (what) {
        case "title": document.title = value; break;
        case "cursor": canvas.style.cursor = cursors[value] ?? "default"; break;
        case "clipboard": navigator.clipboard?.writeText(value).catch(() => {}); break;
        case "fullscreen":
          if (value) canvas.requestFullscreen?.().catch(() => {}); else document.exitFullscreen?.().catch(() => {});
          break;
        case "mouse-captured": if (value) canvas.requestPointerLock?.(); else document.exitPointerLock?.(); break;
        case "error": running = false; onerror(value); break;
        case "result": result = value; break;
      }
    },
    // A browser gives no sound before the first click or key. Until then there is
    // no device, as far as Lisp can tell, and sounds end unheard.
    soundQueued() {
      if (!audio || audio.state !== "running") return -1;
      return Math.max(0, Math.round((playedTo - audio.currentTime) * 48000));
    },
    queueSound(samples) {
      const count = samples.length / 2, buffer = audio.createBuffer(2, count, 48000);
      for (let side = 0; side < 2; side++) {
        const to = buffer.getChannelData(side);
        for (let i = 0; i < count; i++) to[i] = samples[2 * i + side];
      }
      const source = audio.createBufferSource();
      source.buffer = buffer;
      source.connect(audio.destination);
      playedTo = Math.max(playedTo, audio.currentTime);
      source.start(playedTo);
      playedTo += count / 48000;
    },
  };

  function measure(always) {
    const now = window.devicePixelRatio || 1;
    const box = resizable || document.fullscreenElement === canvas ? canvas.parentElement.getBoundingClientRect() : size;
    const width = Math.max(1, Math.floor(box.width)), height = Math.max(1, Math.floor(box.height));
    if (!always && width === size.width && height === size.height && now === density) return;
    size = resizable ? { width, height } : size;
    density = now;
    canvas.style.width = width + "px";
    canvas.style.height = height + "px";
    canvas.width = Math.round(width * density);
    canvas.height = Math.round(height * density);
    tell(":canvas", canvas.width, canvas.height);
    tell(":resize", width, height, number(density));
  }

  function wakeSound() {
    audio ??= new AudioContext({ sampleRate: 48000 });
    if (audio.state === "suspended") audio.resume();
  }

  const at = (event) => {
    const box = canvas.getBoundingClientRect();
    return [event.clientX - box.left, event.clientY - box.top];
  };
  const pointer = (event) => ":" + (event.pointerType || "mouse"); // mouse, pen or touch
  const moved = (event) =>
    tell(":mouse-move", ...[...at(event), event.movementX || 0, event.movementY || 0].map(number), pointer(event));

  // A browser says pointerdown for the first button and pointerup for the last. What happens to the
  // others between the two comes as a pointermove, so every event is asked which buttons are down.
  const masks = { left: 1, right: 2, middle: 4, back: 8, forward: 16 };
  let down = 0;
  function pressed(event) {
    for (const [name, mask] of Object.entries(masks)) {
      if (event.buttons & mask & ~down)
        tell(":mouse-down", ":" + name, Math.max(1, clicks(event)), pointer(event), ...at(event).map(number));
      if (down & mask & ~event.buttons) tell(":mouse-up", ":" + name);
    }
    down = event.buttons;
  }

  // The first finger is the mouse too, as with SDL; the others are only fingers. Two that
  // come nearer or go apart turn the wheel, by as much as a notch of it for 15 %.
  const fingers = new Map();
  const apart = () => {
    const [[ax, ay], [bx, by]] = [...fingers.values()];
    return Math.max(1, Math.hypot(ax - bx, ay - by));
  };
  function finger(event) {
    const id = event.pointerId, known = fingers.has(id);
    if (event.type === "pointerup" || event.type === "pointercancel") {
      if (fingers.delete(id)) tell(":finger-up", id);
    } else if (known || event.type === "pointerdown") {
      const before = known && fingers.size === 2 ? apart() : 0;
      fingers.set(id, at(event));
      tell(known ? ":finger-move" : ":finger-down", id, ...at(event).map(number));
      if (before) tell(":wheel", 0, number(Math.log(apart() / before) / Math.log(1.15)));
    }
  }
  function pointed(event) {
    if (event.pointerType === "touch") finger(event);
    if (event.pointerType === "touch" && !event.isPrimary) return;
    moved(event);
    pressed(event);
  }

  // Anything in the page that is pressed will do, not only the canvas.
  for (const name of ["pointerdown", "keydown"]) listen(window, name, wakeSound, { capture: true });

  listen(canvas, "pointerdown", (event) => {
    canvas.focus();
    canvas.setPointerCapture(event.pointerId);
    event.preventDefault();
  });
  for (const name of ["pointerdown", "pointermove", "pointerup", "pointercancel"]) listen(canvas, name, pointed);

  // The browser may take the graphics card away, and gives it back only to a page that asked to have it
  // back. Nothing is drawn between the two, and then all that was on the card is made again.
  let lost = false;
  listen(canvas, "webglcontextlost", (event) => { lost = true; event.preventDefault(); });
  listen(canvas, "webglcontextrestored", () => { lost = false; tell(":card-lost"); });
  listen(canvas, "contextmenu", (event) => event.preventDefault());
  listen(canvas, "wheel", (event) => {
    const step = event.deltaMode === WheelEvent.DOM_DELTA_PIXEL ? 100 : 3;
    tell(":wheel", number(event.deltaX / step), number(-event.deltaY / step));
    event.preventDefault();
  }, { passive: false });

  // A pointerdown does not say whether it is the second click of two.
  let lastClick = { time: -1000, x: 0, y: 0, button: -1, count: 0 };
  function clicks(event) {
    const near = Math.hypot(event.clientX - lastClick.x, event.clientY - lastClick.y) < 5;
    const again = near && event.button === lastClick.button && event.timeStamp - lastClick.time < 500;
    lastClick = { time: event.timeStamp, x: event.clientX, y: event.clientY, button: event.button,
                  count: again ? lastClick.count + 1 : 1 };
    return lastClick.count;
  }

  // The name a key went down with, so that it comes up with the same: Shift may have changed it.
  const held = new Map();
  listen(canvas, "keydown", (event) => {
    const command = event.ctrlKey || event.metaKey, key = keyName(event);
    if (event.isComposing) return;
    // The paste event has the text; the key follows it there.
    if (command && key === "v") return;
    if (key) {
      if (!event.repeat) held.set(event.code, key);
      tell(":key-down", ":" + key, ...(event.repeat ? ["t"] : []));
    }
    const typed = [...event.key].length === 1 && (!command || event.getModifierState("AltGraph"));
    if (typed) tell(":text", lispString(event.key));
    // What belongs to the browser: reload, close, new tab, its tools.
    if (!(/^f\d+$/.test(key) || (command && ["r", "t", "w", "n", "l"].includes(key)) || (command && event.shiftKey)))
      event.preventDefault();
  });
  listen(canvas, "keyup", (event) => {
    const key = held.get(event.code) ?? keyName(event);
    held.delete(event.code);
    if (key) tell(":key-up", ":" + key);
  });
  listen(document, "paste", (event) => {
    if (document.activeElement !== canvas) return;
    tell(":clipboard", lispString(event.clipboardData.getData("text/plain")));
    tell(":key-down", ":v");
    tell(":key-up", ":v");
    event.preventDefault();
  });
  listen(canvas, "focus", () => tell(":focus"));
  listen(canvas, "blur", () => tell(":focus-lost"));

  function readPads() {
    for (const pad of navigator.getGamepads?.() ?? []) {
      if (!pad || pad.mapping !== "standard") continue;
      let before = pads.get(pad.index);
      if (!before) {
        pads.set(pad.index, (before = { buttons: [], axes: [] }));
        tell(":gamepad-added", pad.index);
      }
      pad.buttons.forEach(({ pressed }, i) => {
        if (padButtons[i] && !!before.buttons[i] !== pressed)
          tell(pressed ? ":gamepad-down" : ":gamepad-up", pad.index, ":" + padButtons[i]);
        before.buttons[i] = pressed;
      });
      const axes = [...pad.axes.slice(0, 4), pad.buttons[6]?.value ?? 0, pad.buttons[7]?.value ?? 0];
      axes.forEach((value, i) => {
        if (before.axes[i] !== value && (before.axes[i] !== undefined || value !== 0))
          tell(":gamepad-axis", pad.index, ":" + [...padAxes, "left-trigger", "right-trigger"][i], number(value));
        before.axes[i] = value;
      });
    }
  }
  listen(window, "gamepaddisconnected", ({ gamepad }) => {
    if (pads.delete(gamepad.index)) tell(":gamepad-removed", gamepad.index);
  });

  const module = await create({ page, ...options });
  // What a program writes in /data, the browser keeps until the next time.
  module.FS.mkdir("/data");
  module.FS.mount(module.IDBFS, { autoPersist: true }, "/data");
  await new Promise((done) => module.FS.syncfs(true, (error) => { if (error) console.warn(error); done(); }));

  for (const [path, content] of Object.entries(files)) {
    module.FS.mkdirTree(path.slice(0, path.lastIndexOf("/")) || "/");
    module.FS.writeFile(path, content);
  }

  function send(call, text) {
    const codes = Uint32Array.from(text, (char) => char.codePointAt(0));
    const place = module._malloc(4 * codes.length + 4);
    module.HEAPU32.set(codes, place >> 2);
    const top = module.stackSave();
    try {
      return call(place, codes.length);
    } catch (error) {                   // not a Lisp error: the browser's own stack ran out, perhaps
      module.stackRestore(top);
      module._raclette_recover();
      throw error;
    } finally { module._free(place); }
  }

  const times = { frames: 0, total: 0, worst: 0 };
  function frame() {
    if (!running) return;
    if (lost) return requestAnimationFrame(frame);
    measure(false);
    readPads();
    const before = performance.now();
    try {
      send(module._raclette_step, events.splice(0).join(""));
    } catch (error) {                   // not a Lisp error: those come to page.set
      running = false;
      onerror(String(error));
    }
    const took = performance.now() - before;
    times.frames++; times.total += took; times.worst = Math.max(times.worst, took);
    requestAnimationFrame(frame);
  }

  canvas.tabIndex = 0;
  canvas.style.touchAction = "none";
  canvas.style.outline = "none";
  send(module._raclette_start, main);
  if (running) { canvas.focus(); requestAnimationFrame(frame); }

  return {
    module, times,
    evaluate(text) { send(module._raclette_evaluate, text); return result; },
    key(name, down) { tell(down ? ":key-down" : ":key-up", ":" + name); },
  };
}
