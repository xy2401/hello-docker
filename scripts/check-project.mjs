import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { loadManifest } from './lib/manifest.mjs'
const root = fileURLToPath(new URL('../', import.meta.url))
const manifests = fs.readdirSync(path.join(root, 'scenarios')).filter(name => name.endsWith('.json')).map(name => loadManifest(root, `scenarios/${name}`))
const ids = new Set(manifests.map(item => item.id))
if (ids.size !== manifests.length) throw new Error('Duplicate scenario id')
const docs = path.join(root, 'docs')
const walk = directory => fs.readdirSync(directory, { withFileTypes: true }).flatMap(entry => {
  if (entry.name === '.vitepress' || entry.name === 'public') return []
  const file = path.join(directory, entry.name)
  return entry.isDirectory() ? walk(file) : entry.name.endsWith('.md') ? [file] : []
})
let links = 0
const pages = walk(docs)
for (const file of pages) {
  const content = fs.readFileSync(file, 'utf8')
  const body = content.replace(/^---\r?\n[\s\S]*?\r?\n---\r?\n/, '').replace(/^```[^\n]*\n[\s\S]*?^```\s*$/gm, '')
  if (path.basename(file) !== 'index.md' || path.dirname(file) !== docs) {
    if ((body.match(/^# /gm) || []).length !== 1) throw new Error(`Expected one title: ${file}`)
  } else if (/^# /m.test(body)) throw new Error('Home body duplicates Hero heading')
  for (const match of body.matchAll(/\]\(([^)]+)\)/g)) {
    const url = match[1]
    if (/^(https?:|#)/.test(url)) continue
    const route = url.split(/[?#]/)[0]
    if (route === '/playground/' && url.includes('?')) {
      const params = new URL(url, 'https://docs.invalid').searchParams
      if (params.getAll('scenario').length !== 1 || !ids.has(params.get('scenario'))) throw new Error(`Invalid scenario in ${file}: ${url}`)
    }
    const target = route.startsWith('/') ? path.resolve(docs, '.' + route) : path.resolve(path.dirname(file), route)
    if (![target, target + '.md', path.join(target, 'index.md')].some(candidate => fs.statSync(candidate, { throwIfNoEntry: false })?.isFile())) throw new Error(`Missing link ${url} in ${file}`)
    links++
  }
}
for (const item of manifests) {
  const evidence = fs.readFileSync(path.join(root, item.output.page), 'utf8')
  if (!evidence.includes(`](/playground/?scenario=${item.id})`)) throw new Error(`Missing scenario link in ${item.output.page}`)
}
console.log(JSON.stringify({ manifests: manifests.length, pages: pages.length, localLinks: links, containerExecution: false }))
