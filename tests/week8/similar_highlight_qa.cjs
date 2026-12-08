// Independent public Web QA; only synthetic query URLs are sent to the API.
const { chromium } = require('../week7/node_modules/playwright');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const web = 'https://phishguardvn-demo.vercel.app';
const api = 'https://phishguardvn-api.onrender.com';
const args = Object.fromEntries(process.argv.slice(2).map(value => {
  const i = value.indexOf('='); return [value.slice(0, i), value.slice(i + 1)];
}));
if (!args['--output'] || !args['--screenshot']) throw Error('Provide --output and --screenshot');
const expectedJs = args['--expected-js'] || '4111fb99345bb3e26b8a3e9eb96ac812453301afd31b7c330896675a11ff0663';
const sourceSha = args['--source-sha'] || '68d174aca4bb2f4c6515a72cbc4fd9a112a4e206';
if (!/^[a-f0-9]{64}$/i.test(expectedJs) || !/^[a-f0-9]{40}$/i.test(sourceSha)) throw Error('Expected JS must be a SHA-256 and source must be a full Git SHA');
const report = {started_at_utc:new Date().toISOString(), web, api, source_revision_handoff:sourceSha, expected_js_sha256:expectedJs, source_verification:'expected hash supplied to runner; no independent deployment-to-source attestation', scope:'production Web, real API, synthetic query; duplicate response injected only in browser', checks:[]};
let browser;
async function check(name, fn) {
  try { await fn(); report.checks.push({name,status:'pass'}); console.log('PASS '+name); }
  catch (e) {report.checks.push({name,status:'fail',error:e.message});process.exitCode=1;console.error('FAIL '+name+': '+e.message);}
}
async function present(page, value) {
  for (let i=0; i<100; i++) {
    const tree=await page.locator('body').ariaSnapshot();
    if (tree.includes(value)) return tree;
    await page.waitForTimeout(200);
  }
  throw Error('Missing UI text: '+value);
}
(async()=>{try{
 await check('Public main.dart.js matches expected SHA-256',async()=>{const response=await fetch(web+'/main.dart.js');assert.equal(response.status,200);report.js_sha256=crypto.createHash('sha256').update(Buffer.from(await response.arrayBuffer())).digest('hex');assert.equal(report.js_sha256,expectedJs);});
 browser=await chromium.launch({headless:true});report.browser=browser.version();
 const context=await browser.newContext({viewport:{width:1440,height:1000}});
 const forbidden=[]; await context.route('**/*',route=>{const u=new URL(route.request().url());if(['data:','blob:','about:'].includes(u.protocol)||[web,api].includes(u.origin))return route.continue();forbidden.push(u.origin);return route.abort();});
 const page=await context.newPage();page.setDefaultTimeout(30000);const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.goto(web,{waitUntil:'domcontentloaded'});await page.getByRole('button',{name:'Kiểm tra URL',exact:true}).first().waitFor();
 const input=page.getByRole('textbox',{name:/URL cần kiểm tra/}).first();await input.click();await page.locator('input:focus, textarea:focus').first().fill('https://my.exness.example.org/');await page.keyboard.press('Tab');
 async function search(){const pending=page.waitForResponse(r=>r.url()===api+'/similar-cases'&&r.request().method()==='POST');const button=page.getByRole('button',{name:'Tìm ca phishing tương tự',exact:true}).first();await button.scrollIntoViewIfNeeded();await button.click();return await pending;}
 let raw;
 await check('Real API fewer-than-five cases, visible text/source and API offset substrings',async()=>{
   const response=await search();assert.equal(response.status(),200);raw=await response.json();assert.equal(raw.status,'ok');assert(raw.cases.length>0&&raw.cases.length<5);
   const items=[];for(const c of raw.cases){const chars=[...c.display_url];const pieces=c.highlights.map(h=>chars.slice(h.start,h.end).join(''));assert(pieces.length>0&&pieces.every(Boolean));await present(page,c.display_url);await present(page,'Nguồn: '+c.source);assert.equal(await page.getByRole('link',{name:c.display_url,exact:true}).count(),0);items.push({display_url:c.display_url,source:c.source,highlights:c.highlights,expected_highlight_text:pieces});}report.api_cases=items;
   await page.mouse.move(1100,750);await page.mouse.wheel(0,400);await page.waitForTimeout(300);
   await page.screenshot({path:path.resolve(args['--screenshot']),fullPage:true});
 });
 await check('Duplicate case injected in API response is rendered once',async()=>{
   assert(raw&&raw.cases.length>0,'Requires successful real API lookup');
   const duplicate={...structuredClone(raw.cases[0]),case_id:'qa-duplicate-url'};
   const sentinel={...structuredClone(raw.cases[0]),case_id:'qa-sentinel',display_url:'hxxps://qa-highlight[.]example',source:'qa_fixture',highlights:[{start:8,end:20}]};
   const fixture={...raw,cases:[...raw.cases,duplicate,sentinel]};
   const intercept=route=>route.fulfill({status:200,headers:{'Access-Control-Allow-Origin':web},json:fixture});
   await page.route(api+'/similar-cases',intercept);try{const response=await search();assert.equal(response.status(),200);await present(page,sentinel.display_url);const tree=await page.locator('body').ariaSnapshot();for(const c of raw.cases)assert.equal(tree.split(c.display_url).length-1,1,`duplicate ${c.case_id}`);assert.equal(tree.split(sentinel.display_url).length-1,1);}finally{await page.unroute(api+'/similar-cases',intercept);}
 });
 await check('No JavaScript errors or visits to inspected website',async()=>{assert.deepEqual(errors,[]);assert.deepEqual(forbidden,[]);});
 }catch(e){report.fatal=String(e.stack||e);process.exitCode=1;console.error(report.fatal);}finally{if(browser)await browser.close();report.passed=report.checks.filter(c=>c.status==='pass').length;report.failed=report.checks.filter(c=>c.status==='fail').length;report.status=process.exitCode?'fail':'pass';const out=path.resolve(args['--output']);fs.mkdirSync(path.dirname(out),{recursive:true});fs.writeFileSync(out,JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify({status:report.status,passed:report.passed,failed:report.failed}));}})();
