'use strict';
// node --test tests/test-webui.js. Execute the shipped inline script, not a copy of its logic.
// The small DOM, clock, XHR, clipboard and named KernelSU callback below are all in-memory.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const {spawnSync} = require('node:child_process');
const root = path.join(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'webroot/index.html'), 'utf8');
const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)];
assert.equal(scripts.length, 1);
const ui = new vm.Script(scripts[0][1], {filename: 'webroot/index.html'});
const epoch = 1700000000;
const bare = 'http://127.0.0.1:3430/';
const fixtureKey = 'test_only-placeholder';
const login = bare + '?k=' + fixtureKey;
const snapshot = (extra = {}) => ({updatedEpoch: epoch, running: true, pid: '123',
  lanOpen: true, apiUrl: 'http://127.0.0.1:3425/v1', lanApiUrl: 'http://192.0.2.5:3425/v1',
  webUrl: bare, ...extra});

class Events {
  constructor() { this.events = {}; }
  addEventListener(type, cb) { (this.events[type] ||= []).push(cb); }
  emit(type) { for (const cb of this.events[type] || []) cb.call(this, {target: this}); }
}
class Element extends Events {
  constructor(tag, attrs) {
    super(); this.tag = tag; this.attrs = attrs; this.style = {}; this.textContent = '';
    this.disabled = 'disabled' in attrs; this.classList = new Set((attrs.class || '').split(' '));
    this.hidden = 'hidden' in attrs;
    this.parentNode = {after: box => { box.anchor = this; }};
    this.scrollIntoView = () => {};
    this.classList.remove = this.classList.delete;
    this.classList.toggle = (c, on) => on ? this.classList.add(c) : this.classList.delete(c);
  }
  getAttribute(k) { return this.attrs[k]; }
  click() { if (!this.disabled) this.emit('click'); }
}
function app(options = {}) {
  // Derive the actual IDs, navigation buttons, copy targets and initial disabled state from the HTML.
  const nodes = [...html.slice(0, scripts[0].index).matchAll(/<(\w+)\b([^<>]*)>/g)].map(m =>
    new Element(m[1], Object.fromEntries([...m[2].matchAll(/([^\s=]+)(?:="([^"]*)")?/g)]
      .map(a => [a[1], a[2] ?? '']))));
  const ids = Object.fromEntries(nodes.filter(n => n.attrs.id).map(n => [n.attrs.id, n]));
  const nav = nodes.filter(n => n.attrs['data-page']);
  const buttons = nodes.filter(n => n.attrs['data-copy']);
  const doc = new Events(), win = new Events();
  const requests = [], commands = [], opened = [], clipboard = [], writes = [];
  const timers = new Map(); let now = epoch * 1000, sequence = 0;
  const later = (fn, ms) => { timers.set(++sequence, {at: now + ms, fn}); return sequence; };
  const clear = id => timers.delete(id);
  function tick(ms) {
    const end = now + ms;
    for (;;) {
      const next = [...timers].sort((a, b) => a[1].at - b[1].at)[0];
      if (!next || next[1].at > end) break;
      clear(next[0]); now = next[1].at; next[1].fn();
    }
    now = end;
  }
  class Xhr {
    constructor() { if (options.xhrError) throw Error('mock XHR unavailable'); }
    setRequestHeader(name, value) { this.header = [name, value]; }
    open(method, url, async) {
      assert.equal(method, 'GET'); assert.equal(async, true);
      this.url = url; this.file = url.split('?')[0];
      assert.ok(['status.json', 'lastlog.txt'].includes(this.file));
    }
    send() {
      requests.push(this);
      if (options.sendError) throw Error('mock send failure');
      if (this.timeout) this.timer = later(() => this.ontimeout(), this.timeout);
    }
    reply(data, status = 200) {
      clear(this.timer); this.status = status;
      this.responseText = typeof data === 'string' ? data : JSON.stringify(data);
      // May also deliver an event already queued before timeout/abort.
      this.onload();
    }
    error() { clear(this.timer); this.onerror(); }
    abort() { this.aborted = true; clear(this.timer); this.onabort(); }
  }
  let area;
  Object.assign(doc, {
    hidden: !!options.hidden,
    getElementById: id => ids[id],
    querySelectorAll: selector => ({'.nav-i': nav, '[data-copy]': buttons}[selector]),
    createElement: tag => { assert.equal(tag, 'textarea'); return {style: {}, select() {}}; },
    body: {appendChild: n => { area = n; }, removeChild: n => { assert.equal(n, area); area = null; }},
    execCommand: op => { assert.equal(op, 'copy'); clipboard.push(area.value); return options.copyOK !== false; },
  });
  Object.defineProperty(doc, 'cookie', {set() { writes.push('cookie'); }});
  const storage = {setItem() { writes.push('storage'); }};
  const context = Object.assign(win, {window: win, document: doc, XMLHttpRequest: Xhr,
    Date: class extends Date { static now() { return now; } },
    setTimeout: later, clearTimeout: clear, scrollTo() {},
    location: {hash: options.hash ?? '', protocol: options.protocol || 'https:',
      replace(s) { if (options.replaceError) throw Error('mock navigation rejection'); opened.push(s); }},
    navigator: {clipboard: options.clipboard}, localStorage: storage, sessionStorage: storage,
    console: {log() { writes.push('console'); }, error() { writes.push('console'); }},
  });
  if (options.bridge) context.ksu = {exec(cmd, opts, name) {
    commands.push({cmd, opts, name, cb: win[name]});
    return typeof options.bridge === 'function' ? options.bridge() : undefined;
  }};
  if (!options.noFrames) {
    context.requestAnimationFrame = fn => later(fn, 16);
    context.cancelAnimationFrame = clear;
  }
  if (options.spawn) context.ksu.spawn = (cmd, args, opts, name) => {
    commands.push({cmd, args, opts, name, child: win[name]});
    if (typeof options.spawn === 'function') return options.spawn();
  };
  ui.runInNewContext(context);
  return {ids, win, doc, buttons, requests, commands, opened, clipboard, writes, tick,
    request: () => requests.at(-1), command: () => commands.at(-1),
    page(name) { nav.find(n => n.attrs['data-page'] === 'page-' + name).click(); },
    hide(hidden) { doc.hidden = hidden; doc.emit('visibilitychange'); },
    text: id => ids[id].textContent,
  };
}
function noAddresses(a) {
  for (const b of a.buttons) {
    assert.equal(b.disabled, true); assert.equal(a.text(b.attrs['data-copy']), '—');
  }
  assert.equal(a.ids.fLanApi.style.display, 'none');
  assert.doesNotMatch(a.text('barSub'), /PID 123/);
}

test('only the visible tab reads; one complete request precedes the next poll', () => {
  const a = app(); const first = a.request();
  assert.equal(first.file, 'status.json'); assert.deepEqual(first.header, ['Cache-Control', 'no-store']);
  a.tick(5000); a.page('home');
  assert.equal(a.requests.length, 1);
  a.page('log'); const log = a.request();
  assert.ok(first.aborted); assert.equal(log.file, 'lastlog.txt');
  first.reply(snapshot()); log.reply(' old log \n'); assert.equal(a.text('log'), 'old log');
  a.tick(4999); assert.equal(a.requests.length, 2);
  a.tick(1); const next = a.request(); assert.equal(next.file, 'lastlog.txt');
  a.tick(8000); assert.match(a.text('log'), /无法读取/); assert.doesNotMatch(a.text('log'), /old log/);
  a.tick(5000); const retry = a.request(); retry.reply('new log');
  next.reply('late log'); assert.equal(a.text('log'), 'new log');
  a.page('home'); a.request().reply(snapshot()); assert.match(a.text('statusText'), /运行中/);
});

test('hidden and pagehide stop I/O, abort old reads/bridge callbacks, and resume immediately', () => {
  const a = app({hidden: true, bridge: true, hash: ''}); a.tick(60000);
  assert.equal(a.requests.length, 0); assert.equal(a.commands.length, 0);
  a.hide(false); assert.equal(a.commands.length, 0);
  a.ids.btnOpen.click(); const old = a.request(), manual = a.command();
  assert.equal(a.requests.length, 1); assert.equal(a.commands.length, 1);
  a.hide(true); assert.ok(old.aborted); assert.equal(a.win[manual.name], undefined);
  old.reply(snapshot()); manual.cb(0, login); a.tick(60000);
  noAddresses(a); assert.equal(a.opened.length, 0); assert.equal(a.requests.length, 1);
  a.hide(false); const newer = a.request(); newer.reply(snapshot()); old.error();
  assert.match(a.text('statusText'), /运行中/); assert.equal(a.commands.length, 1);
  a.win.emit('pagehide'); a.tick(60000); assert.equal(a.requests.length, 2);
  a.win.emit('pageshow'); a.hide(false); assert.equal(a.requests.length, 3);
  noAddresses(a); a.win.emit('pageshow'); assert.equal(a.requests.length, 3);
});

test('read/HTTP/parse/schema/timeout failures clear every previous PID, candidate and copy action', () => {
  const failures = [r => r.error(), r => r.reply(snapshot(), 503), r => r.reply('{'),
    r => r.reply({running: 'false'}), (r, a) => a.tick(8000)];
  for (const fail of failures) {
    const a = app({bridge: true}); a.request().reply(snapshot({configWarning: 'fixture warning'}));
    assert.match(a.text('barSub'), /PID 123/); assert.match(a.text('barSub'), /fixture warning/);
    assert.ok(a.buttons.every(b => !b.disabled)); a.tick(5000);
    const failed = a.request(); fail(failed, a); noAddresses(a);
    assert.equal(a.ids.statusDot.className, 'dot'); assert.match(a.text('statusText'), /读取失败/);
    assert.doesNotMatch(a.text('barSub'), /fixture warning/); assert.equal(a.text('tipApi'), '');
    assert.equal(a.ids.btnOpen.disabled, false); assert.match(a.text('btnOpen'), /进入本体面板/);
    a.tick(5000); a.request().reply(snapshot({running: false})); failed.reply(snapshot());
    assert.match(a.text('statusText'), /已停止/); assert.equal(a.ids.copyWebUrl.disabled, true);
  }
});

test('static file hosts may lack a status code; HTTP status zero and synchronous I/O errors remain unknown', () => {
  const local = app({protocol: 'file:'}); local.request().reply(snapshot(), 0);
  assert.match(local.text('statusText'), /运行中/); assert.equal(local.request().header, undefined);
  local.tick(5000); local.request().reply('', 0); noAddresses(local);
  const http = app(); http.request().reply(snapshot(), 0); noAddresses(http);
  for (const bad of [{xhrError: true}, {sendError: true}]) {
    const a = app({...bad, bridge: true, hash: ''});
    assert.match(a.text('statusText'), /读取失败/); noAddresses(a);
    assert.equal(a.commands.length, 0); a.ids.btnOpen.click();
    assert.equal(a.commands.length, 1); a.command().cb(0, login); assert.deepEqual(a.opened, [login]);
  }
});

test('an unchanged successful read ages out; no midnight guess, future clock, or false stopped badge', () => {
  const a = app(), d = snapshot({updatedEpoch: epoch - 298}); a.request().reply(d);
  assert.match(a.text('statusText'), /快照.*运行中/); a.tick(5000); a.request().reply(d);
  assert.match(a.text('statusText'), /已过期/); noAddresses(a);
  for (const ts of [null, undefined, epoch + 600, 'invalid', 0]) {
    a.tick(5000); a.request().reply(snapshot({updated: '23:59:58', updatedEpoch: ts}));
    assert.match(a.text('statusText'), /时间未知/); noAddresses(a);
  }
  a.tick(5000); a.request().reply(snapshot({configError: '端口冲突'}));
  assert.match(a.text('barSub'), /端口冲突/); noAddresses(a);
});

test('P2 displays only clean addresses; unsupported host cannot enter P1', () => {
  const a = app({hash: ''}); assert.equal(a.ids.btnOpen.tag, 'button');
  a.request().reply(snapshot({webUrl: login, apiUrl: login, lanApiUrl: login}));
  for (const b of a.buttons) assert.ok(b.disabled);
  assert.equal(a.ids.btnOpen.disabled, true); assert.match(a.text('btnOpen'), /不支持/);
  assert.ok(Object.values(a.ids).every(n => !n.textContent.includes(fixtureKey)));
  a.tick(5000); a.request().reply(snapshot()); a.ids.copyWebUrl.click();
  assert.deepEqual(a.clipboard, [bare]); assert.deepEqual(a.opened, []);
});

test('P2 panelAddress contract is canonical loopback HTTP, explicit port and root path only', () => {
  // Production panelAddress contract: http://127/8:port/ or http://[::1]:port/,
  // decimal IPv4 octets 0..255 without leading zeroes, port 1..65535; no
  // credentials, query, fragment, alternate path or extra diagnostic output.
  for (const webUrl of ['http://127.0.0.0:1/', 'http://127.0.0.8:3430/',
    'http://127.255.255.255:65535/', 'http://[::1]:3430/']) {
    const a = app({bridge: true}); a.request().reply(snapshot({webUrl}));
    assert.equal(a.ids.copyWebUrl.disabled, false);
    assert.equal(a.text('vWebUrl'), webUrl); a.ids.copyWebUrl.click();
    assert.deepEqual(a.clipboard, [webUrl]); assert.deepEqual(a.opened, []);
    assert.deepEqual(a.writes, []);
  }
  const rejected = ['http://127.0.0.008:3430/', 'http://127.0.00.8:3430/',
    'http://127.0.0.256:3430/', 'http://127.0.0.1:0/', 'http://127.0.0.1:03430/',
    'http://127.0.0.1:65536/', 'http://localhost:3430/', 'https://127.0.0.1:3430/',
    bare + '?extra=1', bare + '?k=' + fixtureKey, bare + '#' + fixtureKey, bare + '#',
    bare + 'diagnostic', 'diagnostic ' + fixtureKey + '\n' + bare,
    bare + '\ndiagnostic ' + fixtureKey, 'http://user@127.0.0.1:3430/'];
  for (const webUrl of rejected) {
    const a = app({bridge: true}); a.request().reply(snapshot({webUrl}));
    assert.equal(a.ids.copyWebUrl.disabled, true); assert.equal(a.text('vWebUrl'), '—');
    a.ids.copyWebUrl.click(); assert.deepEqual(a.clipboard, []); assert.deepEqual(a.opened, []);
    assert.deepEqual(a.writes, []);
    assert.ok(Object.values(a.ids).every(n => !n.textContent.includes(fixtureKey)));
  }
});

test('P1 requires a click and a fresh controller callback; no DOM, copy or storage of the login link', () => {
  for (const [hash, base] of [['', bare], ['#status', 'http://[::1]:1/'], ['#status', 'http://127.7.0.42:65535/']]) {
    const a = app({bridge: true, hash}); a.request().reply(snapshot({webUrl: ''}));
    assert.equal(a.commands.length, 0); a.ids.btnOpen.click();
    const c = a.command(); assert.equal(c.cmd, 'sh /data/adb/modules/magpie/scripts/magpie.service webui-url');
    assert.equal(c.opts, '{}'); a.ids.btnOpen.click(); assert.equal(a.commands.length, 1);
    assert.ok(a.ids.btnOpen.disabled); assert.match(a.text('btnOpen'), /正在核验/);
    a.tick(5000); a.request().error(); assert.match(a.text('btnOpen'), /正在核验/);
    c.cb(0, base + '?k=' + fixtureKey + '\n'); assert.equal(a.win[c.name], undefined);
    assert.deepEqual(a.opened, [base + '?k=' + fixtureKey]); assert.deepEqual(a.clipboard, []);
    assert.deepEqual(a.writes, []); assert.ok(Object.values(a.ids).every(n => !n.textContent.includes(fixtureKey)));
    c.cb(0, login); assert.equal(a.opened.length, 1);
  }
});

test('P1 fails closed on controller failure or non-contract output, reports failure, allows retry', () => {
  const a = app({bridge: true});
  const samples = [[1, login], [0, bare], [0, 'http://localhost:3430/?k=x'],
    [0, 'http://192.0.2.8:3430/?k=x'], [0, 'http://127.0.0.1:65536/?k=x'],
    [0, 'http://127.0.0.256:3430/?k=x'], [0, 'http://127.00.0.1:3430/?k=x'],
    [0, 'http://127.0.0.008:3430/?k=x'], [0, login + '#fragment'],
    [0, login + '\nsecond line'], [0, 'diagnostic ' + fixtureKey + '\n' + login],
    [0, login + '?extra=x'], [0, login + '&extra=x']];
  for (const [rc, out] of samples) {
    a.ids.btnOpen.click(); const c = a.command(); c.cb(rc, out);
    assert.equal(a.win[c.name], undefined); assert.equal(a.ids.btnOpen.disabled, false);
    assert.deepEqual(a.opened, []); assert.match(a.text('toast'), /重试/);
  }
  assert.equal(a.commands.length, samples.length);
});

test('P1 timeout, late/double callbacks, and a hash change before dispatch cannot navigate', () => {
  const a = app({bridge: true}); a.ids.btnOpen.click(); const first = a.command();
  a.win.location.hash = '#status'; first.cb(0, login); assert.deepEqual(a.opened, []);
  a.ids.btnOpen.click(); const old = a.command(); a.tick(10000);
  assert.equal(a.win[old.name], undefined); assert.equal(a.ids.btnOpen.disabled, false);
  a.ids.btnOpen.click(); const next = a.command(); assert.notEqual(next.name, old.name);
  old.cb(0, login); assert.deepEqual(a.opened, []); assert.ok(a.ids.btnOpen.disabled);
  a.page('log'); next.cb(0, login); assert.deepEqual(a.opened, []);
  a.page('home'); a.ids.btnOpen.click(); a.command().cb(0, login); assert.deepEqual(a.opened, [login]);
});

test('bridge throw, async rejection and navigation rejection restore usable button without echoing errors', async () => {
  for (const bridge of [() => { throw Error(fixtureKey); }, () => Promise.reject(Error(fixtureKey))]) {
    const a = app({bridge}); a.ids.btnOpen.click(); await Promise.resolve();
    assert.equal(a.ids.btnOpen.disabled, false); assert.match(a.text('toast'), /重试/);
    assert.doesNotMatch(a.text('toast'), /test_only/); assert.deepEqual(a.opened, []);
    assert.equal(a.win[a.command().name], undefined);
  }
  const a = app({bridge: true, replaceError: true}); a.ids.btnOpen.click(); a.command().cb(0, login);
  assert.equal(a.ids.btnOpen.disabled, false); assert.match(a.text('toast'), /重试/);
});

test('clipboard rejection/false is not success and a late rejection never copies an invalidated address', async () => {
  let deny;
  const a = app({copyOK: false, clipboard: {writeText() { return new Promise((_, r) => { deny = r; }); }}});
  a.request().reply(snapshot()); a.ids.copyWebUrl.click(); deny(); await Promise.resolve();
  assert.match(a.text('toast'), /复制失败/); assert.deepEqual(a.clipboard, [bare]);
  a.ids.copyWebUrl.click(); a.tick(5000); a.request().error(); deny(); await Promise.resolve();
  assert.deepEqual(a.clipboard, [bare]);
});

test('an older clipboard rejection never overwrites a more recent copy', async () => {
  const replies = [];
  const a = app({clipboard: {writeText() { return new Promise((resolve, reject) => replies.push({resolve, reject})); }}});
  a.request().reply(snapshot()); a.ids.copyApiUrl.click(); a.ids.copyWebUrl.click();
  replies[1].resolve(); await Promise.resolve(); assert.match(a.text('toast'), /已复制/);
  replies[0].reject(); await Promise.resolve(); assert.deepEqual(a.clipboard, []);
});

test('nullable running is an explicit unknown, clears old PID/candidates/copy, and does not echo diagnostics', () => {
  const a = app({bridge: true}); a.request().reply(snapshot());
  assert.match(a.text('barSub'), /PID 123/); assert.ok(a.buttons.every(b => !b.disabled));
  a.tick(5000);
  // Even a mixed-version snapshot retaining old values must not expose them when unknown.
  a.request().reply(snapshot({running: null, configWarning: fixtureKey, diagnostic: fixtureKey}));
  assert.equal(a.text('statusText'), '快照：状态未知'); assert.equal(a.ids.statusDot.className, 'dot');
  noAddresses(a); assert.equal(a.text('tipApi'), ''); assert.match(a.text('barSub'), /采样/);
  assert.doesNotMatch(a.text('barSub'), /test_only|PID/);
  for (const b of a.buttons) b.click();
  assert.deepEqual(a.clipboard, []); assert.deepEqual(a.opened, []);
  // Boolean-only snapshots from older producers remain valid without a second state field.
  for (const running of [false, true]) {
    a.tick(5000); a.request().reply(snapshot({running}));
    assert.equal(a.text('statusText'), running ? '快照：运行中' : '快照：已停止');
  }
});

test('explicit process unknown still obeys sample freshness and configuration-error precedence', () => {
  const a = app();
  for (const [updatedEpoch, label] of [[epoch - 301, '快照已过期'], [undefined, '快照时间未知'],
    [epoch + 600, '快照时间未知'], [epoch, '快照：状态未知']]) {
    a.request().reply(snapshot({running: null, updatedEpoch}));
    assert.equal(a.text('statusText'), label); noAddresses(a); a.tick(5000);
  }
  a.request().reply(snapshot({running: null, configError: '端口冲突'}));
  assert.equal(a.text('statusText'), '快照：配置有误'); noAddresses(a);
  a.tick(5000); a.request().reply(snapshot({running: 'unknown'}));
  assert.match(a.text('statusText'), /读取失败/); noAddresses(a);
});

test('actual producer and real proc helper propagate all three states end-to-end', () => {
  const result = spawnSync('python3', [path.join(__dirname, 'test-process-status.py'), '--snapshots'],
    {cwd: root, timeout: 30000, encoding: 'utf8', env: {PATH: '/usr/bin:/bin'}});
  assert.equal(result.status, 0, result.stderr); assert.equal(result.stderr, '');
  const samples = JSON.parse(result.stdout);
  assert.equal(samples.length, 12);
  const stopped = ['no_process', 'nonserve_only'];
  const running = ['running', 'unknown_then_main'];
  for (const {scenario, snapshot: d} of samples) {
    const a = app(); a.request().reply(snapshot()); // Start with real UI state to be invalidated.
    a.tick(5000); a.request().reply(d);
    const expected = running.includes(scenario) ? true : stopped.includes(scenario) ? false : null;
    assert.equal(d.running, expected, scenario);
    if (expected === null) {
      assert.equal(a.text('statusText'), '快照：状态未知', scenario); noAddresses(a);
      assert.doesNotMatch(a.text('barSub'), /PID|fixture-private/);
      for (const key of ['pid', 'apiUrl', 'apiUrlRoot', 'webUrl', 'lanIp', 'lanApiUrl', 'lanWebUrl']) {
        assert.equal(d[key], '', scenario + ':' + key);
      }
    } else {
      assert.equal(a.text('statusText'), expected ? '快照：运行中' : '快照：已停止', scenario);
      assert.equal(a.ids.copyApiUrl.disabled, false);
      assert.equal(a.ids.copyWebUrl.disabled, !expected);
      if (expected) assert.match(a.text('barSub'), /PID 42/);
      else assert.doesNotMatch(a.text('barSub'), /PID/);
    }
  }
});

test('process unknown never bypasses P1 verification or disables a fresh controller retry', () => {
  const a = app({bridge: true}); a.request().reply(snapshot({running: null, webUrl: login}));
  noAddresses(a); assert.equal(a.ids.btnOpen.disabled, false); assert.equal(a.commands.length, 0);
  for (const [code, out] of [[0, bare], [1, login]]) {
    a.ids.btnOpen.click(); const c = a.command();
    assert.equal(c.cmd, 'sh /data/adb/modules/magpie/scripts/magpie.service webui-url');
    c.cb(code, out); assert.deepEqual(a.opened, []); assert.equal(a.ids.btnOpen.disabled, false);
  }
  a.ids.btnOpen.click(); a.command().cb(0, login);
  assert.deepEqual(a.opened, [login]); assert.deepEqual(a.clipboard, []); assert.deepEqual(a.writes, []);
  assert.ok(Object.values(a.ids).every(n => !n.textContent.includes(fixtureKey)));
});

test('late clipboard rejection after a producer unknown cannot copy the old candidate', async () => {
  let deny;
  const a = app({clipboard: {writeText() { return new Promise((_, reject) => { deny = reject; }); }}});
  a.request().reply(snapshot()); a.ids.copyApiUrl.click();
  a.tick(5000); a.request().reply(snapshot({running: null})); noAddresses(a);
  deny(); await Promise.resolve(); assert.deepEqual(a.clipboard, []);
  assert.doesNotMatch(a.text('toast'), /已复制/);
});

test('producer emits the legacy clock plus an absolute sample time, mode 0600 and no raw bad config', () => {
  const w = fs.mkdtempSync(path.join(os.tmpdir(), 'magpie-webui.'));
  try {
    for (const d of ['scripts', 'webroot', 'run', 'stub']) fs.mkdirSync(path.join(w, d));
    fs.copyFileSync(path.join(root, 'scripts/status.sh'), path.join(w, 'scripts/status.sh'));
    fs.copyFileSync(path.join(root, 'scripts/lib.sh'), path.join(w, 'scripts/lib.sh'));
    // No service or network probes. A 'running' fixture uses only the test shell's PID and a stub controller.
    fs.appendFileSync(path.join(w, 'scripts/lib.sh'), '\nmagpie_main_pid() { [ "$TEST_RUNNING" = 1 ] && echo "$$"; }\n' +
      'magpie_rss_mb() { echo 1; }\nlan_ip() { return 1; }\n');
    fs.writeFileSync(path.join(w, 'scripts/magpie.service'), '#!/bin/sh\n[ "$1" = panel-url ] || exit 9\n' +
      'printf "%s\\n" "$TEST_PANEL"\nexit "$TEST_RC"\n');
    const conf = path.join(w, 'scripts/magpie.config');
    // The temporary path is provided via environment, never inserted as shell source.
    fs.writeFileSync(conf, 'echo fixture-config-chatter\nmagpie_path="$TEST_DATA"\nMAGPIE_ADDR="$TEST_ADDR"\nMAGPIE_WEB_ADDR="127.0.0.1:3430"\n');
    const produce = (addr, panel, rc = 0) => spawnSync('sh', ['scripts/status.sh', '--webonly'], {cwd: w, timeout: 10000,
      env: {PATH: path.join(w, 'stub') + ':/usr/bin:/bin', MAGPIE_CONF: conf, TEST_DATA: w, TEST_ADDR: addr,
        TEST_RUNNING: panel === undefined ? '0' : '1', TEST_PANEL: panel || '', TEST_RC: String(rc)}});
    const f = path.join(w, 'webroot/status.json');
    fs.writeFileSync(path.join(w, 'stub/date'), `#!/bin/sh\necho '${epoch} 22:13:20'\n`, {mode: 0o700});
    for (const [addr, bad] of [['127.0.0.1:3425', false], [login, true], ['127.0.0.1:3430', true]]) {
      const result = produce(addr); assert.equal(result.status, 0); assert.equal(result.stdout.length, 0);
      const raw = fs.readFileSync(f, 'utf8'), d = JSON.parse(raw); assert.ok(!raw.includes(fixtureKey));
      assert.equal(d.updatedEpoch, epoch); assert.equal(d.updated, '22:13:20'); assert.equal(d.running, false);
      assert.equal(!!d.configError, bad); assert.equal(!!d.apiUrl, !bad); assert.equal(d.webUrl, '');
      assert.equal(fs.statSync(f).mode & 0o777, 0o600);
      assert.equal(fs.statSync(path.join(w, 'webroot/lastlog.txt')).mode & 0o777, 0o600);
    }
    for (const [panel, rc, expected] of [[bare, 0, bare], ['http://[::1]:3430/', 0, 'http://[::1]:3430/'],
      [login, 0, ''], ['note: ' + fixtureKey + '\n' + bare, 0, ''], ['http://127.0.0.1:7777/', 0, ''], [bare, 1, '']]) {
      assert.equal(produce('127.0.0.1:3425', panel, rc).status, 0);
      const raw = fs.readFileSync(f, 'utf8'); assert.ok(!raw.includes(fixtureKey));
      assert.equal(JSON.parse(raw).webUrl, expected);
    }
    fs.writeFileSync(path.join(w, 'stub/date'), '#!/bin/sh\nexit 1\n');
    assert.equal(produce('127.0.0.1:3425').status, 0); assert.equal(JSON.parse(fs.readFileSync(f)).updatedEpoch, 0);
    const previous = fs.readFileSync(f, 'utf8');
    fs.writeFileSync(path.join(w, 'stub/chmod'), '#!/bin/sh\nexit 1\n', {mode: 0o700});
    assert.equal(produce('127.0.0.1:3430').status, 1); assert.equal(fs.readFileSync(f, 'utf8'), previous);
    assert.deepEqual(fs.readdirSync(path.join(w, 'webroot')).sort(), ['lastlog.txt', 'status.json']);
  } finally { fs.rmSync(w, {recursive: true, force: true}); }
});

const storePrefix = 'sh /data/adb/modules/magpie/action.sh storage ';
const report = (extra = {}) => JSON.stringify({mode: 'keep', total: 100, binary: 20, cache: 40,
  config: 30, bun: 15, backup: 2, usage: 1, rejected: 0, bunRuntime: 5, bunShared: 6, bunFree: 9,
  model: 7, plugins: 20, history: 3, configAssets: 4, configOther: 9, runtime: 4, otherData: 6, module: 2,
  bunPluginShared: 6, core: 16, logs: 2, ...extra}) + '\n';
function storageApp(bridge = true) {
  const a = app({bridge}); a.page('storage'); a.tick(32); return a;
}

test('Web opens the module home and storage is reachable without a panel request', () => {
  for (const hash of ['', '#status', '#unknown']) {
    const a = app({bridge: true, hash});
    assert.ok(a.ids['page-home'].classList.has('active'));
    assert.equal(a.request().file, 'status.json'); a.request().reply(snapshot());
    a.tick(5000); a.request().reply(snapshot());
    a.win.emit('pagehide'); a.win.emit('pageshow');
    assert.deepEqual(a.commands.map(c => c.cmd), []);
    a.page('storage'); assert.ok(a.ids['page-storage'].classList.has('active'));
    a.tick(32); assert.deepEqual(a.commands.map(c => c.cmd), [storePrefix + 'report']);
    a.command().cb(0, report()); assert.equal(a.text('storeTotal'), '100 KiB');
    a.page('home'); assert.equal(a.ids.btnOpen.disabled, false);
    assert.equal(a.commands.length, 1); assert.deepEqual(a.opened, []);
  }
});

test('storage paints before scanning, cancels queued reads and shares one in-flight scan', () => {
  const a = app({bridge: true, spawn: true});
  a.page('storage'); assert.ok(a.ids['page-storage'].classList.has('active'));
  assert.equal(a.commands.length, 0); assert.match(a.text('storeMessage'), /正在统计存储占用/);
  assert.ok(a.ids.storeRefresh.disabled && a.ids.storeOverview.hidden && a.ids.storeActions.hidden);
  a.tick(16); assert.equal(a.commands.length, 0); a.page('home'); a.tick(50);
  assert.equal(a.commands.length, 0);
  a.page('storage'); a.tick(16); a.hide(true); a.tick(50); assert.equal(a.commands.length, 0);
  a.hide(false); a.tick(32); const first = a.command();
  assert.equal(first.cmd, 'sh'); assert.deepEqual(JSON.parse(first.args), ['/data/adb/modules/magpie/action.sh', 'storage', 'report']);
  assert.equal(first.opts, '{}'); a.ids.storeRefresh.click(); assert.equal(a.commands.length, 1);
  a.page('log'); assert.equal(a.request().file, 'lastlog.txt');
  a.page('storage'); a.tick(32); const fresh = a.command().child;
  assert.equal(fresh, first.child); assert.equal(a.commands.length, 1);
  assert.ok(a.ids.storeOverview.hidden && a.ids.storeRefresh.disabled);
  fresh.stderr.emit('data', fixtureKey); fresh.stdout.emit('data', report());
  assert.ok(a.ids.storeOverview.hidden); fresh.emit('exit', 0);
  assert.equal(a.text('storeTotal'), '100 KiB'); assert.equal(a.text('storeMessage'), '');
  assert.ok(!a.ids.storeRefresh.disabled && !a.ids.storeMessage.classList.has('loading'));
  assert.deepEqual(a.writes, []);
  a.ids.config.click(); a.ids.storeApply.click(); assert.equal(a.command().cmd, storePrefix + 'config');
  a.command().cb(0, ''); a.tick(32); assert.equal(a.commands.length, 2); assert.equal(a.text('config'), '当前');
});

test('async scan fails closed and permits retry, legacy exec also waits for paint', async () => {
  for (const failure of ['throw', 'reject', 'timeout', 'error', 'nonzero', 'invalid', 'oversize']) {
    const a = app({bridge: true, hash: '#storage', spawn() {
      if (failure === 'throw') throw Error(fixtureKey);
      if (failure === 'reject') return Promise.reject(Error(fixtureKey));
    }});
    a.tick(32); await Promise.resolve(); const child = a.command().child;
    if (failure === 'timeout') a.tick(60000);
    if (failure === 'error') child.emit('error', Error(fixtureKey));
    child.stdout.emit('data', failure === 'invalid' ? fixtureKey : failure === 'oversize' ? ' '.repeat(5000) + report() : report());
    child.emit('exit', failure === 'nonzero' ? 1 : 0);
    assert.match(a.text('storeMessage'), /读取失败/); assert.equal(a.commands.length, 1);
    assert.ok(!a.ids.storeMessage.classList.has('loading') && !a.ids.storeRefresh.disabled && a.ids.storeActions.hidden);
    a.ids.storeRefresh.click(); a.tick(32); assert.equal(a.commands.length, 2);
  }
  for (const noFrames of [true, false]) {
    const a = app({bridge: true, noFrames}); a.page('storage');
    assert.equal(a.commands.length, 0); a.tick(32); assert.equal(a.command().cmd, storePrefix + 'report');
    a.command().cb(0, report()); assert.equal(a.text('storeTotal'), '100 KiB');
  }
});

test('storage reuses one result across tabs and resume until manual refresh or a new document', () => {
  const a = storageApp(); a.command().cb(0, report());
  a.ids.purge.click(); a.page('home'); a.page('log'); a.page('storage'); a.tick(1000);
  assert.equal(a.commands.length, 1); assert.ok(!a.ids.storeOverview.hidden && !a.ids.storeActions.hidden);
  assert.ok(a.ids.storeConfirm.hidden); a.ids.storeApply.click(); assert.equal(a.commands.length, 1);
  const stamp = a.text('storeUpdated'); assert.match(stamp, /^更新于 \d\d-\d\d \d\d:\d\d:\d\d$/);
  a.ids.storeRefresh.click(); a.tick(16); a.page('home'); a.page('storage'); a.tick(32);
  assert.equal(a.commands.length, 1); assert.ok(!a.ids.storeActions.hidden && !a.ids.storeRefresh.disabled);
  a.win.emit('pagehide'); a.tick(86400000); a.win.emit('pageshow'); a.tick(100);
  assert.equal(a.text('storeUpdated'), stamp); assert.equal(a.commands.length, 1);
  a.ids.storeRefresh.click(); a.ids.storeRefresh.click(); a.tick(32);
  assert.equal(a.commands.length, 2); assert.equal(a.text('storeUpdated'), stamp);
  assert.ok(!a.ids.storeOverview.hidden && a.ids.storeActions.hidden);
  a.tick(4000); a.command().cb(0, report({total: 2048, binary: 1968, cache: 40, config: 30, runtime: 4, otherData: 6}));
  assert.equal(a.text('storeTotal'), '2 MiB'); assert.notEqual(a.text('storeUpdated'), stamp);
  assert.deepEqual(a.writes, []);
  const b = storageApp(); assert.equal(b.commands.length, 1); assert.equal(b.text('storeUpdated'), '');
  assert.ok(b.ids.storeOverview.hidden);
});

test('storage accepts a completed read off-tab without navigating, and preserves the last good sample on failure', () => {
  const a = storageApp(); a.page('home'); a.tick(1400); a.command().cb(0, report());
  assert.ok(a.ids['page-home'].classList.has('active')); assert.equal(a.request().file, 'status.json');
  a.page('storage'); a.tick(32); assert.equal(a.commands.length, 1);
  const stamp = a.text('storeUpdated'); assert.ok(stamp);
  a.ids.storeRefresh.click(); a.tick(32); const failed = a.command(); a.tick(60000);
  failed.cb(0, report({total: 500, binary: 420, cache: 40, config: 30, runtime: 4, otherData: 6})); a.page('home'); a.page('storage'); a.tick(32);
  assert.equal(a.commands.length, 2); assert.equal(a.text('storeUpdated'), stamp);
  assert.match(a.text('storeMessage'), /读取失败.*上次/); assert.equal(a.text('storeTotal'), '100 KiB');
  assert.ok(!a.ids.storeOverview.hidden && a.ids.storeActions.hidden);
  a.ids.purge.click(); a.ids.storeApply.click(); assert.equal(a.commands.length, 2);
  a.ids.storeRefresh.click(); a.tick(32); a.command().cb(0, report({total: 400, binary: 320, cache: 40, config: 30, runtime: 4, otherData: 6}));
  assert.equal(a.text('storeTotal'), '400 KiB'); assert.ok(!a.ids.storeActions.hidden);
});

test('storage reads on demand, counts nested items once and handles an empty directory', () => {
  const a = storageApp(); assert.equal(a.command().cmd, storePrefix + 'report');
  assert.equal(a.command().opts, '{}'); assert.ok(a.request().aborted);
  a.ids.storeRefresh.click(); assert.equal(a.commands.length, 1);
  a.command().cb(0, report()); assert.equal(a.ids.storeOverview.hidden, false);
  assert.equal(a.text('storeTotal'), '100 KiB'); assert.equal(a.text('size-other'), '10 KiB');
  for (const [k, pct] of Object.entries({binary: 20, cache: 40, config: 30, other: 10})) {
    assert.equal(a.ids['meter-' + k].style.width, pct + '%');
  }
  assert.ok(a.ids.keep.disabled); assert.ok(a.ids['clean-rejected'].disabled);
  a.tick(60000); assert.equal(a.commands.length, 1); assert.equal(a.requests.length, 1);
  const empty = Object.fromEntries(Object.keys(JSON.parse(report())).map(k => [k, k === 'mode' ? 'keep' : 0]));
  a.ids.storeRefresh.click(); a.tick(32); a.command().cb(0, report(empty));
  assert.equal(a.text('storeTotal'), '0 KiB'); assert.equal(a.ids['meter-other'].style.width, '0%');
  assert.equal(a.text('detail-plugins'), '0 KiB'); assert.match(a.text('detail-bun-note'), /暂无/);
  assert.doesNotMatch(a.text('detail-plugins-note'), /已计入/);
  a.ids.storeRefresh.click(); a.tick(32); a.command().cb(0, report({total: 1572864, binary: 1572864 - 80}));
  assert.equal(a.text('storeTotal'), '1.5 GiB');
});

test('each storage action requires confirmation and preserves the sample until manual refresh', () => {
  for (const op of ['keep', 'config', 'purge', 'clean-bun', 'clean-backup', 'clean-rejected', 'clean-usage']) {
    const a = storageApp(); a.command().cb(0, report({mode: op === 'keep' ? 'config' : 'keep', rejected: 1}));
    a.ids[op].click(); assert.equal(a.ids.storeConfirm.hidden, false);
    assert.equal(a.ids.storeConfirm.anchor, a.ids[op]); assert.equal(a.commands.length, 1);
    assert.match(a.text('storeQuestion'), op.startsWith('clean-') ? /立即删除.*停服/ : /仅保存策略/);
    a.ids.storeCancel.click(); a.ids.storeApply.click(); assert.equal(a.commands.length, 1);
    a.ids[op].click(); a.ids.storeApply.click(); a.ids.storeApply.click();
    const task = a.command(); assert.equal(task.cmd, storePrefix + op); assert.equal(a.commands.length, 2);
    const stamp = a.text('storeUpdated'); a.tick(2000);
    task.cb(0, fixtureKey); task.cb(0, ''); a.tick(32); assert.equal(a.commands.length, 2);
    assert.equal(a.win[task.name], undefined); assert.equal(a.text('storeUpdated'), stamp);
    a.page('home'); a.page('storage'); a.tick(32); assert.equal(a.commands.length, 2);
    assert.ok(a.ids[op].disabled && !a.ids.storeActions.hidden);
    if (op.startsWith('clean-')) assert.match(a.text('storeMessage'), /清理完成.*刷新/);
    else assert.equal(a.text(op), '当前');
    a.ids.storeRefresh.click(); a.tick(32); assert.equal(a.command().cmd, storePrefix + 'report');
    assert.ok(Object.values(a.ids).every(n => !n.textContent.includes(fixtureKey)));
    a.command().cb(0, report()); assert.equal(a.text('keep'), '当前');
  }
});

test('storage rejects malformed sizes, untrusted modes and diagnostics without leaking output', () => {
  const a = storageApp(); a.command().cb(0, report());
  assert.equal(a.text('detail-bun-cache'), '15 KiB');
  assert.equal(a.text('detail-plugins'), '20 KiB');
  assert.match(a.text('detail-bun-note'), /共享 6 KiB.*释放 9 KiB/);
  for (const out of ['{', 'null', report() + fixtureKey, report({mode: 'purge; ' + fixtureKey}),
    report({config: -1}), report({usage: 0.5}), report({backup: '2'}), report({total: 10}),
    report({model: 21}), report({usage: 4}), report({logs: 5}), report({core: 19}), report({total: 101}),
    report({bun: undefined}), report({total: 2 ** 54}), report({rejected: 20}), report({bunShared: 16}),
    report({bunFree: 8}), report({configOther: 4}), report({bunPluginShared: 7, configOther: 10}),
    report({diagnostic: fixtureKey}), ' '.repeat(4097) + report()]) {
    a.ids.storeRefresh.click(); a.tick(32); a.command().cb(0, out); assert.match(a.text('storeMessage'), /读取失败/);
    assert.ok(a.ids.storeActions.hidden && !a.ids.storeOverview.hidden && !a.ids.storeDetails.hidden);
    assert.equal(a.text('detail-plugins'), '20 KiB');
    a.ids.purge.click(); a.ids.storeApply.click(); assert.ok(a.commands.every(c => c.cmd === storePrefix + 'report'));
    assert.ok(Object.values(a.ids).every(n => !n.textContent.includes(fixtureKey)));
  }
  a.ids.storeRefresh.click(); a.tick(32); a.command().cb(1, report()); assert.ok(a.ids.storeActions.hidden);
});

test('storage ignores stale callbacks and cancels confirmation across tabs, visibility and timeout', () => {
  const a = storageApp(), old = a.command(); a.tick(60000); assert.equal(a.win[old.name], undefined);
  a.ids.storeRefresh.click(); a.tick(32); old.cb(0, report()); assert.ok(a.ids.storeActions.hidden);
  a.command().cb(0, report()); a.ids.purge.click(); a.hide(true); a.hide(false); a.tick(32);
  a.ids.storeApply.click(); assert.equal(a.commands.length, 2);
  a.ids.config.click(); a.ids.storeApply.click(); const save = a.command(); a.tick(30000);
  assert.match(a.text('storeMessage'), /未确认/); assert.equal(a.win[save.name], undefined);
  a.ids.storeRefresh.click(); a.tick(32); const fresh = a.command(); save.cb(0, ''); assert.equal(a.command(), fresh);
  fresh.cb(0, report()); a.ids['clean-usage'].click(); a.ids.storeApply.click(); const clean = a.command();
  a.win.emit('pagehide'); clean.cb(0, ''); assert.equal(a.command(), clean); assert.equal(a.text('toast'), '');
  a.win.emit('pageshow'); a.tick(32); assert.equal(a.command(), clean);
  assert.match(a.text('storeMessage'), /未确认/); assert.ok(a.ids.storeActions.hidden);
  a.ids.storeRefresh.click(); a.tick(32); const read = a.command(); a.tick(60000); read.cb(0, report());
  assert.match(a.text('storeMessage'), /读取失败/); assert.ok(a.ids.storeActions.hidden);
});

test('storage host exceptions, missing bridge and failed cleanup leave no active actions', async () => {
  assert.match(storageApp(false).text('storeMessage'), /不支持/);
  for (const bridge of [() => { throw Error(fixtureKey); }, () => Promise.reject(Error(fixtureKey))]) {
    const a = storageApp(bridge); await Promise.resolve(); assert.match(a.text('storeMessage'), /读取失败/);
    assert.equal(a.win[a.command().name], undefined); assert.equal(a.ids.storeRefresh.disabled, false);
  }
  const a = storageApp(); a.command().cb(0, report()); a.ids['clean-bun'].click(); a.ids.storeApply.click();
  a.command().cb(1, fixtureKey); assert.match(a.text('storeMessage'), /停止/); assert.ok(a.ids.storeActions.hidden);
  assert.equal(a.text('toast'), ''); assert.equal(a.commands.length, 2); assert.deepEqual(a.writes, []);
});

test('direct storage link skips panel navigation and cancels a pending redirect', () => {
  const a = app({bridge: true, hash: '#storage'}); a.tick(32);
  assert.deepEqual(a.commands.map(c => c.cmd), [storePrefix + 'report']);
  assert.equal(a.requests.length, 0); a.command().cb(0, report());
  a.page('home'); a.hide(true); a.hide(false); a.tick(32);
  assert.equal(a.request().file, 'status.json'); assert.equal(a.commands.length, 1);
  a.ids.btnOpen.click(); a.command().cb(0, login); assert.deepEqual(a.opened, [login]);
  const b = app({bridge: true}); b.ids.btnOpen.click(); const first = b.command();
  b.win.location.hash = '#storage'; b.win.emit('hashchange'); b.tick(32); first.cb(0, login);
  assert.deepEqual(b.opened, []); assert.equal(b.command().cmd, storePrefix + 'report');
  const c = app({bridge: true, hidden: true, hash: '#storage'});
  assert.equal(c.commands.length, 0); c.hide(false); c.tick(32);
  assert.deepEqual(c.commands.map(task => task.cmd), [storePrefix + 'report']);
});

test('storage rejects legacy and incomplete reports, and checks every numeric field', () => {
  const a = storageApp(), data = JSON.parse(report());
  a.command().cb(0, JSON.stringify(Object.fromEntries(Object.entries(data).slice(0, 9))));
  a.page('home'); a.page('storage'); a.tick(1000);
  assert.equal(a.commands.length, 1); assert.match(a.text('storeMessage'), /读取失败/);
  for (const key of Object.keys(data).filter(k => k !== 'mode')) {
    for (const bad of [undefined, '0', -1, 0.5, 2 ** 53, null, false]) {
      a.ids.storeRefresh.click(); a.tick(32); a.command().cb(0, report({[key]: bad}));
      assert.ok(a.ids.storeDetails.hidden && a.ids.storeOverview.hidden && a.ids.storeActions.hidden, key);
      assert.equal(a.text('storeUpdated'), '');
    }
  }
});

test('storage maps all detail rows and never replaces zero reclaimable with cache usage', () => {
  const a = storageApp(); a.command().cb(0, report({bunFree: 0, bunShared: 15}));
  for (const [key, size] of Object.entries({core: 16, 'bin-other': 4, 'bun-runtime': 5, model: 7,
    plugins: 20, 'bun-cache': 15, 'cache-other': 13, history: 3, config: 13, logs: 2, other: 8, module: 2})) {
    assert.equal(a.text('detail-' + key), size + ' KiB');
  }
  const stamp = a.text('storeUpdated');
  assert.match(a.text('detail-plugins-note'), /6 KiB/);
  assert.match(a.text('detail-bun-note'), /共享 15 KiB.*释放 0 KiB/);
  a.ids['clean-bun'].click(); assert.match(a.text('storeQuestion'), /占用 15 KiB.*释放 0 KiB/);
  a.ids.storeApply.click(); a.command().cb(0, ''); a.tick(1500);
  a.ids.config.click(); a.ids.storeApply.click(); a.command().cb(0, '');
  assert.equal(a.text('config'), '当前'); assert.match(a.text('storeMessage'), /清理完成.*刷新/);
  assert.equal(a.commands.length, 3); assert.equal(a.text('storeUpdated'), stamp);
  assert.ok(a.ids['clean-bun'].disabled); assert.equal(a.text('detail-bun-cache'), '15 KiB');
});
