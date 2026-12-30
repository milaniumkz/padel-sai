import {Injectable,OnModuleInit,OnModuleDestroy,BadRequestException,UnauthorizedException} from '@nestjs/common';
import {initializeApp,applicationDefault,getApps} from 'firebase-admin/app';
import {getMessaging} from 'firebase-admin/messaging';
import {db,one,tx} from './db';import {string,sha} from './security';
@Injectable()
export class PushService implements OnModuleInit,OnModuleDestroy {
 private timer?:NodeJS.Timeout;private busy=false;
 onModuleInit(){if(process.env.FCM_ENABLED==='1'){const id=process.env.FCM_PROJECT_ID;if(id!=='padel-sai-milanium')throw Error('FCM_PROJECT_ID must identify PADEL SAI');if(!getApps().length)initializeApp({credential:applicationDefault(),projectId:id});else if(getApps()[0].options.projectId!==id)throw Error('Unexpected Firebase project');}if(process.env.NODE_ENV!=='test')this.timer=setInterval(()=>void this.tick().catch(()=>console.error('Push cycle failed')),30000);}
 onModuleDestroy(){clearInterval(this.timer);}
 async register(client:string,header:string,b:any){
 const tok=string(b.token,4096),platform=string(b.platform,10);if(!['ios','android','web'].includes(platform))throw new BadRequestException('INVALID_PLATFORM');
 const hash=sha(header.slice(7));
 await tx(async q=>{
   // Serialize with logout to stop a delayed old-account registration after revocation.
   const session=await one(q,'SELECT token_hash FROM sessions WHERE token_hash=$1 AND client_id=$2 AND revoked_at IS NULL AND expires_at>now() FOR UPDATE',[hash,client]);
   if(!session)throw new UnauthorizedException();
 await q.query("INSERT INTO push_devices(client_id,session_hash,token,platform) VALUES($1,$2,$3,$4) ON CONFLICT(token) DO UPDATE SET client_id=excluded.client_id,session_hash=excluded.session_hash,platform=excluded.platform,active=true,updated_at=CASE WHEN push_devices.client_id<>excluded.client_id OR push_devices.session_hash<>excluded.session_hash THEN now() ELSE push_devices.updated_at END",[client,hash,tok,platform]); });return {ok:true};
 }
 async tick(){
 if(this.busy)return;this.busy=true;
 try{
 await tx(async q=>{
 await q.query(`INSERT INTO notifications(client_id,kind,body,unique_key)
 SELECT client_id,'booking_reminder',jsonb_build_object('bookingId',id),'reminder:'||id FROM appointments WHERE kind='booking' AND status='confirmed' AND starts_at>now() AND starts_at<=now()+interval '2 hours' ON CONFLICT(unique_key) DO NOTHING`);
 await q.query(`INSERT INTO notifications(client_id,kind,unique_key)
 SELECT client_id,'membership_expiring','membership_expiring:'||id FROM memberships WHERE revoked_at IS NULL AND valid_until>now() AND valid_until<=now()+interval '3 days' ON CONFLICT(unique_key) DO NOTHING`);
 // Do not send old messages to devices newly bound to a different account.
 await q.query(`INSERT INTO push_delivery(notification_id,device_id)
 SELECT n.id,d.id FROM notifications n JOIN push_devices d ON d.client_id=n.client_id AND d.active AND n.created_at>=d.updated_at AND n.created_at>now()-interval '1 day' JOIN sessions s ON s.token_hash=d.session_hash AND s.revoked_at IS NULL AND s.expires_at>now()
 ON CONFLICT DO NOTHING`);
 });
 if(process.env.FCM_ENABLED!=='1')return;
 const rows=await tx(async q=>(await q.query(`WITH jobs AS (
 SELECT pd.notification_id,pd.device_id FROM push_delivery pd JOIN push_devices d ON d.id=pd.device_id AND d.active JOIN sessions s ON s.token_hash=d.session_hash AND s.revoked_at IS NULL AND s.expires_at>now() JOIN notifications n ON n.id=pd.notification_id AND n.client_id=d.client_id AND n.created_at>=d.updated_at
 WHERE pd.sent_at IS NULL AND pd.failed_at IS NULL AND pd.next_attempt_at<=now() AND pd.attempts<4 ORDER BY pd.next_attempt_at FOR UPDATE OF pd SKIP LOCKED LIMIT 20)
 UPDATE push_delivery pd SET attempts=attempts+1,next_attempt_at=now()+interval '3 minutes' FROM jobs WHERE pd.notification_id=jobs.notification_id AND pd.device_id=jobs.device_id RETURNING pd.notification_id,pd.device_id,pd.attempts`)).rows);
 for(const j of rows){
 const d=await one(db,`SELECT d.token,c.language,n.kind FROM push_devices d JOIN clients c ON c.id=d.client_id AND c.deleted_at IS NULL JOIN sessions s ON s.token_hash=d.session_hash AND s.revoked_at IS NULL AND s.expires_at>now() JOIN notifications n ON n.id=$1 AND n.client_id=d.client_id AND n.created_at>=d.updated_at WHERE d.id=$2 AND d.active`,[j.notification_id,j.device_id]);
 if(!d){await db.query('UPDATE push_delivery SET failed_at=now() WHERE notification_id=$1 AND device_id=$2',[j.notification_id,j.device_id]);continue;}
 try{
 await getMessaging().send({token:d.token,notification:{title:'PADEL SAI',body:d.language==='kk'?'Клубта жаңа хабарландыру':'Новое уведомление клуба'},data:{kind:'club_update'},android:{collapseKey:'club_update',ttl:30000},apns:{headers:{'apns-collapse-id':'club_update','apns-expiration':String(Math.floor(Date.now()/1000)+30)}},webpush:{headers:{TTL:'30'},notification:{tag:'club_update',icon:'/icons/Icon-192.png'}}});
 await db.query('UPDATE push_delivery SET sent_at=now() WHERE notification_id=$1 AND device_id=$2',[j.notification_id,j.device_id]);
 }catch(e:any){const unregistered=e?.code==='messaging/registration-token-not-registered'||e?.code==='messaging/invalid-registration-token';
 if(unregistered)await db.query('UPDATE push_devices SET active=false WHERE id=$1',[j.device_id]);
 if(unregistered||j.attempts>=4)await db.query('UPDATE push_delivery SET failed_at=now() WHERE notification_id=$1 AND device_id=$2',[j.notification_id,j.device_id]);}
 }
 }finally{this.busy=false;}
 }
}
