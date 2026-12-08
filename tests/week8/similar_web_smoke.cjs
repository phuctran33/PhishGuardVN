// Web + API thật trên localhost; corpus tổng hợp, không truy cập website đích.
const {chromium} = require('../week7/node_modules/playwright');
const {spawn, spawnSync} = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const args = Object.fromEntries(process.argv.slice(2).map(x => {const i=x.indexOf('='); return [x.slice(0,i),x.slice(i+1)];}));
const root = path.resolve(args['--handoff-root']);
const python = args['--python'];
const out = path.resolve(args['--output']);
const corpus = path.resolve(__dirname, 'fixtures/similar_cases_synthetic.json');
const api = 'http://127.0.0.1:18767', web = 'http://127.0.0.1:13007';
const delay = ms => new Promise(r=>setTimeout(r,ms));
const git=(...a)=>spawnSync('git',['-c',`safe.directory=${root.replaceAll('\\','/')}`,...a],{cwd:root,encoding:'utf8',windowsHide:true}).stdout.trim();
const report={status:'running',web_revision:git('rev-parse','HEAD'),backend_revision:git('rev-parse','MERGE_HEAD'),corpus:'tests/week8/fixtures/similar_cases_synthetic.json',checks:[],responses:{},page_errors:[],external_requests:[],prediction_mocking:false};
let backend,server,browser,page,log='';
async function stop(p){if(!p||p.exitCode!==null)return;const done=new Promise(r=>p.once('exit',r));p.kill();await Promise.race([done,delay(5000)]);if(p.exitCode===null){p.kill('SIGKILL');await done;}}
function startBackend(bad=false){
 const code='import os,uvicorn; from pathlib import Path; from phishguard_vn.api import create_app; uvicorn.run(create_app(similar_cases_path=Path(os.environ["QA_CASES"]),cors_origins=["http://127.0.0.1:13007"]),host="127.0.0.1",port=18767,log_level="warning",access_log=False)';
 const env={...process.env,PYTHONPATH:path.join(root,'src'),PYTHONIOENCODING:'utf-8',QA_CASES:bad?corpus+'.missing':corpus};
 backend=spawn(python,['-c',code],{cwd:root,env,windowsHide:true,stdio:['ignore','pipe','pipe']});backend.on('error',e=>log+=e.message);for(const s of [backend.stdout,backend.stderr])s.on('data',b=>log+=b.toString());
}
async function ready(){for(let i=0;i<120;i++){try{if((await fetch(api+'/health')).ok)return;}catch{}if(backend.exitCode!==null)throw Error('Backend exited: '+log.slice(-1000));await delay(250);}throw Error('Backend startup timeout: '+log.slice(-1000));}
async function text(t){await page.waitForFunction(v=>{const h=document.querySelector('flt-semantics-host');return h&&[h.textContent,...Array.from(h.querySelectorAll('[aria-label]'),e=>e.getAttribute('aria-label'))].join(' ').includes(v);},t);}
async function enter(value){const input=page.getByRole('textbox').first();await input.click();await page.keyboard.press(process.platform==='darwin'?'Meta+A':'Control+A');await page.keyboard.press('Backspace');await page.keyboard.insertText(value);await page.keyboard.press('Tab');await delay(200);assert.equal(await input.inputValue(),value);}
async function lookup(value){await enter(value);const p=page.waitForResponse(r=>r.url()===api+'/similar-cases'&&r.request().method()==='POST');await page.getByRole('button',{name:'Tìm ca phishing tương tự',exact:true}).click();const response=await p;return {status:response.status(),body:await response.json()};}
async function check(name,fn){try{await fn();report.checks.push({name,status:'passed'});console.log('PASS '+name);}catch(e){report.checks.push({name,status:'failed',error:e.message});process.exitCode=1;console.error('FAIL '+name+': '+e.message);}}
(async()=>{try{
 assert.equal(report.web_revision,'4ef609ee3a6842a57b7bf7f561cc4335074b27c0');assert.equal(report.backend_revision,'89adbc89eeed3a6b4e3b86e2ba663e4d58877347');
 startBackend();await ready();server=spawn(python,['-m','http.server','13007','--bind','127.0.0.1','--directory',path.join(root,'apps/web/build/web')],{windowsHide:true,stdio:'ignore'});
 for(let i=0;i<100;i++){try{if((await fetch(web)).ok)break;}catch{}await delay(200);}
 browser=await chromium.launch({executablePath:args['--chrome'],headless:true});report.browser=browser.version();const context=await browser.newContext({viewport:{width:1440,height:1000}});await context.route('**/*',route=>{const u=new URL(route.request().url());if(['data:','blob:','about:'].includes(u.protocol)||u.hostname==='127.0.0.1')return route.continue();report.external_requests.push(u.origin);return route.abort();});
 page=await context.newPage();page.on('pageerror',e=>report.page_errors.push(e.message));page.setDefaultTimeout(20000);await page.goto(web);await page.getByRole('textbox').first().waitFor();
 await check('two historical cases reflect API source and text',async()=>{const r=await lookup('customer-support-0.example.org');report.responses.found=r;assert.equal(r.status,200);assert.equal(r.body.status,'ok');assert.equal(r.body.cases.length,2);for(const c of r.body.cases){await text(c.display_url);await text(`Nguồn: ${c.source}`);assert.equal(await page.getByRole('link',{name:c.display_url,exact:true}).count(),0);assert(c.highlights.length>0);for(const h of c.highlights)assert(c.display_url.slice(h.start,h.end));}if(args['--screenshot'])await page.screenshot({path:path.resolve(args['--screenshot']),fullPage:true});});
 await check('empty case shown',async()=>{const r=await lookup('qzjxkvw.com');report.responses.empty=r;assert.deepEqual(r.body,{status:'empty',cases:[]});await text('Chưa tìm thấy ca lịch sử đủ tương tự.');});
 await check('invalid port displays input error',async()=>{const r=await lookup('http://example.org:99999');report.responses.invalid=r;assert.equal(r.status,422);await text('URL không hợp lệ để tra cứu ca tương tự.');});
 await check('missing corpus shows retryable error',async()=>{await stop(backend);startBackend(true);await ready();const r=await lookup('example.org');report.responses.unavailable=r;assert.equal(r.status,503);await text('Thử lại tra cứu');});
 assert.deepEqual(report.page_errors,[]);assert.deepEqual(report.external_requests,[]);
 }catch(e){report.error=e.stack||String(e);process.exitCode=1;console.error(report.error);}finally{await stop(backend);await stop(server);if(browser)await browser.close();report.passed=report.checks.filter(x=>x.status==='passed').length;report.failed=report.checks.filter(x=>x.status==='failed').length;report.status=process.exitCode?'failed':'passed';fs.mkdirSync(path.dirname(out),{recursive:true});fs.writeFileSync(out,JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify({status:report.status,passed:report.passed,failed:report.failed,output:out}));}})();
