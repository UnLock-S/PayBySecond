const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {createRequire} = require('node:module');
const root = path.resolve(__dirname, '../..');
const {chromium} = createRequire(path.join(root, '.local/qa/package.json'))('playwright');
const base = process.env.PBS_TEST_URL || 'http://127.0.0.1:7357';
const l = JSON.parse(fs.readFileSync(path.join(root, 'src/apps/pay_by_second/lib/l10n/app_zh.arb'), 'utf8'));
const legacy = {schemaVersion: 1, salary: '12345.67', start: '2024-01-01', mode: 'calendar', basis: 'annual', weekdays: [1,2,3,4,5], startMinute: 480, endMinute: 1020, lunch: true, refreshMs: 1000, digits: 4, overrides: {'2026-01-04': true}};
async function click(page, name) { await page.getByRole('button', {name, exact: true}).click(); }
async function reveal(page, role, name) {
  const item = page.getByRole(role, {name, exact:true});
  await page.mouse.move(180,450); await page.mouse.wheel(0,-4000); await page.waitForTimeout(200);
  for (let i=0;i<18;i++) {
    if (await item.count()) { const box=await item.boundingBox(); if(box && box.y>=60 && box.y+box.height<780) return item; }
    await page.mouse.wheel(0,240); await page.waitForTimeout(100);
  }
  throw new Error('Could not reveal '+name);
}
async function boot(page) {
  await page.goto(base);
  const semantics = page.locator('flt-semantics-placeholder');
  await semantics.waitFor({state:'attached',timeout:30000});
  await semantics.evaluate(e=>e.click());
  await page.getByRole('button',{name:l.settings,exact:true}).waitFor();
  await click(page,l.settings);
  await click(page,l.policyTitle+' '+l.policyPending);
}
async function profile(page) {
  return page.evaluate(() => localStorage.getItem('pay_by_second.profile.v2'));
}
(async () => {
  const browser = await chromium.launch({
    ...(process.env.PBS_BROWSER_EXECUTABLE
      ? {executablePath: process.env.PBS_BROWSER_EXECUTABLE}
      : {channel: process.env.PBS_BROWSER_CHANNEL || 'msedge'}),
    headless:true,
  });
  const requests=[], errors=[];
  let page;
  try {
    const context = await browser.newContext({viewport:{width:390,height:844},timezoneId:'America/Los_Angeles'});
    await context.addInitScript(data => {
      if(!localStorage.getItem('qa.seeded')) {
        localStorage.setItem('pay_by_second.profile.v1',JSON.stringify(JSON.stringify(data)));
        localStorage.setItem('qa.seeded','true');
      }
    },legacy);
    await context.route('https://raw.githubusercontent.com/UnLock-S/PayBySecond/main/config/policy/cn-*.json', route => {
      requests.push(route.request().url());
      return route.fulfill({status:503, body:'offline simulation', headers:{'Access-Control-Allow-Origin':'*'}});
    });
    page=await context.newPage();
    page.on('pageerror',e=>errors.push(e.message));
    await page.clock.setFixedTime(new Date('2026-12-31T15:59:59Z'));
    await boot(page);
    await page.getByRole('button',{name:'2026-12',exact:true}).waitFor();
    const before=await profile(page);
    assert.ok(before);
    assert.deepEqual(requests,[]);
    console.log('2026 calendar at 23:59:59 Beijing time');
    await (await reveal(page,'button',l.policyUpdate)).click();
    await click(page,l.confirmSave);
    await page.getByText(l.policyCacheFailed,{exact:true}).waitFor();
    assert.match(requests[0],/cn-2026\.json$/);
    assert.equal(await profile(page),before);
    await page.clock.setFixedTime(new Date('2026-12-31T16:00:00Z'));
    const candidateResponse=page.waitForResponse(r=>r.url().endsWith('/assets/policy/cn-2027.json') && r.ok());
    await boot(page);
    const candidate=await (await candidateResponse).json();
    assert.equal(candidate.payload.version,'cn-2027.arrangements.pending.1');
    assert.equal(candidate.payload.source.review,'pending');
    assert.equal(Object.keys(candidate.payload.days).length,34);
    await page.getByRole('button',{name:'2027-01',exact:true}).waitFor();
    console.log('2027 calendar at 00:00:00 Beijing time');
    await page.mouse.move(180,450); await page.mouse.wheel(0,1400);
    await page.getByText(l.policySource,{exact:true}).waitFor();
    assert.equal(await profile(page),before);
    assert.equal(requests.length,1,'year selection makes no automatic request');
    await (await reveal(page,'button',l.policyUpdate)).click();
    await click(page,l.confirmSave);
    await page.getByText(l.policyCacheFailed,{exact:true}).waitFor();
    assert.equal(requests.length,2);
    assert.match(requests[1],/cn-2027\.json$/);
    assert.equal(await profile(page),before);
    assert.deepEqual(errors,[]);
    console.log(JSON.stringify({status:'PASS',browser:await browser.version(),requests,checks:['2026/2027 China civil midnight on UTC-8 device','2027 bundled candidate','explicit year-specific refresh','offline failure retains profile','no implicit schedule changes'],errors},null,2));
  } catch(e) {
    if(page&&!page.isClosed()) console.error((await page.locator('body').innerText()).slice(-5000));
    throw e;
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
