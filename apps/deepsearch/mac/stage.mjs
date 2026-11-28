import { cp, mkdir, readFile, realpath, symlink, readdir } from 'node:fs/promises'
import { dirname, join, relative, resolve } from 'node:path'

const [source, destination] = process.argv.slice(2)
if (!source || !destination) throw new Error('Expected CLI source and destination')
const seen = new Map()
let sequence = 0
async function locate(from, name) {
  let dir = from
  while (true) {
    try { return await realpath(join(dir, 'node_modules', name)) } catch {}
    const parent = dirname(dir)
    if (parent === dir) return null
    dir = parent
  }
}
async function stage(path, target) {
  const actual = await realpath(path)
  if (seen.has(actual)) return seen.get(actual)
  const dest = target ?? join(destination, '.packages', String(sequence++))
  seen.set(actual, dest)
  await mkdir(dest, { recursive: true })
  await cp(actual, dest, { recursive: true, dereference: false, verbatimSymlinks: true, filter: p => !p.slice(actual.length).split('/').includes('node_modules') && !p.slice(actual.length).split('/').some(part => ['.git', '.env', 'tests', 'test', '__tests__', 'fixtures'].includes(part)) })
  const manifest = JSON.parse(await readFile(join(actual, 'package.json'), 'utf8'))
  const dependencies = { ...manifest.dependencies, ...manifest.optionalDependencies, ...manifest.peerDependencies }
  for (const name of Object.keys(dependencies)) {
    const dependency = await locate(actual, name)
    if (!dependency) {
      if (manifest.optionalDependencies?.[name] || manifest.peerDependenciesMeta?.[name]?.optional) continue
      throw new Error(`Missing dependency ${name} of ${manifest.name}`)
    }
    const link = join(dest, 'node_modules', name)
    const staged = await stage(dependency)
    await mkdir(dirname(link), { recursive: true })
    await symlink(relative(dirname(link), staged), link, 'dir')
  }
  return dest
}
await stage(resolve(source), resolve(destination))

// Staged packages can resolve dependencies exposed by pnpm at the workspace root.
const workspaceModules = resolve(source, '../../node_modules')
const hoisted = join(workspaceModules, '.pnpm/node_modules')
const shared = join(destination, '.packages/node_modules')
const linked = new Set()
async function aliases(dir, prefix = '') {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    if (entry.name.startsWith('.') || entry.name === '.bin') continue
    if (entry.name.startsWith('@') && entry.isDirectory()) {
      await aliases(join(dir, entry.name), entry.name)
      continue
    }
    const name = prefix ? `${prefix}/${entry.name}` : entry.name
    if (linked.has(name)) continue
    let actual
    try { actual = await realpath(join(dir, entry.name)) } catch { continue }
    const staged = seen.get(actual)
    if (!staged) continue
    const link = join(shared, name)
    await mkdir(dirname(link), { recursive: true })
    await symlink(relative(dirname(link), staged), link, 'dir')
    linked.add(name)
  }
}
await aliases(hoisted)
await aliases(workspaceModules)
