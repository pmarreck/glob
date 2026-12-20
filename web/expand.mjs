// Only the fixture's single directory rule is modeled. The CLI tests exercise
// the full ignore-file reader, nested repositories and real directory walks.
export function paths(files) {
  const entries = new Set()
  for (const path of Object.keys(files)) {
    const segments = path.split('/')
    for (let i = 1; i <= segments.length; i++) entries.add(segments.slice(0, i).join('/'))
  }
  return [...entries].sort()
}

// @big_o {"function":"web::expand","id":"web_pack","n":"UTF-8 bytes of sorted fixture","work":"bytes sent to Wasm","model":"O(n)"}
export function expand(kernel, files, pattern, mask) {
  return matchPaths(kernel, paths(files), files['.gitignore'].trim(), pattern, mask)
}

function matchPaths(kernel, entries, ignored, pattern, mask) {
  const candidates = entries.filter(p => (mask & 2) || !(p + '/').startsWith(ignored))
  if (!pattern) return []
  if (/[^ -~]/.test(pattern)) throw Error('Use a single printable ASCII pattern.')
  if (pattern.startsWith('/') || pattern.split('/').includes('..')) throw Error('Use a path inside the sample tree.')
  if (pattern.startsWith('./')) pattern = pattern.slice(2)
  if (pattern.length > 96) throw Error('Limit the pattern to 96 characters.')
  const request = new TextEncoder().encode([pattern, ...candidates].join('\n'))
  if (request.length > 4096) throw Error('Sample tree exceeds the input limit.')
  const {memory, buffer, expand} = new WebAssembly.Instance(kernel).exports
  new Uint8Array(memory.buffer, buffer(), request.length).set(request)
  const ptr = expand(request.length, mask)
  if (!ptr) throw Object.assign(Error('Check the pattern syntax.'),{code:'syntax'})
  if (ptr === 1) throw Object.assign(Error('Pattern exceeds the demo expansion limit.'),{code:'limit'})
  const counts = new Uint8Array(memory.buffer, ptr, candidates.length)
  return candidates.flatMap((p,i) => Array(counts[i]).fill(p))
}
