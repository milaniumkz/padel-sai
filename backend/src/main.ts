import 'reflect-metadata';
import {Inject,Controller,Get,Post,Body,Param,Query,Headers,Req,Module,ExceptionFilter,Catch,ArgumentsHost,HttpException} from '@nestjs/common';
import {NestFactory} from '@nestjs/core';import {NestExpressApplication} from '@nestjs/platform-express';import helmet from 'helmet';
import {resolve} from 'path';
import {AuthService} from './auth';import {WhatsAppService} from './whatsapp';import {ClubService} from './club';import {StaffService} from './staff';
import {db} from './db';import {PushService} from './push';import {secret} from './security';import {accountSupport,publicLinks} from './release';
const clients:['client']=['client'], staff:['admin','reception']=['admin','reception'],admins:['admin']=['admin'];
@Controller('api/v1')
class Api{
 constructor(@Inject(AuthService) private auth:AuthService,@Inject(ClubService) private club:ClubService,@Inject(StaffService) private s:StaffService,@Inject(WhatsAppService) private wa:WhatsAppService,@Inject(PushService) private push:PushService){}
 @Get('public/links') publicLinks(){return publicLinks();}
 @Get('account/support') accountSupport(){return {url:accountSupport()};}
 @Get('health') async health(){await db.query('SELECT 1');return {ok:true};}
 @Post('auth/request') async request(@Body() b:any,@Req() req:any){return this.auth.issue(b.phone,req.ip);}
 @Post('auth/verify') async verify(@Body() b:any,@Req() req:any){return this.auth.verify(b.phone,b.code,b.challengeId,b.accept,req.ip);}
 @Post('auth/staff') staffLogin(@Body() b:any,@Req() r:any){return this.auth.staffLogin(b.username,b.password,r.ip);}
 @Post('auth/revoke-pending') revokePending(@Body() b:any,@Req() r:any){return this.auth.revokePending(b.proof,r.ip);}
 @Post('auth/logout') logout(@Headers('authorization') h:string){return this.auth.revoke(h);}
 @Get('me') async me(@Headers('authorization') h:string){return this.club.me((await this.auth.actor(h,clients)).id);}
 @Post('me/profile') async profile(@Headers('authorization') h:string,@Body() b:any){return this.club.profile((await this.auth.actor(h,clients)).id,b);}
 @Post('me/delete') async delete(@Headers('authorization') h:string){return this.club.deletion((await this.auth.actor(h,clients)).id);}
 @Get('slots') async slots(@Headers('authorization') h:string,@Query('date') d:string){await this.auth.actor(h,[...clients,...staff]);return this.club.availability(d);}
 @Get('bookings') async bookings(@Headers('authorization') h:string){return this.club.bookings((await this.auth.actor(h,clients)).id);}
 @Post('bookings') async book(@Headers('authorization') h:string,@Body() b:any){return this.club.book(await this.auth.actor(h,[...clients,...staff]),b);}
 @Post('bookings/:id/cancel') async cancel(@Headers('authorization') h:string,@Param('id') id:string){return this.club.cancel(await this.auth.actor(h,[...clients,...staff]),id);}
 @Post('me/qr') async qr(@Headers('authorization') h:string){return this.club.qr((await this.auth.actor(h,clients)).id);}
 @Get('me/bonuses') async bonuses(@Headers('authorization') h:string){return this.club.bonuses((await this.auth.actor(h,clients)).id);}
 @Post('me/push-token') async pushToken(@Headers('authorization') h:string,@Body() b:any){return this.push.register((await this.auth.actor(h,clients)).id,h,b);}
 @Get('me/inbox') async inbox(@Headers('authorization') h:string){return this.club.inbox((await this.auth.actor(h,clients)).id);}
 @Post('me/inbox/read') async readInbox(@Headers('authorization') h:string){return this.club.readInbox((await this.auth.actor(h,clients)).id);}
 @Get('admin/courts') async courts(@Headers('authorization') h:string){await this.auth.actor(h,staff);return this.s.courts();}
 @Post('admin/courts') async saveCourt(@Headers('authorization') h:string,@Body() b:any){return this.s.saveCourt(await this.auth.actor(h,admins),b);}
 @Get('admin/plans') async plans(@Headers('authorization') h:string){await this.auth.actor(h,staff);return this.s.plans();}
 @Post('admin/plans') async savePlan(@Headers('authorization') h:string,@Body() b:any){return this.s.savePlan(await this.auth.actor(h,admins),b);}
 @Get('admin/settings') async settings(@Headers('authorization') h:string){await this.auth.actor(h,admins);return this.club.settings();}
 @Post('admin/settings') async saveSettings(@Headers('authorization') h:string,@Body() b:any){return this.s.settings(await this.auth.actor(h,admins),b);}
 @Get('admin/staff') async listStaff(@Headers('authorization') h:string){await this.auth.actor(h,admins);return this.s.listStaff();}
 @Post('admin/staff/:id') async editStaff(@Headers('authorization') h:string,@Param('id') id:string,@Body() b:any){return this.s.editStaff(await this.auth.actor(h,admins),id,b);}
 @Get('admin/visits') async visits(@Headers('authorization') h:string,@Query('date') d:string){await this.auth.actor(h,staff);return this.s.visits(d);}
 @Post('admin/staff') async createStaff(@Headers('authorization') h:string,@Body() b:any){return this.s.staff(await this.auth.actor(h,admins),b);}
 @Get('admin/schedule') async schedule(@Headers('authorization') h:string,@Query('date') d:string){await this.auth.actor(h,staff);return this.s.schedule(d);}
 @Post('admin/block') async block(@Headers('authorization') h:string,@Body() b:any){return this.s.block(await this.auth.actor(h,staff),b);}
 @Post('admin/block/:id/cancel') async unblock(@Headers('authorization') h:string,@Param('id') id:string){return this.s.unblock(await this.auth.actor(h,staff),id);}
 @Get('admin/customer') async customer(@Headers('authorization') h:string,@Query('phone') p:string){await this.auth.actor(h,staff);return this.s.customer(p);}
 @Post('admin/membership') async membership(@Headers('authorization') h:string,@Body() b:any){return this.s.activate(await this.auth.actor(h,admins),b);}
 @Post('admin/checkin') async checkin(@Headers('authorization') h:string,@Body() b:any){return this.club.checkin(await this.auth.actor(h,staff),b.qr,b.phone,b.minutes);}
 @Post('admin/bookings/:id/no-show') async noShow(@Headers('authorization') h:string,@Param('id') id:string){return this.club.noShow(await this.auth.actor(h,staff),id);}
 @Post('admin/bookings/:id/refund-confirmed') async refund(@Headers('authorization') h:string,@Param('id') id:string,@Body() b:any){return this.club.refundPaid(await this.auth.actor(h,admins),id,b);}
 @Post('admin/bookings/:id/paid') async paid(@Headers('authorization') h:string,@Param('id') id:string){return this.club.markPaid(await this.auth.actor(h,staff),id);}
 @Get('admin/customer/:id/bonuses') async staffBonuses(@Headers('authorization') h:string,@Param('id') id:string){await this.auth.actor(h,staff);return this.club.bonuses(id,true);}
 @Post('admin/bonus') async changeBonus(@Headers('authorization') h:string,@Body() b:any){return this.club.bonusChange(await this.auth.actor(h,staff),b);}
 @Get('admin/deletions') async deletions(@Headers('authorization') h:string){await this.auth.actor(h,admins);return this.s.deletionRequests();}
 @Post('admin/deletions/:id/complete') async deletionComplete(@Headers('authorization') h:string,@Param('id') id:string){return this.s.completeDeletion(await this.auth.actor(h,admins),id);}
 @Get('admin/audit') async audits(@Headers('authorization') h:string){await this.auth.actor(h,admins);return this.s.audit();}
 @Get('admin/whatsapp') async waStatus(@Headers('authorization') h:string){await this.auth.actor(h,admins);return this.wa.status();}
 @Post('admin/whatsapp/connect') async waConnect(@Headers('authorization') h:string){await this.auth.actor(h,admins);return this.wa.connect();}
 @Post('admin/whatsapp/disconnect') async waDisconnect(@Headers('authorization') h:string){await this.auth.actor(h,admins);return this.wa.disconnect();}
}
@Module({controllers:[Api],providers:[AuthService,ClubService,StaffService,WhatsAppService,PushService]})
export class AppModule{}
@Catch()
class SafeErrorFilter implements ExceptionFilter{
 catch(e:unknown,host:ArgumentsHost){const res=host.switchToHttp().getResponse();if(e instanceof HttpException){res.status(e.getStatus()).json({error:typeof e.message==='string'?e.message:'REQUEST_FAILED'});return;}const code=(e as any)?.code;if(code==='23505'||code==='23P01'){res.status(409).json({error:'CONFLICT'});return;}if(typeof code==='string'&&/^22|23/.test(code)){res.status(400).json({error:'INVALID_INPUT'});return;}console.error('Request failed',typeof code==='string'&&/^[A-Z0-9]{5}$/.test(code)?code:'INTERNAL');res.status(500).json({error:'INTERNAL_ERROR'});}
}
export async function bootstrap(port=Number(process.env.PORT||3000)){
 if(process.env.NODE_ENV!=='test'&&process.env.OTP_PROVIDER==='test')throw Error('TEST_OTP_PROHIBITED');
 secret('OTP_HMAC_SECRET');secret('QR_HMAC_SECRET');if(!process.env.DATABASE_URL||(process.env.NODE_ENV==='production'&&process.env.DATABASE_URL.includes('replace_with_random_')))throw Error('DATABASE_URL required and must be configured');
 const app=await NestFactory.create<NestExpressApplication>(AppModule,{logger:['error','warn'],bodyParser:true});
 if(process.env.TRUST_LOCAL_PROXY==='1')app.set('trust proxy',1);
 app.enableShutdownHooks();app.use(helmet({contentSecurityPolicy:{directives:{defaultSrc:["'self'"],imgSrc:["'self'",'data:'],connectSrc:["'self'"],scriptSrc:["'self'"],styleSrc:["'self'"]}}}));
 app.use((req:any,res:any,next:any)=>{res.setHeader('Cache-Control','no-store');next();});
 const origin=process.env.WEB_ORIGIN;if(origin)app.enableCors({origin,methods:['GET','POST'],allowedHeaders:['Authorization','Content-Type'],credentials:false});
 app.useGlobalFilters(new SafeErrorFilter());app.useStaticAssets(resolve('public'),{prefix:'/admin/',index:'index.html'});app.useStaticAssets(resolve('account'),{prefix:'/account/',index:'index.html'});await app.listen(port,process.env.HOST||'127.0.0.1');return app;
}
if(require.main===module){bootstrap().catch(e=>{console.error('Startup failed',e.message);process.exitCode=1;});}
