import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

const admin='10000000-0000-0000-0000-000000000001';
const professional='10000000-0000-0000-0000-000000000002';

test('despesas podem ser editadas e excluídas somente pela administradora',async()=>{
 const db=new PGlite();
 await db.exec(`create role anon; create role authenticated; create schema auth; create table auth.users(id uuid primary key); create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$; grant usage on schema auth,public to authenticated,anon; grant execute on function auth.uid() to authenticated,anon;`);
 await db.exec(await readFile('supabase/migrations/001_initial.sql','utf8'));
 await db.exec(await readFile('supabase/migrations/020_expense_management.sql','utf8'));
 await db.exec(`insert into auth.users values('${admin}'),('${professional}'); insert into public.profiles(id,full_name,role) values('${admin}','Dra. Kamila','admin'),('${professional}','Profissional','professional');`);
 const actor=async id=>{await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[id]);await db.exec('set role authenticated');};
 const q=async(sql,params=[])=>(await db.query(sql,params)).rows;
 await actor(admin);
 const id=(await q("insert into expenses(description,amount_cents,paid_on) values('Material',1000,current_date) returning id"))[0].id;
 await actor(professional);
 await assert.rejects(q("select manage_expense($1,'update','Alterada',2000,current_date)",[id]));
 await assert.rejects(q("select manage_expense($1,'delete',null,null,null)",[id]));
 await actor(admin);
 await q("select manage_expense($1,'update','Material clínico',2590,current_date)",[id]);
 assert.deepEqual((await q('select description,amount_cents from expenses where id=$1',[id]))[0],{description:'Material clínico',amount_cents:2590});
 await q("select manage_expense($1,'delete',null,null,null)",[id]);
 assert.equal((await q('select * from expenses where id=$1',[id])).length,0);
 assert.equal(Number((await q("select count(*) total from audit_logs where entity='expenses' and record_id=$1",[id]))[0].total),3);
 await db.close();
});
