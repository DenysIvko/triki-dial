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
    querySelector: element, focus() {}
  };
  const links = ['file.dmg', 'file.exe'].map(pathname => Object.assign(element(pathname), {pathname}));
  const document = {
    getElementById: element, querySelector: element, querySelectorAll: () => links,
    createElement: () => ({}), head: {appendChild: s => scripts.push(s.src)},
    referrer: 'https://example.test/hidden?private=yes',
    get cookie() { return 'other_ga=keep; triki_ga=123; triki_ga_06C6SW984W=456'; },
    set cookie(v) { cookies.push(v); }
  };
  const location = {hostname, origin: 'https://' + hostname, search: '?utm_source=test&private=yes', reload() {}};
  const window = {addEventListener(event, fn) { this[event] = fn; }};
  vm.runInNewContext(site('analytics.js'), {
    window, document, location, URL, URLSearchParams,
    localStorage: {getItem: k => storage.get(k), setItem: (k,v) => storage.set(k,v)}
  });
  return {element, scripts, cookies, links, window};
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
  next.element('.demo').keydown({key: 'Enter'});
  next.element('.demo').keydown({key: 'ArrowRight'});
  assert.equal(layer.slice(3).map(e => e[1]).join(','), 'download_macos,download_windows,demo_start');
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
    assert.equal(second.window.dataLayer.some(e => e[0] === 'event'), false);
  }
});
