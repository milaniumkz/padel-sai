/* Run ONLY against a local isolated synthetic test database with test staff. */
const puppeteer=require('puppeteer');
const assert=require('node:assert/strict');
(async()=>{
 const browser=await puppeteer.launch({executablePath:process.env.CHROME_PATH,headless:true});
 try{
  const page=await browser.newPage();await page.setViewport({width:1200,height:900});let errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  const base='http://127.0.0.1:55464';
  await page.goto(base+'/admin/');
  async function login(user){
   await page.type('[name=username]',user);
   await page.type('[name=password]','test-passphrase-123');
   await page.click('#loginForm button');
   await page.waitForFunction(()=>!document.getElementById('workspace').hidden,{timeout:5000});
   await page.waitForFunction(()=>document.getElementById('panel').innerText.includes('Расписание'),{timeout:5000});
  }
  await login('admin');
  await page.evaluate(()=>[...document.querySelectorAll('#tabs button')].find(b=>b.innerText==='WhatsApp').click());
  await page.waitForFunction(()=>document.getElementById('panel').innerText.includes('disconnected'),{timeout:5000});
  await page.click('#logout');
  await page.waitForFunction(()=>!document.getElementById('login').hidden,{timeout:5000});
  await login('reception');
  assert.equal(await page.evaluate(()=>document.getElementById('tabs').innerText.includes('WhatsApp')),false);
  await page.goto(base+'/account/');
  assert.match(await page.$eval('body',x=>x.innerText),/удалени/i);
  assert.deepEqual(errors,[]);
  console.log('PASS: actual browser admin login, schedule, WhatsApp disconnected, logout, reception role, account-deletion page; zero JS page errors');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
