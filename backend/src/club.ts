import {BadRequestException,ConflictException,ForbiddenException,Injectable,NotFoundException} from '@nestjs/common';
import {db,one,tx,Q} from './db';import {date,int,mac,same,secret,sha,string,time,token,uuid,phone} from './security';
import type {Actor} from './auth';
const missing=()=>new NotFoundException('NOT_FOUND');
const invalid=(s:string)=>new BadRequestException(s);
const conflict=(s:string)=>new ConflictException(s);
export async function audit(q:Q,a:Actor,action:string,type:string,id:string|null,detail:object={}){
 if(a.role!=='client')await q.query('INSERT INTO audit(staff_id,action,entity_type,entity_id,detail) VALUES($1,$2,$3,$4,$5)',[a.id,action,type,id,JSON.stringify(detail)]);
}
async function notify(q:Q,clientId:string,kind:string,key:string,body:object={}){
 await q.query('INSERT INTO notifications(client_id,kind,unique_key,body) VALUES($1,$2,$3,$4) ON CONFLICT(unique_key) DO NOTHING',[clientId,kind,key,JSON.stringify(body)]);
}
export const signedQr=(nonce:string)=>nonce+'.'+mac(nonce,secret('QR_HMAC_SECRET'));
export function parseQr(v:unknown){const s=string(v,200);const parts=s.split('.');if(parts.length!==2||!/^[A-Za-z0-9_-]{43}$/.test(parts[0])||!same(parts[1],mac(parts[0],secret('QR_HMAC_SECRET'))))throw invalid('QR_INVALID');return sha(parts[0]);}
async function lockClient(q:Q,id:string){const r=await one(q,'SELECT id FROM clients WHERE id=$1 AND deleted_at IS NULL FOR UPDATE',[id]);if(!r)throw missing();}
async function bonusBalance(q:Q,id:string){return Number((await one(q,"SELECT coalesce(sum(remaining),0) AS balance FROM bonus_lots WHERE client_id=$1 AND expires_at>now()",[id]))!.balance);}
async function expireLots(q:Q,id:string){
 const lots=(await q.query('SELECT * FROM bonus_lots WHERE client_id=$1 AND remaining>0 AND expires_at<=now() FOR UPDATE',[id])).rows;
 for(const lot of lots){await q.query('UPDATE bonus_lots SET remaining=0 WHERE ledger_id=$1',[lot.ledger_id]);await q.query("INSERT INTO bonus_ledger(client_id,delta,operation,reason,request_key) VALUES($1,$2,'expiry','EXPIRY',$3) ON CONFLICT DO NOTHING",[id,-lot.remaining,'expiry:'+lot.ledger_id]);}
}
async function bonusAdd(q:Q,id:string,staff:string,delta:number,operation:string,reason:string,key:string,appointment:string|null,days:number){
 const r=await one(q,"INSERT INTO bonus_ledger(client_id,staff_id,delta,operation,reason,request_key,appointment_id,expires_at) VALUES($1,$2,$3,$4,$5,$6,$7,CASE WHEN $3>0 THEN now()+($8||' days')::interval END) RETURNING *",[id,staff,delta,operation,reason,key,appointment,String(days)]);
 if(delta>0)await q.query('INSERT INTO bonus_lots(ledger_id,client_id,remaining,expires_at) VALUES($1,$2,$3,$4)',[r!.id,id,delta,r!.expires_at]);return r;
}
async function useLots(q:Q,id:string,amount:number){
 const allocations:{lotId:string,units:number}[]=[];
 const available=await bonusBalance(q,id);if(amount>available)throw conflict('INSUFFICIENT_BONUS');
 const lots=(await q.query('SELECT ledger_id,remaining FROM bonus_lots WHERE client_id=$1 AND expires_at>now() AND remaining>0 ORDER BY expires_at,ledger_id FOR UPDATE',[id])).rows;
 let remaining=amount;for(const lot of lots){if(!remaining)break;const use=Math.min(lot.remaining,remaining);await q.query('UPDATE bonus_lots SET remaining=remaining-$2 WHERE ledger_id=$1',[lot.ledger_id,use]);remaining-=use;allocations.push({lotId:lot.ledger_id,units:use});}return allocations;
}
@Injectable()
export class ClubService{
 async settings(){return one(db,'SELECT * FROM club_settings WHERE singleton');}
 async me(id:string){
   const user=await one(db,'SELECT id,phone,name,language FROM clients WHERE id=$1 AND deleted_at IS NULL',[id]);if(!user)throw missing();
   const membership=await one(db,"SELECT id,plan_name,valid_from,valid_until,limit_type,allowance,remaining,(valid_from<=now() AND valid_until>now() AND revoked_at IS NULL AND (remaining IS NULL OR remaining>0)) AS active FROM memberships WHERE client_id=$1 AND revoked_at IS NULL ORDER BY (valid_from<=now() AND valid_until>now() AND (remaining IS NULL OR remaining>0)) DESC,valid_until DESC LIMIT 1",[id]);
   const upcoming=await one(db,"SELECT a.id,a.starts_at,a.ends_at,a.price_kzt,a.status,c.name court_name,c.type FROM appointments a JOIN courts c ON c.id=a.court_id WHERE a.client_id=$1 AND a.status='confirmed' AND a.ends_at>now() ORDER BY a.starts_at LIMIT 1",[id]);
   return {user,membership:membership||null,upcoming:upcoming||null,bonusBalance:await bonusBalance(db,id),club:await this.settings()};
 }
 async profile(id:string,b:any){const name=string(b.name,100),lang=string(b.language,2);if(!['ru','kk'].includes(lang))throw invalid('INVALID_LANGUAGE');await db.query('UPDATE clients SET name=$2,language=$3 WHERE id=$1',[id,name,lang]);return this.me(id);}
 async availability(d:unknown){
  const day=date(d);
  if(!await one(db,"SELECT 1 WHERE $1::date BETWEEN (now() AT TIME ZONE 'Asia/Almaty')::date AND (now() AT TIME ZONE 'Asia/Almaty')::date+30",[day]))throw invalid('BOOKING_WINDOW');
  const res=await db.query(`WITH slots AS (
    SELECT c.id court_id,c.name,c.type,c.price_kzt,c.slot_minutes,
      (($1::date+make_interval(mins=>g)) AT TIME ZONE 'Asia/Almaty') starts_at,
      (($1::date+make_interval(mins=>g+c.slot_minutes)) AT TIME ZONE 'Asia/Almaty') ends_at
    FROM courts c CROSS JOIN LATERAL generate_series(c.open_minute,c.close_minute-c.slot_minutes,c.slot_minutes) g
    WHERE c.active)
    SELECT s.* FROM slots s WHERE s.starts_at>now() AND NOT EXISTS(SELECT 1 FROM appointments a WHERE a.court_id=s.court_id AND a.status IN ('confirmed','visited','blocked','no_show') AND tstzrange(a.starts_at,a.ends_at,'[)') && tstzrange(s.starts_at,s.ends_at,'[)')) ORDER BY name,starts_at`,[day]);
  return res.rows;
 }
 async bookings(id:string){return (await db.query("SELECT a.*,c.name court_name,c.type FROM appointments a JOIN courts c ON c.id=a.court_id WHERE a.client_id=$1 AND a.kind='booking' ORDER BY a.starts_at DESC LIMIT 200",[id])).rows;}
 async book(a:Actor,b:any){
  const clientId=a.role==='client'?a.id:uuid(b.clientId),courtId=uuid(b.courtId),start=time(b.startsAt),key=string(b.requestKey,100),expected=int(b.priceKzt,0,10000000);
  try{return await tx(async q=>{
    await lockClient(q,clientId);
    const old=await one(q,'SELECT * FROM appointments WHERE client_id=$1 AND request_key=$2',[clientId,key]);
    if(old){if(old.court_id!==courtId||new Date(old.starts_at).getTime()!==start.getTime()||old.price_kzt!==expected)throw conflict('REQUEST_KEY_REUSED');return old;}
    if(!await one(q,'SELECT 1 FROM club_settings WHERE singleton AND configured'))throw conflict('CLUB_NOT_CONFIGURED');
    const c=await one(q,'SELECT * FROM courts WHERE id=$1 AND active FOR UPDATE',[courtId]);if(!c)throw missing();
    if(c.price_kzt!==expected)throw conflict('PRICE_CHANGED');
    const slot=await one(q,`SELECT ($1::timestamptz AT TIME ZONE 'Asia/Almaty')::date AS day,
      extract(hour from $1::timestamptz AT TIME ZONE 'Asia/Almaty')::int*60+extract(minute from $1::timestamptz AT TIME ZONE 'Asia/Almaty')::int AS minutes,
      extract(second from $1::timestamptz)=0 AS exact,
      $1::timestamptz>now() AND ($1::timestamptz AT TIME ZONE 'Asia/Almaty')::date <= (now() AT TIME ZONE 'Asia/Almaty')::date+30 AS valid`,[start]);
    if(!slot!.valid||!slot!.exact||slot!.minutes<c.open_minute||slot!.minutes+c.slot_minutes>c.close_minute||(slot!.minutes-c.open_minute)%c.slot_minutes!==0)throw invalid('SLOT_INVALID');
    const end=new Date(start.getTime()+c.slot_minutes*60000);
    const booked=await one(q,"INSERT INTO appointments(court_id,client_id,kind,starts_at,ends_at,status,price_kzt,request_key) VALUES($1,$2,'booking',$3,$4,'confirmed',$5,$6) RETURNING *",[courtId,clientId,start,end,c.price_kzt,key]);
    await notify(q,clientId,'booking_confirmed','booking:'+booked!.id,{bookingId:booked!.id});await audit(q,a,'book','appointment',booked!.id);return booked;
  });}catch(e:any){if(e?.code==='23P01')throw conflict('SLOT_TAKEN');throw e;}
 }
 private async restoreDebits(q:Q,a:Actor,r:any,reason:string){
   const debits=(await q.query("SELECT b.id,b.delta FROM bonus_ledger b WHERE b.appointment_id=$1 AND operation='redeem' FOR UPDATE",[r.id])).rows;
   for(const debit of debits){
     const rows=(await q.query('SELECT a.*, l.expires_at FROM bonus_allocations a JOIN bonus_lots l ON l.ledger_id=a.lot_id WHERE a.debit_ledger_id=$1 AND a.restored_at IS NULL FOR UPDATE OF a,l',[debit.id])).rows;let restored=0;
     for(const allocation of rows){if(+new Date(allocation.expires_at)>Date.now()){await q.query('UPDATE bonus_lots SET remaining=remaining+$2 WHERE ledger_id=$1',[allocation.lot_id,allocation.units]);restored+=allocation.units;}await q.query('UPDATE bonus_allocations SET restored_at=now() WHERE debit_ledger_id=$1 AND lot_id=$2',[debit.id,allocation.lot_id]);}
     if(restored>0)await q.query("INSERT INTO bonus_ledger(client_id,staff_id,appointment_id,delta,operation,reason,request_key) VALUES($1,$2,$3,$4,'reverse',$5,$6) ON CONFLICT DO NOTHING",[r.client_id,a.role==='client'?null:a.id,r.id,restored,reason,'reverse:'+debit.id]);
   }
 }
 async cancel(a:Actor,id0:unknown){
  const id=uuid(id0);const preview=await one(db,"SELECT client_id FROM appointments WHERE id=$1 AND kind='booking'",[id]);if(!preview||a.role==='client'&&a.id!==preview.client_id)throw missing();
  return tx(async q=>{
   await lockClient(q,preview.client_id);const r=await one(q,"SELECT * FROM appointments WHERE id=$1 AND kind='booking' FOR UPDATE",[id]);if(!r||a.role==='client'&&a.id!==r.client_id)throw missing();
   if(r.status==='cancelled')return r;if(r.paid_at)throw conflict('PAID_BOOKING_REQUIRES_STAFF_REVIEW');if(r.status!=='confirmed')throw conflict('BOOKING_NOT_CANCELLABLE');
   const set=await one(q,'SELECT cancellation_minutes,cancel_bonus_policy FROM club_settings WHERE singleton');
   if(a.role==='client'&&+new Date(r.starts_at)-Date.now()<set!.cancellation_minutes*60000)throw conflict('CANCELLATION_DEADLINE');
   if(set!.cancel_bonus_policy==='restore_unexpired')await this.restoreDebits(q,a,r,'BOOKING_CANCELLED');
   const result=await one(q,"UPDATE appointments SET status='cancelled' WHERE id=$1 RETURNING *",[id]);await notify(q,r.client_id,'booking_cancelled','cancel:'+id,{bookingId:id});await audit(q,a,'cancel','appointment',id);return result;
  });
 }
 async noShow(a:Actor,id0:unknown){
  if(a.role==='client')throw new ForbiddenException();const id=uuid(id0);
  const preview=await one(db,"SELECT client_id FROM appointments WHERE id=$1 AND kind='booking'",[id]);if(!preview)throw missing();
  return tx(async q=>{await lockClient(q,preview.client_id);const r=await one(q,"SELECT *,ends_at<=now() ended FROM appointments WHERE id=$1 AND kind='booking' FOR UPDATE",[id]);
   if(!r)throw missing();if(r.status==='no_show')return r;if(r.status!=='confirmed'||!r.ended)throw conflict('NO_SHOW_NOT_ALLOWED');
   const s=await one(q,'SELECT no_show_bonus_policy FROM club_settings WHERE singleton');
   // A paid booking's discount remains part of the settled service until a separate confirmed refund.
   if(!r.paid_at&&s!.no_show_bonus_policy==='restore_unexpired')await this.restoreDebits(q,a,r,'BOOKING_NO_SHOW');
   const result=await one(q,"UPDATE appointments SET status='no_show' WHERE id=$1 RETURNING *",[id]);await notify(q,r.client_id,'booking_no_show','no-show:'+id,{bookingId:id});await audit(q,a,'no_show','appointment',id);return result;
  });
 }
 async refundPaid(a:Actor,id0:unknown,b:any){
  if(a.role!=='admin')throw new ForbiddenException();const id=uuid(id0),reason=string(b.reason,160);
  if(b.externalRefundConfirmed!==true)throw invalid('REFUND_CONFIRMATION_REQUIRED');
  const preview=await one(db,"SELECT client_id FROM appointments WHERE id=$1 AND kind='booking'",[id]);if(!preview)throw missing();
  return tx(async q=>{await lockClient(q,preview.client_id);const r=await one(q,"SELECT * FROM appointments WHERE id=$1 AND kind='booking' FOR UPDATE",[id]);if(!r)throw missing();
   if(r.refunded_at)return r;if(!r.paid_at||!['confirmed','no_show'].includes(r.status))throw conflict('REFUND_REVIEW_REQUIRED');
   const s=await one(q,'SELECT refund_bonus_policy FROM club_settings WHERE singleton');
   await expireLots(q,r.client_id);
   // Reverse only unspent earned bonuses. Never create a fictitious negative balance
   // or claim a banking operation occurred. Spent earned bonuses require club review.
   const earn=await one(q,"SELECT b.id,b.delta,l.remaining,l.expires_at FROM bonus_ledger b JOIN bonus_lots l ON l.ledger_id=b.id WHERE b.appointment_id=$1 AND b.operation='earn' FOR UPDATE OF b,l",[id]);
   if(earn){
     const spent=Number((await one(q,'SELECT coalesce(sum(units),0) used FROM bonus_allocations WHERE lot_id=$1 AND restored_at IS NULL',[earn.id]))!.used);
     if(spent>0)throw conflict('REFUND_BONUS_REVIEW_REQUIRED');
     if(earn.remaining>0&&+new Date(earn.expires_at)>Date.now()){
       await q.query('UPDATE bonus_lots SET remaining=0 WHERE ledger_id=$1',[earn.id]);
       await q.query("INSERT INTO bonus_ledger(client_id,staff_id,appointment_id,delta,operation,reason,request_key) VALUES($1,$2,$3,$4,'reverse',$5,$6) ON CONFLICT DO NOTHING",[r.client_id,a.id,id,-earn.remaining,'REFUND_CONFIRMED','refund-earn:'+earn.id]);
     }
   }
   if(s!.refund_bonus_policy==='restore_unexpired')await this.restoreDebits(q,a,r,'REFUND_CONFIRMED');
   const result=await one(q,"UPDATE appointments SET status='cancelled',refunded_at=now(),refunded_by=$2,refund_reason=$3 WHERE id=$1 RETURNING *",[id,a.id,reason]);
   await notify(q,r.client_id,'booking_cancelled','refund:'+id,{bookingId:id});await audit(q,a,'refund_confirmed','appointment',id,{reason});return result;
  });
 }
 async qr(id:string){
  const nonce=token(),expiresAt=new Date(Date.now()+90000);await tx(async q=>{await lockClient(q,id);await q.query('UPDATE access_tokens SET used_at=now() WHERE client_id=$1 AND used_at IS NULL',[id]);await q.query('INSERT INTO access_tokens(nonce_hash,client_id,expires_at) VALUES($1,$2,$3)',[sha(nonce),id,expiresAt]);});
  return {qr:signedQr(nonce),expiresAt};
 }
 async checkin(a:Actor,code:unknown,p?:unknown,minutes0?:unknown){
  const source=code?'qr':'manual';const hash=code?parseQr(code):undefined;
  // Resolve client first, then take the client mutex before access-token and booking rows.
  const preview=hash?await one(db,'SELECT client_id FROM access_tokens WHERE nonce_hash=$1',[hash]):await one(db,'SELECT id client_id FROM clients WHERE phone=$1 AND deleted_at IS NULL',[phone(p)]);
  if(!preview)throw invalid('ACCESS_DENIED');
  return tx(async q=>{
   const client=preview.client_id;await lockClient(q,client);
   if(hash){const r=await one(q,'SELECT *,expires_at>now() valid FROM access_tokens WHERE nonce_hash=$1 FOR UPDATE',[hash]);if(!r||r.used_at||!r.valid)throw conflict('QR_EXPIRED_OR_USED');}
   const settings=await one(q,'SELECT * FROM club_settings WHERE singleton');
   const booking=await one(q,"SELECT * FROM appointments WHERE client_id=$1 AND kind='booking' AND status='confirmed' AND now() BETWEEN starts_at-make_interval(mins=>$2) AND ends_at ORDER BY starts_at LIMIT 1 FOR UPDATE",[client,settings!.checkin_early_minutes]);
   const membership=await one(q,"SELECT * FROM memberships WHERE client_id=$1 AND revoked_at IS NULL AND valid_from<=now() AND valid_until>now() AND (remaining IS NULL OR remaining>0) ORDER BY valid_until LIMIT 1 FOR UPDATE",[client]);
   if(!booking&&!membership)throw invalid('NO_ACTIVE_MEMBERSHIP_OR_BOOKING');
   if(!booking&&await one(q,"SELECT id FROM visits WHERE client_id=$1 AND occurred_at>now()-make_interval(mins=>$2) LIMIT 1",[client,settings!.membership_cooldown_minutes]))throw conflict('VISIT_ALREADY_REGISTERED');
   let amount=0;let m=membership;
   if(m){amount=m.limit_type==='visits'?1:m.limit_type==='minutes'?(booking?Math.ceil((+new Date(booking.ends_at)-+new Date(booking.starts_at))/60000):int(minutes0,1,240)):0;
    if(m.remaining!==null&&m.remaining<amount){if(!booking)throw conflict('MEMBERSHIP_LIMIT');m=undefined;amount=0;}}
   if(hash)await q.query('UPDATE access_tokens SET used_at=now() WHERE nonce_hash=$1',[hash]);
   if(m&&amount)await q.query('UPDATE memberships SET remaining=remaining-$2 WHERE id=$1',[m.id,amount]);
   if(booking)await q.query("UPDATE appointments SET status='visited' WHERE id=$1",[booking.id]);
   const v=await one(q,'INSERT INTO visits(client_id,appointment_id,membership_id,staff_id,consumed_units,source) VALUES($1,$2,$3,$4,$5,$6) RETURNING id,occurred_at,consumed_units',[client,booking?.id||null,m?.id||null,a.id,amount,source]);
   await audit(q,a,'checkin','visit',v!.id,{source});return {allowed:true,visit:v,membershipUsed:!!m};
  });
 }
 async bonuses(id:string,staffView=false){return tx(async q=>{await lockClient(q,id);await expireLots(q,id);const columns=staffView?'b.id,b.delta,b.operation,b.reason,b.created_at,b.expires_at,b.appointment_id,b.request_key,s.username staff_username':'b.id,b.delta,b.operation,b.reason,b.created_at,b.expires_at';return {balance:await bonusBalance(q,id),history:(await q.query('SELECT '+columns+' FROM bonus_ledger b LEFT JOIN staff s ON s.id=b.staff_id WHERE b.client_id=$1 ORDER BY b.created_at DESC LIMIT 200',[id])).rows,settings:await one(q,'SELECT * FROM club_settings WHERE singleton')};});}
 async markPaid(a:Actor,id0:unknown){
  const id=uuid(id0),preview=await one(db,"SELECT client_id FROM appointments WHERE id=$1 AND kind='booking'",[id]);if(!preview)throw missing();
  return tx(async q=>{await lockClient(q,preview.client_id);const r=await one(q,'SELECT * FROM appointments WHERE id=$1 FOR UPDATE',[id]);if(!r||!['confirmed','visited'].includes(r.status))throw conflict('BOOKING_NOT_PAYABLE');if(r.paid_at)return r;
   const s=await one(q,'SELECT * FROM club_settings WHERE singleton');const paid=await one(q,'UPDATE appointments SET paid_at=now() WHERE id=$1 RETURNING *',[id]);const redeemed=Number((await one(q,"SELECT coalesce(-sum(delta),0) AS used FROM bonus_ledger WHERE appointment_id=$1 AND operation='redeem'",[id]))!.used);const raw=Math.max(0,r.price_kzt-redeemed)*s!.bonus_rate_bps/10000;const amount=s!.bonus_rounding==='ceil'?Math.ceil(raw):s!.bonus_rounding==='nearest'?Math.round(raw):Math.floor(raw);
   if(amount>0){await expireLots(q,r.client_id);await bonusAdd(q,r.client_id,a.id,amount,'earn','BOOKING_PAID','earn:'+id,id,s!.bonus_validity_days);await notify(q,r.client_id,'bonus_earned','earn:'+id,{delta:amount});}
   await audit(q,a,'mark_paid','appointment',id);return paid;});
 }
 async bonusChange(a:Actor,b:any){
  const client=uuid(b.clientId),key=string(b.requestKey,100),reason=string(b.reason,160),delta=int(b.delta,-10000000,10000000);
  if(delta===0)throw invalid('BONUS_ZERO');const appointment=b.appointmentId?uuid(b.appointmentId):null;
  if(a.role!=='admin'&&delta>0)throw new ForbiddenException();
  return tx(async q=>{
    await lockClient(q,client);await expireLots(q,client);const old=await one(q,'SELECT * FROM bonus_ledger WHERE client_id=$1 AND request_key=$2',[client,key]);
    if(old){if(old.delta!==delta||old.reason!==reason||old.appointment_id!==appointment)throw conflict('REQUEST_KEY_REUSED');return old;}
    const s=await one(q,'SELECT * FROM club_settings WHERE singleton');
    let allocations:{lotId:string,units:number}[]=[];if(delta<0){if(appointment){const booking=await one(q,"SELECT * FROM appointments WHERE id=$1 AND client_id=$2 AND status IN ('confirmed','visited') FOR UPDATE",[appointment,client]);if(!booking||booking.paid_at)throw conflict('BONUS_BOOKING_INVALID');
      const used=Number((await one(q,"SELECT coalesce(-sum(delta),0) AS used FROM bonus_ledger WHERE appointment_id=$1 AND operation='redeem'",[appointment]))!.used);
      if(used-delta>Math.floor(booking.price_kzt*s!.bonus_redeem_max_bps/10000))throw conflict('REDEEM_LIMIT');
    }else if(a.role!=='admin')throw invalid('BOOKING_REQUIRED');allocations=await useLots(q,client,-delta);}
    const op=appointment&&delta<0?'redeem':'adjust';const r=await bonusAdd(q,client,a.id,delta,op,reason,key,appointment,s!.bonus_validity_days);for(const allocation of allocations)await q.query('INSERT INTO bonus_allocations(debit_ledger_id,lot_id,units) VALUES($1,$2,$3)',[r!.id,allocation.lotId,allocation.units]);await audit(q,a,op,'bonus',r!.id,{reason,delta,appointment});return r;
  });
 }
 async inbox(id:string){return (await db.query('SELECT id,kind,body,read_at,created_at FROM notifications WHERE client_id=$1 ORDER BY created_at DESC LIMIT 100',[id])).rows;}
 async readInbox(id:string){await db.query('UPDATE notifications SET read_at=coalesce(read_at,now()) WHERE client_id=$1',[id]);return {ok:true};}
 async deletion(id:string){await tx(async q=>{await lockClient(q,id);await q.query('INSERT INTO account_deletion_requests(client_id) VALUES($1) ON CONFLICT DO NOTHING',[id]);await q.query('UPDATE sessions SET revoked_at=now() WHERE client_id=$1',[id]);});return {requested:true};}
}
