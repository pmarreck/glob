import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const page = readFileSync('README.html','utf8')
const engine = new WebAssembly.Module(Buffer.from(page.match(/id="engine">([^<]+)</)[1], 'base64'))
assert.deepEqual(WebAssembly.Module.imports(engine), [])
const {memory,buffer,expand} = new WebAssembly.Instance(engine).exports
const request = Buffer.from('**/*.{jpg,png}\ncover.jpg\nnotes.txt\nphotos/film/02.jpg\nphotos/lake.png')
new Uint8Array(memory.buffer, buffer(), request.length).set(request)
const start = expand(request.length,0)
assert.ok(start > 1)
assert.deepEqual([...new Uint8Array(memory.buffer,start,4)],[1,0,1,1])
console.log('Deployed matcher verified')
