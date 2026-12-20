// Terminal display is separate from task input. Keep a selectable, accessible
// transcript even when libghostty cannot initialize.
async function terminal(element, transcript) {
  try {
    await GhosttyWeb.init()
    const term = new GhosttyWeb.Terminal({
      cols: 32, rows: 4, fontSize: 14, fontFamily: '"Berkeley Mono",monospace',
      cursorBlink: false, disableStdin: true,
      theme: { background: '#193549', foreground: '#fff', cursor: '#193549' },
    })
    element.hidden = false
    element.setAttribute('aria-hidden', 'true')
    term.open(element)
    element.querySelector('textarea')?.setAttribute('tabindex','-1')
    let lines = []
    function paint() {
      const cols = Math.max(20, Math.floor(element.clientWidth / 9.5))
      const rows = lines.reduce((n, line) => n + Math.max(1, Math.ceil(line.length / cols)), 0)
      term.resize(cols, Math.max(3, rows))
      term.write('\x1b[2J\x1b[H\x1b[?25l\x1b[38;2;255;207;86m' + lines[0] +
        '\x1b[0m\r\n' + lines.slice(1).join('\r\n'))
    }
    new ResizeObserver(() => { if (lines.length) paint() }).observe(element)
    return text => {
      transcript.textContent = text
      lines = text.split('\n')
      paint()
    }
  } catch {
    element.hidden = true
    transcript.classList.remove('sr')
    return text => { transcript.textContent = text }
  }
}

// Never queue stale work. Each request owns its worker and memory.
function runner(script, complete) {
  const url = URL.createObjectURL(new Blob([script], {type:'text/javascript'}))
  let cancel
  return request => {
    cancel?.()
    const worker = new Worker(url)
    const deadline = setTimeout(() => finish({error:'Pattern took too long. Try a simpler one.'}), 3000)
    cancel = () => {
      clearTimeout(deadline)
      worker.onmessage = worker.onerror = null
      worker.terminate()
    }
    function finish(data) {
      cancel()
      complete(data)
    }
    worker.onmessage = e => finish(e.data)
    worker.onerror = () => finish({ error: 'Local worker unavailable.' })
    worker.postMessage(request)
  }
}
