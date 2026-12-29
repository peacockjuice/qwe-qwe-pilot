// Explicit local smoke test. No bb thread, transcript, or real file content is sent.
import fs from 'node:fs'
import assert from 'node:assert/strict'
if (!process.argv.includes('--run-on-idle-mac')) throw Error('Pass --run-on-idle-mac to run inference')
const home = process.env.HOME + '/.pi/agent/'
const read = name => JSON.parse(fs.readFileSync(home + name,'utf8'))
const dir = home+'install/releases/'+fs.readFileSync(home+'install/current-version','utf8').trim()+'/node_modules/@earendil-works/'
const core=dir+'pi-coding-agent/dist/core/'
const { SettingsManager } = await import(core+'settings-manager.js')
const { shouldCompact,prepareCompaction,compact } = await import(core+'compaction/compaction.js')
const { buildSessionProjection } = await import(core+'session-manager.js')
const { convertToLlm } = await import(core+'messages.js')
const { completeSimple } = await import(dir+'pi-ai/dist/compat.js')
const settings=SettingsManager.inMemory(read('settings.json'))
const provider=settings.getDefaultProvider()
const {api,baseUrl,apiKey,models}=read('models.json').providers[provider]
assert.equal(baseUrl,'http://127.0.0.1:8000/v1')
const model={provider,api,baseUrl,cost:{input:0,output:0,cacheRead:0,cacheWrite:0},...models.find(x=>x.id===settings.getDefaultModel())}
const effort=settings.getDefaultThinkingLevel()
const comp=settings.getCompactionSettings(model)
assert.deepEqual([model.contextWindow,model.maxTokens,effort,comp.enabled,comp.keepRecentTokens,comp.reserveTokens],[131072,16384,'high',true,16384,24576])
const url='http://127.0.0.1:8000/status'
async function ready(){
 const status=await (await fetch(url,{headers:{authorization:'Bearer '+apiKey},redirect:'error'})).json()
 assert.equal(status.active_requests.length+status.admission.waiting,0)
 assert.equal(status.maximum_context_tokens,131072)
}
const rows=[]
const record = fields => rows.push({id:String(rows.length+1),parentId:rows.at(-1)?.id??null,timestamp:new Date().toISOString(),...fields})
const options={reasoning:effort,apiKey,timeoutMs:300000,maxRetries:0,onPayload(p){
  assert.equal(p.max_tokens??p.max_completion_tokens,16384)
  assert.equal(p.chat_template_kwargs?.reasoning_effort,'high')
}}
async function step(input,expected){
 await ready()
 record({type:'message', message:{role:'user',content:[{type:'text',text:input}],timestamp:Date.now()}})
 const context={messages:convertToLlm(buildSessionProjection(rows).messages)}
 const out=await completeSimple(model,context,{...options,signal:AbortSignal.timeout(300000)})
 const text=out.content.filter(x=>x.type==='text').map(x=>x.text).join('').trim()
 console.log('Step',new Date().toISOString(),out.stopReason,out.usage.totalTokens-out.usage.output,'in,',out.usage.output,'out. Match:',text===expected)
 assert.equal(out.stopReason,'stop')
 assert.equal(text,expected)
 record({type:'message',message:out})
 return out.usage.totalTokens
}
const first=await step('Retain the project marker KITE85 for the next task.\n<padding>'+(' a b c d e f g h').repeat(4250)+'\n</padding>\nSecond marker FOX27.\n<padding>'+(' i j k l m n o p').repeat(4250)+'\n</padding>\nThird marker LIME36. Return the three markers in order separated with spaces. Nothing else.','KITE85 FOX27 LIME36')
assert(first>68000 && !shouldCompact(first,model.contextWindow,comp))
const end=await step('Retain a new marker FIR90.\n<padding>'+(' c l d g h v j t').repeat(5100)+'\n</padding>\nReturn only the new marker.','FIR90')
assert(shouldCompact(end,model.contextWindow,comp))
const plan=prepareCompaction(rows,comp)
assert(plan && plan.messagesToSummarize.length>0)
console.log('Pi compaction at',plan.tokensBefore,'tokens, summarizing',plan.messagesToSummarize.length,'messages')
await ready()
const result=await compact(plan,model,apiKey,undefined,'Retain the exact markers for the next step. Omit all filler.',AbortSignal.timeout(300000),effort)
assert(result.summary.includes('KITE85'))
record({type:'compaction',...result})
console.log('Pi checkpoint persisted in test memory, resuming')
await step('Give only two markers, separated by a space: the first of the three original markers, then the new one. Nothing else.','KITE85 FIR90')
console.log('PASS')
