import fs from 'node:fs'
import {execFileSync} from 'node:child_process'
import {paths} from './expand.mjs'

const [out, wasm, assets, elm] = process.argv.slice(2)
const read = path => fs.readFileSync(path, 'utf8')
const base64 = path => fs.readFileSync(path).toString('base64')
const json = data => JSON.stringify(data).replaceAll('<', '\\u003c')
const escape = s => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('"', '&quot;')
const html = input => execFileSync('pandoc', ['-f','gfm','-t','html5','--wrap=none'], {input,encoding:'utf8'})
const md = read('README.md')
// Keep every introductory section. Replace the first console block with
// the interactive example, omitting only the badge and the link to this page.
const [, lead, example, after, rest] = md.match(/^(## .*?)\n```console\n(.*?)\n```\n\n(.*?)\n\n(.*)/ms)
const [command, ...matches] = example.split('\n')
const start = command.match(/^\$ glob --mute '([^']+)'$/)[1]
const base = 'https://pmarreck.github.io/glob/'
const files = JSON.parse(read('web/tree.json'))
const entries = paths(files)
const isDir = path => !(path in files)
const tree = entries.sort((a,b) => {
  const x = a.split('/'), y = b.split('/')
  for (let i = 0; i < x.length && i < y.length; i++) {
    if (x[i] === y[i]) continue
    const rank = (parts) => Number(parts[i].startsWith('.'))
    return rank(x) - rank(y) || (x[i] < y[i] ? -1 : 1)
  }
  return x.length - y.length
}).map(path => {
  const parts = path.split('/')
  const classes = [isDir(path) ? 'folder' : 'file', matches.includes(path) ? 'hit' : '']
  return '<li data-path="'+escape(path)+'" style="--depth:'+(parts.length-1)+'" class="'+classes.join(' ')+'">'+escape(parts.at(-1))+'</li>'
}).join('\n')
const worker = read('web/expand.mjs').replaceAll('export function ', 'function ') + `
self.onmessage = ({data: {kernel, paths, ignore, pattern, mask}}) => {
  try { self.postMessage({kind:'ok', matches: matchPaths(kernel, paths, ignore, pattern, mask)}) }
  catch (error) { self.postMessage({kind:error.code || 'unavailable'}) }
}
`
const guide = rest.split('\n').filter(line => !line.includes(']('+base+'README.html)')).join('\n')
  .replaceAll('](docs/', '](https://github.com/pmarreck/glob/blob/yolo/docs/')
  .replaceAll('](LICENSE)', '](https://github.com/pmarreck/glob/blob/yolo/LICENSE)')
const pieces = {
  URL:base+'README.html', BASE:base, ICON:base64('web/icon.png'),
  DESCRIPTION:'Edit a glob pattern and see exactly which paths match in a sample photo collection. Try recursive patterns, braces and hidden files.',
  ALT:'A recursive wildcard selects photos at the root and in a subdirectory.',
  META:json({schema:1,kind:'guide',title:'glob',language:'en',sources:['README.md','web/tree.json']}),
  STYLE:read('web/style.css'), LEAD:html(lead),
  CONSOLE:example.replaceAll('&','&amp;').replaceAll('<','&lt;'),
  AFTER:html(after), GUIDE:html(guide),
  TREE:tree, COUNT:matches.length, IGNORE:escape(files['.gitignore'].trim()),
  LICENSE:escape(['LICENSE',wasm+'/licenses/globlike.txt',wasm+'/licenses/PCRE2.txt',assets+'/zig.txt',
    elm+'/licenses.txt', 'web/Ghostty-LICENSE', assets+'/package/LICENSE'].map(read).join('\n')),
  WASM:base64(assets+'/engine.wasm'), SAMPLE:json({pattern:start, files:Object.keys(files).filter(n => n !== '.gitignore'), ignore:files['.gitignore'].trim(), example}), WORKER:worker,
  GHOSTTY:read(assets+'/package/dist/ghostty-web.umd.cjs'),
  ELM:read(elm+'/elm.min.js'),
  RUNTIME:read('web/terminal.js')+'\n'+read('web/adapter.js')
}
const page = read('web/page.html').replace(/@@([A-Z]+)@@/g, (_, key) => {
  if (!pieces[key]) throw Error('Missing '+key)
  return pieces[key]
})
for (const file of ['README.html','index.html']) fs.writeFileSync(out+'/'+file,page)
for (const file of ['preview.png','icon.png']) fs.copyFileSync('web/'+file,out+'/'+file)
fs.writeFileSync(out+'/.nojekyll','')
