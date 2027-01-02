#!/usr/bin/env node

// Fails when a change adds an npm package or Ruby gem version that was published less than
// MINIMUM_AGE_DAYS ago. Waiting a week before adopting a new release gives the community and
// registries time to catch and pull compromised versions (for example, a hijacked maintainer
// account publishing malware), which is how most recent supply chain attacks have been stopped.
//
// Only versions which are new relative to the base branch are checked, so existing dependencies
// never start failing on their own.
//
// Usage: scripts/check-dependency-age.mjs [base-ref]
//   base-ref defaults to $DEPENDENCY_AGE_BASE_REF, then origin/main.

import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';

const MINIMUM_AGE_DAYS = 7;

// Versions allowed to be newer than the minimum age, for example an urgent security fix. Each
// entry needs a reason and should be removed once the version is older than the minimum age.
/** @type {Array<{ ecosystem: 'npm' | 'gem', name: string, version: string, reason: string }>} */
const EXCEPTIONS = [];

// Packages that Login.gov publishes itself, which can be adopted right away. Keep this in step with
// `min-release-age-exclude` in .npmrc.
const OWN_NPM_PACKAGES = ['@18f/identity-design-system'];

const baseRef = process.argv[2] || process.env.DEPENDENCY_AGE_BASE_REF || 'origin/main';

/**
 * @param {string} ref
 * @param {string} path
 * @return {string}
 */
function readAtRef(ref, path) {
  try {
    return execFileSync('git', ['show', `${ref}:${path}`], {
      encoding: 'utf8',
      maxBuffer: 64 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'ignore'],
    });
  } catch {
    return '';
  }
}

/**
 * @param {string} content
 * @return {Set<string>} "name@version" for every package resolved from the npm registry
 */
function npmPackages(content) {
  const result = new Set();
  if (!content) {
    return result;
  }
  const { packages = {} } = JSON.parse(content);
  for (const entry of Object.values(packages)) {
    // The registry name comes from the tarball URL, so aliased packages are checked by their
    // real name: https://registry.npmjs.org/@scope/name/-/name-1.0.0.tgz
    const match = String(entry.resolved || '').match(/^https:\/\/registry\.npmjs\.org\/(.+?)\/-\//);
    if (match && entry.version) {
      result.add(`${match[1]}@${entry.version}`);
    }
  }
  return result;
}

/**
 * @param {string} content
 * @return {Set<string>} "name@version" for every gem resolved from rubygems.org
 */
function gemPackages(content) {
  const result = new Set();
  let inRubygems = false;
  let inSpecs = false;
  for (const line of content.split('\n')) {
    if (/^\S/.test(line)) {
      inRubygems = line === 'GEM';
      inSpecs = false;
    } else if (inRubygems && line.startsWith('  remote: ')) {
      inRubygems = line.trim() === 'remote: https://rubygems.org/';
    } else if (inRubygems && line === '  specs:') {
      inSpecs = true;
    } else if (inRubygems && inSpecs) {
      const match = line.match(/^ {4}([^\s(]+) \(([^)]+)\)$/);
      if (match) {
        // Gem versions never contain "-", so anything after it is a platform, e.g. "-arm64-darwin"
        result.add(`${match[1]}@${match[2].split('-')[0]}`);
      }
    }
  }
  return result;
}

/**
 * @param {string} url
 * @return {Promise<any>}
 */
async function fetchJSON(url) {
  // Retries are sequential by design.
  /* eslint-disable no-await-in-loop */
  for (let attempt = 1; ; attempt += 1) {
    try {
      const response = await fetch(url, {
        headers: { accept: 'application/json' },
        signal: AbortSignal.timeout(20_000),
      });
      if (!response.ok) {
        throw new Error(`${response.status} ${response.statusText}`);
      }
      return await response.json();
    } catch (error) {
      if (attempt >= 3) {
        const cause = error.cause ? ` (${error.cause.message || error.cause})` : '';
        throw new Error(`Failed to fetch ${url}: ${error.message}${cause}`);
      }
      await new Promise((resolve) => setTimeout(resolve, 1000 * attempt));
    }
  }
  /* eslint-enable no-await-in-loop */
}

/**
 * @param {string} name
 * @param {string} version
 * @return {Promise<Date | undefined>}
 */
async function npmPublishedAt(name, version) {
  const url = `https://registry.npmjs.org/${name.replace('/', '%2F')}`;
  const { time = {} } = await fetchJSON(url);
  return time[version] ? new Date(time[version]) : undefined;
}

/**
 * @param {string} name
 * @param {string} version
 * @return {Promise<Date | undefined>}
 */
async function gemPublishedAt(name, version) {
  const versions = await fetchJSON(`https://rubygems.org/api/v1/versions/${name}.json`);
  const dates = versions
    .filter((/** @type {{ number: string }} */ v) => v.number === version)
    .map((/** @type {{ created_at: string }} */ v) => new Date(v.created_at).getTime());
  return dates.length ? new Date(Math.min(...dates)) : undefined;
}

/**
 * @template T
 * @param {T[]} items
 * @param {(item: T) => Promise<void>} fn
 */
async function eachWithConcurrency(items, fn, concurrency = 8) {
  const queue = [...items];
  await Promise.all(
    Array.from({ length: concurrency }, async () => {
      while (queue.length) {
        // eslint-disable-next-line no-await-in-loop
        await fn(/** @type {T} */ (queue.shift()));
      }
    }),
  );
}

const ecosystems = [
  { ecosystem: 'npm', file: 'package-lock.json', parse: npmPackages, publishedAt: npmPublishedAt },
  { ecosystem: 'gem', file: 'Gemfile.lock', parse: gemPackages, publishedAt: gemPublishedAt },
];

const cutoff = Date.now() - MINIMUM_AGE_DAYS * 24 * 60 * 60 * 1000;
/** @type {string[]} */
const violations = [];

const added = await Promise.all(
  ecosystems.map(async ({ ecosystem, file, parse, publishedAt }) => {
    const before = parse(readAtRef(baseRef, file));
    const after = parse(await readFile(file, 'utf8'));
    return [...after]
      .filter((pkg) => !before.has(pkg))
      .map((pkg) => ({ ecosystem, pkg, publishedAt }));
  }),
).then((lists) => lists.flat());
const checked = added.length;

await eachWithConcurrency(added, async ({ ecosystem, pkg, publishedAt }) => {
  const at = pkg.lastIndexOf('@');
  const name = pkg.slice(0, at);
  const version = pkg.slice(at + 1);
  const excepted = EXCEPTIONS.some(
    (e) => e.ecosystem === ecosystem && e.name === name && e.version === version,
  );
  const isOwnPackage = ecosystem === 'npm' && OWN_NPM_PACKAGES.includes(name);
  if (excepted || isOwnPackage) {
    return;
  }

  const published = await publishedAt(name, version);
  if (!published) {
    violations.push(`${ecosystem} ${name} ${version}: publish date not found in registry`);
  } else if (published.getTime() > cutoff) {
    const days = ((Date.now() - published.getTime()) / 86400000).toFixed(1);
    violations.push(
      `${ecosystem} ${name} ${version}: published ${published.toISOString()} (${days} days ago)`,
    );
  }
});

if (violations.length) {
  // eslint-disable-next-line no-console
  console.error(
    `Dependencies must be published at least ${MINIMUM_AGE_DAYS} days before they are adopted, to limit exposure to compromised releases.

${violations.sort().join('\n')}

Pin an older version, or wait. For an urgent security fix, add an entry with a reason to EXCEPTIONS in scripts/check-dependency-age.mjs.`,
  );
  process.exit(1);
}

// eslint-disable-next-line no-console
console.log(
  `Checked ${checked} new dependency versions against ${baseRef}: all are at least ${MINIMUM_AGE_DAYS} days old or exempt.`,
);
