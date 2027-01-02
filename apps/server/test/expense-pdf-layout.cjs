const assert = require('node:assert/strict');
const { Readable } = require('node:stream');
const { pathToFileURL } = require('node:url');
const { writeFile, mkdir } = require('node:fs/promises');
const { join } = require('node:path');
const sharp = require('sharp');
const { renderExpensePdf } = require('../dist/modules/exports/expense-pdf');
(async()=>{
  const { getDocument, OPS }=await import(pathToFileURL(require.resolve('pdfjs-dist/legacy/build/pdf.mjs')).href);
  const bytes=await sharp({create:{width:524,height:1080,channels:3,background:'#e1f2ef'}}).png().toBuffer();
  const base={tenant_id:'synthetic',expense_no:'EXP-LAYOUT',document_date:'2027-01-02',category:'Handling',customer:'Sample customer',shipping_mark:'MARK',order_no:'PO-SAMPLE',amount:'2999.48',currency:'CNY',version:1,invoice_file_id:'invoice',no_invoice_note:null};
  const file=(id,type='image/png')=>({id,original_name:id+'.'+(type.startsWith('image/')?'png':'pdf'),content_type:type,provider:'local',object_key:id});
  const storage={providerFor:()=>({get:async()=>Readable.from([bytes])})};
  const cases=[
    ['single',base,[file('invoice')],1],
    ['multiple',base,[file('invoice'),file('bank')],1],
    ['many-images',base,Array.from({length:25},(_,i)=>file(i===0?'invoice':'proof-'+i)),1],
    ['exception',{...base,invoice_file_id:null,no_invoice_note:'Documented receipt exception'},[],1],
    ['original',{...base,invoice_file_id:'original'},[file('original','application/pdf')],1],
    ['long',{...base,invoice_file_id:null,customer:'客户 عميل W'.repeat(20)+'CUSTOMER-END',category:'W'.repeat(190)+'CATEGORY-END',no_invoice_note:'Long exception note مصروف '.repeat(60)+'NOTE-END'},[],1],
  ];
  for(const [name,expense,files,count] of cases){
    const client={query:async sql=>({rows:sql.includes('FROM expenses')?[expense]:files})};
    const pdfBytes=await renderExpensePdf(client,storage,'warehouse','expense',1);
    const task=getDocument({data:new Uint8Array(pdfBytes)});const pdf=await task.promise;
    if(count)assert.equal(pdf.numPages,count,name);
    let text='';for(let i=1;i<=pdf.numPages;i++){
      const p=await pdf.getPage(i);const view=p.getViewport({scale:1});assert.ok(view.width>view.height,name+' landscape');
      const items=(await p.getTextContent()).items;text+=items.map(item=>item.str).join(' ');
      assert.ok(items.every(item=>item.transform[5]>=0&&item.transform[5]<=view.height),name+' text on page');
      const painted=(await p.getOperatorList()).fnArray.filter(op=>op===OPS.paintImageXObject).length;
      assert.ok(painted>=files.filter(file=>file.content_type.startsWith('image/')).length+1,'Every evidence image and company logo retained on the page');
    }
    assert.ok(text.includes('2,999.48'));assert.ok(text.includes('EXP-LAYOUT'));
    if(name==='long')for(const marker of ['CUSTOMER-END','CATEGORY-END','NOTE-END'])assert.ok(text.replace(/\s/g,'').includes(marker),marker+' retained');
    if(name==='original')assert.ok(text.includes('original.pdf'));
    if(process.env.EXPENSE_PDF_ARTIFACTS){await mkdir(process.env.EXPENSE_PDF_ARTIFACTS,{recursive:true});await writeFile(join(process.env.EXPENSE_PDF_ARTIFACTS,name+'.pdf'),pdfBytes);}
    console.log('PASS expense PDF single-page V03',name,'pages='+pdf.numPages);await task.destroy();
  }
})().catch(e=>{console.error(e);process.exitCode=1});
