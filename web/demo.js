const q = s => document.querySelector(s)
const pattern = q('#pattern')
const presets = [...document.querySelectorAll('[data-pattern]')]
const flags = [...document.querySelectorAll('.flags input')]
const files = JSON.parse(q('#files').textContent)
const prompt = q('#tty')
let command

function explain(value) {
  if (!value) return 'Enter a pattern to find paths in this tree.'
  if (value.includes('**/')) return '**/ can span zero directories, so cover.jpg is within reach. Try *.jpg to stay at the root.'
  if (value.includes('{')) return 'Each comma inside braces adds another alternative. Quote the whole pattern in your shell.'
  if (value.includes('?')) return '? consumes exactly one character within a name.'
  if (value.includes('[')) return 'Brackets match one character from a set or range.'
  if (value.includes('*')) return '* stays within one path component. Try **/*.jpg to search subdirectories.'
  return 'This demo checks literal names against the sample. The CLI can also pass literal arguments through.'
}

async function start() {
  const bytes = Uint8Array.from(atob(q('#engine').textContent), c => c.charCodeAt(0))
  const kernel = await WebAssembly.compile(bytes)
  const show = await terminal(prompt, q('#accessible'))
  let loaded = false
  const submit = runner(q('#worker').textContent, ({matches = [], error}) => {
    if (!loaded && error) { fallback(); return }
    if (!loaded) {
      loaded = true
      q('#example').hidden = true
      q('#controls').hidden = q('#reset').hidden = false
      if (innerWidth > 800 && !navigator.maxTouchPoints && !location.hash && document.activeElement === document.body) {
        pattern.focus({preventScroll:true})
        pattern.select()
      }
    }
    const selected = new Set(matches)
    for (const item of document.querySelectorAll('[data-path]')) {
      const hit = selected.has(item.dataset.path)
      item.classList.toggle('hit',hit)
      item.setAttribute('aria-label', item.dataset.path + (hit ? ', matched' : ''))
    }
    q('#count').textContent = matches.length + (matches.length === 1 ? ' match' : ' matches')
    q('#state').textContent = 'Local WASM · stdout'
    q('#copy').hidden = !!error || !pattern.value
    q('#hint').textContent = error || explain(pattern.value)
    show(error ? 'Check your pattern' : ['$ ' + command, ...matches].join('\n'))
    q('#demo').dataset.ready = 'true'
  })
  function update() {
    const value = pattern.value
    const enabled = flags.filter(option => option.checked)
    const mask = enabled.reduce((n, option) => n | Number(option.value), 0)
    const args = enabled.map(option => option.parentElement.textContent.trim())
    if (value.startsWith('-')) args.push('--')
    const quoted = "'" + value.replaceAll("'", "'\\''") + "'"
    command = ['glob', '--mute', ...args, quoted].join(' ')
    for (const button of presets) button.setAttribute('aria-pressed', button.dataset.pattern === value)
    q('#copy').textContent = 'Copy command'
    q('#copy').hidden = true
    q('#demo').dataset.ready = 'false'
    submit({kernel, files, pattern:value, mask})
  }
  pattern.oninput = update
  for (const flag of flags) flag.onchange = update
  for (const button of presets) button.onclick = () => {
    pattern.value = button.dataset.pattern
    update()
  }
  q('#reset').onclick = () => {
    pattern.value = pattern.defaultValue
    for (const flag of flags) flag.checked = false
    update()
  }
  q('#display').onclick = () => pattern.focus({preventScroll:true})
  q('#copy').onclick = async () => {
    try {
      await navigator.clipboard.writeText(command)
      q('#copy').textContent = 'Copied'
    } catch {
      q('#accessible').classList.remove('sr')
      prompt.hidden = true
      q('#copy').textContent = 'Select text below'
    }
  }
  update()
}
function fallback() {
  q('#state').textContent = 'Static example'
  q('#example').hidden = false
  prompt.hidden = true
  q('#controls').hidden = q('#reset').hidden = true
}
start().catch(fallback)
