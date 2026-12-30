import {Pool,PoolClient,QueryResultRow} from 'pg';
const poolMax=Number(process.env.DB_POOL_MAX||15);
if(!Number.isInteger(poolMax)||poolMax<1||poolMax>30)throw Error('DB_POOL_MAX must be 1..30');
export const db=new Pool({connectionString:process.env.DATABASE_URL, max:poolMax, connectionTimeoutMillis:5000, statement_timeout:10000,idleTimeoutMillis:30000});
export async function tx<T>(fn:(q:PoolClient)=>Promise<T>):Promise<T>{
 const c=await db.connect();
 try{await c.query('BEGIN'); const v=await fn(c); await c.query('COMMIT');return v;}
 catch(e){await c.query('ROLLBACK');throw e;}finally{c.release();}
}
export type Q=Pick<PoolClient,'query'>;
export async function one<T extends QueryResultRow=any>(q:Q,sql:string,args:any[]=[]):Promise<T|undefined>{return (await q.query<T>(sql,args)).rows[0];}
