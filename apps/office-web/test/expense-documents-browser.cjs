const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { createRequire } = require('node:module');
const { resolve, join } = require('node:path');
const { pathToFileURL } = require('node:url');
const { writeFile } = require('node:fs/promises');

async function checkExpenseDocuments(api, fixture, accounts, browser, mail, db) {
  const { owner, trader, worker, otherTrader } = accounts;
  const { warehouse, unassigned, customer, supplier, product } = fixture;
  const { pageFor, path, click, present, capture } = browser;
  const page = await pageFor(trader);
  const token = trader.accessToken;
  const server = createRequire(resolve(__dirname, '../../server/package.json'));
  const sharp = server('sharp');
  const { getDocument, OPS } = await import(pathToFileURL(server.resolve('pdfjs-dist/legacy/build/pdf.mjs')).href);
  const category = await api('/expense-categories', { token: owner.accessToken, status: 201, json: { name: 'Expense PDF evidence' } });
  await api('/parties/' + customer, { token, method: 'PATCH', json: { email: 'expense-customer@example.test', defaultWhatsAppNumber: '+12025550195' } });
  const order = await api('/orders', { token, status: 201, json: { warehouseId: warehouse, customerId: customer, supplierId: supplier,
    lines: [{ productId: product, cartons: 1, qtyPerCarton: 2 }] } });
  async function image(name, expenseId) {
    const bytes = await sharp({ create: { width: name.startsWith('invoice') ? 524 : 640, height: name.startsWith('invoice') ? 1080 : 480, channels: 3, background: name.startsWith('invoice') ? '#7350e9' : '#14b88a' } }).png().toBuffer();
    const form = new FormData(); form.set('uploadId',randomUUID());form.set('purpose','expense_invoice');
    if (expenseId) { form.set('entityType','expense');form.set('entityId',expenseId); }
    form.set('file',new Blob([bytes],{type:'image/png'}),name);
    return api('/files?warehouseId='+warehouse,{token,form,status:201});
  }
  const invoice = await image('invoice-payment-proof.png');
  const expense = await api('/expenses',{token,status:201,json:{clientOperationId:randomUUID(),warehouseId:warehouse,
    categoryId:category.id,amount:'2999.48',currency:'CNY',expenseDate:'2027-01-02',orderId:order.id,invoiceFileId:invoice.id}});
  assert.equal(expense.expenseDate, '2027-01-02', 'Calendar date survives timezone conversion');
  assert.equal(expense.customerEmail,'expense-customer@example.test','Linked order supplies the customer contact');
  await image('additional-bank-proof.png',expense.id);
  const route='/expenses?expenseId='+expense.id;
  await path(page,route);await present(page,expense.expenseNo);
  const thumbnail='#expense-thumbnail-'+expense.id;
  await page.waitForSelector(thumbnail+' img');
  assert.ok(await page.$eval(thumbnail,button=>{
    const image=button.querySelector('img');const b=button.getBoundingClientRect(),i=image.getBoundingClientRect(),row=button.closest('tr').getBoundingClientRect();
    return image.naturalHeight>image.naturalWidth&&i.height<=b.height+1&&i.bottom<=row.bottom&&i.top>=row.top&&b.height<=44;
  }),'Portrait invoice stays inside its fixed thumbnail and row');
  await page.click(thumbnail);await page.waitForSelector('[role=dialog] img');await page.keyboard.press('Escape');
  await page.waitForFunction(id=>document.activeElement?.id===id,{},'expense-thumbnail-'+expense.id);
  await page.click('#expense-actions-'+expense.id);await click(page,'View expense','[role=menuitem]');
  await present(page,'Generate expense PDF','[role=dialog]');
  assert.equal(mail.sent.length,0);await click(page,'Generate expense PDF');
  const waitJob=async id=>{
    const deadline=Date.now()+120000;while(Date.now()<deadline){
      const jobs=(await api('/exports?warehouseId='+warehouse,{token})).exports;
      const job=jobs.find(j=>j.kind==='expense_pdf'&&j.filters.expenseId===id);
      if(job?.status==='completed')return job;
      assert.notEqual(job?.status,'failed');await delay(200);
    }throw Error('Expense PDF timed out');
  };
  const job=await waitJob(expense.id);await present(page,'Preview PDF','[role=dialog]');await present(page,'Not sent','[role=dialog]');
  const bytes=await api('/exports/'+job.id+'/file',{token,binary:true});assert.equal(bytes.subarray(0,5).toString(),'%PDF-');
  const task=getDocument({data:new Uint8Array(bytes)});const pdf=await task.promise;
  assert.equal(pdf.numPages,1,'All evidence stays beside its expense on one landscape page');
  let text='';for(let i=1;i<=pdf.numPages;i++){
    const p=await pdf.getPage(i);const v=p.getViewport({scale:1});assert.ok(v.width>v.height);
    text+=(await p.getTextContent()).items.map(t=>t.str).join(' ');
    assert.ok((await p.getOperatorList()).fnArray.includes(OPS.paintImageXObject),'Evidence image must be embedded');
  }
  for(const label of [expense.expenseNo,'02 Jan 2027','2,999.48','CNY','invoice-payment-proof.png','additional-bank-proof.png'])assert.ok(text.includes(label),label);
  await task.destroy();
  if(process.env.OFFICE_BROWSER_ARTIFACTS)await writeFile(join(process.env.OFFICE_BROWSER_ARTIFACTS,'verified-expense-evidence.pdf'),bytes);
  await capture(page,'expense-documents-desktop',true);
  await click(page,'Preview PDF');await page.waitForSelector('[role=dialog] iframe[src^="blob:"]');await page.keyboard.press('Escape');
  await page.waitForFunction(()=>document.activeElement?.textContent.trim()==='Preview PDF');
  const chat='[role=dialog] a[href^="https://wa.me/"]';
  await page.waitForSelector(chat);assert.equal(new URL(await page.$eval(chat,a=>a.href)).pathname,'/12025550195');
  await page.$eval(chat,a=>a.addEventListener('click',e=>{e.preventDefault();window.expenseChat=a.href;}));
  const download=page.waitForResponse(r=>r.url().endsWith('/exports/'+job.id+'/file'));
  await click(page,'WhatsApp','a');assert.deepEqual(Buffer.from(await(await download).buffer()),bytes);
  assert.ok((await page.evaluate(()=>window.expenseChat)).includes(encodeURIComponent(expense.expenseNo)));
  assert.equal(mail.sent.length,0);
  await click(page,'Email expense');assert.equal(await page.$eval('[role=dialog] input[type=email]',e=>e.value),'expense-customer@example.test');
  await click(page,'Queue email','[role=dialog] button');await page.waitForSelector('[role=dialog] input[type=email]',{hidden:true});
  await mail.sweep();assert.equal(mail.sent.length,1);assert.equal(mail.sent[0].kind,'expense_pdf');assert.deepEqual(mail.sent[0].bytes,bytes);
  const emailPath='/warehouses/'+warehouse+'/expenses/'+expense.id+'/documents/'+job.id+'/email';
  await api(emailPath,{token,status:200,json:{recipient:'expense-customer@example.test'}});await mail.sweep();assert.equal(mail.sent.length,1);
  await api(emailPath,{token,status:409,json:{recipient:'wrong@example.test'}});
  for(const account of [worker,otherTrader]){
    await api('/exports/'+job.id+'/file',{token:account.accessToken,status:account===worker?403:404});
    await api(emailPath,{token:account.accessToken,status:account===worker?403:[403,404]});
  }
  await api('/exports',{token,status:400,json:{warehouseId:warehouse,kind:'expense_pdf',filters:{}}});
  await api('/exports',{token,status:400,json:{warehouseId:warehouse,kind:'expense_pdf',filters:{expenseId:expense.id,orderId:order.id}}});
  await api('/exports',{token:worker.accessToken,status:403,json:{warehouseId:warehouse,kind:'expense_pdf',filters:{expenseId:expense.id}}});
  await api('/exports',{token,status:[403,404],json:{warehouseId:unassigned,kind:'expense_pdf',filters:{expenseId:expense.id}}});
  for(const language of ['en','ar','zh-Hans']){
    const phone=await pageFor(trader,language,true);await path(phone,route);await present(phone,expense.expenseNo);
    await phone.click('#expense-actions-'+expense.id);await click(phone,{en:'View expense',ar:'عرض المصروف','zh-Hans':'查看费用'}[language],'[role=menuitem]');
    await phone.waitForSelector('#expense-documents');
    assert.ok(await phone.$eval('#expense-documents',title=>{const header=title.parentElement.parentElement.parentElement;const label=header.firstElementChild.getBoundingClientRect();const status=header.lastElementChild.getBoundingClientRect();return label.bottom<=status.top;}),'Narrow document status below title');
    assert.ok(await phone.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),language);
    await capture(phone,'expense-documents-narrow-'+language,true);await phone.browserContext().close();
  }
  const exception=await api('/expenses',{token,status:201,json:{clientOperationId:randomUUID(),warehouseId:warehouse,categoryId:category.id,
    amount:'18.20',currency:'USD',expenseDate:'2027-01-02',noInvoiceNote:'Receipt unavailable - documented exception'}});
  await path(page,'/expenses?expenseId='+exception.id);await present(page,exception.expenseNo);await page.click('#expense-actions-'+exception.id);await click(page,'View expense','[role=menuitem]');
  await click(page,'Generate expense PDF');const noEvidence=await waitJob(exception.id);await present(page,'Preview PDF','[role=dialog]');
  const noBytes=await api('/exports/'+noEvidence.id+'/file',{token,binary:true});const noTask=getDocument({data:new Uint8Array(noBytes)});const noPdf=await noTask.promise;
  assert.equal(noPdf.numPages,1);assert.ok((await(await noPdf.getPage(1)).getTextContent()).items.map(t=>t.str).join(' ').includes('Receipt unavailable'));await noTask.destroy();
  await page.evaluate(()=>{window.open=url=>{window.manualExpenseChat=url;return null;};});await click(page,'WhatsApp');
  await page.type('[role=dialog] input[type=tel]','+12025550196');await click(page,'Download PDF & Open WhatsApp','[role=dialog] button');
  await page.waitForSelector('[role=dialog] input[type=tel]',{hidden:true});assert.equal(new URL(await page.evaluate(()=>window.manualExpenseChat)).pathname,'/12025550196');
  await click(page,'Email expense');assert.equal(await page.$eval('[role=dialog] input[type=email]',e=>e.readOnly),false);
  await page.type('[role=dialog] input[type=email]','manual-expense@example.test');await click(page,'Queue email','[role=dialog] button');
  await page.waitForSelector('[role=dialog] input[type=email]',{hidden:true});await mail.sweep();assert.equal(mail.sent.length,2);assert.deepEqual(mail.sent[1].bytes,noBytes);
  await path(page,route);await present(page,expense.expenseNo);
  await page.click('#expense-actions-'+expense.id);
  assert.equal(await page.$$eval('[role=menuitem]', items=>items.some(i=>i.textContent==='Edit expense'||i.textContent==='Move expense to Trash')),false,'Trader has no expense mutation controls');
  const patch = {version:expense.version,amount:'3001.25',currency:'CNY',expenseDate:'2027-01-01',categoryId:category.id,
    customerId:null,orderId:order.id,invoiceFileId:invoice.id,noInvoiceNote:null};
  for(const actor of [trader,worker,otherTrader]) {
    await api('/expenses/'+expense.id,{token:actor.accessToken,method:'PATCH',json:patch,status:403});
    await api('/expenses/'+expense.id,{token:actor.accessToken,method:'DELETE',json:{version:expense.version},status:403});
  }
  const ownerToken=owner.accessToken;
  await api('/expenses/'+expense.id,{token:ownerToken,method:'PATCH',json:{...patch,amount:'-1'},status:400});
  await api('/expenses/'+expense.id,{token:ownerToken,method:'PATCH',json:{...patch,invoiceFileId:null},status:400});
  await api('/expenses/'+expense.id,{token:ownerToken,method:'PATCH',json:{...patch,version:undefined},status:400});
  const ownerPage=await pageFor(owner);
  await ownerPage.evaluateOnNewDocument((sessionId,id)=>sessionStorage.setItem('jahez.office.warehouse',JSON.stringify({sessionId,id})),owner.sessionId,warehouse);
  await path(ownerPage,route);await present(ownerPage,expense.expenseNo);
  await ownerPage.click('#expense-actions-'+expense.id);await click(ownerPage,'Edit expense','[role=menuitem]');
  await present(ownerPage,'The current invoice will be kept. Choose a file to replace it.','[role=dialog]');
  const amountInput='[role=dialog] input[inputmode=decimal]';
  assert.equal(await ownerPage.$eval(amountInput,e=>e.value),'2999.48');
  await ownerPage.$eval(amountInput,e=>{Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,'3001.25');e.dispatchEvent(new Event('input',{bubbles:true}));});
  await click(ownerPage,'Save','[role=dialog] button');await ownerPage.waitForSelector('[role=dialog]',{hidden:true});
  await ownerPage.waitForFunction(id=>document.activeElement?.id===id,{},'expense-actions-'+expense.id);
  const changed=await api('/expenses/'+expense.id,{token:ownerToken});assert.equal(changed.amount,3001.25);assert.equal(changed.version,expense.version+1);
  assert.equal(changed.invoiceFileId,invoice.id);
  await api('/expenses/'+expense.id,{token:ownerToken,method:'PATCH',json:patch,status:409});
  await api('/expenses/'+expense.id,{token:ownerToken,method:'DELETE',json:{version:expense.version},status:409});
  await api('/exports/'+job.id+'/file',{token:ownerToken,status:409});
  await api(emailPath,{token:ownerToken,json:{recipient:'expense-customer@example.test'},status:404});
  await ownerPage.click('#expense-actions-'+expense.id);await click(ownerPage,'View expense','[role=menuitem]');
  await present(ownerPage,'Generate expense PDF','[role=dialog]');
  await ownerPage.keyboard.press('Escape');
  await capture(ownerPage,'owner-expense-edited',true);
  await ownerPage.click('#expense-actions-'+expense.id);await click(ownerPage,'Move expense to Trash','[role=menuitem]');
  await present(ownerPage,'You can restore it within 30 days.','[role=dialog]');
  await click(ownerPage,'Cancel','[role=dialog] button');
  await ownerPage.waitForFunction(id=>document.activeElement?.id===id,{},'expense-actions-'+expense.id);
  assert.equal((await api('/expenses/'+expense.id,{token:ownerToken})).id,expense.id,'Cancel leaves expense active');
  await ownerPage.click('#expense-actions-'+expense.id);await click(ownerPage,'Move expense to Trash','[role=menuitem]');
  await click(ownerPage,'Move expense to Trash','[role=dialog] button');await ownerPage.waitForSelector('[role=dialog]',{hidden:true});
  for(const actor of [owner,trader]) {
    await api('/expenses/'+expense.id,{token:actor.accessToken,status:404});
    const active=(await api('/expenses?warehouseId='+warehouse,{token:actor.accessToken})).expenses;
    assert.ok(!active.some(e=>e.id===expense.id));
  }
  await api('/exports',{token:ownerToken,status:404,json:{warehouseId:warehouse,kind:'expense_pdf',filters:{expenseId:expense.id}}});
  await api('/expenses/'+expense.id,{token:ownerToken,method:'DELETE',json:{version:changed.version},status:404});
  await ownerPage.browserContext().close();
  await require('./expense-owner-actions.cjs').checkExpenseOwnerActions(api,fixture,accounts,db,expense.id,category.id,job.id);
  await require('./expense-trash-browser.cjs').checkExpenseTrash(api,fixture,accounts,browser,db,expense.id,job.id);
  if (db.orderExpensesBrowser) await require('./order-expenses-browser.cjs').checkOrderExpenses(api,fixture,accounts,browser,mail,db);
  console.log('PASS owner-only expense edit/delete: API role gates, validation, prefilled form and retained invoice, version conflicts, stale PDF/email denied, confirmation/cancel, and deleted record exclusion.');
  await page.browserContext().close();
  console.log('PASS expenses: landscape PDF with two embedded evidence images, no-invoice statement, private/role/warehouse gates, customer fallback, preview/focus, direct WhatsApp, exact PDF email/idempotency, missing contacts, EN/AR/ZH mobile.');
}
module.exports={checkExpenseDocuments};
