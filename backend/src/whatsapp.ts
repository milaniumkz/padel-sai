import {Injectable,OnModuleDestroy,ServiceUnavailableException} from '@nestjs/common';
import {Client,RemoteAuth} from 'whatsapp-web.js';
import QRCode from 'qrcode';
import {createCipheriv,createDecipheriv,randomBytes} from 'crypto';
import {mkdir,readFile,writeFile,stat} from 'fs/promises';
import {join} from 'path';
import {db,one} from './db';
function numberSetting(name:string,fallback:number,min:number,max:number){const n=Number(process.env[name]||fallback);return Number.isInteger(n)&&n>=min&&n<=max?n:fallback;}
export class EncryptedStore {
 constructor(private root:string,private key:Buffer){}
 async sessionExists({session}:{session:string}){return !!await one(db,'SELECT session_name FROM whatsapp_session WHERE session_name=$1',[session]);}
 async save({session}:{session:string}){
   const iv=randomBytes(12),cipher=createCipheriv('aes-256-gcm',this.key,iv);
   cipher.setAAD(Buffer.from(session));
   const archive=join(this.root,session+'.zip');const limit=numberSetting('WHATSAPP_SESSION_MAX_BYTES',64*1024*1024,1024*1024,128*1024*1024);if((await stat(archive)).size>limit)throw Error('SESSION_ARCHIVE_TOO_LARGE');
   const raw=await readFile(archive);if(raw.length>limit)throw Error('SESSION_ARCHIVE_TOO_LARGE');const ciphertext=Buffer.concat([cipher.update(raw),cipher.final()]);
   await db.query('INSERT INTO whatsapp_session(session_name,ciphertext,iv,tag) VALUES($1,$2,$3,$4) ON CONFLICT(session_name) DO UPDATE SET ciphertext=excluded.ciphertext,iv=excluded.iv,tag=excluded.tag,updated_at=now()',[session,ciphertext,iv,cipher.getAuthTag()]);
 }
 async extract({session,path}:{session:string,path:string}){
   const limit=numberSetting('WHATSAPP_SESSION_MAX_BYTES',64*1024*1024,1024*1024,128*1024*1024);
   const row=await one(db,'SELECT ciphertext,iv,tag FROM whatsapp_session WHERE session_name=$1 AND octet_length(ciphertext)<=$2',[session,limit]);if(!row)throw Error('SESSION_MISSING');
   const decipher=createDecipheriv('aes-256-gcm',this.key,row.iv);decipher.setAAD(Buffer.from(session));decipher.setAuthTag(row.tag);
   await writeFile(path,Buffer.concat([decipher.update(row.ciphertext),decipher.final()]),{mode:0o600});
 }
 async delete({session}:{session:string}){await db.query('DELETE FROM whatsapp_session WHERE session_name=$1',[session]);}
}
// RemoteAuth schedules asynchronous periodic backups. Contain a transient quota/I/O
// error, keep the last successful encrypted archive, and never overlap backups.
export class BoundedRemoteAuth extends RemoteAuth {
 private active=true;
 private timer?:NodeJS.Timeout;
 private snapshot?:Promise<void>;
 afterAuthReady=async()=>{
   const self=this as any;
   const exists=await self.store.sessionExists({session:self.sessionName});
   if(!exists){
     await new Promise<void>(r=>{const t=setTimeout(r,60000);t.unref();});
     if(!this.active)return;
     await this.storeRemoteSession({emit:true});
   }
   if(this.active)this.timer=setInterval(()=>void this.storeRemoteSession(),300000);
 }
 async storeRemoteSession(options?:{emit?:boolean}){
   if(!this.active)return;
   if(this.snapshot)return this.snapshot;
   const operation=(async()=>{try{await (RemoteAuth.prototype as any).storeRemoteSession.call(this,options);}
   catch{console.error('WhatsApp session backup failed; inspect storage and previous backup health');}})();
   this.snapshot=operation;
   try{await operation;}finally{this.snapshot=undefined;}
 }
 private async stopSnapshots(){this.active=false;clearInterval(this.timer);await this.snapshot;}
 destroy=async()=>{await this.stopSnapshots();await (RemoteAuth.prototype as any).destroy.call(this);};
 disconnect=async()=>{await this.stopSnapshots();await (RemoteAuth.prototype as any).disconnect.call(this);};
}
@Injectable()
export class WhatsAppService implements OnModuleDestroy {
 private client?:Client;
 private state='disconnected';
 private qr?:string;
 private qrExpires=0;
 private generation=0;
 private lifecycle:Promise<unknown>=Promise.resolve();
 private retryAt=0;
 private stopping=false;
 protected createClient(options:ConstructorParameters<typeof Client>[0]){return new Client(options);}
 private serialize<T>(fn:()=>Promise<T>):Promise<T>{const result=this.lifecycle.then(fn,fn);this.lifecycle=result.catch(()=>{});return result;}
 private cooldown(){this.retryAt=Date.now()+numberSetting('WHATSAPP_CONNECT_COOLDOWN_MS',60000,1000,600000);}
 private testCodes=new Map<string,{code:string,expires:number}>();
 private sessionSaved=false;
 get mode(){return process.env.OTP_PROVIDER||'disabled';}
 status(){return {provider:this.mode,state:this.state,qr:this.qrExpires>Date.now()?this.qr:null,qrExpiresAt:this.qrExpires||null,persisted:this.sessionSaved,retryAfterSeconds:Math.max(0,Math.ceil((this.retryAt-Date.now())/1000))};}
 connect(){return this.serialize(()=>this.connectInternal());}
 private async connectInternal(){
   if(this.stopping)throw new ServiceUnavailableException('WHATSAPP_STOPPING');
   if(this.mode!=='whatsapp-web')throw new ServiceUnavailableException('WHATSAPP_DISABLED');
   if(this.client)return this.status();
   if(Date.now()<this.retryAt)throw new ServiceUnavailableException('WHATSAPP_RETRY_COOLDOWN');
   const key=Buffer.from(process.env.WHATSAPP_SESSION_KEY||'','base64');if(key.length!==32)throw new ServiceUnavailableException('WHATSAPP_KEY_MISSING');
   const root=process.env.WHATSAPP_TMP_DIR||'/tmp/padel-whatsapp';await mkdir(root,{recursive:true,mode:0o700});
   const store=new EncryptedStore(root,key);this.sessionSaved=await store.sessionExists({session:'RemoteAuth-sai'});
   const g=++this.generation;this.state='connecting';this.qr=undefined;
   const client=this.createClient({authStrategy:new BoundedRemoteAuth({clientId:'sai',dataPath:root,store,backupSyncIntervalMs:300000}),webVersionCache:{type:'local',path:join(root,'web-cache')},puppeteer:{headless:true,executablePath:process.env.CHROMIUM_PATH||undefined,args:['--disable-dev-shm-usage',...(process.env.CHROMIUM_NO_SANDBOX==='1'?['--no-sandbox']:[])]}});
   this.client=client;
   client.on('qr',async code=>{if(g!==this.generation)return;try{const image=await QRCode.toDataURL(code,{width:320,margin:2});if(g===this.generation){this.qr=image;this.qrExpires=Date.now()+55000;this.state='qr';}}catch{this.state='error';}});
   client.on('authenticated',()=>{if(g===this.generation){this.state='authenticated';this.qr=undefined;}});
   client.on('ready',()=>{if(g===this.generation){this.state='ready';this.qr=undefined;}});
   client.on('remote_session_saved',()=>{if(g===this.generation)this.sessionSaved=true;});
   const fail=(state='disconnected')=>{if(g!==this.generation)return;void this.serialize(async()=>{if(g!==this.generation)return;++this.generation;this.state=state;this.qr=undefined;this.qrExpires=0;this.sessionSaved=false;this.cooldown();await client.destroy().catch(()=>{});if(this.client===client)this.client=undefined;});};
   client.on('auth_failure',()=>fail());client.on('disconnected',()=>fail());
   void client.initialize().catch(()=>fail('error'));
   return this.status();
 }
 disconnect(){return this.serialize(()=>this.disconnectInternal());}
 private async disconnectInternal(){
   const c=this.client;++this.generation;this.state='disconnected';this.qr=undefined;this.qrExpires=0;this.client=undefined;this.sessionSaved=false;
   if(c){try{await c.logout();}catch{console.error('WhatsApp remote logout failed; remove linked device in phone');}finally{await c.destroy().catch(()=>{});}}
   await db.query("DELETE FROM whatsapp_session WHERE session_name='RemoteAuth-sai'");return this.status();
 }
 async send(phone:string,code:string){
   if(this.mode==='test'&&process.env.NODE_ENV==='test'){this.testCodes.set(phone,{code,expires:Date.now()+300000});return;}
   if(this.mode!=='whatsapp-web'||!this.client||this.state!=='ready')throw new ServiceUnavailableException('WHATSAPP_NOT_CONNECTED');
   const canonical=phone.slice(1);const id=await this.client.getNumberId(canonical);
   if(!id)throw new ServiceUnavailableException('OTP_UNDELIVERABLE');
   await this.client.sendMessage(id._serialized,'PADEL SAI: код входа '+code+'. Действует 5 минут. Никому не сообщайте его.');
 }
 consumeTestCode(phone:string){if(this.mode!=='test'||process.env.NODE_ENV!=='test')throw Error('TEST_ONLY');const r=this.testCodes.get(phone);this.testCodes.delete(phone);return r&&r.expires>Date.now()?r.code:undefined;}
 async onModuleDestroy(){this.stopping=true;await this.serialize(async()=>{++this.generation;await this.client?.destroy().catch(()=>{});this.client=undefined;});}
}
