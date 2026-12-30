export function accountSupport(raw=process.env.ACCOUNT_SUPPORT_URL):string|null {
 if(!raw)return null;
 try {
  const u=new URL(raw);
  if(u.protocol==='https:'&&u.hostname.includes('.')&&!u.username&&!u.password)return u.href;
  if(u.protocol==='mailto:'&&!u.search&&!u.hash&&/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(u.pathname))return u.href;
 }catch{/* invalid config */}
 return null;
}
function httpsLink(raw:string|undefined){try{if(!raw)return null;const u=new URL(raw);return u.protocol==='https:'&&u.hostname.includes('.')&&!u.username&&!u.password?u.href:null;}catch{return null;}}
export function publicLinks(){return {supportUrl:accountSupport(),privacyUrl:httpsLink(process.env.PUBLIC_PRIVACY_URL),termsUrl:httpsLink(process.env.PUBLIC_TERMS_URL)};}
export function releasePreflight(){
 if(!accountSupport())throw Error('ACCOUNT_SUPPORT_URL must be a club-controlled public HTTPS or mailto contact');
 if(process.env.OTP_PROVIDER!=='whatsapp-web')throw Error('Authorized WhatsApp provider must be configured for release');
 if(!publicLinks().privacyUrl)throw Error('PUBLIC_PRIVACY_URL is required');
 if(!publicLinks().termsUrl)throw Error('PUBLIC_TERMS_URL is required');
 if(process.env.FCM_ENABLED!=='1'||process.env.FCM_PROJECT_ID!=='padel-sai-milanium')throw Error('PADEL SAI cloud messaging must be enabled for release');
}
if(require.main===module){try{releasePreflight();console.log('Required release configuration present; live delivery and contact verification still required.');}catch(e:any){console.error(e.message);process.exitCode=1;}}
