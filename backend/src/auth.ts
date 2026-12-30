import {Inject,Injectable,UnauthorizedException,ForbiddenException,HttpException,BadRequestException,ServiceUnavailableException} from '@nestjs/common';
import {randomInt} from 'crypto';
import {db,tx,one,Q} from './db';
import {phone,secret,mac,sha,token,same,string,passwordVerify,passwordHash} from './security';
import {WhatsAppService} from './whatsapp';
export type Actor={id:string,role:'client'|'admin'|'reception'};
@Injectable()
export class AuthService{
 constructor(@Inject(WhatsAppService) private wa:WhatsAppService){}
 async throttle(bucket:string,max:number,seconds:number,q:Q=db){
   const r=await one(q,"INSERT INTO throttle(bucket,window_start) VALUES($1,to_timestamp(floor(extract(epoch from now())/$2)*$2)) ON CONFLICT(bucket,window_start) DO UPDATE SET hits=throttle.hits+1 RETURNING hits",[sha(bucket),seconds]);
   if(r!.hits>max)throw new HttpException('RATE_LIMIT',429);
 }
 async issue(p:unknown,ip:string){
   const n=phone(p);await this.throttle('otp:ip:'+ip,25,600);await this.throttle('otp:phone:'+n,3,600);
   const code=String(randomInt(0,1000000)).padStart(6,'0'),digest=mac(n+':'+code,secret('OTP_HMAC_SECRET'));
   const challenge=await tx(async q=>{
    // Serialize concurrent issue for the same phone without storing a plaintext lookup key.
    await q.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))',[sha(n)]);
    await q.query('UPDATE otp_challenges SET consumed_at=now() WHERE phone=$1 AND consumed_at IS NULL',[n]);
    return one(q,"INSERT INTO otp_challenges(phone,digest,expires_at) VALUES($1,$2,now()+interval '5 minutes') RETURNING id",[n,digest]);
   });
   try{await this.wa.send(n,code);}catch{await db.query('UPDATE otp_challenges SET consumed_at=now() WHERE id=$1',[challenge!.id]);throw new ServiceUnavailableException('OTP_DELIVERY_UNAVAILABLE');}
   const r=await db.query('UPDATE otp_challenges SET delivery_confirmed=true WHERE id=$1 AND consumed_at IS NULL',[challenge!.id]);
   if(!r.rowCount)throw new HttpException('OTP_SUPERSEDED',409);
   return {challengeId:challenge!.id,expiresIn:300};
 }
 async verify(p:unknown,code:unknown,challengeId:unknown,accept:unknown,ip:string){
   const n=phone(p);if(typeof code!=='string'||!/^\d{6}$/.test(code)||typeof challengeId!=='string'||!/^([0-9a-f-]{36})$/i.test(challengeId))throw new BadRequestException('OTP_INVALID');
   await this.throttle('verify:ip:'+ip,60,600);await this.throttle('verify:phone:'+n,12,600);
   if(accept!==true)throw new BadRequestException('CONSENT_REQUIRED');
   const out=await tx(async q=>{
      const ch=await one(q,'SELECT *,expires_at>now() AS valid FROM otp_challenges WHERE id=$1 AND phone=$2 FOR UPDATE',[challengeId,n]);
      if(!ch||!ch.valid||ch.attempts>=5||ch.consumed_at||!ch.delivery_confirmed)return null;
      if(!same(ch.digest,mac(n+':'+code,secret('OTP_HMAC_SECRET')))){
        await q.query('UPDATE otp_challenges SET attempts=attempts+1,consumed_at=CASE WHEN attempts+1>=5 THEN now() ELSE consumed_at END WHERE id=$1',[ch.id]);return null;
      }
      await q.query('UPDATE otp_challenges SET consumed_at=now() WHERE id=$1',[ch.id]);
      const u=await one(q,'INSERT INTO clients(phone,consents_at) VALUES($1,now()) ON CONFLICT(phone) DO UPDATE SET consents_at=now() WHERE clients.deleted_at IS NULL RETURNING id,phone,name,language',[n]);
      if(!u)return null;
      // A pending deletion remains pending until club review; OTP proves possession for repeat request.
      const access=token();await q.query("INSERT INTO sessions(token_hash,client_id,expires_at,revocation_hash) VALUES($1,$2,now()+interval '90 days',$3)",[sha(access),u.id,sha(sha('padel-sai-logout-v1:'+sha(access)))]);
      return {token:access,user:u};
   });
   if(!out)throw new UnauthorizedException('OTP_INVALID_OR_EXPIRED');return out;
 }
 async staffLogin(u:unknown,p:unknown,ip:string){
   const user=string(u,80).toLowerCase(),pwd=string(p,400);
   await this.throttle('staff:ip:'+ip,20,600);await this.throttle('staff:user:'+user,6,600);
   const row=await one(db,'SELECT * FROM staff WHERE username=$1 AND active',[user]);
   // Comparable password work even for nonexistent usernames.
   const dummy='a'.repeat(32)+':'+ 'b'.repeat(128);
   if(!passwordVerify(pwd,row?.password_hash||dummy)||!row)throw new UnauthorizedException('INVALID_CREDENTIALS');
   const access=token();await db.query("INSERT INTO sessions(token_hash,staff_id,expires_at) VALUES($1,$2,now()+interval '12 hours')",[sha(access),row.id]);
   return {token:access,role:row.role};
 }
 async actor(header:string|undefined,roles:Actor['role'][]):Promise<Actor>{
   const v=/^Bearer ([A-Za-z0-9_-]{43})$/.exec(header||'');if(!v)throw new UnauthorizedException();
   const r=await one(db,"SELECT s.client_id,s.staff_id,st.role FROM sessions s LEFT JOIN staff st ON st.id=s.staff_id AND st.active LEFT JOIN clients c ON c.id=s.client_id AND c.deleted_at IS NULL WHERE token_hash=$1 AND revoked_at IS NULL AND expires_at>now() AND (st.id IS NOT NULL OR c.id IS NOT NULL)",[sha(v[1])]);
   if(!r)throw new UnauthorizedException();const a:Actor={id:r.client_id||r.staff_id,role:r.client_id?'client':r.role};
   if(!roles.includes(a.role))throw new ForbiddenException();
   return a;
 }
 private async revokeSession(q:Q,hash:string){
   await q.query('UPDATE sessions SET revoked_at=coalesce(revoked_at,now()) WHERE token_hash=$1',[hash]);
   await q.query('UPDATE push_devices SET active=false WHERE session_hash=$1',[hash]);
 }
 async revoke(header:string|undefined){
   const v=/^Bearer ([A-Za-z0-9_-]{43})$/.exec(header||'');
   if(v)await tx(q=>this.revokeSession(q,sha(v[1])));
   return {ok:true};
 }
 async revokePending(proof:unknown,ip:string){
   if(typeof proof!=='string'||! /^[a-f0-9]{64}$/.test(proof))throw new BadRequestException('INVALID_REVOCATION');
   await this.throttle('revoke:ip:'+ip,120,600);
   await tx(async q=>{
     const row=await one(q,'SELECT token_hash FROM sessions WHERE revocation_hash=$1 AND client_id IS NOT NULL FOR UPDATE',[sha(proof)]);
     if(row)await this.revokeSession(q,row.token_hash);
   });
   return {ok:true};
 }
}
