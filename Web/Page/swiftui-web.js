// Runs an app made with `WebApp` in an element of the page: its files where it reads them, its
// frames shown, and the page's fingers and keys given to it. No dependencies: the page gives it
// JavaScriptKit's `instantiate` and @bjorn3/browser_wasi_shim.

/**
 * @param {object} options
 * @param {HTMLElement} options.element Where the screen goes. It's given the screen's size. The page may
 *   scale it (`transform: scale()`).
 * @param {Function} options.instantiate From the bundle JavaScriptKit's plugin writes.
 * @param {string | URL} options.wasm The program.
 * @param {object} options.wasi The module of @bjorn3/browser_wasi_shim.
 * @param {Record<string, string | URL>} [options.files] What the app reads: its path, and where to fetch it.
 * @param {{ folder: string, prefix: string }} [options.keep] A folder of the app's whose .json files stay in
 *   this browser between visits, and what their names start with in `localStorage`.
 * @param {Record<string, HTMLElement>} [options.holes] What shows through the app's holes, by their names.
 * @param {(name: string, shown: boolean) => void} [options.onHole] A hole came, or went.
 */
export async function run({ element, instantiate, wasm, wasi, files = {}, keep, holes = {}, onHole }) {
  const { WASI, File, OpenFile, ConsoleStdout, PreopenDirectory, Directory } = wasi;
  const layer = () => Object.assign(document.createElement("div"), { style: "position: absolute; inset: 0; pointer-events: none" });
  const under = layer(), over = layer();
  Object.assign(element.style, { position: "relative", overflow: "hidden", touchAction: "none", userSelect: "none" });
  // Where a place of the page's is on the screen, in the screen's points: the page may have scaled it.
  const onScreen = (x, y) => {
    const box = element.getBoundingClientRect(), scale = box.width / element.offsetWidth;
    return [(x - box.left) / scale, (y - box.top) / scale];
  };
  element.prepend(under);
  element.append(over);
  for (const box of Object.values(holes)) Object.assign(box.style, { position: "absolute", inset: "0", visibility: "hidden", overflow: "hidden", isolation: "isolate" });
  // Only what's painted takes a finger: the rest of the screen is the hole's.
  const paint = document.createElement("style");
  paint.textContent = ".swiftui-web svg * { pointer-events: visiblePainted }";
  document.head.append(paint);
  over.className = "swiftui-web";

  // What's drawn before a hole goes under what shows through it, what's after, over it. A page that
  // isn't picked draws nothing, so there's one hole at most.
  let showing;
  function show(svg) {
    over.innerHTML = svg;
    const hole = over.querySelector("[data-hole]"), name = hole?.dataset.hole;
    if (hole && holes[name]) {
      const at = hole.getBoundingClientRect(), [left, top] = onScreen(at.left, at.top), [right, bottom] = onScreen(at.right, at.bottom);
      Object.assign(holes[name].style, { left: `${left}px`, top: `${top}px`, width: `${right - left}px`, height: `${bottom - top}px` });
    }
    if (name !== showing) {
      if (holes[showing]) holes[showing].style.visibility = "hidden";
      if (holes[name]) holes[name].style.visibility = "visible";
      if (showing) onHole?.(showing, false);
      if (name) onHole?.(name, true);
      showing = name;
    }
    under.innerHTML = hole ? svg : "";
    if (!hole) return;
    for (const drawn of over.querySelectorAll("svg > :not(defs), svg > :not(defs) *")) {
      if (drawn === hole) break;
      if (!drawn.contains(hole)) drawn.style.display = "none";
    }
  }

  function listen(screen) {
    const fingers = new Map();
    const at = (event) => onScreen(event.clientX, event.clientY);
    element.addEventListener("pointerdown", (event) => {
      if (Object.values(holes).some((box) => box.contains(event.target))) return;
      event.preventDefault();
      element.setPointerCapture(event.pointerId);
      const finger = screen.down(...at(event));
      if (finger !== null) fingers.set(event.pointerId, finger);
    });
    element.addEventListener("pointermove", (event) => {
      if (fingers.has(event.pointerId)) screen.move(fingers.get(event.pointerId), ...at(event));
    });
    for (const kind of ["pointerup", "pointercancel"]) element.addEventListener(kind, (event) => {
      if (fingers.has(event.pointerId)) screen.up(fingers.get(event.pointerId), ...at(event));
      fingers.delete(event.pointerId);
    });
    addEventListener("keydown", (event) => {
      if (!screen.writing() || event.metaKey || event.ctrlKey) return;
      const key = event.key === "Enter" ? "\n" : event.key;
      if (key.length > 1 && key !== "Backspace") return;
      event.preventDefault();
      screen.key(key);
    });
  }

  const root = new Directory(new Map([["tmp", new Directory(new Map())]]));
  // The folder at `path`, made if it isn't there.
  const folder = (path) => path.split("/").filter(Boolean).reduce((parent, name) => {
    if (!parent.contents.has(name)) parent.contents.set(name, new Directory(new Map()));
    return parent.contents.get(name);
  }, root);
  await Promise.all(Object.entries(files).map(async ([path, from]) => {
    const answer = await fetch(from);
    if (!answer.ok) throw new Error(`${from}: ${answer.status}`);
    const names = path.split("/"), name = names.pop();
    folder(names.join("/")).contents.set(name, new File(new Uint8Array(await answer.arrayBuffer())));
  }));
  if (keep) {
    const { contents } = folder(keep.folder);
    for (const key of Object.keys(localStorage)) {
      if (key.startsWith(keep.prefix)) contents.set(key.slice(keep.prefix.length), new File(new TextEncoder().encode(localStorage[key])));
    }
    const save = () => {
      for (const [name, file] of contents) {
        if (!name.endsWith(".json")) continue;
        const now = new TextDecoder().decode(file.data);
        if (localStorage[keep.prefix + name] !== now) localStorage[keep.prefix + name] = now;
      }
    };
    setInterval(save, 2000);
    addEventListener("pagehide", save);
  }

  // The engine says each thing it lacks every time it's asked for it: once is enough.
  const said = new Set();
  const warn = (line) => {
    const what = line.replace(/^\S+T\S+ /, "");
    if (said.has(what)) return;
    said.add(what);
    if (/OpenSwiftUIProject|incrematic\.compute|<<< invalid type >>>/.test(what)) console.debug(what);
    else console.warn(what);
  };

  let ready;
  const screenReady = new Promise((resolve) => (ready = resolve));
  globalThis.swiftUIWebReady = ready;
  const system = new WASI(["app"], ["TMPDIR=/tmp"], [
    new OpenFile(new File([])),
    ConsoleStdout.lineBuffered((line) => console.log(line)),
    ConsoleStdout.lineBuffered(warn),
    new PreopenDirectory("/", root.contents),
  ], { debug: false });
  await instantiate({ module: fetch(wasm), wasi: Object.assign(system, { setInstance(instance) { system.inst = instance; } }) });

  const screen = await screenReady;
  Object.assign(element.style, { width: `${screen.width}px`, height: `${screen.height}px` });
  listen(screen);
  const stats = { frames: 0, drawn: 0, worst: 0, total: 0 };
  let last = performance.now();
  (function frame(now) {
    const began = performance.now();
    const svg = screen.refresh(Math.max(0, Math.min((now - last) / 1000, 0.1)));
    last = now;
    if (svg !== null) {
      show(svg);
      stats.drawn++;
    }
    const took = performance.now() - began;
    stats.frames++;
    stats.total += took;
    stats.worst = Math.max(stats.worst, took);
    requestAnimationFrame(frame);
  })(last);
  return { screen, stats };
}
