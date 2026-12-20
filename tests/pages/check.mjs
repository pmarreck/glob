import assert from 'node:assert/strict'
import { readFileSync, existsSync, mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { resolve, join, dirname } from 'node:path'
import { spawnSync } from 'node:child_process'

const read = p => readFileSync(p, 'utf8')
const md = read('README.md')
const example = md.split('```console\n')[1].split('\n```')[0]
assert.equal(example, "$ glob --mute '**/*.{jpg,png}'\ncover.jpg\nphotos/film/02.jpg\nphotos/lake.png",
  'First example should show recursive expansion on the sample tree')
const page = process.argv[2]
assert.ok(existsSync(page), 'Missing interactive README')
const html = read(page)
const headings = ['Why make globbing explicit?', 'The early Unix name', 'Try it']
assert.deepEqual([...md.matchAll(/^## (.+)$/gm)].slice(0,headings.length).map(m => m[1]), headings)
const intro = html.slice(html.indexOf('<main'), html.indexOf('<section id="demo"'))
assert.deepEqual([...intro.matchAll(/<h2[^>]*>([^<]+)<\/h2>/g)].map(m => m[1]), headings)
assert.equal(intro.match(/www\.tuhs\.org/g)?.length, 4, 'Preserve the Unix sources before the example')
assert.ok(html.includes('href="https://github.com/pmarreck/globlike#matching"'), 'Link to the Zig API example')
assert.ok(html.includes("Elm.Main.init("), "Mount the optimized Elm application")
assert.ok(html.includes("https://github.com/pmarreck/globlike/blob/yolo/docs/c-api.md"), "Link the C API")
assert.equal(read(join(dirname(page), "index.html")), html, "Both public URLs must run the same guide")
assert.equal(html.split('id="frontmatter"').length, 2)
assert.equal(JSON.parse(html.match(/id="frontmatter">([^<]+)</)[1]).schema, 1)
assert.ok(html.includes(example))
assert.ok(!html.includes('/nix/store/'))
const wasm = Buffer.from(html.match(/id="engine">([^<]+)</)[1], 'base64')
const kernel = new WebAssembly.Module(wasm)
assert.deepEqual(WebAssembly.Module.imports(kernel), [], 'Engine must have no host capabilities')
const { expand } = await import('../../web/expand.mjs')
const files = JSON.parse(read('web/tree.json'))
const sandbox = mkdtempSync(join(tmpdir(), 'glob-web-'))
try {
  mkdirSync(join(sandbox, '.git'))
  const tree = join(sandbox, 'sample')
  mkdirSync(tree)
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(tree, path)), { recursive: true })
    writeFileSync(join(tree, path), text)
  }
  const binary = resolve(process.env.GLOB_BIN || 'bin/glob')
  const flags = ['--hidden', '--gitignored', '-i']
  let cases = 0
  for (const pattern of ['*.jpg', '**/*.jpg', '**/*.{jpg,png}', '**/?.jpg', '**/0[23].???', 'photos/*', '**/*.txt',
      'photos/@(*.jpg|*.png)', 'photos/film/[01]?.jpg', '**/.*', '.drafts/*', 'missing*', '**/*.JPG', 'build/*']) {
    for (let mask = 0; mask < 8; mask++) {
      const argv = flags.filter((_, i) => mask & (1 << i))
      const native = spawnSync(binary, ['--mute', ...argv, pattern], {cwd:tree, encoding:'utf8', env:{PATH:'', HOME:tree}})
      assert.ok([0,1].includes(native.status), native.stderr || String(native.error))
      const expected = native.stdout.split('\n').slice(0,-1)
      const result = expand(kernel, files, pattern, mask)
      assert.deepEqual(result, expected, [pattern, ...argv].join(' '))
      if (!mask && pattern === '**/*.{jpg,png}') assert.equal(result.join('\n'), example.split('\n').slice(1).join('\n'))
      cases++
    }
  }
  const malformed = spawnSync(binary, ['--mute', '**/a@('], {cwd:tree, encoding:'utf8'})
  assert.equal(malformed.status, 2)
  assert.match(malformed.stderr, /unclosed extended glob/)
  assert.throws(() => expand(kernel, files, '**/a@(', 0), /syntax/)
  assert.throws(() => expand(kernel, files, 'x'.repeat(97), 0), /96/)
  assert.throws(() => expand(kernel, files, '{a,b}'.repeat(16)+'*', 0), /limit/i)
  console.log('Verified', cases, 'Wasm / native comparisons and bounded input')
} finally {
  rmSync(sandbox, {recursive:true})
}
