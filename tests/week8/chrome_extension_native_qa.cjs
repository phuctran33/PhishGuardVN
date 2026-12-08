// Native Windows Chrome checks; opens an isolated visible Chromium profile.
const {chromium,request}=require('../week7/node_modules/playwright');
const {execFileSync}=require('child_process');
const {pathToFileURL}=require('url');
const assert=require('assert/strict');
const fs=require('fs');
const path=require('path');
const http=require('http');
const os=require('os');
const opts=Object.fromEntries(process.argv.slice(2).map(value=>{const i=value.indexOf('=');return [value.slice(0,i),value.slice(i+1)];}));
if (!opts['--handoff-root'] || !opts['--output']) throw Error('Specify --handoff-root and --output');
if (process.platform!=='win32') throw Error('Native UI Automation checks require Windows.');
const qa=path.resolve(__dirname,'../..');
const root=path.resolve(opts['--handoff-root']);
const extension=path.join(root,'apps/extension');
const profile=fs.mkdtempSync(path.join(os.tmpdir(),'pgvn-native-extension-'));
const out=path.resolve(opts['--output']);
const report={started_at_utc:new Date().toISOString(), revision:'399fd55d907904541df889b95dde357fdff978ae',scope:'Original extension, headed Chromium, native Windows UI Automation for prompt/menu; localhost outage and public API. Synthetic URL inputs.', checks:[]};
function uia(mode) {return execFileSync('powershell.exe',['-NoProfile','-ExecutionPolicy','Bypass','-File',path.join(__dirname,'native_extension_uia.ps1'),'-Mode',mode],{encoding:'utf8',timeout:15000}).trim();}
async function check(name,fn) {try{const details=await fn(); report.checks.push({name,status:'pass',details});console.log('PASS '+name);}catch(e){report.checks.push({name,status:'fail',error:String(e.stack||e)});process.exitCode=1;console.error('FAIL '+name+': '+e.message);}}
async function main(){
 let context,localServer;
 try {
  const sha=execFileSync('git',['-c','safe.directory='+root.replaceAll('\\','/'),'-C',root,'rev-parse','HEAD'],{encoding:'utf8'}).trim();assert.equal(sha,report.revision);
  report.browser=execFileSync(chromium.executablePath(),['--version'],{encoding:'utf8'}).trim();
  context=await chromium.launchPersistentContext(profile,{channel:'chromium',headless:false,args:['--disable-extensions-except='+extension,'--load-extension='+extension]});
  const worker=context.serviceWorkers()[0]||await context.waitForEvent('serviceworker',{timeout:20000});
  const origin=worker.url().split('/').slice(0,3).join('/');
  const page=await context.newPage();
  await page.goto(pathToFileURL(path.join(qa,'tests/week8/fixtures/extension_context_links.html')).href);
  await page.evaluate(()=>document.title='PGVN Native Extension QA');
  await page.bringToFront();
  const options=await context.newPage();await options.goto(origin+'/options.html');await options.evaluate(()=>document.title='PGVN Native Extension QA');await options.bringToFront();await page.evaluate(()=>document.title='PGVN extension fixture');
  await check('Native HTTPS permission prompt approves only the API host',async()=>{
   await options.locator('#backend').fill('https://phishguardvn-api.onrender.com');await options.locator('#save').click();uia('allow');await options.getByText('Đã lưu địa chỉ backend.').waitFor({timeout:15000});
   const state=await worker.evaluate(async()=>({storage:await chrome.storage.local.get(null),permissions:await chrome.permissions.getAll()}));assert.equal(state.storage.backend,'https://phishguardvn-api.onrender.com');assert(state.permissions.origins.includes('https://phishguardvn-api.onrender.com/*'));return state;
  });
  await options.evaluate(()=>document.title='PGVN extension options');await page.evaluate(()=>document.title='PGVN Native Extension QA');await page.bringToFront();
  async function select(selector){await page.bringToFront();await page.locator(selector).click({button:'right'});let next=context.waitForEvent('page',{timeout:20000});uia('invoke');let result=await next;await result.waitForLoadState();return result;}
  const api=await request.newContext({baseURL:'https://phishguardvn-api.onrender.com',timeout:60000});
  for(const [selector,label] of [['#benign','benign example'],['#phishing','phishing example']]){
   await check('Native menu result matches /predict: '+label,async()=>{
    const raw=await page.locator(selector).getAttribute('href');const response=await api.post('/predict',{data:{url:raw}});assert.equal(response.status(),200);const prediction=await response.json();
    const result=await select(selector);await result.locator('#details').waitFor({state:'visible',timeout:90000});
    const got={hostname:await result.locator('#hostname').textContent(),label:await result.locator('#label').textContent(),model:await result.locator('#model').textContent(),score:Number(await result.locator('#score').textContent()),threshold:Number(await result.locator('#threshold').textContent())};
    assert.equal(got.hostname,'Hostname: '+new URL(raw).hostname);assert.equal(got.label,prediction.label);assert.equal(got.model,prediction.model);assert.equal(got.score,prediction.score);assert.equal(got.threshold,prediction.threshold);await result.close();return {input:raw,actual:got};
   });
  }
  await check('Native menu reports API-rejected URL',async()=>{
   const raw=await page.locator('#invalid').getAttribute('href');const response=await api.post('/predict',{data:{url:raw}});assert.equal(response.status(),422);const result=await select('#invalid');await result.getByText('Chưa kiểm tra được đường dẫn').waitFor({timeout:30000});const note=await result.locator('#note').textContent();assert.match(note,/từ chối URL/);await result.close();return {input:raw,http_status:response.status(),note};
  });
  await api.dispose();
  await check('Native menu reports a stopped local backend',async()=>{
   localServer=http.createServer((req,res)=>{res.writeHead(200);res.end('{}');});await new Promise(r=>localServer.listen(0,'127.0.0.1',r));const port=localServer.address().port;await new Promise(r=>localServer.close(r));localServer=null;
   await options.bringToFront();await options.locator('#backend').fill('http://127.0.0.1:'+port);await options.locator('#save').click();await options.getByText('Đã lưu địa chỉ backend.').waitFor();
   const result=await select('#benign');await result.getByText('Chưa kiểm tra được đường dẫn').waitFor({timeout:30000});const note=await result.locator('#note').textContent();assert.match(note,/Không kết nối được backend/);assert(await result.locator('#retry').isVisible());await result.close();return {backend:'127.0.0.1 dynamically allocated then stopped',note,retry_visible:true};
  });
  await check('Native context menu is absent for plain text',async()=>{
   await page.bringToFront();await page.locator('#plain').click({button:'right'});await page.waitForTimeout(500);const items=JSON.parse(uia('list'));assert(!items.includes('Kiểm tra bằng PhishGuardVN'));return {plain_text_menu_absent:true,native_menu_items:items};
  });
 }catch(e){report.fatal=String(e.stack||e);process.exitCode=1;console.error(report.fatal);}finally{
  if(localServer)await new Promise(r=>localServer.close(r));if(context)await context.close();
  report.passed=report.checks.filter(c=>c.status==='pass').length;report.failed=report.checks.filter(c=>c.status==='fail').length;report.status=process.exitCode?'failed':'passed';fs.mkdirSync(path.dirname(out),{recursive:true});fs.writeFileSync(out,JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify({status:report.status,passed:report.passed,failed:report.failed,out,profile}));
 }
}
main();
