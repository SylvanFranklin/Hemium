// End-to-end test of the packaged app. Only disposable profiles get a private
// DevTools pipe and a mock keychain. The installed app has neither test flag.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const executable = resolve('.build/Hemium.app/Contents/MacOS/Hemium');
const importer = resolve('.build/hemium');
const readJson = async file => JSON.parse(await readFile(file, 'utf8'));
const writeJson = (file, obj) => writeFile(file, JSON.stringify(obj));

async function until(message, check, timeout = 20_000) {
  const deadline = Date.now() + timeout;
  let error;
  do {
    try {
      const result = await check();
      if (result) return result;
    } catch (e) {
      error = e;
    }
    await delay(150);
  } while (Date.now() < deadline);
  throw new Error(message, { cause: error });
}

class TestBrowser {
  #process;
  #exit;
  #nextId = 1;
  #pending = new Map();
  #diagnostics = '';
  #failure;

  constructor(directory, first, livePackages) {
    this.#process = spawn(executable, [
      '--user-data-dir=' + directory, '--use-mock-keychain', '--remote-debugging-pipe',
      '--no-first-run',
      ...(!livePackages ? ['--disable-background-networking'] : []),
      ...(first ? ['--hemium-import'] : []), 'about:blank',
    ], { stdio: ['ignore', 'ignore', 'pipe', 'pipe', 'pipe'] });
    this.#exit = new Promise(resolve => {
      this.#process.once('close', (code, signal) => resolve({ code, signal }));
    });
    this.#process.stderr.setEncoding('utf8').on('data', chunk => {
      this.#diagnostics = (this.#diagnostics + chunk).slice(-2048);
    });
    let buffer = '';
    this.#process.stdio[4].setEncoding('utf8').on('data', chunk => {
      buffer += chunk;
      for (let end; (end = buffer.indexOf('\0')) !== -1;) {
        const message = JSON.parse(buffer.slice(0, end));
        buffer = buffer.slice(end + 1);
        const task = this.#pending.get(message.id);
        if (task) {
          if (message.error) task.reject(new Error(message.error.message));
          else task.resolve(message.result);
        }
      }
    });
    const fail = error => {
      this.#failure ??= error;
      for (const pending of this.#pending.values()) pending.reject(error);
    };
    this.#process.once('error', fail);
    this.#process.stdio[3].on('error', fail);
    this.#process.once('exit', (code, signal) => {
      fail(new Error(`Browser exited (${code ?? signal})\n${this.#diagnostics}`));
    });
  }

  async call(method, params = {}, sessionId) {
    if (this.#failure) throw this.#failure;
    assert.equal(this.#process.exitCode, null, this.#diagnostics);
    const id = this.#nextId++;
    const pending = Promise.withResolvers();
    this.#pending.set(id, pending);
    const timer = setTimeout(() => pending.reject(new Error(`${method} timed out`)), 20_000);
    try {
      this.#process.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0');
      return await pending.promise;
    } finally {
      clearTimeout(timer);
      this.#pending.delete(id);
    }
  }

  async tab(url) {
    const { targetId } = await this.call('Target.createTarget', { url: 'about:blank' });
    const { sessionId } = await this.call('Target.attachToTarget', { targetId, flatten: true });
    const send = (method, params) => this.call(method, params, sessionId);
    const evaluate = async expression => {
      const { result, exceptionDetails } = await send('Runtime.evaluate', {
        expression, awaitPromise: true, returnByValue: true,
      });
      if (exceptionDetails) throw new Error(exceptionDetails.exception?.description || exceptionDetails.text);
      return result.value;
    };
    const navigation = await send('Page.navigate', { url });
    assert.ok(!navigation.errorText, navigation.errorText);
    return { targetId, send, evaluate };
  }

  async closeTab({ targetId }) {
    const { success } = await this.call('Target.closeTarget', { targetId });
    assert.equal(success, true);
    // The protocol acknowledges the request before the tab is destroyed.
    await until('Tab did not close', async () =>
      !(await this.call('Target.getTargets')).targetInfos.some(t => t.targetId === targetId));
  }

  async close() {
    const timer = setTimeout(() => this.#process.kill('SIGTERM'), 10_000);
    const escalated = setTimeout(() => this.#process.kill('SIGKILL'), 20_000);
    try {
      if (this.#process.exitCode === null && !this.#process.signalCode) {
        await this.call('Browser.close').catch(() => {});
      }
      const { code, signal } = await this.#exit;
      assert.equal(code, 0, `Browser exited (${code ?? signal})\n${this.#diagnostics}`);
    } finally {
      clearTimeout(timer);
      clearTimeout(escalated);
    }
  }
}

const fixtureId = 'abcdefghijklmnopabcdefghijklmnop';
const fixtureName = 'Hemium test extension';
const bundledUblock = 'blockjmkbacgjkknlgpkjjiijinjdanf';

async function fixtures(root) {
  const source = join(root, 'Source');
  const extension = join(root, 'Example extension');
  await mkdir(extension);
  await mkdir(join(source, 'Profile 2'), { recursive: true });
  await writeJson(join(extension, 'manifest.json'), {
    name: fixtureName, manifest_version: 3, version: '1.0',
    permissions: ['storage'],
    content_scripts: [{ matches: ['http://127.0.0.1/*'], js: ['test.js'] }],
  });
  await writeFile(join(extension, 'test.js'), `
    chrome.storage.local.get({ count: 0 }).then(async ({ count }) => {
      await chrome.storage.local.set({ count: count + 1 });
      document.documentElement.dataset.hemium = count + 1;
    });
  `);
  await writeJson(join(source, 'Local State'), { profile: { last_used: 'Profile 2' } });
  await writeJson(join(source, 'Profile 2', 'Preferences'), {
    helium: { browser: { show_back_button: true, show_reload_button: false } },
  });
  await writeJson(join(source, 'Profile 2', 'Secure Preferences'), {
    extensions: { settings: {
      [fixtureId]: { location: 4, path: extension, disable_reasons: [] },
      ['b'.repeat(32)]: { location: 4, path: extension, disable_reasons: [1] },
    } },
  });
  return source;
}

async function extensionList(page) {
  return page.evaluate(`chrome.developerPrivate.getExtensionsInfo({
    includeDisabled: true, includeTerminated: true
  }).then(items => items.map(({id, name, state, location, version}) => ({
    id, name, state, location, version
  })))`);
}

async function verifyNewTab(browser) {
  const page = await browser.tab('chrome://new-tab-page/');
  try {
    await until('New Tab did not finish rendering', () => page.evaluate(`
      document.documentElement.hasAttribute('lazy-loaded') &&
          !!document.querySelector('ntp-app')?.shadowRoot
    `));
    const controls = await page.evaluate(`
      Array.from(document.querySelector('ntp-app').shadowRoot.querySelectorAll(
          '#mostVisited, #customizeButtons'), element => element.id)
    `);
    assert.deepEqual(controls, [], 'New Tab should start without shortcut or customization buttons');
  } finally {
    await browser.closeTab(page);
  }
}

async function verifyTabs(browser, origin, first, lastCount) {
  const page = await browser.tab(origin + '/one');
  const count = () => page.evaluate('Number(document.documentElement.dataset.hemium)');
  const previous = await until('Content script did not execute', count);
  assert.equal(previous, lastCount + 1, 'Unexpected extension storage count after launch');
  // The server reports whether the request already carried its preference,
  // before the response has a chance to set it.
  const remembered = () => page.evaluate('document.body.dataset.remembered === "true"');
  assert.equal(await remembered(), !first, 'Unexpected first-party cookie state on launch');
  await page.send('Page.navigate', { url: origin + '/two' });
  await until('Second page did not load', async () => (await count()) === previous + 1);
  assert.equal(await remembered(), true, 'First-party preference lost between pages');
  const history = await page.send('Page.getNavigationHistory');
  const firstPage = history.entries.find(item => item.url === origin + '/one');
  const secondPage = history.entries.find(item => item.url === origin + '/two');
  assert.ok(firstPage, 'Missing navigation entry');
  assert.ok(secondPage, 'Missing second navigation entry');
  await page.send('Page.navigateToHistoryEntry', { entryId: firstPage.id });
  await until('Back navigation failed', async () =>
    (await page.evaluate('location.pathname')) === '/one');
  await until('Back navigation lost the extension', count);
  await page.send('Page.navigateToHistoryEntry', { entryId: secondPage.id });
  await until('Forward navigation failed', async () =>
    (await page.evaluate('location.pathname')) === '/two');
  // A history entry can be restored from the back-forward cache or loaded
  // again. Compare the new document with the one actually shown.
  const restored = await until('Content script not restored', count);
  await page.send('Page.reload');
  const finalCount = await until('Reload failed', async () => {
    const value = await count();
    return value > Math.max(previous + 1, restored) && value;
  });
  await browser.call('Target.activateTarget', { targetId: page.targetId });
  await browser.closeTab(page);
  return finalCount;
}

async function verify(root, source, livePackages, origin) {
  const directory = join(root, 'Hemium test profile');
  if (!livePackages) {
    const diagnostics = join(directory, 'Crashpad');
    await mkdir(diagnostics, { recursive: true });
    await writeFile(join(diagnostics, 'marker'), 'preserve');
  }
  execFileSync(importer, ['--seed', source, directory]);
  if (!livePackages) {
    assert.equal(await readFile(join(directory, 'Crashpad', 'marker'), 'utf8'), 'preserve');
  }
  const preferences = join(directory, 'Default', 'Preferences');
  const seed = await readJson(preferences);
  const selection = seed.hemium.initial_extensions;
  assert.equal(seed.hemium.keyboard_only, true);
  assert.ok(selection?.length, 'No eligible extensions were found');
  if (!livePackages) assert.deepEqual(selection.map(item => item.id), [fixtureId]);
  const expected = [];
  for (const { id } of selection) {
    const manifest = await readJson(join(directory, 'Default', 'Hemium Extensions', id, 'manifest.json'));
    if (!manifest.theme) expected.push({ id, name: manifest.name, keyed: !!manifest.key });
  }
  let original;
  let lastCount = 0;
  for (const first of [true, false]) {
    const browser = new TestBrowser(directory, first, livePackages);
    try {
      const version = await browser.call('Browser.getVersion');
      assert.match(version.product, /159\.0\.8154\.112/);
      const page = await browser.tab('chrome://extensions/');
      let items;
      const enabled = item => item.state === 'ENABLED';
      const matches = (request, item) => request.keyed ? item.id === request.id : item.name === request.name;
      try {
        await until('Selected extensions did not become active', async () => {
          items = await extensionList(page);
          return items.some(item => item.id === bundledUblock && enabled(item)) &&
            expected.every(request => items.some(item => matches(request, item) && enabled(item)));
        }, livePackages ? 90_000 : 20_000);
      } finally {
        console.log(first ? 'First launch' : 'Restart', items);
      }
      const ids = expected.map(request => items.find(item => matches(request, item) && enabled(item)).id).sort();
      assert.equal(new Set(ids).size, expected.length);
      if (first) original = ids;
      else assert.deepEqual(ids, original, 'Extension identifiers changed on restart');
      const pages = (await browser.call('Target.getTargets')).targetInfos.filter(t => t.type === 'page');
      assert.ok(pages.length >= 2);
      if (!first) assert.equal(pages.length, 2, 'Restart opened extra extension tabs');
      await verifyNewTab(browser);
      if (!livePackages) lastCount = await verifyTabs(browser, origin, first, lastCount);
    } finally {
      await browser.close();
    }
    const prefs = await readJson(preferences);
    assert.equal(prefs.hemium?.initial_extensions, undefined, 'First launch import must run once');
    assert.equal(prefs.hemium?.keyboard_only, true);
    assert.deepEqual(prefs.helium.browser.custom_accelerators, seed.helium.browser.custom_accelerators);
    for (const [key, shortcut] of Object.entries(seed.extensions?.commands ?? {})) {
      assert.deepEqual(prefs.extensions?.commands?.[key], shortcut, `Lost shortcut ${key}`);
    }
    const secure = await readJson(join(directory, 'Default', 'Secure Preferences'));
    const registry = secure.extensions.settings;
    assert.ok(registry[bundledUblock], 'Missing Helium uBlock Origin component');
    if (livePackages && selection.length > expected.length) {
      assert.ok(prefs.extensions?.theme?.id, 'The imported theme was not selected');
    }
  }
}

const root = await mkdtemp(join(tmpdir(), 'hemium-browser-'));
const server = createServer((request, response) => {
  const headers = { 'content-type': 'text/html', 'cache-control': 'no-store' };
  const remembered = (request.headers.cookie ?? '').split(/;\s*/).includes('hemium_fixture=crimson');
  if (request.url === '/one' && !remembered) {
    headers['set-cookie'] = 'hemium_fixture=crimson; Path=/; Max-Age=3600; HttpOnly; SameSite=Lax';
  }
  response.writeHead(200, headers);
  response.end(`<!doctype html><title>Hemium</title><body data-remembered="${remembered}"><p>Local tab test</p>`);
});
try {
  const livePackages = process.argv[2] === '--from-helium';
  const source = livePackages
    ? join(process.env.HOME, 'Library/Application Support/net.imput.helium')
    : await fixtures(root);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  await verify(root, source, livePackages, 'http://127.0.0.1:' + server.address().port);
  console.log('Hemium browser checks passed');
} finally {
  server.close();
  await rm(root, { recursive: true, force: true });
}
