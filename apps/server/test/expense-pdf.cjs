const assert = require('node:assert/strict');
const { Readable } = require('node:stream');
const { renderExpensePdf } = require('../dist/modules/exports/expense-pdf');
const expense = { tenant_id:'tenant', invoice_file_id:'invoice' };
const client = (row, files=[]) => ({ query: async sql => ({ rows: sql.includes('FROM expenses') ? row ? [row] : [] : files }) });
(async()=>{
  const unavailable = { providerFor: () => { throw Error('Evidence must not be read for an unavailable expense'); } };
  await assert.rejects(renderExpensePdf(client(null),unavailable,'warehouse','expense'),error=>error.status===404);
  await assert.rejects(renderExpensePdf(client(expense),unavailable,'warehouse','expense'),error=>error.status===422);
  const files=[{id:'invoice',content_type:'image/png',provider:'local',object_key:'private-evidence'}];
  const broken={providerFor:()=>({get:async()=>Readable.from([Buffer.from('not an image')])})};
  await assert.rejects(renderExpensePdf(client(expense,files),broken,'warehouse','expense'));
  console.log('PASS expense PDF fails on unavailable expense, missing private invoice and corrupt image instead of silently omitting evidence.');
})().catch(error=>{console.error(error);process.exitCode=1});
