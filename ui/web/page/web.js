// The page's half of jm:ui/web: it draws the frames the program makes on a
// canvas, measures its text, and sends it input. Nothing here knows the app.

// ops.Key, for the keys that are not a letter or a digit. F11 and F12 are left
// to the browser.
const KEYS = {
  Enter: 1, Escape: 2, Tab: 3, Backspace: 4, Delete: 5,
  ArrowLeft: 6, ArrowRight: 7, ArrowUp: 8, ArrowDown: 9,
  Home: 10, End: 11, PageUp: 12, PageDown: 13, ' ': 14,
  F1: 51, F2: 52, F3: 53, F4: 54, F5: 55, F6: 56, F7: 57, F8: 58, F9: 59, F10: 60,
  Shift: 63, Control: 64, Alt: 65, Meta: 66, ContextMenu: 69,
};
const KEY_A = 15;
const KEY_0 = 41;

// ops.Event_Kind, ops.Cursor, ops.Line_Cap and ops.Line_Join, in order.
const PRESS = 0, RELEASE = 1, MOVE = 2, SCROLL = 5;
const CURSORS = [
  'default', 'text', 'pointer', 'grab', 'grabbing', 'move', 'ew-resize', 'ns-resize',
  'nesw-resize', 'nwse-resize', 'not-allowed', 'crosshair', 'wait', 'progress', 'none',
];
const CAPS = ['butt', 'round', 'square'];
const JOINS = ['miter', 'round', 'bevel'];
const RULES = ['nonzero', 'evenodd'];

// ops.Button, from a DOM button. The side buttons navigate, as the browser has them do.
const BUTTONS = { 0: 0, 1: 2, 2: 1 };

const SCROLL_STEP = 48; // ui.SCROLL_STEP: a wheel's delta is in these
const LINE = 16; // pixels to a wheel delta given in lines
const DOUBLE_MS = 400;
const DOUBLE_PX = 5;
const GLYPH_BYTES = 20; // size_of(ops.Glyph)
const PLACEMENT_BYTES = 12; // size_of(Placement), in text_js.odin
const METRICS_SIZE = 1000; // measured large, so a browser's rounding is lost
const OFFSTAGE = 20000; // device pixels: further than any canvas is wide
const FALLBACK = 'system-ui, sans-serif';
const FAR = { x: -1e4, y: -1e4 };

export const css_color = (c) =>
  `rgba(${c >>> 24},${(c >>> 16) & 255},${(c >>> 8) & 255},${(c & 255) / 255})`;

// Text measures and draws text on context. Graphemes are numbered as they are
// first seen; their numbers are the glyph ids the program holds.
export class Text {
  constructor(context) {
    this.context = context;
    this.fonts = new Map(); // font id to its CSS weight and families
    this.graphemes = [];
    this.ids = new Map();
    this.widths = new Map(); // CSS font to the widths of its graphemes and pairs
    this.segmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
  }

  add(id, family, weight) {
    this.fonts.set(id, { weight: weight || 400, families: `${family}, ${FALLBACK}` });
  }

  css(id, size) {
    const font = this.fonts.get(id);
    return font ? `${font.weight} ${size}px ${font.families}` : `400 ${size}px ${FALLBACK}`;
  }

  id(grapheme) {
    let id = this.ids.get(grapheme);
    if (id === undefined) {
      id = this.graphemes.push(grapheme) - 1;
      this.ids.set(grapheme, id);
    }
    return id;
  }

  // A grapheme's width, or a pair's, at the context's font.
  width(css, text) {
    let widths = this.widths.get(css);
    if (!widths) this.widths.set(css, (widths = new Map()));
    let width = widths.get(text);
    if (width === undefined) {
      this.context.font = css;
      width = this.context.measureText(text).width;
      widths.set(text, width);
    }
    return width;
  }

  // text's graphemes, each where the pen is when it is drawn, and the pen's
  // place after them. Kerning is what a pair is narrower than its two halves.
  shape(id, size, text) {
    const css = this.css(id, size);
    const placed = [];
    let pen = 0, before = '', at = 0;
    for (const { segment } of this.segmenter.segment(text)) {
      const width = this.width(css, segment);
      if (before) pen += this.width(css, before + segment) - this.width(css, before) - width;
      placed.push({ id: this.id(segment), cluster: at, x: pen });
      pen += width;
      at += utf8_length(segment);
      before = segment;
    }
    return { placed, advance: pen };
  }

  metrics(id) {
    this.context.font = this.css(id, METRICS_SIZE);
    const m = this.context.measureText('x');
    return [m.fontBoundingBoxAscent / METRICS_SIZE, m.fontBoundingBoxDescent / METRICS_SIZE];
  }
}

// whole_pixel is y moved to the nearest whole device pixel under transform m,
// unless m turns it. Between two, a small letter's strokes blur into each
// other at one pixel to a point: the dot of an i joins its stem.
function whole_pixel(m, y) {
  if (m.b !== 0 || m.c !== 0 || m.d === 0) return y;
  return (Math.round(m.d * y + m.f) - m.f) / m.d;
}

function utf8_length(text) {
  let n = 0;
  for (const c of text) {
    const point = c.codePointAt(0);
    n += point < 0x80 ? 1 : point < 0x800 ? 2 : point < 0x10000 ? 3 : 4;
  }
  return n;
}

// key_code is event's key as an ops.Key, 0 for one the toolkit has no name for.
export function key_code(event) {
  if (Object.hasOwn(KEYS, event.key)) return KEYS[event.key];
  if (/^[a-z]$/i.test(event.key)) return KEY_A + event.key.toUpperCase().charCodeAt(0) - 65;
  if (/^[0-9]$/.test(event.key)) return KEY_0 + Number(event.key);
  return 0;
}

// modifiers is event's, as ops.Mods. The program is built once for every
// system and takes Ctrl for the command key, so on a Mac the two change places.
export function modifiers(event, mac) {
  const ctrl = mac ? event.metaKey : event.ctrlKey;
  const meta = mac ? event.ctrlKey : event.metaKey;
  return Number(event.shiftKey) | (Number(ctrl) << 1) | (Number(event.altKey) << 2) | (Number(meta) << 3);
}

// belongs_to_browser is whether event is a shortcut to leave alone: every
// command but those that edit text. Paste is the browser's too, which then
// sends the text.
export function belongs_to_browser(event, mac) {
  if (event.key === 'F11' || event.key === 'F12') return true;
  const command = mac ? event.metaKey : event.ctrlKey;
  return command && !/^([acxyz]|Arrow.*|Home|End|Backspace|Delete|Enter|Control|Meta|Shift)$/i.test(event.key);
}

// Page is what the program's imports share: the canvas, its text, the program's
// memory once it has one, and two scales. The program's units are CSS pixels
// times zoom, which is under 1 when the page is smaller than the app's least
// size; ratio is device pixels to a unit.
class Page {
  constructor(canvas, context) {
    this.canvas = canvas;
    this.context = context;
    this.text = new Text(context);
    this.ratio = 1;
    this.zoom = 1;
    this.min_width = 0;
    this.min_height = 0;
    this.loading = []; // a promise to each font
    this.warned = new Set();
    this.decoder = new TextDecoder();
    this.memory = null;
  }

  // Memory's buffer is another one after it grows, so every read starts here.
  view() { return new DataView(this.memory.buffer); }

  string(at, n) {
    return this.decoder.decode(new Uint8Array(this.memory.buffer, at >>> 0, n));
  }
}

// platform is the imports that stand for the window and the system.
const platform = (page) => ({
  page(title, title_length, min_width, min_height) {
    document.title = page.string(title, title_length);
    page.min_width = min_width;
    page.min_height = min_height;
  },
  title(at, n) { document.title = page.string(at, n); },
  cursor(cursor) { page.canvas.style.cursor = CURSORS[cursor] ?? 'default'; },
  copy(at, n) {
    navigator.clipboard?.writeText(page.string(at, n)).catch((error) => console.warn(`copy: ${error}`));
  },
  open(at, n) {
    const url = new URL(page.string(at, n), location.href);
    if (/^(https?|mailto):$/.test(url.protocol)) window.open(url, '_blank', 'noopener');
  },
  unsupported(at, n) {
    const what = page.string(at, n);
    if (!page.warned.has(what)) console.warn(`jm:ui/web does not draw ${what}`);
    page.warned.add(what);
  },
});

// lettering is the imports that measure and draw text.
const lettering = (page) => ({
  font(id, url, url_length, weight) {
    // calt and liga join letters that are drawn one at a time here.
    const family = `jm-${id}`;
    const face = new FontFace(family, `url(${JSON.stringify(page.string(url, url_length))})`, {
      weight: '1 1000',
      featureSettings: '"calt" 0, "liga" 0',
    });
    page.text.add(id, family, weight);
    document.fonts.add(face);
    page.loading.push(face.load().catch((error) => {
      console.error(`font ${id}: ${error}; the system's is used instead`);
    }));
  },
  metrics(id, out) {
    const [ascent, descent] = page.text.metrics(id);
    const memory = page.view();
    memory.setFloat32(out >>> 0, ascent, true);
    memory.setFloat32((out >>> 0) + 4, descent, true);
  },
  shape(id, size, at, n, out) {
    const { placed, advance } = page.text.shape(id, size, page.string(at, n));

    const memory = page.view();
    let to = out >>> 0;
    for (const glyph of placed) {
      memory.setUint32(to, glyph.id, true);
      memory.setUint32(to + 4, glyph.cluster, true);
      memory.setFloat32(to + 8, glyph.x, true);
      to += PLACEMENT_BYTES;
    }
    memory.setFloat32(to + 8, advance, true);
    return placed.length;
  },
  glyphs(at, n, size, x, y, color) {
    const { context, text } = page;
    const memory = page.view();
    const baseline = whole_pixel(context.getTransform(), y);
    context.fillStyle = css_color(color);
    let font = -1;
    for (let i = 0, from = at >>> 0; i < n; i++, from += GLYPH_BYTES) {
      const id = memory.getUint32(from + 16, true);
      if (id !== font) context.font = text.css((font = id), size);
      context.fillText(
        text.graphemes[memory.getUint32(from, true)],
        x + memory.getFloat32(from + 8, true),
        baseline + memory.getFloat32(from + 12, true),
      );
    }
  },
});

// drawing is the imports that set the canvas up for a draw and that draw shapes.
const drawing = (page) => {
  const { context } = page;
  let style = '';
  const rect = (x, y, w, h, radius) => {
    if (radius > 0 && w > 0 && h > 0) context.roundRect(x, y, w, h, Math.min(radius, w / 2, h / 2));
    else context.rect(x, y, w, h);
  };
  return {
    begin(w, h, background) {
      context.save();
      context.setTransform(page.ratio, 0, 0, page.ratio, 0, 0);
      context.globalAlpha = 1;
      context.fillStyle = css_color(background);
      context.fillRect(0, 0, w, h);
      context.textBaseline = 'alphabetic';
      context.save();
    },
    end() { context.restore(); context.restore(); },
    clip(rule) { context.clip(RULES[rule]); },
    unclip() { context.restore(); context.save(); },
    transform(a, b, c, d, e, f) {
      const k = page.ratio;
      context.setTransform(a * k, b * k, c * k, d * k, e * k, f * k);
    },
    alpha(alpha) { context.globalAlpha = alpha; },

    path() { context.beginPath(); },
    move(x, y) { context.moveTo(x, y); },
    line(x, y) { context.lineTo(x, y); },
    cubic(ax, ay, bx, by, x, y) { context.bezierCurveTo(ax, ay, bx, by, x, y); },
    close() { context.closePath(); },
    rect,
    ellipse(x, y, w, h) {
      if (w > 0 && h > 0) context.ellipse(x + w / 2, y + h / 2, w / 2, h / 2, 0, 0, Math.PI * 2);
    },

    color(color) { style = css_color(color); },
    linear(x0, y0, x1, y1) { style = context.createLinearGradient(x0, y0, x1, y1); },
    radial(x, y, radius) { style = context.createRadialGradient(x, y, 0, x, y, Math.max(0, radius)); },
    stop(t, color) { style.addColorStop(Math.min(1, Math.max(0, t)), css_color(color)); },

    fill(rule) {
      context.fillStyle = style;
      context.fill(RULES[rule]);
    },
    stroke(width, cap, join) {
      if (!(width > 0)) return; // a canvas ignores 0 and strokes at the last width
      context.strokeStyle = style;
      context.lineWidth = width;
      context.lineCap = CAPS[cap];
      context.lineJoin = JOINS[join];
      context.stroke();
    },
    // Only the shadow is wanted, and a canvas draws one under a shape, so the
    // shape is drawn off to the side and its shadow thrown back. Blur and
    // offset are in device pixels whatever the transform is.
    shadow(x, y, w, h, radius, blur, color) {
      context.save();
      const m = context.getTransform();
      context.setTransform(m.a, m.b, m.c, m.d, m.e - OFFSTAGE, m.f);
      context.shadowColor = css_color(color);
      context.shadowBlur = Math.max(0, blur) * Math.sqrt(Math.abs(m.a * m.d - m.b * m.c));
      context.shadowOffsetX = OFFSTAGE;
      context.fillStyle = '#000';
      context.beginPath();
      rect(x, y, w, h, radius);
      context.fill();
      context.restore();
    },
  };
};

// load starts the program in wasm on page and waits for the fonts it names.
async function load(page, wasm, odin) {
  const memory = new odin.WasmMemoryInterface();
  const { instance } = await WebAssembly.instantiate(wasm, {
    ...odin.setupDefaultImports(memory, null, null),
    jm_web: { ...platform(page), ...lettering(page), ...drawing(page) },
  });
  const program = instance.exports;
  page.memory = program.memory;
  memory.setExports(program);
  memory.setMemory(program.memory);
  program._start();
  await Promise.all(page.loading);
  return program;
}

const on = (target, name, handler) => target.addEventListener(name, handler, { passive: false });

// listen_to_pointer sends send the pointer's events on page's canvas, and returns what
// ends a press that the system has taken away.
function listen_to_pointer(page, send) {
  const { canvas } = page;
  const at = (event) => {
    const box = canvas.getBoundingClientRect();
    return { x: (event.clientX - box.left) / page.zoom, y: (event.clientY - box.top) / page.zoom };
  };
  let pressed = null; // the press being held
  let click = { time: -Infinity, x: 0, y: 0, button: 0, count: 0 };

  on(canvas, 'pointerdown', (event) => {
    if (!(event.button in BUTTONS)) return;
    event.preventDefault();
    canvas.focus({ preventScroll: true });
    canvas.setPointerCapture(event.pointerId);
    const p = at(event);
    const again = event.button === click.button && event.timeStamp - click.time < DOUBLE_MS
      && Math.hypot(p.x - click.x, p.y - click.y) < DOUBLE_PX;
    click = { ...p, time: event.timeStamp, button: event.button, count: again ? click.count + 1 : 1 };
    pressed = event;
    send(PRESS, event, p, { clicks: Math.min(click.count, 255) });
  });
  on(canvas, 'pointerup', (event) => {
    if (!pressed) return;
    pressed = null;
    send(RELEASE, event, at(event), { clicks: Math.min(click.count, 255) });
  });
  on(canvas, 'pointermove', (event) => send(MOVE, event, at(event)));
  on(canvas, 'pointerleave', (event) => { if (!pressed) send(MOVE, event, FAR); });
  on(canvas, 'contextmenu', (event) => event.preventDefault());
  on(canvas, 'wheel', (event) => {
    if (event.ctrlKey) return; // a pinch, or zooming the page
    event.preventDefault();
    const unit = [1, LINE, canvas.clientHeight][event.deltaMode] / SCROLL_STEP;
    send(SCROLL, event, at(event), { dx: event.deltaX * unit, dy: event.deltaY * unit });
  });

  // It ends off every widget, so none is clicked.
  const let_go = () => {
    if (!pressed) return;
    const event = pressed;
    pressed = null;
    send(MOVE, event, FAR);
    send(RELEASE, event, FAR);
  };
  on(canvas, 'pointercancel', let_go);
  on(canvas, 'lostpointercapture', let_go);
  return let_go;
}

// listen sends program the input to page's canvas. after wraps a handler that calls the
// program, so that a frame follows it.
function listen(page, program, after) {
  const { canvas } = page;
  const mac = /mac|iphone|ipad/i.test(navigator.userAgentData?.platform ?? navigator.platform ?? '');
  const let_go = listen_to_pointer(page, after((kind, event, { x, y }, { clicks = 0, dx = 0, dy = 0 } = {}) => {
    program.jm_web_pointer(kind, x, y, BUTTONS[event.button] ?? 0, clicks, dx, dy, modifiers(event, mac));
  }));

  const key = after((event, down) => {
    if (event.isComposing || (down && belongs_to_browser(event, mac))) return;
    const code = key_code(event);
    if (code) program.jm_web_key(code, modifiers(event, mac), down);
    const typed = down && !event.ctrlKey && !event.metaKey && [...event.key].length === 1;
    if (typed) program.jm_web_text(event.key.codePointAt(0));
    if (code || typed) event.preventDefault();
  });
  on(canvas, 'keydown', (event) => key(event, true));
  on(canvas, 'keyup', (event) => key(event, false));

  on(document, 'paste', after((event) => {
    const bytes = new TextEncoder().encode(event.clipboardData?.getData('text/plain') ?? '');
    if (!bytes.length) return;
    event.preventDefault();
    const to = program.jm_web_alloc(bytes.length) >>> 0;
    new Uint8Array(program.memory.buffer, to, bytes.length).set(bytes);
    program.jm_web_paste(to, bytes.length);
  }));
  // A key let go while another window has focus is never heard of.
  on(window, 'blur', after(() => {
    let_go();
    program.jm_web_key(0, 0, false);
  }));
}

// start runs the program in wasm on canvas, filling stage, until it fails.
export async function start({ canvas, stage, wasm, odin, onError }) {
  const context = canvas.getContext('2d', { alpha: false });
  if (!context) throw new Error('this browser has no canvas');
  const page = new Page(canvas, context);
  const program = await load(page, wasm, odin);

  // After a trap the program's memory cannot be trusted, so nothing more runs.
  let stopped = false;
  const guard = (run) => (...args) => {
    if (stopped) return;
    try {
      run(...args);
    } catch (error) {
      stopped = true;
      onError(error);
    }
  };

  let width = 0, height = 0, queued = 0, timer = 0, last = 0;
  const frame = guard((now) => {
    queued = 0;
    const wait = program.jm_web_frame(width, height, page.ratio, last ? (now - last) / 1000 : 0);
    last = now;
    if (wait === 0) wake();
    else if (wait > 0) timer = setTimeout(wake, wait * 1000);
  });
  function wake() {
    clearTimeout(timer);
    if (!queued && !stopped) queued = requestAnimationFrame(frame);
  }
  function resize() {
    const { clientWidth, clientHeight } = stage;
    const density = window.devicePixelRatio || 1;
    page.zoom = Math.min(1, clientWidth / page.min_width, clientHeight / page.min_height) || 1;
    page.ratio = density * page.zoom;
    width = clientWidth / page.zoom;
    height = clientHeight / page.zoom;
    canvas.width = Math.round(clientWidth * density);
    canvas.height = Math.round(clientHeight * density);
    canvas.style.width = `${clientWidth}px`;
    canvas.style.height = `${clientHeight}px`;
  }

  resize();
  guard(() => program.jm_web_start(width, height, page.ratio))();
  listen(page, program, (run) => guard((...args) => { run(...args); wake(); }));
  // A resized canvas is blank, so it is drawn before the browser shows it.
  new ResizeObserver(() => {
    resize();
    cancelAnimationFrame(queued);
    frame(performance.now());
  }).observe(stage);
  wake();
  canvas.focus({ preventScroll: true });
}
