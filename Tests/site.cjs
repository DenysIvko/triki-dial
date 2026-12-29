const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const test = require('node:test');
const site = file => fs.readFileSync('Site/' + file, 'utf8');
const host = 'triki.kivdra.com';
const url = 'https://' + host + '/';

test('discovery files, installer links and social cards agree with the canonical page', () => {
  const page = site('index.html');
  const app = JSON.parse(page.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/)[1]);
  assert.equal(app.url, url);
  assert.equal(app['@type'], 'SoftwareApplication');
  assert.equal(app.downloadUrl.length, 2);
  assert.ok(page.includes('rel="canonical" href="' + url + '"'));
  assert.ok(page.includes('property="og:image" content="' + app.image + '"'));
  assert.ok(fs.existsSync('Site/' + new URL(app.image).pathname.slice(1)));
  assert.match(site('robots.txt'), /User-agent: \*\s+Allow: \/\s+Sitemap: https:\/\/triki\.kivdra\.com\/sitemap.xml/);
  assert.ok(site('sitemap.xml').includes('<loc>' + url + '</loc>'));
  assert.ok(site('llms.txt').includes(url + 'index.md'));
  for (const link of app.downloadUrl) {
    assert.ok(page.includes('href="' + link + '"'));
    assert.ok(site('index.md').includes(link));
  }
  assert.doesNotMatch(page, /googletagmanager|google-analytics\.com/);
});

function visit(storage = new Map(), hostname = host) {
  const elements = {}, scripts = [], cookies = [];
  const element = id => elements[id] ??= {
    addEventListener(event, fn) { this[event] = fn; },
    dispatchEvent(event) { this[event.type]?.(event); },
    querySelector: element, focus() {},
    children: [], appendChild(child) { this.children.push(child); },
    classList: {toggle() {}}, style: {setProperty() {}}, setAttribute() {},
    firstElementChild: {setAttribute() {}}, setPointerCapture() {},
    getBoundingClientRect: () => ({top: 0, left: 0, width: 100, height: 100})
  };
  const downloads = site('index.html').split('<div class="downloads">')[1].split('</div>')[0];
  const links = Array.from(downloads.matchAll(/<a href="([^"]+)"/g), ([, href]) =>
    Object.assign(element(href), {href}));
  const document = {
    getElementById: element, querySelector: element, querySelectorAll: () => links,
    createElement: tag => element(Symbol(tag)), head: {appendChild: s => scripts.push(s.src)},
    referrer: 'https://example.test/hidden?private=yes',
    get cookie() { return 'other_ga=keep; triki_ga=123; triki_ga_06C6SW984W=456'; },
    set cookie(v) { cookies.push(v); }
  };
  const location = {hostname, origin: 'https://' + hostname, search: '?utm_source=test&private=yes', reload() {}};
  const window = {addEventListener(event, fn) { this[event] = fn; }};
  const context = vm.createContext({
    window, document, location, URL, URLSearchParams, Event, setTimeout() {}, clearTimeout() {},
    localStorage: {getItem: k => storage.get(k), setItem: (k,v) => storage.set(k,v)}
  });
  vm.runInContext(site('dial.js'), context);
  vm.runInContext(site('analytics.js'), context);
  const events = () => Array.from(window.dataLayer.slice(3), command => Array.from(command));
  return {element, scripts, cookies, links, window, events};
}

test('no Google requests until opt-in, no tracking on other hosts, revoke and opt back in', () => {
  const storage = new Map();
  const first = visit(storage);
  first.links[0].click();
  assert.equal(first.scripts.length, 0);
  assert.equal(first.window.dataLayer, undefined);
  first.element('decline').onclick();
  const next = visit(storage);
  assert.equal(next.element('analytics-choice').hidden, true);
  assert.equal(next.scripts.length, 0);
  next.element('manage-analytics').onclick();
  next.element('accept').onclick();
  assert.equal(next.scripts.length, 1);
  assert.match(next.scripts[0], /gtag\/js\?id=G-06C6SW984W$/);
  const layer = next.window.dataLayer;
  assert.equal(layer[0][2].ad_storage, 'denied');
  assert.equal(layer[2][2].campaign_source, 'test');
  assert.ok(!JSON.stringify(layer).includes('private'));
  next.links.forEach(link => link.click());
  next.links[0].click();
  next.links[1].href = 'https://example.test/other.exe';
  next.links[1].click();
  assert.deepEqual(next.events(), [
    ['event', 'download_macos'], ['event', 'download_windows'], ['event', 'download_macos']
  ]);
  assert.equal(visit(storage).scripts.length, 1);
  assert.equal(visit(storage, 'localhost').scripts.length, 0);
  next.element('decline').onclick();
  assert.equal(next.window['ga-disable-G-06C6SW984W'], true);
  assert.equal(next.cookies.filter(c => c.startsWith('triki_')).length, 2);
  assert.equal(next.cookies.length, 2);
  assert.equal(visit(storage).scripts.length, 0);
  next.element('accept').onclick();
  assert.equal(next.window['ga-disable-G-06C6SW984W'], false);
});

test('another tab can revoke consent or clear saved settings', () => {
  for (const clear of [false, true]) {
    const storage = new Map();
    const first = visit(storage);
    first.element('accept').onclick();
    const second = visit(storage);
    const key = 'triki-analytics-v1';
    const disabled = 'ga-disable-G-06C6SW984W';
    second.window.storage({key});
    assert.equal(second.window[disabled], false);
    if (clear) storage.clear();
    else first.element('decline').onclick();
    second.window.storage({key: 'unrelated'});
    assert.equal(second.window[disabled], false);
    second.window.storage({key: clear ? null : key});
    assert.equal(second.window[disabled], true);
    second.links[0].click();
    second.element('next').onclick();
    second.element('center').onclick();
    assert.equal(second.window.dataLayer.some(e => e[0] === 'event'), false);
  }
});

test('wheel milestones describe state changes once per page, without input values', () => {
  const {element, events} = visit();
  const dial = element('.dial');
  element('next').onclick();
  element('accept').onclick();
  element('items').children[1].onclick(); // already selected
  dial.keydown({key: 'Enter', target: element('center')}); // native click follows
  dial.wheel({deltaY: 1, ctrlKey: true});
  assert.deepEqual(events(), []);
  dial.keydown({key: 'ArrowLeft', preventDefault() {}});
  assert.deepEqual(events(), [['event', 'web_wheel_change']]);
  dial.keydown({key: 'Enter', target: dial});
  assert.equal(element('selection').textContent, '42%');
  assert.deepEqual(events()[1], ['event', 'web_wheel_confirm']);
  const ring = element('ring');
  const start = {pointerId: 1, button: 0, clientX: 50, clientY: 0};
  ring.onpointerdown(start);
  ring.onpointermove(start);
  assert.equal(events().length, 2);
  ring.onpointermove({...start, clientX: 100, clientY: 50});
  assert.equal(element('selection').textContent, '67%');
  assert.deepEqual(events()[2], ['event', 'web_volume_adjust']);
  ring.onlostpointercapture(start);
  element('next').onclick();
  element('center').onclick();
  dial.wheel({deltaY: 1, timeStamp: 200, preventDefault() {}});
  element('center').onclick();
  assert.equal(events().length, 3);
});

test('consent does not replay prior use, volume limits and closing are not milestones', () => {
  const {element, events} = visit();
  element('center').onclick();
  for (let i = 0; i < 30; i++) element('prev').onclick();
  element('accept').onclick();
  element('prev').onclick(); // already muted
  element('center').onclick(); // close volume
  assert.deepEqual(events(), []);
  element('center').onclick(); // confirm default item without changing selection
  element('next').onclick();
  assert.deepEqual(events(), [['event', 'web_wheel_confirm'], ['event', 'web_volume_adjust']]);
});
