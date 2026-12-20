// Platform boundary only. Elm chooses the request and renders every outcome.
{
  const read = id => document.getElementById(id).textContent
  let flags
  try { flags = JSON.parse(read('sample')) } catch { flags = null }
  const app = Elm.Main.init({node:document.getElementById('demo'),flags})
  let kernel, url, cancel, disposed = false
  const reply = (id,data) => {
    if (!disposed) app.ports.response.send({...data,id})
  }

  function run(request) {
    cancel?.()
    const worker = new Worker(url)
    const finish = data => {
      dispose()
      reply(request.id,{kind:'result',data})
    }
    const timeout = setTimeout(() => finish({kind:'timeout'}),3000)
    function dispose() {
      clearTimeout(timeout)
      worker.onmessage = worker.onerror = worker.onmessageerror = null
      worker.terminate()
      cancel = null
    }
    cancel = dispose
    worker.onmessage = e => finish(e.data)
    worker.onmessageerror = worker.onerror = () => finish({kind:'unavailable'})
    worker.postMessage({...request,kernel})
  }

  async function handle(request) {
    const {id,kind} = request
    try {
      switch(kind) {
        case 'load':
          kernel = await WebAssembly.compile(Uint8Array.from(atob(read('engine')),c=>c.charCodeAt(0)))
          if (disposed) return
          url = URL.createObjectURL(new Blob([read('worker')],{type:'text/javascript'}))
          return reply(id,{kind:'loaded'})
        case 'run': return run(request)
        case 'cancel': return cancel?.()
        case 'copy':
          await navigator.clipboard.writeText(request.command)
          return reply(id,{kind,ok:true})
        case 'autofocus':
        case 'focus': {
          if (kind === 'autofocus') await new Promise(requestAnimationFrame)
          const field = document.getElementById('pattern')
          if (kind === 'autofocus' && (innerWidth <= 800 || navigator.maxTouchPoints ||
              location.hash || document.activeElement !== document.body)) return
          if (!field || disposed) return
          field.focus({preventScroll:true})
          if (kind === 'autofocus') field.select()
          return
        }
        default: return reply(id,{kind:'invalid'})
      }
    } catch {
      if (kind === 'copy') return reply(id,{kind,ok:false})
      cancel?.()
      reply(id,{kind:'unavailable'})
    }
  }
  app.ports.effect.subscribe(handle)
  window.addEventListener('pagehide',event=>{
    if (event.persisted) return
    disposed = true
    cancel?.()
    if (url) URL.revokeObjectURL(url)
    app.ports.effect.unsubscribe(handle)
    document.querySelector('glob-output')?.remove()
  })
}
