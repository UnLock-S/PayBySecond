const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {createRequire} = require('node:module');
const root = path.resolve(__dirname, '../..');
const {chromium} = createRequire(path.join(root, '.local/qa/package.json'))('playwright');
const base = process.env.PBS_TEST_URL || 'http://127.0.0.1:7357';
const output = path.join(root, 'out/reports/simple-dashboard-browser');
fs.mkdirSync(output, {recursive:true});
const l = JSON.parse(fs.readFileSync(path.join(root, 'src/apps/pay_by_second/lib/l10n/app_zh.arb'), 'utf8'));
// Synthetic demo only; never read the user's profile for screenshots.
const legacy = {schemaVersion:1, salary:'12345.67', start:'2024-01-01', mode:'calendar', basis:'annual', weekdays:[1,2,3,4,5], startMinute:480, endMinute:1020, lunch:true, refreshMs:1000, digits:4, overrides:{}};

async function boot(page) {
  await page.goto(base);
  const semantics = page.locator('flt-semantics-placeholder');
  await semantics.waitFor({state:'attached',timeout:30000});
  await semantics.evaluate(e=>e.click());
  await page.getByRole('button',{name:l.settings,exact:true}).waitFor();
}
async function profile(page) { return page.evaluate(()=>localStorage.getItem('pay_by_second.profile.v2')); }
async function shot(page, name) {
  await page.mouse.move(195,400);
  await page.waitForTimeout(600);
  await page.screenshot({path:path.join(output,name+'.png')});
}
async function wheel(page, delta) {
  await page.mouse.move(195,400);
  await page.mouse.wheel(0,delta);
  await page.waitForTimeout(500);
}
(async()=>{
  const browser=await chromium.launch({
    ...(process.env.PBS_BROWSER_EXECUTABLE ? {executablePath:process.env.PBS_BROWSER_EXECUTABLE} : {channel:process.env.PBS_BROWSER_CHANNEL||'msedge'}),
    headless:true,
  });
  const errors=[];
  let page;
  try {
    const context=await browser.newContext({viewport:{width:390,height:844},deviceScaleFactor:2});
    await context.addInitScript(data=>{
      if(!localStorage.getItem('qa.seeded')) {
        localStorage.setItem('pay_by_second.profile.v1',JSON.stringify(JSON.stringify(data)));
        localStorage.setItem('qa.seeded','true');
      }
    },legacy);
    page=await context.newPage();
    page.on('pageerror',e=>errors.push(e.message));
    await page.clock.setFixedTime(new Date('2026-12-24T03:00:00Z'));
    await boot(page);
    await page.getByText(l.headline,{exact:true}).waitFor();
    const original=await profile(page);
    assert.ok(original);
    await shot(page,'full');

    await page.getByText(l.dashboardSimple,{exact:true}).click();
    await page.getByText(l.dashboardFull,{exact:true}).waitFor();
    await page.mouse.move(195,400);
    assert.match(await page.locator('body').ariaSnapshot(), /模拟累计.*CN¥/);
    assert.equal(await page.getByText(l.headline,{exact:true}).count(),0);
    assert.equal(await profile(page),original);
    await shot(page,'simple-income');

    await wheel(page,580);
    assert.match(await page.locator('body').ariaSnapshot(), /每秒 CN¥/);
    await shot(page,'simple-rate');
    await page.getByRole('button',{name:new RegExp(l.hideAmount)}).click();
    await page.mouse.move(195,400); await page.waitForTimeout(500);
    assert.match(await page.locator('body').ariaSnapshot(), /每秒 ••••••/);
    await page.getByRole('button',{name:new RegExp(l.showAmount)}).click();
    await page.mouse.move(195,400); await page.waitForTimeout(500);
    assert.match(await page.locator('body').ariaSnapshot(), /每秒 CN¥/);

    await wheel(page,580);
    assert.match(await page.locator('body').ariaSnapshot(), /累计加班.*00:00:00/);
    await page.getByRole('button',{name:l.otStart,exact:true}).waitFor();
    await shot(page,'simple-overtime');
    await wheel(page,-580);
    assert.match(await page.locator('body').ariaSnapshot(), /每秒 CN¥/);

    await page.getByText(l.dashboardFull,{exact:true}).click();
    await page.getByText(l.headline,{exact:true}).waitFor();
    await page.getByText(l.dashboardSimple,{exact:true}).click();
    await page.getByText(l.dashboardFull,{exact:true}).waitFor();
    await boot(page);
    await page.getByText(l.dashboardFull,{exact:true}).waitFor();
    assert.equal(await page.getByText(l.headline,{exact:true}).count(),0);
    assert.equal(await profile(page),original);
    assert.deepEqual(errors,[]);
    const report={status:'PASS',browser:await browser.version(),checks:['full default','simple income single panel','mouse wheel snap to rate and overtime','global privacy','switch back and persistence on reload','financial profile unchanged'],errors};
    fs.writeFileSync(path.join(output,'result.json'),JSON.stringify(report,null,2));
    console.log(JSON.stringify(report,null,2));
  } catch(error) {
    if(page&&!page.isClosed()) {
      await shot(page,'failure');
      console.error((await page.locator('body').innerText()).slice(-5000));
    }
    throw error;
  } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
