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
p.stdio[4].setEncoding('utf8').on('data',data=>{
 buf+=data
 while(buf.includes('\0')){
 const j=buf.indexOf('\0'),msg=JSON.parse(buf.slice(0,j))
 buf=buf.slice(j+1)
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
  const screenshot = async name => fs.writeFileSync('.nix-out/pages-qa/'+name+'.png',
    Buffer.from((await dom('Page.captureScreenshot')).data,'base64'))
  await dom('Page.addScriptToEvaluateOnNewDocument', {source: `
    window.focusLog = []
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
        if(element.dataset.ready==='true') {observer.disconnect();res()}
      }
      const observer = new MutationObserver(check)
      observer.observe(element,{attributes:true})
      check()
      setTimeout(()=>rej(Error('No result: '+document.querySelector('#state').textContent)),20000)
    })`)
  }
  const matches = () => js('[...document.querySelectorAll(".hit")].map(row=>row.dataset.path)')
  const open = async url => {
    const loaded = waitFor('Page.loadEventFired')
    await dom('Page.navigate',{url})
    await loaded
    assert.equal(await js('document.documentElement.scrollWidth<=innerWidth'),true)
    assert.equal(await js('JSON.parse(document.querySelector("#frontmatter").textContent).schema'),1)
  }
  const original = ['cover.jpg','photos/film/02.jpg','photos/lake.png']
  for (const [width,height] of [[1360,980],[390,844],[320,760],[1024,768]]) {
    await dom('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<800})
    await dom('Emulation.setTouchEmulationEnabled',{enabled:width!==1360})
    await open(base+'?view='+width)
    await ready()
    assert.deepEqual(await matches(),original)
    assert.deepEqual(await js('document.querySelector("#accessible").textContent.split("\\n").slice(1)'),original)
    assert.deepEqual(await js('focusLog'),width===1360 ? ['pattern'] : [])
    assert.equal(await js('document.activeElement.id==="pattern"'),width===1360)
    assert.equal(await js('!!document.querySelector("#tty canvas")'),true)
    assert.equal(await js('document.documentElement.scrollWidth<=innerWidth'),true)
    await js('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    await screenshot('view-'+width)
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
  await open(base+'?open=direct#install')
  await ready()
  assert.equal(await js('document.querySelector(":target").id'),'install')
  assert.deepEqual(await js('focusLog'),[])
  await dom('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true})
  await dom('Emulation.setScriptExecutionDisabled',{value:true})
  await open(base+'?offline#demo')
  assert.deepEqual(await matches(),original)
  assert.equal(await js('document.querySelector("#example").offsetHeight>0'),true)
  await screenshot('fallback')
  console.log('Static example, deep link and history verified')
} finally {
  await send('Browser.close')
}
