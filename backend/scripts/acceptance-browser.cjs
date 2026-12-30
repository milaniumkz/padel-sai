/* Real browser acceptance against explicitly isolated localhost test API+DB.
   Never run against production. Synthetic phone/credentials, no WhatsApp/FCM sends. */
const assert=require('node:assert/strict'),puppeteer=require('puppeteer'),{Pool}=require('pg'),{createHash}=require('node:crypto');
const base='http://127.0.0.1:55464',phone='+7700'+String(Date.now()).slice(-7),bearer=require('node:crypto').randomBytes(32).toString('base64url');
if(!process.env.DATABASE_URL?.includes('padel_sai_test'))throw Error('Dedicated padel_sai_test required');
const db=new Pool({connectionString:process.env.DATABASE_URL});
const hash=s=>createHash('sha256').update(s).digest('hex');
(async()=>{
 const client=(await db.query("INSERT INTO clients(phone,name,consents_at) VALUES($1,'Synthetic Browser QA',now()) ON CONFLICT(phone) DO UPDATE SET name=excluded.name RETURNING id",[phone])).rows[0].id;
 await db.query("INSERT INTO sessions(token_hash,client_id,expires_at,revocation_hash) VALUES($1,$2,now()+interval '1 hour',$3) ON CONFLICT(token_hash) DO UPDATE SET expires_at=excluded.expires_at,revoked_at=NULL",[hash(bearer),client,hash(hash('padel-sai-logout-v1:'+hash(bearer)))]);
 const plan=(await db.query("INSERT INTO plans(name,days,limit_type,allowance) VALUES('Synthetic Browser minutes',30,'minutes',120) ON CONFLICT(name) DO UPDATE SET active=true RETURNING id")).rows[0].id;
 await db.query("INSERT INTO memberships(client_id,plan_id,plan_name,valid_from,valid_until,limit_type,allowance,remaining) VALUES($1,$2,'Synthetic Browser minutes',now(),now()+interval '30 days','minutes',120,120)",[client,plan]);
 const qrRes=await fetch(base+'/api/v1/me/qr',{method:'POST',headers:{Authorization:'Bearer '+bearer,'Content-Type':'application/json'},body:'{}'});assert.equal(qrRes.status,201);const qr=(await qrRes.json()).qr;
 const browser=await puppeteer.launch({executablePath:process.env.CHROME_PATH,headless:true});
 try{
 const page=await browser.newPage();let errors=[];page.on('pageerror',e=>errors.push(e.message));await page.setViewport({width:1200,height:900});
 await page.goto(base+'/admin/');
 async function button(text,scope='body'){await page.evaluate(({text,scope})=>{const b=[...document.querySelectorAll(scope+' button')].find(x=>x.innerText.trim()===text);if(!b)throw Error('Button not found: '+text);b.click()},{text,scope});}
 async function waitText(text){await page.waitForFunction(t=>document.body.innerText.includes(t),{timeout:8000},text);}
 async function login(user){await page.type('[name=username]',user);await page.type('[name=password]','test-passphrase-123');await page.click('#loginForm button');await page.waitForFunction(()=>!document.getElementById('workspace').hidden,{timeout:8000});await waitText('Расписание');}
 await login('admin');
 await page.click('#language');await waitText('Кесте');await button('Корттар','#tabs');await waitText('Жаңа корт');await page.click('#language');await waitText('Новый корт');
 await button('Корты','#tabs');await waitText('Acceptance court');
 await button('Правила','#tabs');await waitText('Округление');assert.equal(await page.$('[name=noShowBonusPolicy]')!==null,true);
 await button('Сотрудники','#tabs');await waitText('acceptance-staff');assert.ok(await page.$('[name=active]'));
 await button('Клиенты','#tabs');await page.type('[name=phone]',phone);await button('Найти','#panel');await waitText('Synthetic Browser QA');await waitText('Synthetic Browser minutes');
 await page.evaluate(()=>{const original=window.fetch.bind(window);window.syntheticKeys=[];let dropped=false;window.fetch=async(...args)=>{const [url,opt]=args;if(String(url).includes('/admin/bonus')&&opt?.method==='POST'){window.syntheticKeys.push(JSON.parse(opt.body).requestKey);const r=await original(...args);if(!dropped&&r.ok){dropped=true;throw Error('Synthetic lost response');}return r;}return original(...args);};});
 await page.$eval('[name=delta]',el=>{el.value='10'});await page.type('[name=reason]','Synthetic browser retry');await button('Корректировать','#panel');await waitText('Synthetic lost response');
 await button('Корректировать','#panel');await waitText('Бонусный баланс: 10');const keys=await page.evaluate(()=>window.syntheticKeys);assert.equal(keys.length,2);assert.equal(keys[0],keys[1]);assert.equal((await db.query("SELECT count(*)::int count FROM bonus_ledger WHERE client_id=$1 AND reason='Synthetic browser retry'",[client])).rows[0].count,1);
 await button('QR / визит','#tabs');await waitText('Журнал визитов');
 await page.type('[name=qr]',qr);await page.$eval('form [name=minutes]',(el)=>{el.value='45'});await button('Проверить QR','#panel');await waitText('Доступ разрешён · списано 45');await waitText('Synthetic Browser QA');
 await button('Проверить QR','#panel');await waitText('Доступ запрещён');
 await page.setViewport({width:390,height:844});assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
 await button('Расписание','#tabs');await waitText('Закрыть интервал');assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
 await button('WhatsApp','#tabs');await waitText('disconnected');
 await page.click('#logout');await page.waitForFunction(()=>!document.getElementById('login').hidden,{timeout:8000});
 await login('reception');assert.equal(await page.evaluate(()=>document.getElementById('tabs').innerText.includes('WhatsApp')),false);assert.equal(await page.evaluate(()=>document.getElementById('tabs').innerText.includes('Правила')),false);await button('QR / визит','#tabs');await waitText('Журнал визитов');
 await page.goto(base+'/account/');await waitText('Удаление аккаунта');await page.click('#language');await waitText('Аккаунтты жою');assert.deepEqual(errors,[]);console.log('PASS browser: staff login, courts, policy fields, staff roles, RU/KK switch, customer detail and lost-response bonus idempotency, QR minutes/duplicate deny, visit journal, responsive 390px, WhatsApp disconnected, reception restrictions; zero JS page errors.');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1}).finally(()=>db.end());
