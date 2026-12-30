import {db,tx} from './db';
import {readdirSync,readFileSync} from 'fs';
import {createHash} from 'crypto';
async function run(){
 await tx(async q=>{
 await q.query('SELECT pg_advisory_xact_lock(5241941)');
 await q.query('CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY, digest char(64) NOT NULL, applied_at timestamptz NOT NULL DEFAULT now())');
 for(const file of readdirSync('migrations').filter(x=>x.endsWith('.sql')).sort()){
 const sql=readFileSync('migrations/'+file,'utf8'),digest=createHash('sha256').update(sql).digest('hex');
 const prev=await q.query('SELECT digest FROM schema_migrations WHERE name=$1',[file]);
 if(prev.rowCount){if(prev.rows[0].digest!==digest)throw Error('Migration digest mismatch '+file);continue;}
 await q.query(sql);await q.query('INSERT INTO schema_migrations(name,digest) VALUES($1,$2)',[file,digest]);console.log('Applied '+file);
 }
 });
}
run().catch(e=>{console.error(e.message);process.exitCode=1}).finally(()=>db.end());
