import {test,before,after} from 'node:test';import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
process.env.NODE_ENV='test';process.env.OTP_PROVIDER='test';process.env.OTP_HMAC_SECRET='test-otp-key-is-not-production-00000000000000000';process.env.QR_HMAC_SECRET='test-qr-key-is-not-production-000000000000000000';process.env.HOST='127.0.0.1';
if(!process.env.DATABASE_URL||!process.env.DATABASE_URL.includes('padel_sai_test'))throw Error('Use ONLY dedicated padel_sai_test database');
import {db} from '../src/db';import {bootstrap} from '../src/main';import {WhatsAppService} from '../src/whatsapp';import {passwordHash} from '../src/security';
let app:any,base:string,wa:WhatsAppService,adminToken:string,receptionToken:string;
async function req(path:string,body?:any,token?:string){const r=await fetch(base+'/api/v1/'+path,{method:body===undefined?'GET':'POST',headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:body===undefined?undefined:JSON.stringify(body)});return {status:r.status,data:await r.json() as any};}
async function login(p:string){const issue=await req('auth/request',{phone:p});assert.equal(issue.status,201);const code=wa.consumeTestCode(p);assert.ok(code);const verified=await req('auth/verify',{phone:p,code,challengeId:issue.data.challengeId,accept:true});assert.equal(verified.status,201);return verified.data;}
before(async()=>{
 execFileSync('node',['--import','tsx','src/migrate.ts'],{stdio:'inherit'});
 await db.query('TRUNCATE push_delivery, push_devices, audit, notifications, bonus_allocations, bonus_lots, bonus_ledger, visits, access_tokens, memberships, plans, appointments, courts, sessions, otp_challenges, throttle, account_deletion_requests, clients, staff, whatsapp_session RESTART IDENTITY CASCADE');
 for(const [username,role] of [['admin','admin'],['reception','reception']])await db.query('INSERT INTO staff(username,password_hash,role) VALUES($1,$2,$3)',[username,passwordHash('test-passphrase-123'),role]);
 app=await bootstrap(0);base=await app.getUrl();wa=app.get(WhatsAppService);
 adminToken=(await req('auth/staff',{username:'admin',password:'test-passphrase-123'})).data.token;
 receptionToken=(await req('auth/staff',{username:'reception',password:'test-passphrase-123'})).data.token;
});
after(async()=>{await app?.close();await db.end();});
test('one-time OTP, wrong attempt, role segregation, logout',async()=>{
 const p='+77000000001',issue=await req('auth/request',{phone:p});assert.equal(issue.status,201);assert.equal(issue.data.code,undefined);const code=wa.consumeTestCode(p)!;
 assert.equal((await req('auth/verify',{phone:p,challengeId:issue.data.challengeId,code:code==='123456'?'123457':'123456',accept:true})).status,401);
 const auth=await req('auth/verify',{phone:p,challengeId:issue.data.challengeId,code,accept:true});assert.equal(auth.status,201);
 assert.equal((await req('auth/verify',{phone:p,challengeId:issue.data.challengeId,code,accept:true})).status,401);
 assert.equal((await req('admin/whatsapp',undefined,auth.data.token)).status,403);
 assert.equal((await req('admin/whatsapp',undefined,receptionToken)).status,403);
 assert.equal((await req('admin/whatsapp',undefined,adminToken)).status,200);
 assert.equal((await req('auth/logout',{},auth.data.token)).status,201);
 assert.equal((await req('me',undefined,auth.data.token)).status,401);
});
test('end-to-end booking concurrency, retry, cancellation, blocked interval and bonus/visit rules',async()=>{
 const a=await login('+77000000002'),b=await login('+77000000003');const court=(await req('admin/courts',{name:'Корт 2',type:'Double',priceKzt:10000,slotMinutes:60,openMinute:0,closeMinute:1440},adminToken)).data;
 const settings=await req('admin/settings',{cancellationMinutes:0,checkinEarlyMinutes:30,membershipCooldownMinutes:60,bonusRateBps:1000,bonusRedeemMaxBps:3000,bonusValidityDays:365,address:'Synthetic',contact:'Synthetic'},adminToken);assert.equal(settings.status,201);
 const d=new Date(Date.now()+86400000).toISOString().slice(0,10),slot=(await req('slots?date='+d,undefined,a.token)).data[0];assert.ok(slot);
 const args={courtId:court.id,startsAt:slot.starts_at,priceKzt:10000};
 const results=await Promise.all([req('bookings',{...args,requestKey:'a'},a.token),req('bookings',{...args,requestKey:'b'},b.token)]);
 assert.deepEqual(results.map(x=>x.status).sort(),[201,409]);const winner=results[0].status===201?a:b,key=winner===a?'a':'b',loser=winner===a?b:a,book=results.find(x=>x.status===201)!.data;
 const retry=await req('bookings',{...args,requestKey:key},winner.token);assert.equal(retry.data.id,book.id);
 assert.equal((await req('bookings/'+book.id+'/cancel',{},loser.token)).status,404);
 assert.equal((await req('bookings/'+book.id+'/cancel',{},winner.token)).status,201);
 assert.equal((await req('admin/block',{courtId:court.id,startsAt:slot.starts_at,endsAt:slot.ends_at},receptionToken)).status,201);
 assert.equal((await req('bookings',{...args,requestKey:'new'},loser.token)).status,409);
 const next=(await req('slots?date='+d,undefined,a.token)).data[0];
 const booking=(await req('bookings',{courtId:court.id,startsAt:next.starts_at,priceKzt:10000,requestKey:'paid'},a.token)).data;
 const paid=await Promise.all([req('admin/bookings/'+booking.id+'/paid',{},receptionToken),req('admin/bookings/'+booking.id+'/paid',{},receptionToken)]);assert.equal(paid[0].status,201);assert.equal(paid[1].status,201);
 const bonus=(await req('me/bonuses',undefined,a.token)).data;assert.equal(bonus.balance,1000);assert.equal(bonus.history.length,1);
 const plan=(await req('admin/plans',{name:'8 игр',days:30,limitType:'visits',allowance:8},adminToken)).data;
 assert.equal((await req('admin/membership',{clientId:a.user.id,planId:plan.id},adminToken)).status,201);
 const q=await req('me/qr',{},a.token);const scans=await Promise.all([req('admin/checkin',{qr:q.data.qr},receptionToken),req('admin/checkin',{qr:q.data.qr},receptionToken)]);
 assert.deepEqual(scans.map(x=>x.status).sort(),[201,409]);assert.equal((await req('me',undefined,a.token)).data.membership.remaining,7);
 assert.equal((await req('me/qr',{},b.token)).status,201);
 const invalid=await req('admin/checkin',{phone:b.user.phone},receptionToken);assert.equal(invalid.status,400);
 assert.equal((await req('admin/bonus',{clientId:a.user.id,delta:-2000,requestKey:'over',reason:'Test'},adminToken)).status,409);
 assert.equal((await req('admin/bonus',{clientId:a.user.id,delta:100,requestKey:'unsafe',reason:'Test'},receptionToken)).status,403);
 assert.equal((await req('me/delete',{},b.token)).status,201);assert.equal((await req('me',undefined,b.token)).status,401);
});
test('expired OTP and QR, staff role boundaries, deletion and token revoke',async()=>{
 const n='+77000000004',challenge=(await req('auth/request',{phone:n})).data,code=wa.consumeTestCode(n)!;
 await db.query("UPDATE otp_challenges SET expires_at=now()-interval '1 second' WHERE id=$1",[challenge.challengeId]);
 assert.equal((await req('auth/verify',{phone:n,code,challengeId:challenge.challengeId,accept:true})).status,401);
 const c=await login(n);const qr=(await req('me/qr',{},c.token)).data.qr;
 await db.query("UPDATE access_tokens SET expires_at=now()-interval '1 second' WHERE client_id=$1",[c.user.id]);
 assert.equal((await req('admin/checkin',{qr},receptionToken)).status,409);
 assert.equal((await req('me/push-token',{token:'synthetic-device-token',platform:'android'},c.token)).status,201);
 assert.equal((await req('auth/logout',{},c.token)).status,201);
 const d=await db.query("SELECT active FROM push_devices WHERE client_id=$1",[c.user.id]);assert.equal(d.rows[0].active,false);
 const fresh=await login(n);assert.equal((await req('me/delete',{},fresh.token)).status,201);
 assert.equal((await req('admin/deletions',undefined,receptionToken)).status,403);
 assert.equal((await req('admin/deletions/'+c.user.id+'/complete',{},adminToken)).status,201);
 const erased=await db.query('SELECT phone,name,deleted_at FROM clients WHERE id=$1',[c.user.id]);assert.equal(erased.rows[0].phone,null);assert.ok(erased.rows[0].deleted_at);assert.equal((await db.query('SELECT count(*)::int count FROM push_devices WHERE client_id=$1',[c.user.id])).rows[0].count,0);
});
test('bonus debit idempotency, rollback on cancellation, concurrent booking same-key and request-key mismatch',async()=>{
 const c=await login('+77000000005');const day=new Date(Date.now()+172800000).toISOString().slice(0,10),available=(await req('slots?date='+day,undefined,c.token)).data;
 const slot=available[0];assert.ok(slot);const args={courtId:slot.court_id,startsAt:slot.starts_at,priceKzt:slot.price_kzt,requestKey:'same-key'};
 const x=await Promise.all([req('bookings',args,c.token),req('bookings',args,c.token)]);
 assert.equal(x[0].status,201);assert.equal(x[1].status,201);assert.equal(x[0].data.id,x[1].data.id);
 assert.equal((await req('bookings',{...args,startsAt:available[1].starts_at},c.token)).status,409);
 const adj={clientId:c.user.id,delta:1000,requestKey:'credit',reason:'Synthetic'};
 assert.equal((await req('admin/bonus',adj,adminToken)).status,201);
 const debit={clientId:c.user.id,appointmentId:x[0].data.id,delta:-500,requestKey:'debit',reason:'Synthetic'};
 const debitResults=await Promise.all([req('admin/bonus',debit,receptionToken),req('admin/bonus',debit,receptionToken)]);
 assert.equal(debitResults[0].status,201);assert.equal(debitResults[0].data.id,debitResults[1].data.id);
 assert.equal((await req('me/bonuses',undefined,c.token)).data.balance,500);
 assert.equal((await req('bookings/'+x[0].data.id+'/cancel',{},c.token)).status,201);
 assert.equal((await req('bookings/'+x[0].data.id+'/cancel',{},c.token)).status,201);
 assert.equal((await req('me/bonuses',undefined,c.token)).data.balance,1000);
});
test('public deletion support is independent of WhatsApp and release config fails closed',async()=>{
 const {accountSupport,releasePreflight}=await import('../src/release');
 const old=process.env.ACCOUNT_SUPPORT_URL;
 try{
 delete process.env.ACCOUNT_SUPPORT_URL;
 assert.equal((await req('account/support')).data.url,null);
 assert.throws(()=>releasePreflight(),/ACCOUNT_SUPPORT_URL/);
 assert.equal(accountSupport('javascript:alert(1)'),null);
 assert.equal(accountSupport('https://user:password@example.invalid/'),null);
 assert.equal(accountSupport('mailto:synthetic@example.invalid'), 'mailto:synthetic@example.invalid');
 process.env.ACCOUNT_SUPPORT_URL='https://support.example.invalid/deletion';
 assert.equal((await req('account/support')).data.url,'https://support.example.invalid/deletion');
 }finally{if(old===undefined) delete process.env.ACCOUNT_SUPPORT_URL;else process.env.ACCOUNT_SUPPORT_URL=old;}
});

test('web push registration is limited to authenticated clients and revoked with sessions',async()=>{
 const c=await login('+77000000098');
 assert.equal((await req('me/push-token',{token:'synthetic-web-device-token',platform:'web'})).status,401);
 assert.equal((await req('me/push-token',{token:'synthetic-web-device-token',platform:'web'},adminToken)).status,403);
 assert.equal((await req('me/push-token',{token:'synthetic-web-device-token',platform:'web'},c.token)).status,201);
 const first=await db.query("SELECT platform,active FROM push_devices WHERE client_id=$1",[c.user.id]);
 assert.deepEqual(first.rows,[{platform:'web',active:true}]);
 await req('auth/logout',{},c.token);
 const second=await db.query("SELECT active FROM push_devices WHERE client_id=$1",[c.user.id]);
 assert.equal(second.rows[0].active,false);
});

test('WhatsApp lifecycle single instance, serialized cleanup and retry cooldown without external connection',async()=>{
 const {EventEmitter}=await import('node:events');const {mkdtemp,rm}=await import('node:fs/promises');const {tmpdir}=await import('node:os');const {join}=await import('node:path');
 const root=await mkdtemp(join(tmpdir(),'sai-wa-fake-'));const env={...process.env};let created=0,destroyed=0;let fake:any;
 class FakeClient extends EventEmitter{async initialize(){}async destroy(){destroyed++;}async logout(){}}
 class FakeWhatsApp extends WhatsAppService{protected createClient(_options:any):any{created++;fake=new FakeClient();return fake;}}
 const service=new FakeWhatsApp();
 try{process.env.OTP_PROVIDER='whatsapp-web';process.env.WHATSAPP_TMP_DIR=root;process.env.WHATSAPP_SESSION_KEY=Buffer.alloc(32,1).toString('base64');process.env.WHATSAPP_CONNECT_COOLDOWN_MS='60000';
 await Promise.all(Array.from({length:12},()=>service.connect()));assert.equal(created,1);
 fake.emit('auth_failure');await assert.rejects(service.connect(),/WHATSAPP_RETRY_COOLDOWN/);assert.equal(destroyed,1);assert.equal(created,1);assert.ok(service.status().retryAfterSeconds>0);
 await service.disconnect();await service.onModuleDestroy();assert.equal(destroyed,1);
 }finally{await service.onModuleDestroy();process.env=env;await rm(root,{recursive:true,force:true});}
});
test('encrypted WhatsApp archive preserves previous successful backup on size limit',async()=>{
 const {EncryptedStore}=await import('../src/whatsapp');const {mkdtemp,rm,writeFile,readFile}=await import('node:fs/promises');const {tmpdir}=await import('node:os');const {join}=await import('node:path');
 const root=await mkdtemp(join(tmpdir(),'sai-wa-archive-'));const previous=process.env.WHATSAPP_SESSION_MAX_BYTES;
 const store=new EncryptedStore(root,Buffer.alloc(32,2));const name='synthetic-archive';const archive=join(root,name+'.zip');
 try{
 process.env.WHATSAPP_SESSION_MAX_BYTES='1048576';
 const bytes=Buffer.from('synthetic session sample; no real credentials');await writeFile(archive,bytes);await store.save({session:name});
 const row=await db.query('SELECT ciphertext FROM whatsapp_session WHERE session_name=$1',[name]);assert.notDeepEqual(row.rows[0].ciphertext,bytes);
 await writeFile(archive,Buffer.alloc(1048577));await assert.rejects(store.save({session:name}),/SESSION_ARCHIVE_TOO_LARGE/);
 const restored=join(root,'restored.zip');await store.extract({session:name,path:restored});assert.deepEqual(await readFile(restored),bytes);
 }finally{await store.delete({session:name});await rm(root,{recursive:true,force:true});if(previous===undefined)delete process.env.WHATSAPP_SESSION_MAX_BYTES;else process.env.WHATSAPP_SESSION_MAX_BYTES=previous;}
});
test('offline logout proof revokes only A and prevents delayed push registration; B sees only B',async()=>{
 const {sha}=await import('../src/security');const {PushService}=await import('../src/push');
 const a=await login('+77000000081'),b=await login('+77000000082');
 const device='synthetic-account-switch-device';
 const revokeProof=sha('padel-sai-logout-v1:'+sha(a.token));
 assert.equal((await req('me/push-token',{token:device,platform:'web'},a.token)).status,201);
 await db.query("INSERT INTO notifications(client_id,kind,unique_key) VALUES($1,'booking_confirmed','synthetic-inbox-A')",[a.user.id]);
 assert.ok((await req('me/inbox',undefined,a.token)).data.some((x:any)=>x.kind==='booking_confirmed'));
 // A has signed out locally but network request failed: registration still active.
 assert.equal((await db.query('SELECT active FROM push_devices WHERE token=$1',[device])).rows[0].active,true);
 // Proof cannot authenticate, and an invalid proof cannot disclose existence.
 assert.equal((await req('me/inbox',undefined,revokeProof)).status,401);
 assert.equal((await req('auth/revoke-pending',{proof:'not-a-valid-proof'})).status,400);
 assert.equal((await req('auth/revoke-pending',{proof:'f'.repeat(64)})).status,201);
 // Connectivity restored: A's revocation is independent of current bearer.
 assert.equal((await req('auth/revoke-pending',{proof:revokeProof},b.token)).status,201);
 assert.equal((await req('auth/revoke-pending',{proof:revokeProof})).status,201);
 assert.equal((await req('me/inbox',undefined,a.token)).status,401);
 assert.equal((await req('me',undefined,b.token)).status,200);
 assert.equal((await req('me/push-token',{token:device,platform:'web'},a.token)).status,401);
 assert.equal((await req('me/push-token',{token:device,platform:'web'},b.token)).status,201);
 await db.query("INSERT INTO notifications(client_id,kind,unique_key) VALUES($1,'bonus_earned','synthetic-inbox-B')",[b.user.id]);
 const inbox=(await req('me/inbox',undefined,b.token)).data;
 assert.ok(inbox.some((x:any)=>x.kind==='bonus_earned'));assert.ok(!inbox.some((x:any)=>x.kind==='booking_confirmed'));
 await app.get(PushService).tick();
 const deliveries=await db.query("SELECT n.client_id,n.unique_key FROM push_delivery p JOIN notifications n ON n.id=p.notification_id JOIN push_devices d ON d.id=p.device_id WHERE d.token=$1",[device]);
 assert.deepEqual(deliveries.rows,[{client_id:b.user.id,unique_key:'synthetic-inbox-B'}]);
 // Online logout remains compatible, and a racing registration cannot resurrect it.
 const result=await Promise.all([req('me/push-token',{token:device,platform:'web'},b.token),req('auth/logout',{},b.token)]);
 assert.equal(result[1].status,201);assert.ok([201,401].includes(result[0].status));
 const final=await db.query('SELECT client_id,active FROM push_devices WHERE token=$1',[device]);assert.deepEqual(final.rows,[{client_id:b.user.id,active:false}]);
 assert.equal((await req('me/inbox',undefined,b.token)).status,401);
});
test('acceptance: configured rounding, paid refund recorded once and no-show policies',async()=>{
 const a=await login('+77000000071');
 const settings={cancellationMinutes:0,checkinEarlyMinutes:30,membershipCooldownMinutes:60,bonusRateBps:100,bonusRedeemMaxBps:10000,bonusValidityDays:365,address:'Synthetic',contact:'Synthetic',bonusRounding:'nearest',cancelBonusPolicy:'restore_unexpired',noShowBonusPolicy:'restore_unexpired',refundBonusPolicy:'restore_unexpired'};
 assert.equal((await req('admin/settings',settings,adminToken)).status,201);
 const court=(await req('admin/courts',{name:'Acceptance court',type:'Single',priceKzt:250,slotMinutes:60,openMinute:0,closeMinute:1440},adminToken)).data;
 const day=new Date(Date.now()+2*86400000).toISOString().slice(0,10);
 const slots=(await req('slots?date='+day,undefined,a.token)).data.filter((s:any)=>s.court_id===court.id);
 const make=async(i:number)=>{
  const s=slots[i];const x=await req('bookings',{courtId:court.id,startsAt:s.starts_at,priceKzt:s.price_kzt,requestKey:'acceptance-'+i},a.token);assert.equal(x.status,201);return x.data;
 };
 const first=await make(0);
 assert.equal((await req('admin/bookings/'+first.id+'/paid',{},receptionToken)).status,201);
 const bonusBefore=(await req('me/bonuses',undefined,a.token)).data;assert.equal(bonusBefore.balance,3);
 assert.equal((await req('admin/bookings/'+first.id+'/refund-confirmed',{reason:'Synthetic external refund',externalRefundConfirmed:true},receptionToken)).status,403);
 assert.equal((await req('admin/bookings/'+first.id+'/refund-confirmed',{reason:'Synthetic',externalRefundConfirmed:false},adminToken)).status,400);
 const refund=await req('admin/bookings/'+first.id+'/refund-confirmed',{reason:'Synthetic external refund',externalRefundConfirmed:true},adminToken);
 assert.equal(refund.status,201);assert.equal(refund.data.status,'cancelled');assert.ok(refund.data.refunded_at);
 assert.equal((await req('admin/bookings/'+first.id+'/refund-confirmed',{reason:'Repeat',externalRefundConfirmed:true},adminToken)).status,201);
 const after=(await req('me/bonuses',undefined,a.token)).data;assert.equal(after.balance,0);assert.equal(after.history.filter((x:any)=>x.operation==='reverse').length,1);
 assert.ok((await req('slots?date='+day,undefined,a.token)).data.some((s:any)=>s.court_id===court.id&&s.starts_at===slots[0].starts_at));
 await req('admin/bonus',{clientId:a.user.id,delta:200,reason:'Synthetic correction',requestKey:'acceptance-credit'},adminToken);
 const second=await make(1);
 assert.equal((await req('admin/bonus',{clientId:a.user.id,appointmentId:second.id,delta:-100,reason:'Synthetic debit',requestKey:'acceptance-debit'},receptionToken)).status,201);
 assert.equal((await req('admin/bookings/'+second.id+'/no-show',{},a.token)).status,403);
 assert.equal((await req('admin/bookings/'+second.id+'/no-show',{},receptionToken)).status,409);
 // Backdate only this synthetic fixture; no real member data.
 await db.query("UPDATE appointments SET starts_at=now()-interval '2 days',ends_at=now()-interval '2 days'+interval '1 hour' WHERE id=$1",[second.id]);
 const noShow=await req('admin/bookings/'+second.id+'/no-show',{},receptionToken);assert.equal(noShow.status,201);assert.equal(noShow.data.status,'no_show');
 assert.equal((await req('admin/bookings/'+second.id+'/no-show',{},receptionToken)).status,201);
 assert.equal((await req('me/bonuses',undefined,a.token)).data.balance,200);
 const history=(await req('admin/customer/'+a.user.id+'/bonuses',undefined,adminToken)).data.history;
 assert.ok(history.some((x:any)=>x.staff_username&&x.id&&x.reason==='BOOKING_NO_SHOW'));
 assert.ok((await req('me/inbox',undefined,a.token)).data.some((x:any)=>x.kind==='booking_no_show'));
});
test('acceptance: minutes QR, staff role change/revoke, protected journal and safe public links',async()=>{
 const c=await login('+77000000072');
 const plan=(await req('admin/plans',{name:'Acceptance minutes',days:30,limitType:'minutes',allowance:120},adminToken)).data;
 assert.equal((await req('admin/membership',{clientId:c.user.id,planId:plan.id},adminToken)).status,201);
 const qr=(await req('me/qr',{},c.token)).data.qr;
 const visit=await req('admin/checkin',{qr,minutes:45},receptionToken);assert.equal(visit.status,201);assert.equal(visit.data.visit.consumed_units,45);
 assert.equal((await req('admin/checkin',{qr,minutes:45},receptionToken)).status,409);
 assert.equal((await req('me',undefined,c.token)).data.membership.remaining,75);
 const day=new Date(Date.now()+5*3600000).toISOString().slice(0,10);
 assert.equal((await req('admin/visits?date='+day,undefined,c.token)).status,403);
 assert.ok((await req('admin/visits?date='+day,undefined,receptionToken)).data.some((v:any)=>v.id===visit.data.visit.id));
 const staff=(await req('admin/staff',{username:'acceptance-staff',password:'synthetic-long-password',role:'reception'},adminToken)).data;
 assert.equal((await req('admin/staff',undefined,receptionToken)).status,403);
 const loginStaff=await req('auth/staff',{username:'acceptance-staff',password:'synthetic-long-password'});
 assert.equal(loginStaff.status,201);assert.equal((await req('admin/staff/'+staff.id,{role:'admin',active:true},loginStaff.data.token)).status,403);
 assert.equal((await req('admin/staff/'+staff.id,{role:'reception',active:false},adminToken)).status,201);
 assert.equal((await req('admin/visits?date='+day,undefined,loginStaff.data.token)).status,401);
 assert.equal((await req('admin/customer?phone='+encodeURIComponent("'+7700' OR 1=1"),undefined,receptionToken)).status,400);
 const old=process.env.PUBLIC_TERMS_URL;try{
 process.env.PUBLIC_TERMS_URL='javascript:alert(1)';assert.equal((await req('public/links')).data.termsUrl,null);
 process.env.PUBLIC_TERMS_URL='https://terms.example.invalid';assert.equal((await req('public/links')).data.termsUrl,'https://terms.example.invalid/');
 }finally{if(old===undefined)delete process.env.PUBLIC_TERMS_URL;else process.env.PUBLIC_TERMS_URL=old;}
});
