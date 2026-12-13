'use strict'
const fs = require('node:fs'), path = require('node:path')
const send = process.stdout.write.bind(process.stdout)
process.stdout.write = () => true
const dir = fs.mkdtempSync(path.join(require('node:os').tmpdir(),'tide-api-'))
process.env.TMPDIR = dir
process.chdir(dir)
process.on('exit',()=>fs.rmSync(dir,{recursive:true,force:true}))
process.on('SIGTERM',()=>process.exit(0))
fs.writeFileSync('anonymous_token','')
const root = '@mf-creations/neteasecloudmusicapi/'
const mod = name => require(root+'module/'+name+'.js')
const request = require(root+'util/request')
const {generateDeviceId} = require(root+'util/index')
global.deviceId = generateDeviceId()
require('axios').default.defaults.timeout = 5500
let account = {}, guest = {}, pending = '', init
const session = () => Object.keys(account).length ? account : guest
const invoke = (name,params={}) => mod(name)({...params,cookie:{...session()},timeout:5500},request)
function cookies(rows) {
  const result = {}
  for (const line of rows || []) {
    const pair = line.split(';')[0], i = pair.indexOf('=')
    const name = pair.slice(0,i)
    if (['MUSIC_U','MUSIC_A','__csrf','NMTID'].includes(name)) result[name]=pair.slice(i+1)
  }
  return result
}
async function initialize() {
  const data = await invoke('register_xeapikey',{deviceId:global.deviceId})
  fs.writeFileSync('xeapi_public_key',JSON.stringify(data.body))
  if (!account.MUSIC_U) guest = cookies((await invoke('register_anonimous')).cookie)
}
const routes = new Map([['/cloudsearch','cloudsearch'],['/search','search'],['/song/url/v1','song_url_v1'],['/song/url','song_url'],['/lyric','lyric']])
async function run({route,args}) {
  if(route==='health') {
    for (const name of routes.values()) mod(name)
    return {version:require(root+'package.json').version}
  }
  if(route==='logout') { pending=''; account={};return {code:200} }
  if(route==='cancel') { pending='';return {code:200} }
  if(route==='qr') {
    pending=''
    const key=(await invoke('login_qr_key')).body.data.unikey
    if(!key) throw Error()
    pending=key
    const data=await invoke('login_qr_create',{key,qrimg:true})
    return {img:data.body.data.qrimg.split(',')[1]}
  }
  if(route==='poll') {
    const key=pending
    if(!key) return {code:800}
    const r=await invoke('login_qr_check',{key})
    if(key!==pending) return {code:800}
    if(r.body.code===803) {
      const c=cookies(r.cookie)
      if(!c.MUSIC_U) throw Error()
      account=c;pending=''
    }
    return {code:r.body.code}
  }
  if(!routes.has(route)) throw Error()
  if(route==='/song/url/v1') {
    init ??= initialize().catch(()=>{init=null})
    await init
  }
  const params = route.includes('search') ? {keywords:args.keywords,type:1,offset:0,limit:50} :
      {id:args.id,br:128000,level:'standard'}
  const {body}=await invoke(routes.get(route),params)
  return body
}
const reader=require('node:readline').createInterface({input:process.stdin})
reader.on('close',()=>process.exit(0))
reader.on('line',async line=>{
  const msg=JSON.parse(line)
  let timer
  try {
    const body=await Promise.race([run(msg),new Promise((_,reject)=>{timer=setTimeout(reject,12500)})])
    send(JSON.stringify({id:msg.id,body})+'\n')
  } catch {send(JSON.stringify({id:msg.id,error:true})+'\n')}
  finally {clearTimeout(timer)}
})
