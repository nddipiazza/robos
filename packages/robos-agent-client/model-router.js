'use strict';
// RobOS Model router: an agent choice in <robos-agent-selector> that sends each request to
// the cheapest model that can do it, escalates to a stronger model when the attempt fails
// (agent error, no answer, or your verify command fails), and writes every attempt to a local
// ledger so you can compare cost per passing task.
//
// Two engines do the per-request routing:
//   litellm  The open-source LiteLLM gateway (./litellm.js). Its complexity router scores every
//            model call inside a Claude Code run and sends it to the small or large model.
//            Used when LiteLLM is installed and an API key for the models is saved.
//   rules    Built in. Picks one agent CLI and model per task from the roster below, by kind
//            of work, keywords and prompt length. Works with signed-in CLIs and no API keys.
// "engine": "auto" (default) uses litellm when it can run and rules otherwise.
//
// Policy, merged in this order (later wins):
//   built-in defaults  <  ~/.config/robos/model-router.json  <  <repo>/.robos/model-router.json
//
//   {
//     "engine":   "auto",                           // auto | litellm | rules
//     "litellm":  { "models": { "small": "anthropic/claude-haiku-5-5",
//                               "large": "anthropic/claude-sonnet-5-5" },
//                   "tiers": { "SIMPLE": "small", "MEDIUM": "small", "COMPLEX": "large", "REASONING": "large" },
//                   "port": 4141 },
//     "roster":   { "small": { "agent": "claude", "model": "haiku" },
//                   "large": { "agent": "claude", "model": "sonnet" } },
//     "advisor":  { "model": "opus" },              // optional, Claude Code tiers only
//     "routes":   { "one-shot": "small", "plan": "large", "implement": "small" },
//     "hard":     { "tier": "large", "keywords": ["architecture", ...], "minPromptChars": 12000 },
//     "escalate": { "to": "large", "maxAttempts": 2 },
//     "verify":   "npm test",                       // optional, run after implement attempts
//     "assignment": "policy"                        // policy | small | large | random
//   }
//
// The selector's Model field picks the assignment for one run: Policy (default), Always
// small, Always large, or Random, the baseline every router should be compared with.
//
// CLI:  node model-router.js policy [repo]   print the effective policy
//       node model-router.js init            write a starter ~/.config/robos/model-router.json
//       node model-router.js report [--since 2026-12-01]   cost per passing task, and calls per model
//       node model-router.js install-litellm | stop-litellm
const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),crypto=require('node:crypto');
const {spawn}=require('node:child_process');
const litellm=require('./litellm');

const ID='router';
const LABEL='Model router';
const TIERS=['small','large'];
const ASSIGNMENTS=[
 {id:'small',label:'Always small (no escalation)'},
 {id:'large',label:'Always large'},
 {id:'random',label:'Random small or large (baseline)'},
];
const configDir=()=>path.join(os.homedir(),'.config','robos');
const userPolicyFile=()=>process.env.ROBOS_MODEL_ROUTER_POLICY||path.join(configDir(),'model-router.json');
const ledgerFile=()=>process.env.ROBOS_MODEL_ROUTER_LEDGER||path.join(configDir(),'model-router-ledger.jsonl');

const DEFAULTS=Object.freeze({
 engine:'auto',
 litellm:{},
 roster:null, // null: chosen from the signed-in agents, see defaultRoster()
 advisor:null,
 routes:{'one-shot':'small',plan:'large',implement:'small'},
 hard:{tier:'large',minPromptChars:12000,keywords:['architecture','architectural','design doc','threat model','security review','migration plan','concurrency','race condition','deadlock','root cause','refactor across']},
 escalate:{to:'large',maxAttempts:2},
 verify:'',
 verifyTimeoutMs:15*60*1000,
 assignment:'policy',
});

// Small and large picks per agent when you have not written a roster.
const PAIRS={
 claude:{small:'haiku',large:'sonnet'},
 copilot:{small:/mini|haiku|flash|nano/i,large:/sonnet|gpt-\d(\.\d)?$|opus/i},
 codex:{small:/mini|nano/i,large:/^(gpt-[\d.]+|gpt-[\d.]+-codex)$/i},
 agy:{small:/flash|lite/i,large:/pro/i},
};

const readJson=file=>{try{return JSON.parse(fs.readFileSync(file,'utf8'));}catch(e){if(e.code==='ENOENT')return null;throw Error(`${file}: ${e.message}`);}};
const isObj=v=>v&&typeof v==='object'&&!Array.isArray(v);
function merge(base,over){
 if(!isObj(over))return base;
 const out={...base};
 for(const [k,v] of Object.entries(over))out[k]=isObj(v)&&isObj(base[k])?merge(base[k],v):v;
 return out;
}

/** The policy for a working directory: defaults, then the user file, then the repo file. */
function loadPolicy({cwd}={}){
 let policy=merge(DEFAULTS,readJson(userPolicyFile()));
 const sources=[];
 if(fs.existsSync(userPolicyFile()))sources.push(userPolicyFile());
 if(cwd){
  const repoFile=path.join(cwd,'.robos','model-router.json');
  const repo=readJson(repoFile);
  if(repo){policy=merge(policy,repo);sources.push(repoFile);}
 }
 return {...policy,sources};
}

function pickModel(models,want){
 if(!want)return '';
 if(typeof want==='string')return want;
 return (models||[]).find(m=>want.test(m.id))?.id||'';
}

/** A two-model roster from the agents that are signed in, preferring Claude Code, then Copilot, Codex, AGY. */
function defaultRoster(catalog=[]){
 const available=catalog.filter(p=>p.available&&p.id!==ID);
 for(const id of ['claude','copilot','codex','agy']){
  const p=available.find(a=>a.id===id);if(!p)continue;
  const pair=PAIRS[id];
  const small=pickModel(p.models,pair.small),large=pickModel(p.models,pair.large);
  if(small&&large&&small!==large)return {small:{agent:id,model:small},large:{agent:id,model:large}};
 }
 const first=available[0];
 if(!first)return null;
 // One agent with no recognisable small model: both tiers use its default model.
 return {small:{agent:first.id,model:''},large:{agent:first.id,model:''}};
}

function validateRoster(roster){
 if(!isObj(roster))throw Error('The Model router has no roster. Sign in to an agent in RobOS Agents, or add a roster to ~/.config/robos/model-router.json.');
 for(const tier of TIERS){
  const t=roster[tier];
  if(!isObj(t)||!t.agent)throw Error(`The Model router roster needs a "${tier}" entry with an "agent".`);
  if(!['codex','agy','claude','copilot'].includes(t.agent))throw Error(`Unknown agent "${t.agent}" in the Model router ${tier} tier.`);
 }
 return roster;
}

function claudeInstalled(){try{return !!require('./providers').binary('claude');}catch{return false;}}

/** Which engine routes requests, and why. `status` and `claude` can be passed in by tests. */
function chooseEngine(policy,{status,claude}={}){
 const st=status||litellm.status(policy.litellm||{});
 const hasClaude=claude??claudeInstalled();
 const want=policy.engine||'auto';
 if(want==='rules')return {engine:'rules',reason:'the policy sets engine "rules"',status:st};
 const why=!st.ready?st.reason:(!hasClaude?'Claude Code is not installed.':'');
 if(want==='litellm'){
  if(why)throw Error(`The Model router policy asks for LiteLLM, but ${why.charAt(0).toLowerCase()+why.slice(1)}`);
  return {engine:'litellm',reason:'the policy sets engine "litellm"',status:st};
 }
 return why?{engine:'rules',reason:`LiteLLM is not used: ${why}`,status:st}:{engine:'litellm',reason:'LiteLLM is installed and has API keys',status:st};
}

async function resolvePolicy({cwd,catalog,listProviders,litellmStatus,claude}={}){
 const policy=loadPolicy({cwd});
 const choice=chooseEngine(policy,{status:litellmStatus,claude});
 policy.engineInfo={engine:choice.engine,reason:choice.reason};
 if(choice.engine==='litellm'){
  policy.litellmModels=choice.status.models;
  policy.litellmStatus=choice.status;
  return policy;
 }
 if(!policy.roster){
  const list=catalog||(listProviders?await listProviders():await require('./providers').options({refresh:false}).catch(()=>[]));
  policy.roster=defaultRoster(list);
  policy.rosterSource='signed-in agents';
 }else policy.rosterSource='policy file';
 validateRoster(policy.roster);
 return policy;
}

/** Which tier a request goes to, and why. */
function route({kind='one-shot',prompt='',policy,assignment='',random=Math.random}){
 const mode=assignment||policy.assignment||'policy';
 if(mode==='small'||mode==='large')return {tier:mode,assignment:mode,reason:`assignment: always ${mode}`};
 if(mode==='random'){const tier=random()<0.5?'small':'large';return {tier,assignment:'random',reason:'assignment: random baseline'};}
 if(policy.engineInfo?.engine==='litellm'){
  if(policy.routes?.[kind]==='large')return {tier:'large',assignment:'policy',reason:`${kind} work goes to large`};
  return {tier:'auto',assignment:'policy',reason:'LiteLLM picks the model for each call'};
 }
 const text=String(prompt).toLowerCase(),hard=policy.hard||{};
 const keyword=(hard.keywords||[]).find(k=>text.includes(String(k).toLowerCase()));
 if(keyword&&TIERS.includes(hard.tier))return {tier:hard.tier,assignment:'policy',reason:`prompt mentions "${keyword}"`};
 if(hard.minPromptChars&&text.length>=hard.minPromptChars&&TIERS.includes(hard.tier))return {tier:hard.tier,assignment:'policy',reason:`prompt is ${text.length} characters`};
 const tier=TIERS.includes(policy.routes?.[kind])?policy.routes[kind]:'small';
 return {tier,assignment:'policy',reason:`${kind} work goes to ${tier}`};
}

function nextTier(tier,policy,assignment){
 if(assignment==='small'||assignment==='large'||assignment==='random')return null;
 const to=policy.escalate?.to||'large';
 return to!==tier&&TIERS.includes(to)?to:null;
}

// What one attempt runs on: an agent CLI and model, plus, for LiteLLM, the proxy env.
function tierLabel(policy,tier){
 if(policy.engineInfo?.engine!=='litellm'){const t=policy.roster[tier];return `${tier} tier, ${t.agent}${t.model?' · '+t.model:''}`;}
 const m=policy.litellmModels||{},name=e=>typeof e==='string'?e:(e?.model||'');
 if(tier==='auto')return `LiteLLM complexity router (small: ${name(m.small)}, large: ${name(m.large)})`;
 return `LiteLLM ${tier} model, ${name(m[tier])}`;
}
function ledgerModel(policy,tier){
 if(policy.engineInfo?.engine!=='litellm')return policy.roster[tier].model||'';
 const m=policy.litellmModels||{},e=m[tier];
 return tier==='auto'?'litellm:auto':(typeof e==='string'?e:(e?.model||''));
}
const settle=(ms=400)=>new Promise(r=>setTimeout(r,ms));
// LiteLLM's callback writes a task's calls as they finish; this collects one attempt's calls.
async function attemptCalls(tag){await settle();return litellm.summarize(litellm.readCalls().filter(c=>c.task===tag));}

// ── Ledger ───────────────────────────────────────────────────────────────────

function record(entry,file=ledgerFile()){
 try{fs.mkdirSync(path.dirname(file),{recursive:true});fs.appendFileSync(file,JSON.stringify({ts:new Date().toISOString(),...entry})+'\n');}catch{}
}
function readLedger(file=ledgerFile()){
 try{return fs.readFileSync(file,'utf8').split('\n').filter(Boolean).map(l=>{try{return JSON.parse(l);}catch{return null;}}).filter(Boolean);}catch{return [];}
}

/** Cost and pass rate per assignment, counted per task (a task's attempts are added together). */
function report(entries=readLedger(),{since}={}){
 const tasks=new Map();
 for(const e of entries){
  if(since&&e.ts<since)continue;
  const t=tasks.get(e.task)||{assignment:e.assignment,kind:e.kind,attempts:0,escalated:false,ok:false,input:0,output:0,cached:0,costUsd:0,costKnown:true,ms:0};
  t.attempts++;if(e.attempt>1)t.escalated=true;
  t.ok=!!e.ok;
  const u=e.usage||{};
  t.input+=u.input||0;t.output+=u.output||0;t.cached+=(u.cacheRead||0)+(u.cacheWrite||0);
  if(typeof e.costUsd==='number')t.costUsd+=e.costUsd;else t.costKnown=false;
  t.ms+=e.durationMs||0;
  tasks.set(e.task,t);
 }
 const groups={};
 for(const t of tasks.values()){
  const g=groups[t.assignment]||(groups[t.assignment]={assignment:t.assignment,tasks:0,passed:0,escalated:0,input:0,output:0,cached:0,costUsd:0,costKnownTasks:0,ms:0});
  g.tasks++;if(t.ok)g.passed++;if(t.escalated)g.escalated++;
  g.input+=t.input;g.output+=t.output;g.cached+=t.cached;g.ms+=t.ms;
  if(t.costKnown){g.costUsd+=t.costUsd;g.costKnownTasks++;}
 }
 return Object.values(groups).map(g=>({...g,passRate:g.tasks?g.passed/g.tasks:0,costPerPassingTask:g.passed&&g.costKnownTasks===g.tasks?g.costUsd/g.passed:null,avgSeconds:g.tasks?g.ms/g.tasks/1000:0}));
}

function formatReport(rows){
 if(!rows.length)return 'The Model router ledger is empty. Run some tasks with the Model router first.';
 const head=['assignment','tasks','passed','pass rate','escalated','input tok','output tok','cached tok','cost USD','USD per passing task','avg s'];
 const body=rows.map(r=>[r.assignment,r.tasks,r.passed,(r.passRate*100).toFixed(0)+'%',r.escalated,r.input,r.output,r.cached,r.costKnownTasks===r.tasks?r.costUsd.toFixed(4):'partial',r.costPerPassingTask==null?'n/a':r.costPerPassingTask.toFixed(4),r.avgSeconds.toFixed(1)].map(String));
 const widths=head.map((h,i)=>Math.max(h.length,...body.map(r=>r[i].length)));
 return [head,...body].map(r=>r.map((c,i)=>c.padEnd(widths[i])).join('  ')).join('\n');
}

// ── Verify ───────────────────────────────────────────────────────────────────

function runVerify(command,{cwd,timeoutMs,spawnCLI=spawn}){
 return new Promise(resolve=>{
  let child,out='';
  try{child=spawnCLI('sh',['-c',command],{cwd,env:{...process.env},stdio:['ignore','pipe','pipe']});}
  catch(e){return resolve({ok:false,output:e.message});}
  const timer=setTimeout(()=>{try{child.kill('SIGTERM');}catch{}},timeoutMs);
  const add=d=>{out=(out+d).slice(-20000);};
  child.stdout.on('data',add);child.stderr.on('data',add);
  child.on('error',e=>{clearTimeout(timer);resolve({ok:false,output:e.message});});
  child.on('close',code=>{clearTimeout(timer);resolve({ok:code===0,code,output:out});});
 });
}

const tail=(s,n=1500)=>{s=String(s||'').trim();return s.length>n?'…'+s.slice(-n):s;};
function escalationNote(failure){
 return `\n\nNOTE FROM THE ROBOS MODEL ROUTER: a previous attempt at this task by a smaller model failed (${failure.reason}).`
  +(failure.detail?`\nWhat it reported:\n${tail(failure.detail)}`:'')
  +'\nThe working tree may contain its partial changes. Review them, keep what is right, and finish the task.';
}

// ── Work tasks (Task Implementer, plan generation) ──────────────────────────

/**
 * start(options) -> { child, provider, label, stop() }
 * Same options as work-task/runner.start; `model` holds the assignment ('' = policy).
 * onExit also gets { tier, agent, model, attempts, routerTask }.
 */
function start(opts={}){
 const runner=require('./work-task/runner');
 const {mode='implement',prompt='',model:assignment='',cwd,onEvent=()=>{},onExit=()=>{},random,catalog,listProviders,spawnCLI}=opts;
 const kind=mode==='plan'?'plan':'implement';
 const task=crypto.randomUUID();
 // Claude Code warns that the router's model aliases are unknown to it; that is expected.
 const emit=e=>{if(e?.role==='stderr'&&/unrecognized_model[^\n]*robos-(auto|small|large)/.test(String(e.text)))return;try{onEvent(e);}catch{}};
 let stopped=false,current=null,done=false;
 const finish=r=>{if(done)return;done=true;try{onExit(r);}catch{}};
 const handle={provider:ID,label:LABEL,child:{kill(){stopped=true;current?.stop();}},stop(){this.child.kill();}};

 (async()=>{
  let policy;
  try{policy=await resolvePolicy({cwd,catalog,listProviders,litellmStatus:opts.litellmStatus,claude:opts.claude});}
  catch(e){emit({role:'error',text:e.message});return finish({code:-1,text:'',error:e.message,provider:ID,label:LABEL});}
  const scan=(opts.guard||(p=>require('./one-shot').guard(p)))(String(prompt));
  if(scan.blocked){const error=scan.summary||'The prompt security policy blocked this prompt.';emit({role:'error',text:error});return finish({code:-1,text:'',error,provider:ID,label:LABEL});}
  const choice=route({kind,prompt:scan.text,policy,assignment,random});
  const max=Math.max(1,Number(policy.escalate?.maxAttempts)||1);
  let tier=choice.tier,reason=choice.reason,attemptPrompt=scan.text;
  for(let attempt=1;;attempt++){
   const viaLitellm=policy.engineInfo.engine==='litellm',tag=`${task}:${attempt}`;
   const t=viaLitellm?{agent:'claude',model:litellm.ALIASES[tier]}:policy.roster[tier];
   emit({role:'system',text:`Model router: attempt ${attempt} on the ${tierLabel(policy,tier)} (${reason}).`});
   const started=Date.now();
   let proxy=null,proxyError=null;
   if(viaLitellm){try{proxy=await (opts.ensureProxy||litellm.ensureProxy)(policy.litellm||{},{onLog:text=>emit({role:'system',text:'Model router: '+text})});}catch(e){proxyError=e.message;}}
   const result=proxyError?{code:-1,text:'',error:proxyError}:await new Promise(resolve=>{
    try{
     const run=viaLitellm
      ?{provider:'claude',model:t.model,effort:'',advisor:'',env:litellm.claudeEnv(opts.env||process.env,proxy,tag),authenticate:()=>{}}
      :{provider:t.agent,model:t.model||'',effort:t.effort||'',advisor:t.agent==='claude'?(t.advisor??policy.advisor?.model??''):''};
     current=runner.start({...opts,...run,prompt:attemptPrompt,guard:p=>({blocked:false,text:p}),onEvent:emit,onExit:resolve,...(spawnCLI?{spawnCLI}:{})});
    }catch(e){resolve({code:-1,text:'',error:e.message});}
   });
   current=null;
   if(viaLitellm&&!proxyError){
    // LiteLLM knows the real model and price of each call; Claude Code only saw the router's alias.
    const sum=await attemptCalls(tag);
    Object.assign(result,{usage:sum.usage,costUsd:sum.costUsd,calls:sum.calls});
    const used=Object.entries(sum.calls).map(([m,n])=>`${m} ×${n}`).join(', ');
    if(used)emit({role:'system',text:`Model router: LiteLLM sent this attempt's calls to ${used}.`});
   }
   let failure=null;
   if(result.code!==0||result.error)failure={reason:result.error?'the agent reported an error':`the agent exited with code ${result.code}`,detail:result.error||result.text};
   else if(!String(result.text||'').trim())failure={reason:'the agent returned no answer'};
   let verify=null;
   if(!failure&&!stopped&&kind==='implement'&&policy.verify){
    emit({role:'system',text:`Model router: running verify command: ${policy.verify}`});
    verify=await runVerify(policy.verify,{cwd,timeoutMs:policy.verifyTimeoutMs,...(spawnCLI?{spawnCLI}:{})});
    emit({role:verify.ok?'system':'error',text:verify.ok?'Model router: verify passed.':`Model router: verify failed.\n${tail(verify.output,800)}`});
    if(!verify.ok)failure={reason:`the verify command "${policy.verify}" failed`,detail:verify.output};
   }
   const ok=!failure&&!stopped;
   record({task,kind,engine:policy.engineInfo.engine,assignment:choice.assignment,attempt,tier,agent:t.agent,model:ledgerModel(policy,tier),reason,ok,stopped:stopped||undefined,verify:verify?{ok:verify.ok}:undefined,durationMs:Date.now()-started,usage:result.usage,costUsd:result.costUsd,calls:result.calls,cwd});
   const up=nextTier(tier,policy,choice.assignment);
   if(ok||stopped||!up||attempt>=max){
    return finish({...result,provider:ID,label:LABEL,engine:policy.engineInfo.engine,tier,agent:t.agent,model:ledgerModel(policy,tier),attempts:attempt,routerTask:task,error:ok?null:(result.error||failure?.reason||'Stopped.'),code:ok?0:(result.code||1)});
   }
   emit({role:'system',text:`Model router: escalating to the ${up} ${viaLitellm?'model':'tier'} because ${failure.reason}.`});
   attemptPrompt=scan.text+escalationNote(failure);
   reason=`escalated: ${failure.reason}`;tier=up;
  }
 })();
 return handle;
}

// ── One-shot requests ───────────────────────────────────────────────────────

/** ask({ prompt, model: assignment, ... }) -> { ok, text, error, provider: 'router', tier, agent, model } */
async function ask(opts={}){
 const oneShot=require('./one-shot');
 const {prompt='',model:assignment='',random,catalog,listProviders,cwd}=opts;
 let policy;
 try{policy=await resolvePolicy({cwd:opts.policyCwd,catalog,listProviders,litellmStatus:opts.litellmStatus,claude:opts.claude});}
 catch(e){return {ok:false,text:'',error:e.message,provider:ID};}
 const scan=oneShot.guard(String(prompt));
 if(scan.blocked)return {ok:false,text:'',error:scan.summary,code:'prompt_security_violation',provider:ID};
 const choice=route({kind:'one-shot',prompt:scan.text,policy,assignment,random});
 const task=crypto.randomUUID(),max=Math.max(1,Number(policy.escalate?.maxAttempts)||1);
 let tier=choice.tier,reason=choice.reason;
 for(let attempt=1;;attempt++){
  const started=Date.now(),viaLitellm=policy.engineInfo.engine==='litellm',tag=`${task}:${attempt}`;
  let res,agent;
  if(viaLitellm){
   agent='litellm';
   try{
    const proxy=await (opts.ensureProxy||litellm.ensureProxy)(policy.litellm||{});
    res=await litellm.complete(proxy,{model:litellm.ALIASES[tier],prompt:scan.text,task:tag,...(opts.timeoutMs?{timeoutMs:opts.timeoutMs}:{}),...(opts.fetchFn?{fetchFn:opts.fetchFn}:{})});
   }catch(e){res={ok:false,text:'',error:e.message};}
   const sum=await attemptCalls(tag);
   Object.assign(res,{usage:sum.usage,costUsd:sum.costUsd,calls:sum.calls});
  }else{
   const t=policy.roster[tier];agent=t.agent;
   res=await oneShot.ask({...opts,provider:t.agent,model:t.model||'',effort:t.effort||'',prompt:scan.text,withUsage:true,skipGuard:true,...(cwd?{cwd}:{})});
  }
  record({task,kind:'one-shot',engine:policy.engineInfo.engine,assignment:choice.assignment,attempt,tier,agent,model:ledgerModel(policy,tier),reason,ok:!!res.ok,durationMs:Date.now()-started,usage:res.usage,costUsd:res.costUsd,calls:res.calls});
  const up=nextTier(tier,policy,choice.assignment);
  if(res.ok||!up||attempt>=max||res.code==='prompt_security_violation')return {...res,provider:ID,engine:policy.engineInfo.engine,tier,agent,model:res.routedModel||ledgerModel(policy,tier),attempts:attempt};
  reason=`escalated: ${agent} ${res.error?'failed':'returned no answer'}`;tier=up;
 }
}

// ── Catalog entry for <robos-agent-selector> ────────────────────────────────

/** The selector entry. `catalog` is the other providers' options, used for the default roster. */
function option(catalog=[],{litellmStatus,claude}={}){
 const item={id:ID,label:LABEL,available:true,model:'',models:ASSIGNMENTS.map(a=>({...a})),router:true};
 try{
  const policy=loadPolicy({});
  const choice=chooseEngine(policy,{status:litellmStatus,claude});
  item.engine=choice.engine;item.engineReason=choice.reason;
  if(choice.engine==='litellm'){
   const m=choice.status.models,name=e=>typeof e==='string'?e:(e?.model||'');
   item.hint=`LiteLLM routes each call. Small: ${name(m.small)}. Large: ${name(m.large)}.`;
   return item;
  }
  const roster=policy.roster||defaultRoster(catalog);
  validateRoster(roster);
  const unavailable=TIERS.map(t=>roster[t].agent).filter(a=>!catalog.some(p=>p.id===a&&p.available));
  if(catalog.length&&unavailable.length)throw Error(`The Model router roster uses ${[...new Set(unavailable)].join(' and ')}, which is not signed in.`);
  item.roster=roster;
  item.hint=`Rules engine (${choice.reason.replace(/\.$/,'')}). Small: ${roster.small.agent}${roster.small.model?' · '+roster.small.model:''}. Large: ${roster.large.agent}${roster.large.model?' · '+roster.large.model:''}.`;
 }catch(e){item.available=false;item.error=e.message;}
 return item;
}

function starterPolicy(catalog=[]){
 return {
  engine:'auto',
  litellm:{models:litellm.defaultModels()||{small:'anthropic/claude-haiku-5-5',large:'anthropic/claude-sonnet-5-5'},tiers:{...litellm.DEFAULT_TIERS},port:litellm.DEFAULT_PORT},
  roster:defaultRoster(catalog)||{small:{agent:'claude',model:'haiku'},large:{agent:'claude',model:'sonnet'}},
  advisor:null,
  routes:{...DEFAULTS.routes},
  hard:{...DEFAULTS.hard,keywords:[...DEFAULTS.hard.keywords]},
  escalate:{...DEFAULTS.escalate},
  verify:'',
  assignment:'policy',
 };
}

module.exports={ID,LABEL,TIERS,ASSIGNMENTS,DEFAULTS,chooseEngine,loadPolicy,resolvePolicy,defaultRoster,validateRoster,route,start,ask,option,record,readLedger,report,formatReport,starterPolicy,userPolicyFile,ledgerFile,runVerify};

if(require.main===module){
 const [cmd,...rest]=process.argv.slice(2);
 (async()=>{
  if(cmd==='policy'){
   const p=await resolvePolicy({cwd:rest[0]?path.resolve(rest[0]):process.cwd()});
   console.log(JSON.stringify(p,null,2));
  }else if(cmd==='init'){
   const file=userPolicyFile();
   if(fs.existsSync(file)){console.error(`${file} already exists.`);process.exit(1);}
   const catalog=await require('./providers').options({refresh:false}).catch(()=>[]);
   fs.mkdirSync(path.dirname(file),{recursive:true});
   fs.writeFileSync(file,JSON.stringify(starterPolicy(catalog),null,2)+'\n');
   console.log(`Wrote ${file}`);
  }else if(cmd==='report'){
   const at=rest.indexOf('--since');
   const since=at>=0?rest[at+1]:undefined;
   console.log(formatReport(report(readLedger(),{since})));
   const calls=litellm.callReport(litellm.readCalls(),{since});
   if(calls.length){
    console.log('\nCalls per model (LiteLLM engine):');
    for(const r of calls)console.log(`  ${r.model.padEnd(36)} ${String(r.calls).padStart(6)} calls  ${(r.share*100).toFixed(0).padStart(3)}%  ${r.input} in / ${r.output} out  $${r.costUsd.toFixed(4)}`);
   }
  }else if(cmd==='install-litellm'){
   const r=await litellm.install({onLine:l=>console.log(l)});
   console.log(`Installed LiteLLM: ${r.bin}`);
  }else if(cmd==='stop-litellm'){
   console.log(litellm.stop()?'Stopped the LiteLLM proxy.':'The LiteLLM proxy was not running.');
  }else{
   console.log('Usage: node model-router.js policy [repo] | init | report [--since YYYY-MM-DD] | install-litellm | stop-litellm');
   process.exit(cmd?1:0);
  }
 })().catch(e=>{console.error(e.message);process.exit(1);});
}
