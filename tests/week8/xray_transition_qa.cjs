// Diagnose real Flutter Web tab timing without modifying product code or responses.
const {chromium}=require('../week7/node_modules/playwright');
const fs=require('node:fs');
const path=require('node:path');
const crypto=require('node:crypto');
const assert=require('node:assert/strict');
const opts=Object.fromEntries(process.argv.slice(2).map(v=>{const i=v.indexOf('=');return[v.slice(0,i),v.slice(i+1)];}));
if(!opts['--output'])throw Error('Provide --output');
const mode=opts['--mode']||'legacy';assert(['legacy','synced'].includes(mode));
const rounds=Number(opts['--iterations']||12);assert(Number.isInteger(rounds)&&rounds>0&&rounds<=30);
const web='https://phishguardvn-demo.vercel.app',api='https://phishguardvn-api.onrender.com';
const expected='6b8800aab580804a589d5d909275b03ac2bc98e82128d46e709612142db98562';
const report={started_at_utc:new Date().toISOString(),mode,rounds,checks:[],requests:[],page_errors:[]};
let browser;
async function text(page,value,ms=18000){const stop=Date.now()+ms;while(Date.now()<stop){if((await page.locator('body').ariaSnapshot()).includes(value))return true;await page.waitForTimeout(100);}return false;}
async function enter(page,value){await page.getByRole('textbox',{name:/URL cần kiểm tra/}).first().click();await page.waitForTimeout(200);const edit=page.locator('input:focus, textarea:focus').first();await edit.fill(value);await page.keyboard.press('Tab');return value;}
(async()=>{try{
 const js=await fetch(web+'/main.dart.js');report.js_sha256=crypto.createHash('sha256').update(Buffer.from(await js.arrayBuffer())).digest('hex');assert.equal(report.js_sha256,expected);
 if(opts['--warmup']==='true'){report.preflight=[];for(const url of ['https://napas.com.vn/','https://example.com/one']){const start=Date.now();const r=await fetch(api+'/inspect/v3',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({url}),signal:AbortSignal.timeout(60000)});const body=await r.json();report.preflight.push({url,status:r.status,elapsed_ms:Date.now()-start,domain:body.anatomy?.registrable_domain});assert.equal(r.status,200);}}
 browser=await chromium.launch({headless:true});report.browser=browser.version();const context=await browser.newContext({viewport:{width:1440,height:960}});
 await context.route('**/*',r=>{const u=new URL(r.request().url());return ['data:','blob:','about:'].includes(u.protocol)||[web,api].includes(u.origin)?r.continue():r.abort();});
 const page=await context.newPage();page.setDefaultTimeout(25000);page.on('pageerror',e=>report.page_errors.push(e.message));
 page.on('request',r=>{if(r.method()==='POST'&&r.url().includes('/inspect'))report.requests.push({event:'request',at:Date.now(),body:r.postDataJSON()});});
 page.on('requestfailed',r=>{if(r.method()==='POST'&&r.url().includes('/inspect'))report.requests.push({event:'requestfailed',at:Date.now(),body:r.postDataJSON(),error:r.failure(),timing:r.timing()});});
 page.on('response',async r=>{if(r.request().method()==='POST'&&r.url().includes('/inspect')){let body;try{body=await r.json();}catch{}report.requests.push({event:'response',at:Date.now(),request:r.request().postDataJSON(),status:r.status(),anatomy:body?.anatomy});}});
 await page.goto(web,{waitUntil:'domcontentloaded'});await page.getByRole('button',{name:'Kiểm tra URL',exact:true}).first().waitFor();
 for(let i=0;i<rounds;i++){
  for(const [url,domain] of [['https://napas.com.vn/','napas.com.vn'],['https://example.com/one','example.com']]){
   await enter(page,url);let pending;
   if(mode==='synced')pending=page.waitForResponse(r=>r.url()===api+'/inspect/v3'&&r.request().method()==='POST'&&r.request().postDataJSON()?.url===url);
   await page.getByRole('button',{name:'Brand Detector & URL X-Ray',exact:true}).first().click();
   const tab=page.getByRole('tab',{name:'URL X-Ray',exact:true});const tabCountAtOpen=await tab.count();
   if(mode==='synced'){const r=await pending;assert.equal(r.status(),200);await tab.waitFor({state:'visible'});await tab.click();await page.waitForFunction(()=>!!document.querySelector('[role=tab][aria-selected=true]'));}
   else if(tabCountAtOpen)await tab.click();
   const passed=await text(page,'Domain đăng ký thực tế: '+domain);
   const state={round:i+1,url,tab_count_at_open:tabCountAtOpen,passed,selected_tabs:await page.getByRole('tab').evaluateAll(xs=>xs.map(x=>({name:x.textContent,selected:x.getAttribute('aria-selected')})))};
   if(!passed){state.accessibility=await page.locator('body').ariaSnapshot();report.checks.push(state);console.log(JSON.stringify({failed:state.url,tab_count_at_open:tabCountAtOpen,mode}));process.exitCode=1;break;}
   report.checks.push(state);console.log('PASS '+mode+' '+(i+1)+' '+domain);
  }
  if(process.exitCode)break;
 }
}catch(e){report.fatal=String(e.stack||e);process.exitCode=1;console.error(report.fatal);}finally{
 if(browser)await browser.close();report.passed=report.checks.filter(x=>x.passed).length;report.failed=report.checks.filter(x=>!x.passed).length;report.status=process.exitCode?'failed':'passed';const out=path.resolve(opts['--output']);fs.mkdirSync(path.dirname(out),{recursive:true});fs.writeFileSync(out,JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify({status:report.status,passed:report.passed,failed:report.failed,out}));
}})();
