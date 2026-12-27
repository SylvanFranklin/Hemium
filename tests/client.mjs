// Only disposable profiles get a private DevTools pipe and a mock keychain.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { setTimeout as delay } from 'node:timers/promises';

export async function until(message, check, timeout = 20_000) {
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

export class TestBrowser {
  #process;
  #exit;
  #nextId = 1;
  #pending = new Map();
  #loads = new Map();
  #diagnostics = '';
  #failure;

  constructor(executable, directory, { first = false, livePackages = false, headless = false } = {}) {
    this.#process = spawn(executable, [
      '--user-data-dir=' + directory, '--use-mock-keychain', '--remote-debugging-pipe',
      '--no-first-run',
      ...(headless ? ['--headless=new', '--disable-component-update'] : []),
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
        if (message.method === 'Page.lifecycleEvent' && message.params.name === 'load') {
          this.#loads.get(message.sessionId)?.(message.params.loaderId);
        }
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

  get pid() { return this.#process.pid; }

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
    if (url) {
      const navigation = await send('Page.navigate', { url });
      assert.ok(!navigation.errorText, navigation.errorText);
    } else {
      await send('Page.enable');
      await send('Page.setLifecycleEventsEnabled', { enabled: true });
    }
    const load = async destination => {
      // A delayed about:blank load can race the first real navigation.
      // Match by loader ID even if the event precedes the protocol response.
      const completed = new Set();
      const event = Promise.withResolvers();
      let expected;
      this.#loads.set(sessionId, id => {
        completed.add(id);
        if (id === expected) event.resolve();
      });
      let timer;
      try {
        let nav = await send('Page.navigate', { url: destination });
        if (nav.errorText === 'net::ERR_ABORTED') {
          nav = await send('Page.navigate', { url: destination });
        }
        assert.ok(!nav.errorText, nav.errorText);
        expected = nav.loaderId;
        if (completed.has(expected)) return;
        timer = setTimeout(() => event.reject(new Error('Page load timed out')), 20_000);
        await event.promise;
      } finally {
        clearTimeout(timer);
        this.#loads.delete(sessionId);
      }
    };
    return { targetId, send, evaluate, load };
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
