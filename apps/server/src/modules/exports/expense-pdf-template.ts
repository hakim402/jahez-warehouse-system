export const EXPENSE_PDF_LAYOUT_VERSION = 3;
export type ExpensePdfImage = { name: string; source: string };
export type ExpensePdfData = {
  expense_no: string; document_date: string; category: string; category_cn?: string | null;
  customer: string | null; shipping_mark: string | null; order_no: string | null;
  amount: string | number; currency: string; no_invoice_note: string | null;
};
const escape = (value: unknown) => String(value ?? '—').replace(/[&<>"']/g, char => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]!);

export function expensePdfHtml(expense: ExpensePdfData, images: ExpensePdfImage[], originals: string[],
  assets: { css: string; logo: string; roboto: string; cairo: string }) {
  const ar = (text: string) => `<span class="ar" lang="ar">${text}</span>`;
  const customer = escape(expense.customer);
  const category = escape(expense.category);
  const order = escape(expense.order_no);
  const mark = escape(expense.shipping_mark);
  const formattedDate = new Intl.DateTimeFormat('en-GB', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'UTC' })
    .format(new Date(expense.document_date + 'T00:00:00Z'));
  const amount = Number(expense.amount).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  let currencyName = '';
  try { currencyName = new Intl.DisplayNames(['en'], { type: 'currency' }).of(expense.currency) ?? ''; } catch { /* Valid stored code remains visible. */ }
  const note = expense.no_invoice_note ? escape(expense.no_invoice_note) : '';
  const dense = [expense.customer, expense.category, expense.shipping_mark, expense.no_invoice_note, ...originals].join('').length > 500;
  const columns = Math.max(1, Math.ceil(Math.sqrt(images.length * 2 / 3)));
  const header = () => `<header class="masthead"><img class="logo" alt="Jahez Trade Co." src="data:image/png;base64,${assets.logo}">
    <div class="company"><div class="cn">义乌市加赫梓贸易有限公司</div><h1>Yiwu Jahez Trade Co., Ltd.</h1><div class="ar" lang="ar">شركة جاهز للتجارة</div></div>
    <div class="document"><small>EXPENSE VOUCHER</small><strong>${escape(expense.expense_no)}</strong><span class="sample" aria-hidden="true">&nbsp;</span></div></header>`;
  const title = (en: string, cn: string, arabic: string) => `<div class="document-title"><strong>${en}</strong><span class="cn">${cn}</span>${ar(arabic)}</div>`;
  const footer = (page: number) => `<footer class="footer"><address><strong>Yiwu Jahez Trade Co., Ltd. · شركة جاهز للتجارة</strong>China · Zhejiang Province · Jinhua · Yiwu</address>
    <address><strong>+86 15268664202 &nbsp; / &nbsp; +86 15088299607</strong>jahez-tradeyiwu@hotmail.com &nbsp; · &nbsp; jahez.online</address>
    <div class="page"><b>${escape(expense.expense_no)}</b>Page ${page} of 1 · ${ar(`صفحة ${page} من 1`)}</div></footer>`;
  const field = (en: string, arabic: string, value: string) => `<div class="field"><dt><span>${en}</span>${ar(arabic)}</dt><dd dir="auto">${value}</dd></div>`;
  const heading = (en: string, arabic: string) => `<div class="section-heading"><span>${en}</span>${ar(arabic)}</div>`;
  const evidence = images.length ? `<div class="proof-gallery" style="grid-template-columns:repeat(${columns},minmax(0,1fr));grid-template-rows:repeat(${Math.ceil(images.length / columns)},minmax(0,1fr))">${images.map((image, index) => `<figure><div class="gallery-image"><img alt="Expense evidence ${index + 1}" src="data:image/jpeg;base64,${image.source}"></div><figcaption dir="auto">${index + 1}. ${escape(image.name)}</figcaption></figure>`).join('')}</div>`
    : `<div class="proof"><div class="empty-proof">${expense.no_invoice_note ? 'Documented invoice exception' : 'Original evidence file available separately'}<br>${ar(expense.no_invoice_note ? 'استثناء فاتورة موثق' : 'ملف الإثبات الأصلي متاح بشكل منفصل')}</div></div>`;
  const summaryPage = `<article class="sheet${dense ? ' dense' : ''}${images.length ? '' : ' no-images'}">${header()}${title('EXPENSE STATEMENT', '费用凭证', 'بيان مصروف')}
    <div class="content"><section class="details">${heading('EXPENSE DETAILS', 'تفاصيل المصروف')}
    <dl class="fields">${field('Customer', 'العميل', customer)}${field('Expense date', 'تاريخ المصروف', formattedDate)}
    ${field('Category', 'الفئة', category)}${field('Currency', 'العملة', `${escape(expense.currency)} <span class="muted">· ${escape(currencyName)}</span>`)}
    ${field('Linked purchase order', 'أمر الشراء المرتبط', order)}${field('Shipping mark', 'علامة الشحن', mark)}</dl>
    ${heading('EXPENSE AMOUNT', 'قيمة المصروف')}<table class="expense-table"><thead><tr><th>Expense description${ar('بيان المصروف')}</th><th>Amount${ar('المبلغ')}</th></tr></thead>
    <tbody><tr><td class="description"><strong dir="auto">${category}</strong>${ar('بيان المصروف المسجّل')}</td><td><span class="currency">${escape(expense.currency)}</span><span class="number">${amount}</span></td></tr></tbody>
    <tfoot><tr><td><strong>TOTAL EXPENSE</strong>${ar('إجمالي المصروف')}</td><td class="number"><small>${escape(expense.currency)}</small>${amount}</td></tr></tfoot></table>
    <div class="attachment-note"><span>${images.length ? 'Supporting payment evidence is included in this statement.' : 'Retain this statement with the original expense documents.'}</span>
    <span class="count">${images.length} evidence image${images.length === 1 ? '' : 's'}</span></div>
    ${note ? `<div class="exception-note"><b>Invoice exception / ${ar('سبب عدم وجود فاتورة')}</b><br><span dir="auto">${note}</span></div>` : ''}
    ${originals.length ? `<div class="original-files"><b>Original files available separately / ${ar('الملفات الأصلية متاحة بشكل منفصل')}</b>${originals.map(name => `<div dir="auto">${escape(name)}</div>`).join('')}</div>` : ''}</section>
    <aside class="evidence"><header class="evidence-heading"><strong>SUPPORTING EVIDENCE</strong>${ar('إثبات المصروف')}</header>${evidence}</aside></div>${footer(1)}</article>`;
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; style-src 'unsafe-inline'">
    <title>Expense ${escape(expense.expense_no)}</title><style>@font-face{font-family:Jahez;src:url(data:font/woff2;base64,${assets.roboto}) format('woff2');font-weight:100 900}
    @font-face{font-family:JahezArabic;src:url(data:font/woff2;base64,${assets.cairo}) format('woff2');font-weight:100 900}
    ${assets.css}</style></head><body>${summaryPage}</body></html>`;
}
