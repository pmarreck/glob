// Elm owns the transcript. This inert renderer owns only its internal canvas.
class GlobOutput extends HTMLElement {
  #term
  #resize
  #text = ''
  #width = 0
  #generation = 0
  set transcript(value) {
    this.#text = value
    this.#paint()
  }
  async connectedCallback() {
    const generation = ++this.#generation
    try {
      await GhosttyWeb.init()
      if (!this.isConnected || generation !== this.#generation) return
      this.#term = new GhosttyWeb.Terminal({
        cols:32, rows:4, fontSize:14, fontFamily:'"Berkeley Mono",monospace',
        cursorBlink:false, disableStdin:true,
        theme:{background:'#193549',foreground:'#fff',cursor:'#193549'},
      })
      this.#term.open(this)
      this.querySelector('textarea')?.setAttribute('tabindex','-1')
      this.#resize = new ResizeObserver(() => {
        if (this.clientWidth !== this.#width) this.#paint()
      })
      this.#resize.observe(this)
      this.#paint()
    } catch {
      this.disconnectedCallback()
    }
  }
  #paint() {
    if (!this.#term || !this.clientWidth || !this.#text) {
      this.removeAttribute('painted')
      return
    }
    try {
      this.#width = this.clientWidth
      const lines = this.#text.split('\n')
      const cols = Math.max(20, Math.floor(this.#width / 9.5))
      const rows = lines.reduce((n,line) => n + Math.max(1,Math.ceil(line.length / cols)),0)
      // Keep a multi-thousand-line result in the scrollable text fallback.
      if (rows > 400) { this.removeAttribute('painted'); return }
      this.#term.resize(cols,Math.max(3,rows))
      this.#term.write('\x1b[?25l\x1b[2J\x1b[H\x1b[38;2;255;207;86m' + lines[0] +
        '\x1b[0m' + lines.slice(1).map(line=>'\r\n'+line).join(''))
      this.setAttribute('painted','')
    } catch {
      this.disconnectedCallback()
    }
  }
  disconnectedCallback() {
    ++this.#generation
    this.#resize?.disconnect()
    this.#term?.dispose()
    this.#term = null
    this.removeAttribute('painted')
    this.replaceChildren()
  }
}
window.customElements?.define('glob-output',GlobOutput)
