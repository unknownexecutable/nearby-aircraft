// What widget.js expects from the app around it: a canvas that records, nodes, storage, the net and the place.
// The Swift side gives __fetch, __sleep, __place, __read, __write, __drop, __log and __done, and answers through answer().

// ---------- paths ----------
// A path is a flat list of numbers: 0 x y (move), 1 x y (line), 2 cx cy x y, 3 ax ay bx by x y, 4 (close).
class Path2D {
  constructor(from) { this.d = []; this.x = this.y = this.X = this.Y = 0; if (typeof from === "string") readPath(this, from); else if (from) this.addPath(from); }
  moveTo(x, y) { this.d.push(0, x, y); this.X = this.x = x; this.Y = this.y = y; }
  lineTo(x, y) { if (!this.d.length) return this.moveTo(x, y); this.d.push(1, x, y); this.x = x; this.y = y; }
  quadraticCurveTo(a, b, x, y) { if (!this.d.length) this.moveTo(a, b); this.d.push(2, a, b, x, y); this.x = x; this.y = y; }
  bezierCurveTo(a, b, c, e, x, y) { if (!this.d.length) this.moveTo(a, b); this.d.push(3, a, b, c, e, x, y); this.x = x; this.y = y; }
  closePath() { if (this.d.length) { this.d.push(4); this.x = this.X; this.y = this.Y; } }
  rect(x, y, w, h) { this.moveTo(x, y); this.lineTo(x + w, y); this.lineTo(x + w, y + h); this.lineTo(x, y + h); this.closePath(); }
  roundRect(x, y, w, h, radius = 0) {
    const r = Math.min(Array.isArray(radius) ? radius[0] : radius, w / 2, h / 2), k = r * 0.4477;
    this.moveTo(x + r, y); this.lineTo(x + w - r, y); this.bezierCurveTo(x + w - k, y, x + w, y + k, x + w, y + r); this.lineTo(x + w, y + h - r); this.bezierCurveTo(x + w, y + h - k, x + w - k, y + h, x + w - r, y + h);
    this.lineTo(x + r, y + h); this.bezierCurveTo(x + k, y + h, x, y + h - k, x, y + h - r); this.lineTo(x, y + r); this.bezierCurveTo(x, y + k, x + k, y, x + r, y); this.closePath();
  }
  arc(cx, cy, r, from, to, isBack = false) { this.ellipse(cx, cy, r, r, 0, from, to, isBack); }
  ellipse(cx, cy, rx, ry, turn, from, to, isBack = false) {
    const full = 2 * Math.PI; let sweep = to - from;
    if (isBack) sweep = sweep <= -full ? -full : ((sweep % full) - full) % full; else sweep = sweep >= full ? full : ((sweep % full) + full) % full;
    const n = Math.max(1, Math.ceil(Math.abs(sweep) / (Math.PI / 2) - 1e-9)), step = sweep / n, k = 4 / 3 * Math.tan(step / 4), c = Math.cos(turn), s = Math.sin(turn), at = (u, v) => [cx + rx * u * c - ry * v * s, cy + rx * u * s + ry * v * c];
    this.lineTo(...at(Math.cos(from), Math.sin(from)));
    for (let i = 0; i < n; i++) {
      const a = from + i * step, b = a + step, [ca, sa, cb, sb] = [Math.cos(a), Math.sin(a), Math.cos(b), Math.sin(b)];
      this.bezierCurveTo(...at(ca - k * sa, sa + k * ca), ...at(cb + k * sb, sb - k * cb), ...at(cb, sb));
    }
  }
  // m: a matrix as { a, b, c, d, e, f }
  addPath(p, m) {
    const { a = 1, b = 0, c = 0, d = 1, e = 0, f = 0 } = m ?? {}, at = (x, y) => [a * x + c * y + e, b * x + d * y + f], q = p.d;
    for (let i = 0; i < q.length;) { const op = q[i++]; this.d.push(op); for (let k = [1, 1, 2, 3, 0][op]; k > 0; k--) this.d.push(...at(q[i++], q[i++])); }
    [this.x, this.y] = at(p.x, p.y); [this.X, this.Y] = at(p.X, p.Y);
  }
}
// The letters of an SVG path, but for its arcs.
function readPath(p, text) {
  const marks = text.match(/[a-zA-Z]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?/g) ?? []; let i = 0, op = "", cx = 0, cy = 0, was = "";
  const num = () => +marks[i++];
  while (i < marks.length) {
    if (/[a-zA-Z]/.test(marks[i])) op = marks[i++]; const O = op.toUpperCase(), dx = op !== O ? p.x : 0, dy = op !== O ? p.y : 0;
    if (O === "Z") { p.closePath(); was = O; continue; }
    if (O === "M") { p.moveTo(dx + num(), dy + num()); op = op === "m" ? "l" : "L"; }
    else if (O === "L") p.lineTo(dx + num(), dy + num());
    else if (O === "H") p.lineTo(dx + num(), p.y);
    else if (O === "V") p.lineTo(p.x, dy + num());
    else if (O === "C" || O === "S") {
      const a = O === "C" ? dx + num() : was === "C" || was === "S" ? 2 * p.x - cx : p.x, b = O === "C" ? dy + num() : was === "C" || was === "S" ? 2 * p.y - cy : p.y;
      cx = dx + num(); cy = dy + num(); p.bezierCurveTo(a, b, cx, cy, dx + num(), dy + num());
    } else if (O === "Q" || O === "T") {
      cx = O === "Q" ? dx + num() : was === "Q" || was === "T" ? 2 * p.x - cx : p.x; cy = O === "Q" ? dy + num() : was === "Q" || was === "T" ? 2 * p.y - cy : p.y; p.quadraticCurveTo(cx, cy, dx + num(), dy + num());
    } else throw new Error("A path with " + op);
    was = O;
  }
}

// ---------- the canvas ----------
const NOISE = (() => { let s = 7; const next = () => { s = Math.imul(s ^ (s >>> 15), 2246822519) + 0x6d2b79f5 | 0; let t = Math.imul(s ^ (s >>> 13), 3266489917); return ((t ^ (t >>> 16)) >>> 0) / 4294967296; }; return { lattice: Array.from({ length: 1024 }, () => next() * 2 - 1), rows: Array.from({ length: 256 }, () => Math.floor(next() * 1024)) }; })();
const CAPS = { butt: 0, round: 1, square: 2 }, JOINS = { miter: 0, round: 1, bevel: 2 }, BLENDS = { "source-over": 0, "destination-out": 1 };
// Numbers for Swift: 1 save, 2 restore, 3 transform (6), 4 fill, 5 stroke, 6 clip. A path follows as its length and its numbers.
class Recorder {
  constructor() {
    this.n = []; this.paints = []; this.known = new Map(); this.path = new Path2D(); this.saved = []; this.dash = []; this.seeded = 1;
    Object.assign(this, { fillStyle: "#000", strokeStyle: "#000", lineWidth: 1, lineCap: "butt", lineJoin: "miter", miterLimit: 10, globalAlpha: 1, globalCompositeOperation: "source-over" });
  }
  look() { const { fillStyle, strokeStyle, lineWidth, lineCap, lineJoin, miterLimit, globalAlpha, globalCompositeOperation, dash } = this; return { fillStyle, strokeStyle, lineWidth, lineCap, lineJoin, miterLimit, globalAlpha, globalCompositeOperation, dash }; }
  save() { this.saved.push(this.look()); this.n.push(1); }
  restore() { if (this.saved.length) { Object.assign(this, this.saved.pop()); this.n.push(2); } }
  transform(a, b, c, d, e, f) { this.n.push(3, a, b, c, d, e, f); }
  translate(x, y) { this.transform(1, 0, 0, 1, x, y); }
  scale(x, y = x) { this.transform(x, 0, 0, y, 0, 0); }
  rotate(a) { const c = Math.cos(a), s = Math.sin(a); this.transform(c, s, -s, c, 0, 0); }
  paint(style) {
    if (typeof style !== "string") { const i = this.paints.indexOf(style); return i < 0 ? this.paints.push(style) - 1 : i; }
    if (!this.known.has(style)) this.known.set(style, this.paints.push(style) - 1);
    return this.known.get(style);
  }
  line(path) { this.n.push(path.d.length); for (const v of path.d) this.n.push(v); }
  beginPath() { this.path = new Path2D(); }
  fill(path, rule) { if (typeof path === "string") [path, rule] = [undefined, path]; this.n.push(4, this.paint(this.fillStyle), this.globalAlpha, BLENDS[this.globalCompositeOperation] ?? 0, rule === "evenodd" ? 1 : 0); this.line(path ?? this.path); }
  stroke(path) { this.n.push(5, this.paint(this.strokeStyle), this.globalAlpha, BLENDS[this.globalCompositeOperation] ?? 0, this.lineWidth, CAPS[this.lineCap] ?? 0, JOINS[this.lineJoin] ?? 0, this.miterLimit, this.dash.length, ...this.dash); this.line(path ?? this.path); }
  clip(path, rule) { if (typeof path === "string") [path, rule] = [undefined, path]; this.n.push(6, rule === "evenodd" ? 1 : 0); this.line(path ?? this.path); }
  fillRect(x, y, w, h) { const p = new Path2D(); p.rect(x, y, w, h); this.fill(p); }
  strokeRect(x, y, w, h) { const p = new Path2D(); p.rect(x, y, w, h); this.stroke(p); }
  setLineDash(d) { this.dash = d.slice(); }
  gradient(kind, p) { const g = { kind, p, stops: [], addColorStop(at, color) { this.stops.push([at, color]); } }; return g; }
  createLinearGradient(...p) { return this.gradient("linear", p); }
  createRadialGradient(...p) { return this.gradient("radial", p); }
  createConicGradient(...p) { return this.gradient("conic", p); }
  seed(n) { this.seeded = Math.imul(n + 1, 2654435761) | 1; }
  random() { this.seeded = this.seeded + 0x6d2b79f5 | 0; let t = Math.imul(this.seeded ^ (this.seeded >>> 15), 1 | this.seeded); t = t + Math.imul(t ^ (t >>> 7), 61 | t) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }
  noise(x, y = 0) {
    const i = Math.floor(x), j = Math.floor(y), { lattice, rows } = NOISE, at = (a, b) => lattice[(rows[b & 255] + a) & 1023]; let u = x - i, v = y - j; u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v);
    return (at(i, j) * (1 - u) + at(i + 1, j) * u) * (1 - v) + (at(i, j + 1) * (1 - u) + at(i + 1, j + 1) * u) * v;
  }
}
for (const name of ["moveTo", "lineTo", "quadraticCurveTo", "bezierCurveTo", "closePath", "rect", "roundRect", "arc", "ellipse"]) Recorder.prototype[name] = function (...a) { this.path[name](...a); };

// ---------- the nodes ----------
let room = [342, 162], drawings = [], painted = new Map();
class Node { constructor(t) { this.t = t; this.p = {}; this.c = []; } }
function build(t, args) {
  const node = new Node(t), add = a => {
    if (a == null || typeof a === "boolean") return;
    if (Array.isArray(a)) a.forEach(add);
    else if (typeof a === "string" || typeof a === "number") { if (t === "Text") node.x = (node.x ?? "") + a; else if (t === "Link" && !node.u) node.u = String(a); else node.c.push(Object.assign(new Node("Text"), { x: String(a) })); }
    else if (a instanceof Node) node.c.push(a);
    else if (typeof a === "function") node.paint = a;
    else Object.assign(node.p, a);
  };
  args.forEach(add); return node;
}
const maker = t => (...args) => build(t, args);
const [ZStack, VStack, HStack, Text, Button, Link, Progress, Path, Rectangle, Capsule, Circle] = ["ZStack", "VStack", "HStack", "Text", "Button", "Link", "Progress", "Path", "Rectangle", "Capsule", "Circle"].map(maker);
// A picture with the same key and size is recorded once.
function Canvas(...args) {
  const node = build("Canvas", args), { paint } = node, [w, h] = [node.p.width ?? room[0], node.p.height ?? room[1]], key = node.p.key == null ? null : [node.p.key, w, h].join("|"); delete node.paint; delete node.p.key; node.p.width = w; node.p.height = h;
  let at = key == null ? undefined : painted.get(key);
  if (at === undefined) { const c = new Recorder(); paint(c, w, h); at = drawings.push({ n: Float32Array.from(c.n), paints: c.paints.map(p => (typeof p === "string" ? p : [p.kind, p.p, p.stops])) }) - 1; if (key != null) painted.set(key, at); }
  node.i = at; return node;
}

// ---------- the app around it ----------
const waiting = new Map(); let calls = 0;
const ask = start => new Promise((ok, no) => { const id = ++calls; waiting.set(id, [ok, no]); start(id); });
function answer(id, value, error) { const w = waiting.get(id); waiting.delete(id); if (w) error ? w[1](new Error(error)) : w[0](value); }
const sleep = ms => ask(id => __sleep(id, ms));
const location = { current: async () => { const [latitude, longitude, accuracy] = await ask(id => __place(id)); return { latitude, longitude, accuracy, timestamp: Date.now() }; } };
const fetch = async url => { const { status, body } = await ask(id => __fetch(id, String(url))); return { status, ok: status >= 200 && status < 300, headers: { get: () => null }, text: async () => body, json: async () => JSON.parse(body) }; };
const storage = { get: (key, other) => { const s = __read(key); return typeof s === "string" ? JSON.parse(s) : other; }, set: (key, value) => __write(key, JSON.stringify(value)), remove: key => __drop(key) };
const FORMATS = new Map(), formatOf = (locale, options) => { const key = locale + JSON.stringify(options); if (!FORMATS.has(key)) FORMATS.set(key, new Intl.DateTimeFormat(locale, options)); return FORMATS.get(key); };
globalThis.console = { log: (...a) => __log(a.map(String).join(" ")) };
function __parts() {}
var widget;

// Asks the net, and gives the new state back as text.
function load(id, job, isTap) {
  const ctx = JSON.parse(job); ctx.state = { ...structure(widget.initialState), ...ctx.state };
  widget.load(ctx, isTap).then(() => __done(id, JSON.stringify(ctx.state), ""), e => __done(id, JSON.stringify(ctx.state), String(e?.message ?? e)));
}
const structure = v => JSON.parse(JSON.stringify(v));
// All pictures of the next minutes, as text: { at, tree }. drawings holds what their canvases drew.
function pictures(job) {
  const ctx = JSON.parse(job); ctx.state = { ...structure(widget.initialState), ...ctx.state }; room = [ctx.width, ctx.height]; drawings = []; painted = new Map();
  const face = widget.lockScreen[ctx.family] ?? widget.render, times = [{ at: ctx.now }, ...widget.timeline(ctx)];
  return JSON.stringify(times.map(({ at, state }) => ({ at, tree: face({ ...ctx, now: at, state: { ...ctx.state, ...state } }) })));
}
function drawingCount() { return drawings.length; }
function drawingNumbers(i) { return drawings[i].n; }
function drawingPaints(i) { return JSON.stringify(drawings[i].paints); }
