/** Bundle the local Markdown viewer and the licenses of its browser dependencies. */
import { copyFile } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { build } from 'vite'

const output = resolve(process.argv[2])
const source = import.meta.dirname
await build({
  configFile: false,
  publicDir: false,
  logLevel: 'warn',
  build: {
    outDir: output,
    emptyOutDir: true,
    license: { fileName: 'licenses.md' },
    lib: { entry: join(source, 'report.mjs'), name: 'DeepSearchReport', formats: ['iife'], fileName: () => 'report.js' },
  },
})
for (const name of ['index.html', 'report.css']) {
  await copyFile(join(source, name), join(output, name))
}
