// Run with Node 22+ on an idle Mac after make app. Optional environment
// variables HELIUM and BASELINE are paths to browser executables.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { once } from 'node:events';
import { access, mkdtemp, rm } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { TestBrowser } from './client.mjs';

const rounds = Number(process.env.ROUNDS ?? 15);
assert.ok(Number.isSafeInteger(rounds) && rounds > 0);
const apps = [
  ['Helium', process.env.HELIUM ?? '/Applications/Helium.app/Contents/MacOS/Helium'],
  ['Hemium', resolve('.build/Hemium.app/Contents/MacOS/Hemium')],
];
if (process.env.BASELINE) apps.push(['Baseline', process.env.BASELINE]);
for (const [, executable] of apps) await access(executable);

function median(samples) {
  const sorted = samples.toSorted((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  return (sorted[middle] + sorted[sorted.length - 1 - middle]) / 2;
}

// Sum macOS physical footprint across the browser and all its helpers.
// rusage_info_v2 begins with a 16-byte UUID and seven uint64s before this field.
function memoryMiB(pid) {
  const rows = execFileSync('ps', ['-axo', 'pid=,ppid='], { encoding: 'utf8' })
    .trim().split('\n').map(row => row.trim().split(/\s+/).map(Number));
  const pids = new Set([pid]);
  for (const parent of pids) {
    for (const [child, ppid] of rows) if (ppid === parent) pids.add(child);
  }
  return Number(execFileSync('python3', ['-c', `
import ctypes, sys
lib = ctypes.CDLL('/usr/lib/libproc.dylib')
total = 0
for pid in sys.argv[1:]:
    info = (ctypes.c_uint64 * 40)()
    if lib.proc_pid_rusage(int(pid), 2, ctypes.byref(info)) != 0:
        raise RuntimeError('Could not measure process ' + pid)
    total += info[9]
print(total / 1048576)
`, ...Array.from(pids, String)]));
}

// These three workloads execute entirely in the renderer.
function js() {
  let seed = 1;
  const random = () => (seed = (seed * 16807) % 2147483647);
  const start = performance.now();
  let checksum = 0;
  for (let k = 0; k < 12; k++) {
    const a = Array.from({ length: 100000 }, random);
    a.sort((p, q) => p - q);
    checksum += a[5];
    const counts = new Map();
    for (const v of a) counts.set(v % 5000, (counts.get(v % 5000) || 0) + 1);
    checksum += counts.size;
    const json = JSON.stringify(a.slice(0, 50000).map(v => ({ v, s: 'k' + v })));
    checksum += JSON.parse(json).length;
    const f = new Float64Array(200000);
    for (let j = 0; j < 20; j++) {
      for (let i = 1; i < f.length; i++) f[i] = Math.sqrt(f[i - 1] + i * j);
    }
    checksum += f[9];
  }
  if (!(checksum > 0)) throw Error('Invalid checksum');
  return performance.now() - start;
}

function dom() {
  const start = performance.now();
  for (let k = 0; k < 10; k++) {
    const container = document.createElement('div');
    for (let i = 0; i < 5000; i++) {
      const row = document.createElement('p');
      row.className = 'c';
      row.textContent = 'row ' + i;
      container.append(row);
    }
    document.body.append(container);
    container.getBoundingClientRect();
    for (const row of container.children) row.style.width = (50 + k) + 'px';
    if (!container.offsetHeight) throw Error('Layout failed');
    container.remove();
  }
  return performance.now() - start;
}

function html() {
  const markup = '<ul>' + '<li class=c><a href=#>x</a><i>y</i></li>'.repeat(20000) + '</ul>';
  const start = performance.now();
  for (let k = 0; k < 10; k++) document.createElement('div').innerHTML = markup;
  return performance.now() - start;
}

async function measure(executable, directory, url, warmup) {
  const start = performance.now();
  const browser = new TestBrowser(executable, directory, { headless: true });
  try {
    const { product } = await browser.call('Browser.getVersion');
    const ready = performance.now() - start;
    // Give first-run components time to initialize before warmup navigation.
    if (warmup) await delay(3000);
    const page = await browser.tab();
    await page.load(url);
    const firstPage = performance.now() - start;
    const loads = [];
    for (let i = 0; i < 7; i++) {
      const before = performance.now();
      await page.load(url);
      loads.push(performance.now() - before);
    }
    assert.equal(await page.evaluate('document.querySelectorAll(".c").length'), 4000);
    await delay(2500);
    const sample = { ready, firstPage, load: median(loads), memoryMiB: memoryMiB(browser.pid) };
    for (const work of [js, dom, html]) {
      const expression = '(' + work + ')()';
      await page.evaluate(expression);
      sample[work.name] = await page.evaluate(expression);
    }
    console.error(product, JSON.stringify(sample));
    return sample;
  } finally {
    await browser.close();
  }
}

const body = '<!doctype html><title>x</title><style>.c{display:inline-block;padding:2px;border:1px solid}</style>' +
  Array.from({ length: 4000 }, (_, i) => `<div class=c><b>${i}</b> <a href="#${i}">item</a></div>`).join('');
const server = createServer((request, response) => {
  response.writeHead(200, { 'content-type': 'text/html', 'cache-control': 'no-store' });
  response.end(body);
});
const root = await mkdtemp(join(tmpdir(), 'hemium-perf-'));
try {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const results = Object.fromEntries(apps.map(([name]) => [name, []]));
  for (let round = -1; round < rounds; round++) {
    for (let i = 0; i < apps.length; i++) {
      const [name, executable] = apps[(Math.max(0, round) + i) % apps.length];
      console.error(round < 0 ? 'warmup' : round + 1, name);
      const sample = await measure(executable, join(root, name), url, round < 0);
      if (round >= 0) results[name].push(sample);
    }
  }
  const summary = {};
  for (const [name, executable] of apps) {
    const samples = results[name];
    summary[name] = Object.fromEntries(Object.keys(samples[0]).map(key =>
      [key, median(samples.map(row => row[key]))]));
    const bundle = resolve(executable, '../../..');
    summary[name].diskMiB = parseInt(execFileSync('du', ['-sk', bundle]), 10) / 1024;
  }
  console.log(JSON.stringify({ summary, results }, null, 2));
} finally {
  server.close();
  await rm(root, { recursive: true, force: true, maxRetries: 5 });
}
