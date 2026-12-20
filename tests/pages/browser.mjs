import {spawn} from 'node:child_process'
import fs from 'node:fs'
import assert from 'node:assert/strict'
import path from 'node:path'
import {pathToFileURL} from 'node:url'
fs.mkdirSync('.nix-out/pages-qa',{recursive:true})
const profile=fs.mkdtempSync(path.resolve('.nix-out/pages-qa/check-'))
const p=spawn('chromium',['--headless','--disable-gpu','--no-first-run','--disable-background-networking','--remote-debugging-pipe','--user-data-dir='+profile,'about:blank'],{stdio:['ignore','ignore','ignore','pipe','pipe']})
let id=0,buf=''
const callbacks=new Map()
const errors=[]
p.stdio[4].setEncoding('utf8').on('data',data=>{
 buf+=data
 while(buf.includes('\0')){
 const j=buf.indexOf('\0'),msg=JSON.parse(buf.slice(0,j))
 buf=buf.slice(j+1)
 if(msg.method==='Runtime.exceptionThrown' || (msg.method==='Runtime.consoleAPICalled' && msg.params.type==='error')) errors.push(msg.params)
 if(msg.method && waits.has(msg.method)){waits.get(msg.method)();waits.delete(msg.method)}
 if(callbacks.has(msg.id)){callbacks.get(msg.id)(msg);callbacks.delete(msg.id)}
 }
})
const send=(method,params={},sessionId)=>new Promise((resolve,reject)=>{
 const current=++id
 callbacks.set(current,m=>m.error?reject(Error(m.error.message)):resolve(m.result))
 p.stdio[3].write(JSON.stringify({id:current,method,params,sessionId})+'\0')
})
const input = process.argv[2] || '.nix-out/pages/README.html'
const base = input.startsWith('https://') ? input : pathToFileURL(path.resolve(input)).href
const waits = new Map()
const waitFor = (what) => new Promise((resolve, reject) => {
  const timeout = setTimeout(() => reject(Error('No '+what)), 60000)
  waits.set(what, () => { clearTimeout(timeout); resolve() })
})
try {
  const {targetId} = await send('Target.createTarget',{url:'about:blank'})
  const {sessionId} = await send('Target.attachToTarget',{targetId,flatten:true})
  const dom = (m,a) => send(m,a,sessionId)
  const js = async expression => {
    const r = await dom('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true})
    if(r.exceptionDetails) throw Error(r.exceptionDetails.exception?.description||r.exceptionDetails.text)
    return r.result.value
  }
  await dom('Page.enable')
  await dom('Runtime.enable')
  const screenshot = async name => fs.writeFileSync('.nix-out/pages-qa/'+name+'.png',
    Buffer.from((await dom('Page.captureScreenshot')).data,'base64'))
  await dom('Page.addScriptToEvaluateOnNewDocument', {source: `
    window.focusLog = []
    if(location.search.includes('blocked')) window.WebAssembly = undefined
    if(location.search.includes('hold')) window.Worker = class {
      postMessage(){}
      terminate(){window.canceled=true}
    }
    if(location.search.includes('malformed')) window.Worker = class {
      postMessage(){this.onmessage({data:{kind:"ok",matches:[null]}})}
      terminate(){}
    }
    document.addEventListener('focusin', e => focusLog.push(e.target.id || e.target.tagName))
    if(location.search.includes('existing')) document.addEventListener('DOMContentLoaded', () => {
      document.querySelector('nav a').focus()
    })
  `})
  const ready = async () => {
    await js(`new Promise((res,rej) => {
      const element = document.querySelector('#demo')
      if(!element) return rej(Error('Missing demo'))
      const check = () => {
        if(element.dataset.ready==='true') {observer.disconnect();clearTimeout(timeout);res()}
      }
      const observer = new MutationObserver(check)
      observer.observe(element,{attributes:true})
      const timeout=setTimeout(()=>rej(Error('No result: '+document.querySelector('#state').textContent)),20000)
      requestAnimationFrame(check)
    })`)
  }
  const matches = () => js('[...document.querySelectorAll(".hit")].map(row=>row.dataset.path)')
  const frames = () => js('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
  const waitSelector = selector => js(`new Promise((resolve,reject)=>{
    const observer=new MutationObserver(check)
    const timeout=setTimeout(()=>{observer.disconnect();reject(Error('Missing '+${JSON.stringify(selector)}))},20000)
    function check(){
      if(document.querySelector(${JSON.stringify(selector)})){clearTimeout(timeout);observer.disconnect();resolve()}
    }
    observer.observe(document.body,{childList:true,attributes:true,subtree:true})
    check()
  })`)
  const point = async selector => js(`(()=>{
    const el = document.querySelector(${JSON.stringify(selector)})
    el.scrollIntoView({block:'center'})
    const box=el.getBoundingClientRect()
    const x=box.left+box.width/2,y=box.top+box.height/2
    return {x,y,cursor:getComputedStyle(document.elementFromPoint(x,y)).cursor}
  })()`)
  const open = async url => {
    const loaded = waitFor('Page.loadEventFired')
    await dom('Page.navigate',{url})
    await loaded
    assert.equal(await js('document.documentElement.scrollWidth<=innerWidth'),true)
    assert.equal(await js('JSON.parse(document.querySelector("#frontmatter").textContent).schema'),1)
  }
  const original = ['cover.jpg','photos/film/02.jpg','photos/lake.png']
  const key = async (key,windowsVirtualKeyCode) => {
    // Enter activates a summary on keypress. rawKeyDown alone omits that event.
    const down = key === 'Enter' ? {type:'keyDown',text:'\r'} : {type:'rawKeyDown'}
    await dom('Input.dispatchKeyEvent',{...down,key,code:key,windowsVirtualKeyCode})
    await dom('Input.dispatchKeyEvent',{type:'keyUp',key,code:key,windowsVirtualKeyCode})
  }
  const edit = async (text, selector='#pattern') => {
    await js('document.querySelector('+JSON.stringify(selector)+').select()')
    await dom('Input.insertText',{text})
    await ready()
  }
  for (const [width,height] of [[1360,980],[390,844],[320,760],[1024,768],[3440,1440]]) {
    await dom('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<800})
    await dom('Emulation.setTouchEmulationEnabled',{enabled:width<1360})
    await open(base+'?view='+width)
    await ready()
    await waitSelector('#tty[painted] canvas')
    await frames()
    assert.deepEqual(await matches(),original)
    assert.deepEqual(await js('document.querySelector("#accessible").textContent.split("\\n").slice(1)'),original)
    assert.deepEqual(await js('focusLog'),width>=1360 ? ['pattern'] : [])
    assert.equal(await js('document.activeElement.id==="pattern"'),width>=1360)
    assert.equal(await js('!!document.querySelector("#tty canvas")'),true)
    assert.equal(await js('document.documentElement.scrollWidth<=innerWidth'),true)
    assert.equal(await js('document.querySelector("#tty").hasAttribute("painted")'),true)
    await screenshot('view-'+width)
    assert.equal(await js('!!window.Elm?.Main && document.querySelector("#tty").inert'),true)
    assert.equal(await js('getComputedStyle(document.querySelector("#pattern")).caretColor!=="rgba(0, 0, 0, 0)"'),true)
    assert.equal(await js('[...document.querySelectorAll("summary, a, button:enabled, .flags label, .flags input")].every(el=>getComputedStyle(el).cursor==="pointer")'),true)
    if(width===3440) assert.ok(await js('document.querySelector("main").offsetWidth>2000'))
    if(width!==1360) await js('document.querySelector("#pattern").select()')
    await dom('Input.insertText',{text:'*.jpg'})
    await ready()
    assert.deepEqual(await matches(),['cover.jpg'])
    await js('document.querySelectorAll("[data-pattern]")[2].click()')
    await ready()
    assert.deepEqual(await matches(),original.slice(0,2))
    await js('document.querySelectorAll(".flags input").forEach(el=>el.click())')
    await ready()
    assert.deepEqual((await matches()).sort(),['.drafts/test.jpg','cover.jpg','photos/film/02.jpg','photos/peak.JPG'])
    await js('document.querySelector("#pattern").select()')
    await dom('Input.insertText',{text:'{a,b}'.repeat(16)+'*'})
    await ready()
    assert.match(await js('document.querySelector("#hint").textContent'),/limit/)
    await js('document.querySelector("#reset").click()')
    await ready()
    assert.deepEqual(await matches(),original)
    assert.deepEqual(await js('document.querySelector("#accessible").textContent.split("\\n").slice(1)'),original)
    assert.equal(await js('document.querySelectorAll(":checked").length'),0)
    assert.equal(await js('localStorage.length+sessionStorage.length'),0)
    await edit('photos/film/02.jg')
    await key('ArrowLeft',37)
    await dom('Input.insertText',{text:'p'})
    await ready()
    assert.deepEqual(await matches(),['photos/film/02.jpg'])
    assert.equal(await js('document.querySelector("#pattern").selectionStart'),17)
    await key('Backspace',8)
    await ready()
    await key('Delete',46)
    await ready()
    assert.equal(await js('document.querySelector("#pattern").value'),'photos/film/02.j')
    await key('Home',36)
    await key('ArrowLeft',37)
    assert.equal(await js('document.querySelector("#pattern").selectionStart'),0)
    await key('End',35)
    await dom('Input.insertText',{text:'*'})
    await ready()
    assert.deepEqual(await matches(),['photos/film/02.jpg'])
    await edit('**/a@(')
    assert.match(await js('document.querySelector("#state").textContent'),/exit 2/)
    assert.match(await js('document.querySelector("#hint").textContent'),/syntax/)
    await edit('**/0[23].???')
    assert.deepEqual(await matches(),['photos/film/02.jpg','photos/film/03.txt'])
    assert.match(await js('document.querySelector("#state").textContent'),/exit 0/)
    await js('document.querySelector("#paths").closest("details").open=true')
    await edit('extra/02.jpg\nnew.png','#paths')
    assert.deepEqual(await matches(),['extra/02.jpg'])
    await edit('missing*')
    assert.match(await js('document.querySelector("#state").textContent'),/exit 1/)
    await js('document.querySelector("#reset").click()')
    await ready()
    assert.deepEqual(await matches(),original)
    const {x,y,cursor} = await point('main > details:last-child summary')
    assert.equal(cursor,'pointer')
    if(width<800) {
      await dom('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x,y}]})
      await dom('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]})
      await waitSelector('main > details:last-child[open]')
    } else {
      await js('document.querySelector("main > details:last-child summary").focus()')
      await key('Enter',13)
    }
    assert.equal(await js('document.querySelector("main > details:last-child").open'),true)
    await js('document.querySelector("main > details:last-child").open=false')
    console.log('Browser controls verified at',width)
  }
  await js('document.querySelector("nav a:nth-child(2)").click()')
  assert.equal(await js('location.hash'), '#usage')
  await js('new Promise(resolve=>{onhashchange=()=>resolve(true);history.back()})')
  assert.equal(await js('location.hash'), '')
  await js('new Promise(resolve=>{onhashchange=()=>resolve(true);history.forward()})')
  assert.equal(await js('location.hash'), '#usage')
  await dom('Emulation.setTouchEmulationEnabled',{enabled:false})
  await dom('Emulation.setDeviceMetricsOverride',{width:1200,height:800,deviceScaleFactor:1,mobile:false})
  await open(base+'?existing')
  await ready()
  assert.deepEqual(await js('focusLog'),['A'])
  const position = await point('#pattern')
  const scroll = await js('scrollY')
  assert.ok(scroll>0)
  const left = await js('document.querySelector("#pattern").getBoundingClientRect().left')
  const start = left+2
  const end = position.x
  assert.equal(await js(`document.elementFromPoint(${start},${position.y}).id`),'pattern')
  // Chromium needs the held button on move as well as the pressed-buttons mask.
  for (const [type,x] of [['mousePressed',start],['mouseMoved',start+18],['mouseMoved',end],['mouseReleased',end]]) {
    await dom('Input.dispatchMouseEvent',{type,x,y:position.y,button:'left',buttons:type==='mouseReleased'?0:1,clickCount:1})
    assert.equal(await js('scrollY'),scroll,type)
  }
  assert.equal(await js('((el)=>el.value.slice(el.selectionStart,el.selectionEnd))(document.querySelector("#pattern"))'),'**/*.{jpg,png}')
  await dom('Emulation.setPageScaleFactor',{pageScaleFactor:2})
  assert.equal(await js('document.activeElement.id'), 'pattern')
  await dom('Emulation.setPageScaleFactor',{pageScaleFactor:1})
  await js(`Object.defineProperty(navigator, "clipboard", {value:{
    writeText(value){ window.clipboardText=value; return new Promise(resolve=>window.completeCopy=resolve) }
  }});void 0`)
  await js('document.querySelector("#copy").click()')
  await waitSelector('#copy:disabled')
  assert.equal(await js('clipboardText'), "glob --mute '**/*.{jpg,png}'")
  await edit('*.txt')
  await js('window.completeCopy()')
  await frames()
  assert.equal(await js('document.querySelector("#copy").textContent'),'Copy command')
  await js('navigator.clipboard.writeText=()=>Promise.reject(Error("denied"));document.querySelector("#copy").click()')
  await waitSelector('#display[hidden]')
  assert.equal(await js('document.querySelector("#accessible").textContent'),"$ glob --mute '*.txt'\nnotes.txt")
  assert.ok(await js('document.querySelector("#accessible").clientWidth>1'))
  await open(base+'?open=direct#install')
  await ready()
  assert.equal(await js('document.querySelector(":target").id'),'install')
  assert.deepEqual(await js('focusLog'),[])
  const reload = waitFor('Page.loadEventFired')
  await dom('Page.reload')
  await reload
  await ready()
  assert.equal(await js('location.hash'),'#install')
  await open(base+'?open=unknown#not-a-heading')
  await ready()
  assert.deepEqual(await matches(),original)
  await open(base+'?hold')
  await waitSelector('#cancel:not([hidden])')
  await js('document.querySelector("#cancel").click()')
  await ready()
  assert.equal(await js('document.querySelector("#state").textContent'),'Canceled')
  assert.equal(await js('window.canceled'),true)
  await open(base+'?malformed')
  await ready()
  assert.match(await js('document.querySelector("#hint").textContent'),/invalid reply/i)
  await open(base+'?blocked')
  await ready()
  assert.match(await js('document.querySelector("#hint").textContent'),/unavailable/i)
  assert.equal(await js('document.querySelector("#example").offsetHeight>0'),true)
  await dom('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true})
  await dom('Emulation.setScriptExecutionDisabled',{value:true})
  await open(base+'?offline#demo')
  assert.deepEqual(await matches(),original)
  assert.equal(await js('document.querySelector("#example").offsetHeight>0'),true)
  await screenshot('fallback')
  assert.deepEqual(errors,[])
  console.log('Static example, deep link and history verified')
} finally {
  await send('Browser.close')
}
