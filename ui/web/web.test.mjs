// Runs examples/web-counter, built by tools/web-build, against a canvas that
// writes down what it is asked to draw: the program, its exports and web.js
// together, with only the browser made up.
//
//	just web-test
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

import { belongs_to_browser, key_code, modifiers, start, Text } from './page/web.js';

const built = new URL('../../build/web-counter/', import.meta.url);

// Every letter is half its size wide, and A before V is kerned by a tenth.
const letter_width = (text, size) =>
  ([...text].length * 0.5 - (text.match(/AV/g)?.length ?? 0) * 0.1) * size;
const size_of = (font) => Number(/([\d.]+)px/.exec(font)[1]);

class Context {
  matrix = { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 };
  saved = [];
  drawn = [];
  font = '';
  measureText(text) {
    const size = size_of(this.font);
    return {
      width: letter_width(text, size),
      fontBoundingBoxAscent: 0.9 * size,
      fontBoundingBoxDescent: 0.2 * size,
    };
  }
  save() { this.saved.push({ matrix: this.matrix }); }
  restore() {
    assert.ok(this.saved.length, 'restored more than was saved');
    Object.assign(this, this.saved.pop());
  }
  setTransform(a, b, c, d, e, f) { this.matrix = { a, b, c, d, e, f }; }
  getTransform() { return this.matrix; }
  fillRect(x, y, w, h) { this.drawn = [{ kind: 'background', w, h }]; }
  fillText(text, x, y) {
    const m = this.matrix;
    this.drawn.push({ kind: 'text', text, x: m.a * x + m.e, y: m.d * y + m.f });
  }
  createLinearGradient() { return { addColorStop() {} }; }
  createRadialGradient() { return { addColorStop() {} }; }
}
for (const name of ['beginPath', 'moveTo', 'lineTo', 'bezierCurveTo', 'closePath', 'rect',
  'roundRect', 'ellipse', 'clip', 'fill', 'stroke']) {
  Context.prototype[name] = () => {};
}

const listeners = () => {
  const map = new Map();
  return {
    addEventListener: (name, handler) => map.set(name, [...(map.get(name) ?? []), handler]),
    send(name, event = {}) {
      const sent = { preventDefault() { this.prevented = true; }, ...event };
      for (const handler of map.get(name) ?? []) handler(sent);
      return sent;
    },
  };
};

// open is a running page: its canvas, and frame, which runs what is queued.
async function open({ fontFails = false, ratio = 1, width = 480, height = 240 } = {}) {
  const context = new Context();
  const errors = [];
  const copied = [];
  let queue = [], now = 0;
  const canvas = {
    ...listeners(), style: {}, focus() {}, setPointerCapture() {}, getContext: () => context,
    getBoundingClientRect: () => ({ left: 0, top: 0 }),
  };
  const define = (name, value) =>
    Object.defineProperty(globalThis, name, { value, configurable: true, writable: true });
  define('window', { ...listeners(), devicePixelRatio: ratio });
  define('document', { ...listeners(), title: '', fonts: { add() {} } });
  define('navigator', { platform: 'Linux', clipboard: { writeText: async (text) => { copied.push(text); } } });
  define('FontFace', class {
    load() { return fontFails ? Promise.reject(new Error('404')) : Promise.resolve(); }
  });
  define('ResizeObserver', class { observe() {} });
  define('requestAnimationFrame', (run) => queue.push(run));
  define('cancelAnimationFrame', () => { queue = []; });
  vm.runInThisContext(readFileSync(new URL('odin.js', built), 'utf8'));

  await start({
    canvas, stage: { clientWidth: width, clientHeight: height },
    wasm: readFileSync(new URL('app.wasm', built)), odin: globalThis.window.odin,
    onError: (error) => errors.push(error),
  });

  const frame = (n = 4) => {
    for (; n > 0 && queue.length; n--) {
      const due = queue;
      queue = [];
      now += 16;
      for (const run of due) run(now);
    }
    assert.deepEqual(errors, []);
  };
  frame();
  // The lines of text drawn, by baseline.
  const lines = () => {
    const rows = Map.groupBy(context.drawn.filter((d) => d.kind === 'text'), (d) => d.y);
    return [...rows.values()].map((row) => row.sort((a, b) => a.x - b.x));
  };
  const said = () => lines().map((row) => row.map((d) => d.text).join('')).join('\n');
  const find = (text) => {
    for (const row of lines()) {
      const at = row.map((d) => d.text).join('').indexOf(text);
      if (at >= 0) return row.slice(at, at + text.length);
    }
    return assert.fail(`${text} is not drawn in:\n${said()}`);
  };
  const event = (x, y, more) => ({
    clientX: x / ratio, clientY: y / ratio, button: 0, pointerId: 1, timeStamp: now,
    shiftKey: false, ctrlKey: false, altKey: false, metaKey: false, ...more,
  });
  const click = (text) => {
    const { x, y } = find(text)[0];
    for (const name of ['pointermove', 'pointerdown', 'pointerup']) {
      canvas.send(name, event(x + 2, y - 2));
      frame();
    }
  };
  const key = (name, more) => {
    const down = canvas.send('keydown', event(0, 0, { key: name, ...more }));
    canvas.send('keyup', event(0, 0, { key: name, ...more }));
    frame();
    return down;
  };
  return { canvas, context, copied, frame, said, find, click, key, idle: () => queue.length === 0 };
}

test('a click on the canvas reaches the program', async () => {
  const page = await open();
  assert.equal(document.title, 'Counter');
  page.find('AVA 0');
  page.click('More');
  page.click('More');
  page.click('Fewer');
  page.find('AVA 1');
});

test('letters are kerned, and evenly spaced otherwise', async () => {
  const [a, v, a2] = (await open()).find('AVA');
  const body = 14;
  assert.ok(Math.abs(v.x - a.x - 0.4 * body) < 0.01, `A to V is ${v.x - a.x}`);
  assert.ok(Math.abs(a2.x - v.x - 0.5 * body) < 0.01, `V to A is ${a2.x - v.x}`);
});

test('baselines sit on whole pixels', async () => {
  for (const ratio of [1, 1.5, 2]) {
    for (const glyph of (await open({ ratio })).find('More')) {
      assert.ok(Math.abs(glyph.y - Math.round(glyph.y)) < 1e-6, `${glyph.y} at ${ratio}`);
    }
  }
});

// The counter asks for 320 by 160.
test('a page under the app\'s least size shows all of it, shrunk', async () => {
  const page = await open({ width: 160, height: 200 });
  const { w, h } = page.context.drawn[0];
  assert.deepEqual([w, h], [320, 400]);
  assert.equal(page.context.drawn[1].kind, 'text');
  page.click('More');
  page.find('AVA 1');
});

test('typing, pasting and copying go through the field', async () => {
  const page = await open();
  page.click('Name');
  page.key('R');
  page.key('é');
  page.find('Ré');
  assert.ok(!page.key('v', { ctrlKey: true }).prevented, 'the paste event needs the shortcut');
  document.send('paste', { clipboardData: { getData: () => ' pasted ✓' } });
  page.frame();
  page.find('Ré pasted ✓');
  page.key('a', { ctrlKey: true });
  page.key('c', { ctrlKey: true });
  assert.deepEqual(page.copied, ['Ré pasted ✓']);
});

test('a press the system takes away clicks nothing', async () => {
  const page = await open();
  const { x, y } = page.find('More')[0];
  const event = { clientX: x + 2, clientY: y - 2, button: 0, pointerId: 1, timeStamp: 0 };
  page.canvas.send('pointermove', event);
  page.canvas.send('pointerdown', event);
  page.frame();
  page.canvas.send('pointercancel', event);
  page.canvas.send('pointerup', event);
  page.frame();
  assert.match(page.said(), /AVA 0/);
  page.click('More');
  assert.match(page.said(), /AVA 1/);
});

test('a still page asks for no frames', async () => {
  const page = await open();
  page.frame(200);
  assert.ok(page.idle());
});

test('a font that cannot be fetched is reported, and the page still runs', async (t) => {
  const error = t.mock.method(console, 'error', () => {});
  (await open({ fontFails: true })).find('More');
  assert.match(error.mock.calls[0].arguments[0], /font 0: .*404/);
});

test('a cluster is the byte its grapheme starts at', () => {
  const context = new Context();
  const { placed } = new Text(context).shape(0, 10, 'é👍🏽x');
  assert.deepEqual(placed.map((p) => p.cluster), [0, 2, 10]);
});

test('keys are the toolkit\'s, and command is Ctrl on a Mac', () => {
  assert.deepEqual(['a', 'Z', '0', 'F10', 'Dead'].map((key) => key_code({ key })), [15, 40, 41, 60, 0]);
  const command = { key: 'c', metaKey: true };
  assert.equal(modifiers(command, true), 2);
  assert.equal(modifiers(command, false), 8);
  assert.ok(!belongs_to_browser(command, true));
  for (const key of ['r', 't', 'l', 'v']) assert.ok(belongs_to_browser({ key, metaKey: true }, true), key);
});
