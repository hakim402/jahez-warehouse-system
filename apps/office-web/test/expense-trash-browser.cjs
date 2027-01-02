const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {setTimeout:delay}=require('node:timers/promises');
const {createRequire}=require('node:module');
const {resolve}=require('node:path');

async function checkExpenseTrash(api,fixture,accounts,browser,{pool,role},expenseId,oldJob) {
  const {owner,trader,worker}=accounts;const token=owner.accessToken;
  const {pageFor,path,click,present,capture}=browser;
  const other=await api('/auth/login',{status:201,json:{phone:'0004',password:fixture.password}});
  const limited=await api('/auth/login',{status:201,json:{phone:'0007',password:fixture.password}});
  const stored=(await pool.query('SELECT *,expense_date::text AS expense_date FROM expenses WHERE id=$1',[expenseId])).rows[0];
  const entry=async id=>(await pool.query("SELECT * FROM system_trash WHERE kind='expense' AND record_id=$1",[id])).rows[0];
  let item=await entry(expenseId);assert.ok(item);assert.equal(item.warehouse_id,fixture.warehouse);
  assert.deepEqual(item.record_data,{version:stored.version},'Trash does not duplicate cost/evidence snapshots');
  for(const actor of [trader,worker]){
    await api('/trash?kind=expense',{token:actor.accessToken,status:403});
    await api('/trash/'+item.id+'/restore',{token:actor.accessToken,method:'POST',status:403});
    await api('/trash/'+item.id,{token:actor.accessToken,method:'DELETE',status:403});
  }
  await api('/trash/'+item.id+'/restore',{token:other.accessToken,method:'POST',status:404});
  await api('/trash/'+item.id,{token:other.accessToken,method:'DELETE',status:404});
  const read=await api('/trash?kind=expense',{token});assert.ok(read.items.some(row=>row.id===item.id));
  // Direct runtime execution must also enforce owner scope, independently of HTTP guards.
  const db=await pool.connect();try{
    await db.query('BEGIN');await db.query('SET LOCAL ROLE "'+role+'"');
    await db.query("SELECT set_config('app.tenant_id',$1,true),set_config('app.user_id',$2,true)",[trader.user.tenantId,trader.user.id]);
    assert.equal((await db.query('SELECT * FROM restore_expense_from_trash($1)',[item.id])).rowCount,0);
  }finally{await db.query('ROLLBACK');db.release();}
  const page=await pageFor(owner);
  await page.evaluateOnNewDocument((sessionId,id)=>sessionStorage.setItem('jahez.office.warehouse',JSON.stringify({sessionId,id})),owner.sessionId,fixture.warehouse);
  await path(page,'/trash');await present(page,stored.expense_no);
  await page.click('#trash-actions-'+item.id);await click(page,'Restore','[role=menuitem]');
  await present(page,'Item restored.');
  assert.equal(await page.evaluate(()=>document.activeElement?.tagName),'H1','Restore returns keyboard focus to Trash heading');
  const restored=await api('/expenses/'+expenseId,{token});assert.equal(restored.version,stored.version+1);
  assert.equal(restored.amount,Number(stored.amount));assert.equal(restored.invoiceFileId,stored.invoice_file_id);
  assert.equal(restored.expenseDate,typeof stored.expense_date==='string'?stored.expense_date:stored.expense_date.toISOString().slice(0,10));
  assert.equal(await entry(expenseId),undefined);
  await api('/trash/'+item.id+'/restore',{token,method:'POST',status:404});
  await api('/exports/'+oldJob+'/file',{token,status:409});
  const server=createRequire(resolve(__dirname,'../../server/package.json'));
  const reportClient=await pool.connect();let sheet;
  try { sheet=await server('./dist/modules/exports/reports/builders').expenses(reportClient,fixture.warehouse,{}); }
  finally { reportClient.release(); }
  assert.ok(sheet.rows.some(row=>row.expenseNo===stored.expense_no),'Restore recovers report totals');
  await path(page,'/expenses?expenseId='+expenseId);await present(page,stored.expense_no);
  await page.click('#expense-actions-'+expenseId);await click(page,'View expense','[role=menuitem]');
  await present(page,'Generate expense PDF','[role=dialog]');await page.keyboard.press('Escape');
  await capture(page,'expense-restored',true);
  await api('/expenses/'+expenseId,{token,method:'DELETE',json:{version:restored.version},status:204});
  item=await entry(expenseId);
  await path(page,'/trash');await present(page,stored.expense_no);
  await page.click('#trash-actions-'+item.id);await click(page,'Delete permanently','[role=menuitem]');
  await present(page,'The financial record, evidence and audit history will be retained.','[role=dialog]');
  await capture(page,'expense-trash-permanent-confirm',true);await click(page,'Cancel','[role=dialog] button');
  assert.ok(await entry(expenseId));
  await page.click('#trash-actions-'+item.id);await click(page,'Delete permanently','[role=menuitem]');
  await click(page,'Delete permanently','[role=dialog] button');await page.waitForSelector('[role=dialog]',{hidden:true});
  await api('/trash/'+item.id+'/restore',{token,method:'POST',status:404});assert.equal(await entry(expenseId),undefined);
  const retained=(await pool.query('SELECT * FROM expenses WHERE id=$1',[expenseId])).rows[0];assert.ok(retained.deleted_at);
  assert.equal(retained.invoice_file_id,stored.invoice_file_id);
  const audits=(await pool.query("SELECT action,before,after FROM audit_events WHERE entity='expense' AND entity_id=$1",[expenseId])).rows;
  assert.ok(audits.some(row=>row.action==='expense.restored'));assert.ok(audits.some(row=>row.action==='expense.deleted'&&row.before));
  assert.ok((await pool.query('SELECT 1 FROM files WHERE id=$1',[stored.invoice_file_id])).rowCount);
  const body={warehouseId:fixture.warehouse,amount:'9.95',currency:'USD',expenseDate:'2027-01-02',categoryId:stored.category_id,noInvoiceNote:'Trash retention fixture'};
  const record=async warehouse=>api('/expenses',{token,status:201,json:{...body,warehouseId:warehouse??fixture.warehouse,clientOperationId:randomUUID()}});
  const remove=async row=>{await api('/expenses/'+row.id,{token,method:'DELETE',json:{version:row.version},status:204});return entry(row.id)};
  const foreign=await record(fixture.unassigned);const foreignEntry=await remove(foreign);
  const visible=await api('/trash?kind=expense',{token:limited.accessToken});assert.ok(!visible.items.some(row=>row.id===foreignEntry.id));
  await api('/trash/'+foreignEntry.id+'/restore',{token:limited.accessToken,method:'POST',status:404});
  await api('/trash/'+foreignEntry.id,{token:limited.accessToken,method:'DELETE',status:404});
  const expired=await record();const expiringEntry=await remove(expired);
  await pool.query("UPDATE system_trash SET expires_at=now()-interval '1 second' WHERE id=$1",[expiringEntry.id]);
  await api('/trash/'+expiringEntry.id+'/restore',{token,method:'POST',status:404});
  assert.ok(!(await api('/trash?kind=expense',{token})).items.some(row=>row.id===expiringEntry.id));
  await pool.query('SELECT purge_expired_trash()');assert.equal(await entry(expired.id),undefined);
  assert.ok((await pool.query('SELECT deleted_at FROM expenses WHERE id=$1',[expired.id])).rows[0].deleted_at);
  assert.ok((await pool.query("SELECT before FROM audit_events WHERE entity_id=$1 AND action='expense.deleted'",[expired.id])).rows[0].before,'Expiry retains financial audit');
  const race=await record();const racing=await remove(race);
  const results=await Promise.all([
    api('/trash/'+racing.id+'/restore',{token,method:'POST',status:[201,404]}),
    api('/trash/'+racing.id,{token,method:'DELETE',status:[204,404]})
  ]);
  assert.equal(results.filter(result=>result?.statusCode===404).length,1,'Restore and permanent removal have exactly one winner');
  assert.equal(await entry(race.id),undefined);
  const nearExpiry=await record();const near=await remove(nearExpiry);
  const locker=await pool.connect();try{
    await locker.query('BEGIN');await locker.query("SELECT pg_advisory_xact_lock(hashtextextended('jahez.catalog:' || $1,0))",[owner.user.tenantId]);
    await locker.query("UPDATE system_trash SET expires_at=clock_timestamp()+interval '250 milliseconds' WHERE id=$1",[near.id]);
    // Commit the expiry adjustment before blocking restore behind a separate catalog lock.
    await locker.query('COMMIT');await locker.query('BEGIN');await locker.query("SELECT pg_advisory_xact_lock(hashtextextended('jahez.catalog:' || $1,0))",[owner.user.tenantId]);
    const pending=api('/trash/'+near.id+'/restore',{token,method:'POST',status:404});await delay(500);await locker.query('COMMIT');await pending;
  }finally{await locker.query('ROLLBACK');locker.release();}
  await pool.query('SELECT purge_expired_trash()');
  const category=await api('/expense-categories',{token,status:201,json:{name:'Trash cleanup regression'}});
  await api('/expense-categories/'+category.id,{token,method:'DELETE',status:204});
  let categoryTrash=(await pool.query("SELECT id FROM system_trash WHERE record_id=$1 AND kind='expense_category'",[category.id])).rows[0];
  await api('/trash/'+categoryTrash.id+'/restore',{token,method:'POST',status:201});
  assert.ok((await api('/expense-categories',{token})).categories.some(row=>row.id===category.id));
  await api('/expense-categories/'+category.id,{token,method:'DELETE',status:204});
  categoryTrash=(await pool.query("SELECT id FROM system_trash WHERE record_id=$1 AND kind='expense_category'",[category.id])).rows[0];
  await api('/trash/'+categoryTrash.id,{token,method:'DELETE',status:204});
  assert.ok((await pool.query("SELECT before,after FROM audit_events WHERE entity_id=$1",[category.id])).rows.every(row=>row.before===null&&row.after===null),'Existing catalog audit cleanup remains unchanged');
  await page.browserContext().close();
  console.log('PASS expense Trash: owner/tenant/warehouse gates, direct SQL role denial, browser restore/focus, version/report/evidence recovery, fresh PDF requirement, cancel/permanent removal, financial audit retention, expiry and restore/purge race.');
}
module.exports={checkExpenseTrash};
