import {Injectable,OnModuleDestroy,ServiceUnavailableException} from '@nestjs/common';
import {Client,RemoteAuth} from 'whatsapp-web.js';
import QRCode from 'qrcode';
import {createCipheriv,createDecipheriv,randomBytes} from 'crypto';
import {mkdir,readFile,writeFile} from 'fs/promises';
import {join} from 'path';
import {db,one} from './db';
class EncryptedStore {
 constructor(private root:string,private key:Buffer){}
 async sessionExists({session}:{session:string}){return !!await one(db,'SELECT session_name FROM whatsapp_session WHERE session_name=$1',[session]);}
 async save({session}:{session:string}){
   const iv=randomBytes(12),cipher=createCipheriv('aes-256-gcm',this.key,iv);
   cipher.setAAD(Buffer.from(session));
   const raw=await readFile(join(this.root,session+'.zip')), ciphertext=Buffer.concat([cipher.update(raw),cipher.final()]);
   await db.query('INSERT INTO whatsapp_session(session_name,ciphertext,iv,tag) VALUES($1,$2,$3,$4) ON CONFLICT(session_name) DO UPDATE SET ciphertext=excluded.ciphertext,iv=excluded.iv,tag=excluded.tag,updated_at=now()',[session,ciphertext,iv,cipher.getAuthTag()]);
 }
 async extract({session,path}:{session:string,path:string}){
   const row=await one(db,'SELECT ciphertext,iv,tag FROM whatsapp_session WHERE session_name=$1',[session]);if(!row)throw Error('SESSION_MISSING');
   const decipher=createDecipheriv('aes-256-gcm',this.key,row.iv);decipher.setAAD(Buffer.from(session));decipher.setAuthTag(row.tag);
   await writeFile(path,Buffer.concat([decipher.update(row.ciphertext),decipher.final()]),{mode:0o600});
 }
 async delete({session}:{session:string}){await db.query('DELETE FROM whatsapp_session WHERE session_name=$1',[session]);}
}
@Injectable()
export class WhatsAppService implements OnModuleDestroy {
 private client?:Client;
 private state='disconnected';
 private qr?:string;
 private qrExpires=0;
 private generation=0;
 private testCodes=new Map<string,{code:string,expires:number}>();
 private sessionSaved=false;
 get mode(){return process.env.OTP_PROVIDER||'disabled';}
 status(){return {provider:this.mode,state:this.state,qr:this.qrExpires>Date.now()?this.qr:null,qrExpiresAt:this.qrExpires||null,persisted:this.sessionSaved};}
 async connect(){
   if(this.mode!=='whatsapp-web')throw new ServiceUnavailableException('WHATSAPP_DISABLED');
   if(this.client)return this.status();
   const key=Buffer.from(process.env.WHATSAPP_SESSION_KEY||'','base64');if(key.length!==32)throw new ServiceUnavailableException('WHATSAPP_KEY_MISSING');
   const root=process.env.WHATSAPP_TMP_DIR||'/tmp/padel-whatsapp';await mkdir(root,{recursive:true,mode:0o700});
   const store=new EncryptedStore(root,key);this.sessionSaved=await store.sessionExists({session:'RemoteAuth-sai'});
   const g=++this.generation;this.state='connecting';this.qr=undefined;
   const client=new Client({authStrategy:new RemoteAuth({clientId:'sai',dataPath:root,store,backupSyncIntervalMs:60000}),puppeteer:{headless:true,executablePath:process.env.CHROMIUM_PATH||undefined,args:['--disable-dev-shm-usage',...(process.env.CHROMIUM_NO_SANDBOX==='1'?['--no-sandbox']:[])]}});
   this.client=client;
   client.on('qr',async code=>{if(g!==this.generation)return;try{const image=await QRCode.toDataURL(code,{width:320,margin:2});if(g===this.generation){this.qr=image;this.qrExpires=Date.now()+55000;this.state='qr';}}catch{this.state='error';}});
   client.on('authenticated',()=>{if(g===this.generation){this.state='authenticated';this.qr=undefined;}});
   client.on('ready',()=>{if(g===this.generation){this.state='ready';this.qr=undefined;}});
   client.on('remote_session_saved',()=>{if(g===this.generation)this.sessionSaved=true;});
   const fail=()=>{if(g===this.generation){this.state='disconnected';this.qr=undefined;this.client=undefined;this.sessionSaved=false;void client.destroy().catch(()=>{});}};
   client.on('auth_failure',fail);client.on('disconnected',fail);
   void client.initialize().catch(()=>{if(g===this.generation){this.state='error';this.client=undefined;void client.destroy().catch(()=>{});}});
   return this.status();
 }
 async disconnect(){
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
 async onModuleDestroy(){++this.generation;await this.client?.destroy().catch(()=>{});}
}
