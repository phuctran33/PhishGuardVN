// QA-only unpacked extension copy: selected-link callback is instrumented.
// The local proxy forwards requests to the public API; native menu is NOT tested.
const { chromium } = require('../week7/node_modules/playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const api = 'https://phishguardvn-api.onrender.com';
const opts = Object.fromEntries(process.argv.slice(2).map(v=>{const i=v.indexOf('=');return [v.slice(0,i),v.slice(i+1)];}));
if (!opts['--handoff-root'] || !opts['--output']) throw Error('Provide --handoff-root and --output');
const source = path.resolve(opts['--handoff-root'],'apps/extension');
const temp = fs.mkdtempSync(path.join(os.tmpdir(),'pgvn-w9-ext-'));
function removeTemp(){const root=fs.realpathSync(os.tmpdir());const target=fs.realpathSync(temp);const relative=path.relative(root,target);assert(relative&&!relative.startsWith('..'+path.sep)&&!path.isAbsolute(relative));assert(path.basename(target).startsWith('pgvn-w9-ext-'));fs.rmSync(target,{recursive:true,force:true});}
const extension = path.join(temp,'extension');
const result = {started_at_utc:new Date().toISOString(), source_revision:'3bce3726bc800b840713d543beb6b7824d77e7c4', scope:'unpacked extension, instrumented selected-link callback, local forwarding proxy, real API; native context menu not tested', checks:[]};
let context, server;
async function check(name,fn){try{await fn();result.checks.push({name,status:'pass'});console.log('PASS '+name);}catch(e){result.checks.push({name,status:'fail',error:e.message});process.exitCode=1;console.error('FAIL '+name+': '+e.message);}}
(async()=>{try{
 fs.cpSync(source,extension,{recursive:true});const manifestPath=path.join(extension,'manifest.json');const manifest=JSON.parse(fs.readFileSync(manifestPath,'utf8'));manifest.background.service_worker='qa-entry.mjs';fs.writeFileSync(manifestPath,JSON.stringify(manifest));
 fs.writeFileSync(path.join(extension,'qa-entry.mjs'),"import './qa-capture.mjs';\nimport './background.mjs';\n");
 fs.writeFileSync(path.join(extension,'qa-capture.mjs'),"const event=chrome.contextMenus.onClicked;const add=event.addListener.bind(event);event.addListener=fn=>{add(fn);globalThis.qaSelect=url=>fn({linkUrl:url,menuItemId:'phishguard-check-link'});};\n");
 server=http.createServer(async(req,res)=>{try{let chunks=[];for await(const b of req)chunks.push(b);const options={method:req.method,headers:{'Content-Type':'application/json'}};if(chunks.length)options.body=Buffer.concat(chunks);const upstream=await fetch(api+req.url,options);res.writeHead(upstream.status,{'Content-Type':upstream.headers.get('content-type')||'application/json','Cache-Control':'no-store'});res.end(Buffer.from(await upstream.arrayBuffer()));}catch(e){res.writeHead(502);res.end();}});
 await new Promise((resolve,reject)=>server.listen(0,'127.0.0.1',resolve).once('error',reject));const local='http://127.0.0.1:'+server.address().port;
 context=await chromium.launchPersistentContext(path.join(temp,'profile'),{channel:'chromium',headless:true,args:['--disable-extensions-except='+extension,'--load-extension='+extension]});
 const worker=context.serviceWorkers()[0]||await context.waitForEvent('serviceworker',{timeout:20000});const origin=worker.url().split('/').slice(0,3).join('/');result.browser=context.browser()?.version()||'Chromium';
 await check('Unpacked MV3 worker and link-only menu declaration',async()=>{const m=await worker.evaluate(()=>chrome.runtime.getManifest());assert.equal(m.manifest_version,3);const b=fs.readFileSync(path.join(source,'background.mjs'),'utf8');assert.match(b,/contexts:\s*\[\s*['\"]link['\"]\s*\]/);});
 await worker.evaluate(value=>chrome.storage.local.set({backend:value}),local);
 async function select(url){const pending=context.waitForEvent('page',{timeout:15000});await worker.evaluate(value=>globalThis.qaSelect(value),url);const page=await pending;await page.waitForURL(origin+'/result.html',{timeout:10000});return page;}
 for(const [name,url,expected] of [['benign','https://www.vietcombank.com.vn/','benign'],['phishing','https://vietcombank-verify.example.net/login/secure?mode=demo','phishing']]){
  await check('Extension '+name+' matches real API through local proxy',async()=>{const page=await select(url);try{await page.locator('#label').waitFor({state:'visible',timeout:30000});const response=await fetch(api+'/predict',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({url})});assert.equal(response.status,200);const data=await response.json();assert.equal(data.label,expected);assert.equal(await page.locator('#label').textContent(),data.label);assert.equal(await page.locator('#model').textContent(),data.model);assert.equal(Number(await page.locator('#score').textContent()),data.score);assert.equal(Number(await page.locator('#threshold').textContent()),data.threshold);assert.equal(await page.locator('#hostname').textContent(),'Hostname: '+new URL(url).hostname);}finally{await page.close();}});
 }
 await check('Extension shows real API rejection for invalid URL',async()=>{const url='https://no-domain.invalid/';const response=await fetch(api+'/predict',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({url})});assert.equal(response.status,422);const page=await select(url);try{await page.getByText('Máy chủ từ chối URL. Kiểm tra tên miền và cổng.').waitFor({timeout:30000});assert.equal(await page.locator('#label').isVisible(),false);}finally{await page.close();}});
 await check('Local proxy outage shows error and retry reaches real API',async()=>{const port=server.address().port;server.closeIdleConnections?.();await new Promise(r=>server.close(r));const page=await select('https://www.vietcombank.com.vn/');try{await page.getByText('Không kết nối được backend. Kiểm tra cấu hình hoặc thử lại.').waitFor({timeout:30000});await new Promise((resolve,reject)=>server.listen(port,'127.0.0.1',resolve).once('error',reject));await page.locator('#retry').click();await page.locator('#label').waitFor({state:'visible',timeout:30000});assert.equal(await page.locator('#label').textContent(),'benign');}finally{await page.close();}});
 }catch(e){result.fatal=String(e.stack||e);process.exitCode=1;console.error(result.fatal);}finally{if(context)await context.close();if(server)await new Promise(r=>server.close(r));removeTemp();result.passed=result.checks.filter(x=>x.status==='pass').length;result.failed=result.checks.filter(x=>x.status==='fail').length;result.status=process.exitCode?'fail':'pass';fs.mkdirSync(path.dirname(path.resolve(opts['--output'])),{recursive:true});fs.writeFileSync(path.resolve(opts['--output']),JSON.stringify(result,null,2)+'\n');console.log(JSON.stringify({status:result.status,passed:result.passed,failed:result.failed}));}})();
