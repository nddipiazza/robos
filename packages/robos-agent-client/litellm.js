'use strict';
// LiteLLM engine for the RobOS Model router.
//
// LiteLLM (https://github.com/BerriAI/litellm, MIT) is an open-source gateway that puts many
// model providers behind one API. Its complexity router scores every request locally, with no
// model call, and sends it to the model of the matching tier. RobOS runs it as a local proxy on
// 127.0.0.1 and points Claude Code at it, so every model call inside an agent run, not just the
// first prompt, is routed: reading files and small edits go to the small model, multi-step
// reasoning goes to the large one.
//
// RobOS writes the proxy config from the Model router policy, keeps the API keys in `pass`
// (the same entries as API mode), and adds a callback (litellm/robos_ledger.py) that logs the
// model chosen for each call to ~/.config/robos/model-router-calls.jsonl.
const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),crypto=require('node:crypto');
const {spawn}=require('node:child_process');

const ALIASES={small:'robos-small',large:'robos-large',auto:'robos-auto'};
const DEFAULT_PORT=4141;
const DEFAULT_TIERS={SIMPLE:'small',MEDIUM:'small',COMPLEX:'large',REASONING:'large'};
const KEY_ENV={anthropic:'ANTHROPIC_API_KEY',openai:'OPENAI_API_KEY',gemini:'GEMINI_API_KEY'};

const home=()=>process.env.HOME||os.homedir();
const stateDir=()=>process.env.ROBOS_MODEL_ROUTER_DIR||path.join(home(),'.config','robos','model-router');
const callsFile=()=>process.env.ROBOS_MODEL_ROUTER_CALLS||path.join(home(),'.config','robos','model-router-calls.jsonl');
const venvDir=()=>process.env.ROBOS_LITELLM_VENV||path.join(home(),'.local','share','robos','litellm');

function credentials(){
 for(const p of [path.resolve(__dirname,'..','robos-llm','credentials'),'/usr/local/share/robos/robos-llm/credentials']){try{return require(p);}catch{}}
 return {hasKey:p=>p==='ollama'||!!(KEY_ENV[p]&&process.env[KEY_ENV[p]]),readKey:p=>process.env[KEY_ENV[p]]||''};
}

function isFile(p){try{return fs.statSync(p).isFile();}catch{return false;}}
/** The litellm executable: the policy, ROBOS_LITELLM_BIN, the RobOS venv, then PATH. */
function findBinary(settings={}){
 if(settings.bin)return isFile(settings.bin)?settings.bin:null;
 // An explicit ROBOS_LITELLM_BIN wins, even when it points nowhere (tests use that to turn LiteLLM off).
 if(process.env.ROBOS_LITELLM_BIN!==undefined)return isFile(process.env.ROBOS_LITELLM_BIN)?process.env.ROBOS_LITELLM_BIN:null;
 const candidates=[settings.bin,process.env.ROBOS_LITELLM_BIN,path.join(venvDir(),'bin','litellm'),...(process.env.PATH||'').split(path.delimiter).filter(Boolean).map(d=>path.join(d,'litellm'))];
 return candidates.find(p=>p&&isFile(p))||null;
}

const modelName=entry=>typeof entry==='string'?entry:(entry?.model||'');
const providerOf=entry=>{const m=modelName(entry);return m.includes('/')?m.split('/')[0]:'anthropic';};

/** Default small and large models: Claude Haiku and Sonnet when an Anthropic API key is saved. */
function defaultModels(creds=credentials()){
 if(creds.hasKey('anthropic'))return {small:'anthropic/claude-haiku-5-5',large:'anthropic/claude-sonnet-5-5'};
 return null;
}

/** What the LiteLLM engine would use, and whether it can run. Synchronous; starts nothing. */
function status(settings={},{creds=credentials()}={}){
 const bin=findBinary(settings);
 const models=settings.models||defaultModels(creds);
 const out={bin,installed:!!bin,models,port:Number(settings.port)||DEFAULT_PORT,missingKeys:[],ready:false,reason:''};
 if(!bin){out.reason='LiteLLM is not installed.';return out;}
 if(!models?.small||!models?.large){out.reason='Save an Anthropic API key in RobOS Preferences > AI, or set litellm.models in the Model router policy.';return out;}
 for(const tier of ['small','large']){
  const provider=providerOf(models[tier]);
  if(provider==='ollama'||(typeof models[tier]==='object'&&models[tier].api_key))continue;
  if(KEY_ENV[provider]&&!creds.hasKey(provider))out.missingKeys.push(provider);
 }
 out.missingKeys=[...new Set(out.missingKeys)];
 if(out.missingKeys.length){out.reason=`No API key for ${out.missingKeys.join(' and ')}. Save it in RobOS Preferences > AI.`;return out;}
 out.ready=true;
 return out;
}

function deployment(entry){
 const params=typeof entry==='string'?{model:entry}:{...entry};
 const provider=providerOf(entry);
 if(!params.api_key&&KEY_ENV[provider])params.api_key=`os.environ/${KEY_ENV[provider]}`;
 return params;
}

// LiteLLM complexity-router classifiers RobOS can switch with litellm.classifier, and the
// extra settings each one needs. The LLM-based ones use the small model as the judge unless
// litellm.classifierModel names another model (robos-small, robos-large or a model_list name).
const CLASSIFIERS={
 heuristic:{llm:false},
 heuristic_v2:{llm:false},
 llm:{llm:true},
 heuristic_first:{llm:true,defaults:{heuristic_first_max_tier:'MEDIUM'}},
 hybrid:{llm:true,defaults:{hybrid_boundary_margin:0.03}},
 capability:{llm:true,defaults:{capability_classifier_config:{efficient_tier:'SIMPLE',capable_tier:'REASONING',base_threshold:0.5,threshold_step:0.1}}},
};

/** complexity_router_config for litellm.classifier, before litellm.complexityRouter overrides. */
function classifierConfig(settings={}){
 const name=settings.classifier||'heuristic';
 const spec=CLASSIFIERS[name];
 if(!spec)throw Error(`Unknown LiteLLM classifier "${name}". Use one of: ${Object.keys(CLASSIFIERS).join(', ')}, or set litellm.complexityRouter.classifier_type directly.`);
 const out={classifier_type:name,...(spec.defaults||{})};
 if(spec.llm){const m=settings.classifierModel||'small';out.classifier_llm_config={model:ALIASES[m]||m};}
 return out;
}

/** The LiteLLM proxy config, as an object. It is written as JSON, which YAML loaders accept. */
function buildConfig(settings={},{models=settings.models,masterKey}={}){
 const tiers={...DEFAULT_TIERS,...(settings.tiers||{})};
 const routerTiers=Object.fromEntries(Object.entries(tiers).map(([k,v])=>[k,ALIASES[v]||v]));
 return {
  model_list:[
   {model_name:ALIASES.small,litellm_params:deployment(models.small)},
   {model_name:ALIASES.large,litellm_params:deployment(models.large)},
   {model_name:ALIASES.auto,litellm_params:{model:'auto_router/complexity_router',complexity_router_config:{...classifierConfig(settings),tiers:routerTiers,...(settings.complexityRouter||{})},complexity_router_default_model:ALIASES.small}},
  ],
  litellm_settings:{callbacks:'robos_ledger.handler',drop_params:true},
  general_settings:{master_key:masterKey},
 };
}

function masterKey(){
 const file=path.join(stateDir(),'master-key');
 try{const k=fs.readFileSync(file,'utf8').trim();if(k)return k;}catch{}
 const key='sk-robos-'+crypto.randomBytes(24).toString('hex');
 fs.mkdirSync(stateDir(),{recursive:true});
 fs.writeFileSync(file,key+'\n',{mode:0o600});
 return key;
}

async function alive(baseUrl,fetchFn=globalThis.fetch){
 try{const r=await fetchFn(baseUrl+'/health/liveliness',{signal:AbortSignal.timeout(2000)});return r.ok;}catch{return false;}
}
const readState=()=>{try{return JSON.parse(fs.readFileSync(path.join(stateDir(),'proxy.json'),'utf8'));}catch{return null;}};
function stop(){
 const state=readState();
 if(state?.pid){try{process.kill(-state.pid,'SIGTERM');}catch{try{process.kill(state.pid,'SIGTERM');}catch{}}}
 try{fs.rmSync(path.join(stateDir(),'proxy.json'),{force:true});}catch{}
 return !!state?.pid;
}

/**
 * Starts the local LiteLLM proxy if it is not already running with the same config.
 * Returns { baseUrl, masterKey }.
 */
async function ensureProxy(settings={},{spawnFn=spawn,fetchFn=globalThis.fetch,creds=credentials(),timeoutMs=120000,onLog=()=>{}}={}){
 const st=status(settings,{creds});
 if(!st.ready)throw Error(`The LiteLLM engine cannot start: ${st.reason}`);
 const key=masterKey();
 const config=buildConfig(settings,{models:st.models,masterKey:key});
 const text=JSON.stringify(config,null,2)+'\n';
 const hash=crypto.createHash('sha256').update(text+st.bin+fs.readFileSync(path.join(__dirname,'litellm','robos_ledger.py'),'utf8')).digest('hex').slice(0,16);
 const baseUrl=`http://127.0.0.1:${st.port}`;
 const state=readState();
 if(state?.hash===hash&&await alive(baseUrl,fetchFn))return {baseUrl,masterKey:key,started:false};
 if(state)stop();
 const dir=stateDir();
 fs.mkdirSync(dir,{recursive:true});
 const configFile=path.join(dir,'litellm-config.yaml');
 fs.writeFileSync(configFile,text,{mode:0o600});
 fs.copyFileSync(path.join(__dirname,'litellm','robos_ledger.py'),path.join(dir,'robos_ledger.py'));
 const env={...process.env,ROBOS_MODEL_ROUTER_CALLS:callsFile()};
 for(const provider of new Set(['small','large'].map(t=>providerOf(st.models[t])))){const name=KEY_ENV[provider];if(name&&!env[name]){const k=creds.readKey(provider);if(k)env[name]=k;}}
 const log=fs.openSync(path.join(dir,'litellm.log'),'a');
 onLog(`Starting LiteLLM on ${baseUrl}`);
 const child=spawnFn(st.bin,['--config',configFile,'--host','127.0.0.1','--port',String(st.port)],{cwd:dir,env,detached:true,stdio:['ignore',log,log]});
 try{fs.closeSync(log);}catch{}
 child.unref?.();
 fs.writeFileSync(path.join(dir,'proxy.json'),JSON.stringify({pid:child.pid,hash,port:st.port,startedAt:new Date().toISOString()}));
 const start=Date.now();
 while(Date.now()-start<timeoutMs){
  if(await alive(baseUrl,fetchFn))return {baseUrl,masterKey:key,started:true};
  if(child.exitCode!=null)break;
  await new Promise(r=>setTimeout(r,500));
 }
 let tail='';try{tail=fs.readFileSync(path.join(dir,'litellm.log'),'utf8').slice(-800);}catch{}
 throw Error(`LiteLLM did not start on ${baseUrl}. See ${path.join(dir,'litellm.log')}.${tail?'\n'+tail:''}`);
}

/** Environment for a Claude Code run whose model calls all go through the proxy. */
function claudeEnv(base,{baseUrl,masterKey:key},task){
 const env={...base};
 for(const k of ['ANTHROPIC_API_KEY','CLAUDE_CODE_OAUTH_TOKEN','CLAUDE_CODE_USE_BEDROCK','CLAUDE_CODE_USE_VERTEX'])delete env[k];
 const noProxy=['127.0.0.1','localhost',env.NO_PROXY||env.no_proxy].filter(Boolean).join(',');
 return {...env,ANTHROPIC_BASE_URL:baseUrl,ANTHROPIC_AUTH_TOKEN:key,
  // Claude Code's own model aliases (subagents, background calls) map onto the router's names.
  ANTHROPIC_DEFAULT_HAIKU_MODEL:ALIASES.small,ANTHROPIC_DEFAULT_SONNET_MODEL:ALIASES.auto,ANTHROPIC_DEFAULT_OPUS_MODEL:ALIASES.large,
  ANTHROPIC_CUSTOM_HEADERS:`x-robos-task: ${task}`,NO_PROXY:noProxy,no_proxy:noProxy};
}

/** A one-shot request straight to the proxy (OpenAI chat format). */
async function complete({baseUrl,masterKey:key},{model=ALIASES.auto,prompt,task,timeoutMs=180000,fetchFn=globalThis.fetch}){
 const r=await fetchFn(baseUrl+'/v1/chat/completions',{method:'POST',signal:AbortSignal.timeout(timeoutMs),headers:{'content-type':'application/json',authorization:`Bearer ${key}`,'x-robos-task':task},body:JSON.stringify({model,messages:[{role:'user',content:prompt}]})});
 const body=await r.json().catch(()=>({}));
 if(!r.ok)return {ok:false,text:'',error:body?.error?.message||`LiteLLM returned HTTP ${r.status}.`};
 const text=String(body?.choices?.[0]?.message?.content||'').trim();
 const routedModel=r.headers?.get?.('x-litellm-model-name')||body?.model||'';
 return text?{ok:true,text,error:null,routedModel}:{ok:false,text:'',error:'LiteLLM returned no answer.',routedModel};
}

function readCalls(file=callsFile()){
 try{return fs.readFileSync(file,'utf8').split('\n').filter(Boolean).map(l=>{try{return JSON.parse(l);}catch{return null;}}).filter(Boolean);}catch{return [];}
}

/** Token, cost and per-model call totals for one task's calls. */
function summarize(calls){
 const out={usage:{input:0,output:0,cacheRead:0,cacheWrite:0},costUsd:0,calls:{}};
 for(const c of calls){
  out.usage.input+=c.input||0;out.usage.output+=c.output||0;out.usage.cacheRead+=c.cached||0;
  out.costUsd+=Number(c.costUsd)||0;
  out.calls[c.model]=(out.calls[c.model]||0)+1;
 }
 return out;
}

/** Calls per model across the ledger: how much of the work each model did. */
function callReport(calls=readCalls(),{since}={}){
 const rows={};
 for(const c of calls){
  if(since&&c.ts<since)continue;
  const r=rows[c.model]||(rows[c.model]={model:c.model,calls:0,input:0,output:0,cached:0,costUsd:0});
  r.calls++;r.input+=c.input||0;r.output+=c.output||0;r.cached+=c.cached||0;r.costUsd+=Number(c.costUsd)||0;
 }
 const list=Object.values(rows).sort((a,b)=>b.calls-a.calls);
 const total=list.reduce((n,r)=>n+r.calls,0);
 return list.map(r=>({...r,share:total?r.calls/total:0}));
}

/** Creates a Python virtualenv under ~/.local/share/robos/litellm and installs litellm[proxy]. */
function install({onLine=()=>{},spawnFn=spawn,python='python3'}={}){
 const dir=venvDir();
 const run=(bin,args)=>new Promise((resolve,reject)=>{
  onLine(`$ ${bin} ${args.join(' ')}`);
  const child=spawnFn(bin,args,{stdio:['ignore','pipe','pipe']});
  const pass=d=>String(d).split('\n').filter(Boolean).forEach(onLine);
  child.stdout?.on('data',pass);child.stderr?.on('data',pass);
  child.on('error',reject);
  child.on('close',code=>code===0?resolve():reject(Error(`${path.basename(bin)} exited with code ${code}.`)));
 });
 return (async()=>{
  if(!isFile(path.join(dir,'bin','python')))await run(python,['-m','venv',dir]);
  await run(path.join(dir,'bin','python'),['-m','pip','install','--upgrade','litellm[proxy]']);
  const bin=path.join(dir,'bin','litellm');
  if(!isFile(bin))throw Error('pip finished, but the litellm command is missing.');
  return {ok:true,bin};
 })();
}

module.exports={ALIASES,DEFAULT_PORT,DEFAULT_TIERS,CLASSIFIERS,classifierConfig,findBinary,defaultModels,status,buildConfig,ensureProxy,stop,claudeEnv,complete,readCalls,summarize,callReport,install,callsFile,stateDir,venvDir};
