const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { createRequire } = require('node:module');
const { resolve } = require('node:path');

async function checkExpenseOwnerActions(api, fixture, accounts, db, deletedId, categoryId, originalJob) {
  const { pool, role } = db;
  const { owner, trader, worker } = accounts;
  const token = owner.accessToken;
  const other = await api('/auth/login', { status:201, json:{phone:'0004',password:fixture.password} });
  const fields = {warehouseId:fixture.warehouse,amount:'45.80',currency:'USD',expenseDate:'2027-01-02',categoryId,
    customerId:null,orderId:null,invoiceFileId:null,noInvoiceNote:'Synthetic receipt exception'};
  const record = await api('/expenses',{token,status:201,json:{...fields,clientOperationId:randomUUID()}});
  const body = {...fields,version:record.version};
  await api('/expenses/'+record.id,{token:other.accessToken,method:'PATCH',json:body,status:404});
  await api('/expenses/'+record.id,{token:other.accessToken,method:'DELETE',json:{version:record.version},status:404});

  const warehouseRecord=await api('/expenses',{token,status:201,json:{...fields,warehouseId:fixture.unassigned,clientOperationId:randomUUID()}});
  const limited=randomUUID();
  await pool.query(`INSERT INTO users(id,tenant_id,name,phone,role,password_hash)
    SELECT $1,tenant_id,'Limited expense owner','0007','owner',password_hash FROM users WHERE id=$2`,[limited,owner.user.id]);
  await pool.query('INSERT INTO memberships(tenant_id,user_id,warehouse_id) VALUES($1,$2,$3)',[owner.user.tenantId,limited,fixture.warehouse]);
  const limitedOwner=await api('/auth/login',{status:201,json:{phone:'0007',password:fixture.password}});
  await api('/expenses/'+warehouseRecord.id,{token:limitedOwner.accessToken,method:'PATCH',json:{...body,version:warehouseRecord.version},status:404});
  await api('/expenses/'+warehouseRecord.id,{token:limitedOwner.accessToken,method:'DELETE',json:{version:warehouseRecord.version},status:404});

  async function as(actor, run) {
    const client=await pool.connect();
    try { await client.query('BEGIN');await client.query('SET LOCAL ROLE "'+role+'"');
      await client.query("SELECT set_config('app.tenant_id',$1,true),set_config('app.user_id',$2,true)",[actor.user.tenantId,actor.user.id]);
      return await run(client);
    } finally { await client.query('ROLLBACK');client.release(); }
  }
  for(const actor of [trader,worker,other]) {
    await as(actor, async client => assert.equal((await client.query('UPDATE expenses SET amount=99 WHERE id=$1',[record.id])).rowCount,0,'RLS denies unauthorized mutation'));
  }
  await as(limitedOwner, async client=>assert.equal((await client.query('UPDATE expenses SET amount=99 WHERE id=$1',[warehouseRecord.id])).rowCount,0));
  await assert.rejects(as(owner,client=>client.query('DELETE FROM expenses WHERE id=$1',[record.id])),error=>error.code==='42501');
  await assert.rejects(as(owner,client=>client.query('UPDATE expenses SET warehouse_id=$2 WHERE id=$1',[record.id,fixture.unassigned])),error=>error.code==='42501');

  const pendingJob=randomUUID();
  await pool.query(`INSERT INTO export_jobs(id,tenant_id,warehouse_id,kind,filters,requested_by,created_by,status,expense_version,storage_provider,object_key,file_name)
    SELECT $1,tenant_id,warehouse_id,'expense_pdf',$2,requested_by,created_by,'completed',$3,storage_provider,object_key,file_name FROM export_jobs WHERE id=$4`,
    [pendingJob,JSON.stringify({expenseId:record.id}),record.version,originalJob]);
  await api('/exports/'+pendingJob+'/file',{token,status:409});
  await api('/warehouses/'+fixture.warehouse+'/expenses/'+record.id+'/documents/'+pendingJob+'/email',{token,status:404});
  await pool.query(`INSERT INTO document_email_deliveries(tenant_id,warehouse_id,document_job_id,recipient,status,due_at)
    VALUES($1,$2,$3,'synthetic@example.test','queued',now()+interval '1 day')`,[owner.user.tenantId,fixture.warehouse,pendingJob]);
  try {
    await api('/expenses/'+record.id,{token,method:'PATCH',json:body,status:409});
    await api('/expenses/'+record.id,{token,method:'DELETE',json:{version:record.version},status:409});
  } finally {
    await pool.query('DELETE FROM document_email_deliveries WHERE document_job_id=$1',[pendingJob]);
    await pool.query('DELETE FROM export_jobs WHERE id=$1',[pendingJob]);
  }
  for(const invalid of [{expenseDate:'2027-02-30'},{currency:'usd'},{invoiceFileId:randomUUID(),noInvoiceNote:null},{categoryId:randomUUID()}]) {
    await api('/expenses/'+record.id,{token,method:'PATCH',json:{...body,...invalid},status:invalid.invoiceFileId||invalid.categoryId?404:400});
  }
  await api('/expense-categories/'+categoryId,{token,method:'PATCH',json:{active:false}});
  const race=await Promise.all([46,47].map(amount=>api('/expenses/'+record.id,{token,method:'PATCH',json:{...body,amount:String(amount)},status:[200,409]})));
  assert.equal(race.filter(result=>result.id===record.id).length,1,'Exactly one concurrent correction wins');
  const changed=await api('/expenses/'+record.id,{token});assert.equal(changed.version,record.version+1);
  const invoice=(await pool.query('SELECT invoice_file_id FROM expenses WHERE id=$1',[deletedId])).rows[0].invoice_file_id;
  const replacement=await api('/expenses/'+record.id,{token,method:'PATCH',json:{...body,version:changed.version,invoiceFileId:invoice,noInvoiceNote:null}});
  assert.equal(replacement.invoiceFileId,invoice);assert.equal(replacement.noInvoiceNote,null);
  await api('/expense-categories/'+categoryId,{token,method:'PATCH',json:{active:true}});
  const races=await Promise.all([
    api('/expenses/'+record.id,{token,method:'PATCH',json:{...body,version:replacement.version},status:[200,404,409]}),
    api('/expenses/'+record.id,{token,method:'DELETE',json:{version:replacement.version},status:[204,409]})
  ]);
  const current=(await pool.query('SELECT * FROM expenses WHERE id=$1',[record.id])).rows[0];
  assert.equal(current.version,replacement.version+1,'Edit/delete race changes one revision only');
  assert.equal(races.filter(item=>item?.statusCode===409).length+(races[0]?.statusCode===404?1:0),1);
  const retained=(await pool.query('SELECT deleted_at,invoice_file_id FROM expenses WHERE id=$1',[deletedId])).rows[0];
  assert.ok(retained.deleted_at);assert.ok(retained.invoice_file_id,'Deleted invoice metadata retained');
  assert.ok((await pool.query('SELECT 1 FROM files WHERE id=$1',[retained.invoice_file_id])).rowCount);
  const audit=await pool.query("SELECT action,before,after FROM audit_events WHERE entity='expense' AND entity_id=$1",[deletedId]);
  assert.ok(audit.rows.some(row=>row.action==='expense.updated'&&row.before&&row.after));
  assert.ok(audit.rows.some(row=>row.action==='expense.deleted'&&row.before));
  const server=createRequire(resolve(__dirname,'../../server/package.json'));
  const sheet=await as(owner,client=>server('./dist/modules/exports/reports/builders').expenses(client,fixture.warehouse,{}));
  const number=(await pool.query('SELECT expense_no FROM expenses WHERE id=$1',[deletedId])).rows[0].expense_no;
  assert.ok(!sheet.rows.some(row=>row.expenseNo===number),'Deleted expense absent from period report');
  assert.deepEqual(await server('./dist/platform/migrator').runMigrations(pool,role),[],'Migration rerun is empty');
  console.log('PASS expense owner security: tenant/warehouse gates and RLS, immutable scope/hard-delete denial, queued-mail guard, invalid references/dates, inactive-category retention, concurrent edit/delete, invoice replacement, retained audit/evidence and report exclusion.');
}
module.exports={checkExpenseOwnerActions};
