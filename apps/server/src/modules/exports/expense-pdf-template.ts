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
  const continuations: { label: string; text: string }[] = [];
  // Keep the approved summary grid intact while retaining long values in readable appendices.
  const summary = (label: string, value: string | null | undefined, limit = 44) => {
    if (!value) return '—';
    const chars = Array.from(value);
    if (chars.length <= limit && !/[\r\n]/.test(value)) return escape(value);
    continuations.push({ label, text: value });
    return escape(chars.slice(0, limit - 1).join('')) + '…';
  };
  const customer = summary('Customer / العميل', expense.customer, 24);
  const category = summary('Category / الفئة', expense.category, 24);
  const order = summary('Linked purchase order / أمر الشراء المرتبط', expense.order_no, 24);
  const mark = summary('Shipping mark / علامة الشحن', expense.shipping_mark, 24);
  const formattedDate = new Intl.DateTimeFormat('en-GB', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'UTC' })
    .format(new Date(expense.document_date + 'T00:00:00Z'));
  const amount = Number(expense.amount).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  let currencyName = '';
  try { currencyName = new Intl.DisplayNames(['en'], { type: 'currency' }).of(expense.currency) ?? ''; } catch { /* Valid stored code remains visible. */ }
  const note = expense.no_invoice_note ? summary('Invoice exception / سبب عدم وجود فاتورة', expense.no_invoice_note, 150) : '';
  const primaryName = images[0] ? summary('Primary evidence filename / اسم ملف الإثبات', images[0].name, 38) : '';
  const remainingNames = images.slice(1).map(image => summary('Evidence filename / اسم ملف الإثبات', image.name, 140));
  for (const name of originals) continuations.push({ label: 'Original file available separately / الملف الأصلي متاح بشكل منفصل', text: name });
  const continuationPages: { label: string; text: string }[] = [];
  // Bound every appendix page by code points as well as line length, including unbroken input.
  for (const entry of continuations) {
    const chars = Array.from(entry.text);
    let lines: string[] = [], line = '';
    for (const char of chars) {
      if (char === '\r') continue;
      if (char === '\n' || Array.from(line).length >= 65) { lines.push(line); line = ''; }
      if (char !== '\n') line += char;
    }
    if (line || !lines.length) lines.push(line);
    while (lines.length) continuationPages.push({ label: entry.label, text: lines.splice(0, 15).join('\n') });
  }
  const totalPages = 1 + Math.max(0, images.length - 1) + continuationPages.length;
  const header = () => `<header class="masthead"><img class="logo" alt="Jahez Trade Co." src="data:image/png;base64,${assets.logo}">
    <div class="company"><div class="cn">义乌市加赫梓贸易有限公司</div><h1>Yiwu Jahez Trade Co., Ltd.</h1><div class="ar" lang="ar">شركة جاهز للتجارة</div></div>
    <div class="document"><small>EXPENSE VOUCHER</small><strong>${escape(expense.expense_no)}</strong><span class="sample" aria-hidden="true">&nbsp;</span></div></header>`;
  const title = (en: string, cn: string, arabic: string) => `<div class="document-title"><strong>${en}</strong><span class="cn">${cn}</span>${ar(arabic)}</div>`;
  const footer = (page: number) => `<footer class="footer"><address><strong>Yiwu Jahez Trade Co., Ltd. · شركة جاهز للتجارة</strong>China · Zhejiang Province · Jinhua · Yiwu</address>
    <address><strong>+86 15268664202 &nbsp; / &nbsp; +86 15088299607</strong>jahez-tradeyiwu@hotmail.com &nbsp; · &nbsp; jahez.online</address>
    <div class="page"><b>${escape(expense.expense_no)}</b>Page ${page} of ${totalPages} · ${ar(`صفحة ${page} من ${totalPages}`)}</div></footer>`;
  const field = (en: string, arabic: string, value: string) => `<div class="field"><dt><span>${en}</span>${ar(arabic)}</dt><dd dir="auto">${value}</dd></div>`;
  const heading = (en: string, arabic: string) => `<div class="section-heading"><span>${en}</span>${ar(arabic)}</div>`;
  const primary = images[0] ? `<img alt="Expense evidence 1" src="data:image/jpeg;base64,${images[0].source}">`
    : `<div class="empty-proof">${expense.no_invoice_note ? 'Documented invoice exception' : 'Original evidence file available separately'}<br>${ar(expense.no_invoice_note ? 'استثناء فاتورة موثق' : 'ملف الإثبات الأصلي متاح بشكل منفصل')}</div>`;
  const summaryPage = `<article class="sheet">${header()}${title('EXPENSE STATEMENT', '费用凭证', 'بيان مصروف')}
    <div class="content"><section class="details">${heading('EXPENSE DETAILS', 'تفاصيل المصروف')}
    <dl class="fields">${field('Customer', 'العميل', customer)}${field('Expense date', 'تاريخ المصروف', formattedDate)}
    ${field('Category', 'الفئة', category)}${field('Currency', 'العملة', `${escape(expense.currency)} <span class="muted">· ${escape(currencyName)}</span>`)}
    ${field('Linked purchase order', 'أمر الشراء المرتبط', order)}${field('Shipping mark', 'علامة الشحن', mark)}</dl>
    ${heading('EXPENSE AMOUNT', 'قيمة المصروف')}<table class="expense-table"><thead><tr><th>Expense description${ar('بيان المصروف')}</th><th>Amount${ar('المبلغ')}</th></tr></thead>
    <tbody><tr><td class="description"><strong dir="auto">${category}</strong>${ar('بيان المصروف المسجّل')}</td><td><span class="currency">${escape(expense.currency)}</span><span class="number">${amount}</span></td></tr></tbody>
    <tfoot><tr><td><strong>TOTAL EXPENSE</strong>${ar('إجمالي المصروف')}</td><td class="number"><small>${escape(expense.currency)}</small>${amount}</td></tr></tfoot></table>
    <div class="attachment-note"><span>${continuations.length ? 'Full details and original filenames continue in the appendix.' : images.length ? 'Supporting payment evidence is included in this statement.' : 'Retain this statement with the original expense documents.'}</span>
    <span class="count">${images.length} evidence image${images.length === 1 ? '' : 's'}</span></div>
    ${note ? `<div class="exception-note"><b>Invoice exception / ${ar('سبب عدم وجود فاتورة')}</b><br><span dir="auto">${note}</span></div>` : ''}</section>
    <aside class="evidence"><header class="evidence-heading"><strong>SUPPORTING EVIDENCE</strong>${ar('إثبات المصروف')}</header><div class="proof">${primary}</div>
    <div class="proof-caption"><span dir="auto">${primaryName || escape(formattedDate)}</span><span>${images.length ? `01 / ${String(images.length).padStart(2, '0')}` : '—'}</span></div></aside></div>${footer(1)}</article>`;
  const imagePages = images.slice(1).map((image, index) => `<article class="sheet">${header()}${title('SUPPORTING EVIDENCE', '费用凭证附件', 'إثبات المصروف')}
    <div class="appendix-body"><p class="appendix-caption" dir="auto">${index + 2} / ${images.length} · ${remainingNames[index]}</p><div class="appendix-image"><img alt="Expense evidence ${index + 2}" src="data:image/jpeg;base64,${image.source}"></div></div>${footer(index + 2)}</article>`).join('');
  const detailPages = continuationPages.map((page, index) => `<article class="sheet">${header()}${title('EXPENSE DETAILS · CONTINUED', '费用详情', 'تفاصيل المصروف · تابع')}
    <div class="appendix-body"><section class="continuation"><h2 dir="auto">${escape(page.label)}</h2><p dir="auto">${escape(page.text)}</p></section></div>${footer(1 + Math.max(0, images.length - 1) + index + 1)}</article>`).join('');
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; style-src 'unsafe-inline'">
    <title>Expense ${escape(expense.expense_no)}</title><style>@font-face{font-family:Jahez;src:url(data:font/woff2;base64,${assets.roboto}) format('woff2');font-weight:100 900}
    @font-face{font-family:JahezArabic;src:url(data:font/woff2;base64,${assets.cairo}) format('woff2');font-weight:100 900}
    ${assets.css}</style></head><body>${summaryPage}${imagePages}${detailPages}</body></html>`;
}
