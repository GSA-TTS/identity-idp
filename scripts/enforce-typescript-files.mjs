#!/usr/bin/env node

import assert from 'node:assert';
import { readFile, glob } from 'node:fs/promises';
import { dirname, relative, join } from 'node:path';

// All scripts should be written in TypeScript. Scripts which are loaded directly by Node.js should
// exist within packages with a defined entrypoint.

const packagesWithEntrypoints = await Array.fromAsync(
  glob('app/javascript/packages/*/package.json'),
)
  .then((files) => Promise.all(files.map(async (file) => [file, await readFile(file, 'utf-8')])))
  .then((contents) => contents.map(([file, content]) => [file, JSON.parse(content)]))
  .then((manifests) => manifests.filter(([_file, manifest]) => manifest.exports || manifest.main))
  .then((manifests) => manifests.map(([file]) => dirname(file)));

const jsFileEntries = await Array.fromAsync(
  glob(['app/{javascript/packages,components}/**/*.{js,jsx}', 'spec/javascript/*/**/*.{js,jsx}'], {
    exclude: (fileName) =>
      packagesWithEntrypoints.some((path) =>
        relative(process.cwd(), fileName.parentPath).startsWith(path),
      ),
    withFileTypes: true,
  }),
);

const jsFiles = jsFileEntries.map(({ parentPath, name }) =>
  relative(process.cwd(), join(parentPath, name)),
);

assert(
  !jsFiles.length,
  `All new JavaScript files should be written with TypeScript extensions (.ts, .tsx).

Found ${JSON.stringify(jsFiles)}
`,
);
