import {createHash,createHmac,randomBytes,scryptSync,timingSafeEqual} from 'crypto';
import {BadRequestException} from '@nestjs/common';
export const sha=(s:string)=>createHash('sha256').update(s).digest('hex');
export const token=()=>randomBytes(32).toString('base64url');
export function secret(name:string){const s=process.env[name];if(!s||s.length<32||(process.env.NODE_ENV==='production'&&s.startsWith('replace_')))throw Error(name+' must be >=32 characters');return s;}
export function mac(s:string,key:string){return createHmac('sha256',key).update(s).digest('hex');}
export function same(a:string,b:string){const aa=Buffer.from(a),bb=Buffer.from(b);return aa.length===bb.length&&timingSafeEqual(aa,bb);}
export function phone(v:unknown){if(typeof v!=='string')throw new BadRequestException('PHONE_INVALID');const p=v.trim().replace(/[\s()-]/g,'').replace(/^8(?=\d{10}$)/,'+7');if(!/^\+[1-9]\d{7,14}$/.test(p))throw new BadRequestException('PHONE_INVALID');return p;}
export function string(v:unknown,max=100,min=1){if(typeof v!=='string'||v.trim().length<min||v.length>max)throw new BadRequestException('INVALID_INPUT');return v.trim();}
export function int(v:unknown,min:number,max:number){if(typeof v!=='number'||!Number.isSafeInteger(v)||v<min||v>max)throw new BadRequestException('INVALID_INPUT');return v;}
export function uuid(v:unknown){if(typeof v!=='string'||!/^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/i.test(v))throw new BadRequestException('INVALID_ID');return v;}
export function time(v:unknown){if(typeof v!=='string'||!/^\d{4}-\d\d-\d\dT\d\d:\d\d(:\d\d(\.\d{1,3})?)?(Z|[+-]\d\d:\d\d)$/.test(v)||!Number.isFinite(Date.parse(v)))throw new BadRequestException('INVALID_TIME');return new Date(v);}
export function date(v:unknown){if(typeof v!=='string'||!/^\d{4}-\d\d-\d\d$/.test(v)||!Number.isFinite(Date.parse(v))||new Date(v).toISOString().slice(0,10)!==v)throw new BadRequestException('INVALID_DATE');return v;}
export function passwordHash(password:string){const salt=randomBytes(16).toString('hex');return salt+':'+scryptSync(password,salt,64).toString('hex');}
export function passwordVerify(password:string,hash:string){try{const [salt,digest]=hash.split(':');return same(scryptSync(password,salt,64).toString('hex'),digest);}catch{return false;}}
