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
 await db.query('TRUNCATE audit, notifications, bonus_allocations, bonus_lots, bonus_ledger, visits, access_tokens, memberships, plans, appointments, courts, sessions, otp_challenges, throttle, account_deletion_requests, clients, staff, whatsapp_session RESTART IDENTITY CASCADE');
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
