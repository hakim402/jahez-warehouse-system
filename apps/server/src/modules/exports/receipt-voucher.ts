import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { launch } from 'puppeteer-core';
import { toDataURL } from 'qrcode';
import type { ReceiptSnapshot } from '../receiving/receipt-approval-store';

const assets = resolve(__dirname, '../../assets/receipt-documents');
const website = 'https://jahez.online/en';
const voucherQrTarget = 'https://q.me-qr.com/dap5lsxt';
const arabicTerms = [
  'على العميل تحمل توصيل البضائع الى مخازن التحميل ولا تتحمل دفع قيمة البضائع للموردين.',
  'مواعيد الوصول متغيرة بحسب ظروف الشحن الخارجة عن سيطرتا، لذا يفضل عدم الإلتزام للغير بالمواعيد ولا تتحمل مسؤولية ذلك.',
  'الشركة تخلى مسؤوليتها عن أي مصادرة للبضائع المقلدة أو المخالفة من قبل الهيئات الصينية واليمنية وعليه الزبون تحمل المسؤولية عن كافة الخسائر الناتجة عن مصادرتها.',
  'يفضل الالتزام التغليف الجيد للبضائع قبل تسليمها لمستودعاتنا لذا نحن لا نتحمل أي كسر نتيجة القصور في التغليف',
  'في حالة فقدان البضاعة لأسباب خارجة عن ارادتنا كحوادث الغرق والحريق وغيرها فإننا نلتزم بإعادة تكلفة الشحن فقط',
  'الشركة غير مسؤولة عن البضاعة التي لم يتم استلامها من قبل أصحابها خلال مدة ٢٠ يوم من وصولها مستودعاتنا، ويتحمل الزبون تكلفة التخزين في حال استلامها خلال عشرة ايام من وصولها مستودعاتنا.',
  'أي زيادة في اسعار الشحن من قبل الخطوط الملاحية أو زيادة في الرسوم الجمركية من قبل الجهات الرسمية سواء بسبب المخاطر الملاحية أو غيرها بعد اصدار هذه الفاتورة فإنه سيتم اضافة الفارق على الفاتورة عند وصول البضاعة الى مستودعاتنا',
];

export async function renderReceiptVoucher(snapshot: ReceiptSnapshot): Promise<Buffer> {
  const [css, logo, qr] = await Promise.all([
    readFile(resolve(assets, 'voucher.css'), 'utf8'),
    readFile(resolve(assets, 'voucher-logo.png'), 'base64'),
    toDataURL(voucherQrTarget, { width: 256, margin: 3 }),
  ]);
  const browser = await launch({
    executablePath: process.env.CHROME_EXECUTABLE || (process.platform === 'darwin'
      ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' : '/usr/bin/chromium'),
    headless: true,
    pipe: true,
    timeout: 20_000,
    protocolTimeout: 25_000,
    env: { PATH: process.env.PATH, HOME: process.env.HOME, TMPDIR: process.env.TMPDIR, LANG: process.env.LANG },
    args: [
      '--no-sandbox', '--disable-setuid-sandbox', '--disable-dev-shm-usage', '--disable-background-networking',
      // This offline, one-page-at-a-time renderer runs within the rootless worker's process limit.
      ...(process.platform === 'linux' ? ['--no-zygote', '--single-process', '--disable-gpu', '--num-raster-threads=1'] : []),
    ],
  });
  try {
    const page = await browser.newPage();
    await page.setJavaScriptEnabled(false);
    await page.setRequestInterception(true);
    page.on('request', request => {
      void (request.url().startsWith('data:') ? request.continue() : request.abort()).catch(() => undefined);
    });
    await page.setContent(voucherHtml(snapshot, css, logo, qr), { waitUntil: 'load', timeout: 15_000 });
    return Buffer.from(await page.pdf({ preferCSSPageSize: true, printBackground: true, waitForFonts: true, timeout: 20_000 }));
  } finally {
    await browser.close();
  }
}

function voucherHtml(s: ReceiptSnapshot, css: string, logo: string, qr: string) {
  const prices = s.pricing;
  const rows = s.lines.map(line => {
    const languages = [line.nameAr, line.nameEn, line.nameCn].filter(Boolean).map(name => `<span dir="auto">${html(name)}</span>`).join('');
    const details = [line.modelNo, line.brand].filter(Boolean).join(' / ');
    const dimensions = [line.lengthCm, line.widthCm, line.heightCm];
    const size = dimensions.every(value => value !== null) ? dimensions.join(' × ') + ' cm' : line.size;
    return `<tr><td>${languages}<span dir="auto">${html(details)}</span></td><td>${line.cartons}</td>
      <td dir="auto">${html(size)}</td><td>${html(line.cbm)}</td><td>${html(line.weightKg)}</td><td></td></tr>`;
  }).join('');
  const padding = '<tr><td></td><td></td><td></td><td></td><td></td><td></td></tr>'.repeat(Math.max(0, 13 - s.lines.length));
  return `<!doctype html><html lang="en"><head><meta charset="utf-8">
  <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
  <title>Goods Receipt Voucher ${html(s.receiptNo)}</title><style>${css}</style></head><body>
  <header class="masthead">
    <div class="brand">JAHEZ<br>TRADE CO.</div>
    <div class="title"><h1><bdi lang="ar" dir="rtl">سند استلام بضائع</bdi><span>GOODS RECEIPT VOUCHER</span></h1>
    <p class="ref"><b>No.</b> <bdi>${html(s.receiptNo)}</bdi><br>Mark <bdi>${html(s.shippingMark)}</bdi></p></div>
    <img class="logo" alt="Jahez Trade Co." src="data:image/png;base64,${logo}">
  </header>
  <table class="contacts"><thead><tr>
    ${heading('رقم التواصل', 'Contact Number')}${heading('منطقة الاستلام', 'Receiving Area')}
    ${heading('المستلم', 'Recipient')}${heading('المرسل', 'Sender')}
  </tr></thead><tbody><tr>
    <td><bdi dir="ltr">${html(s.whatsAppNumber)}</bdi></td><td dir="auto">${html(s.receivingArea)}</td>
    <td dir="auto">${html(s.recipient)}</td><td dir="auto">${html(s.sender)}</td>
  </tr><tr><td colspan="4" class="contact-note"><bdi lang="ar">العميل</bdi> / Customer <bdi>${html(s.customerName)}</bdi>
    &nbsp; · &nbsp;<bdi lang="ar">تاريخ الاستلام</bdi> / Received ${html(s.arrivedAt.slice(0, 10))}</td></tr></tbody></table>
  <table class="lines"><colgroup><col style="width:25.5%"><col style="width:13.5%"><col style="width:13.5%">
    <col style="width:13.5%"><col style="width:13%"><col style="width:21%"></colgroup><thead><tr>
    ${heading('نوع البضاعة', 'DESCRIPTION')}${heading('عدد الكراتين', 'CTN')}${heading('المقاس', 'SIZE')}
    ${heading('إجمالي الحجم', 'CBM')}${heading('الوزن (كجم)', 'WEIGHT (KG)')}${heading('ملاحظات', 'NOTES')}
  </tr></thead><tbody>${rows}${padding}
    <tr class="total"><th scope="row">Total / <bdi lang="ar">الإجمالي</bdi></th>
      <td>${s.totals.cartons}</td><td></td><td>${html(s.totals.cbm)}</td><td>${html(s.totals.weightKg)}</td><td></td></tr>
  </tbody></table>
  <table class="charges"><tbody><tr><td><b>CBM Cost</b>${money(prices.currency, prices.ratePerCbm)}</td>
    <td><b>Total Cost</b>${money(prices.currency, prices.totalCost)}</td></tr></tbody></table>
  ${s.customerNotes ? `<p class="notes" dir="auto">${html(s.customerNotes)}</p>` : ''}
  <section class="terms" lang="ar"><h2>الشروط والملاحظات</h2>
    <ul>${arabicTerms.map(term => `<li>${term}</li>`).join('')}</ul>
  </section>
  <footer class="footer"><address>+86 / 15268664202 – 15088299607<br>China Zhejiang province, Jinhua city, Yiwu City<br>
    jahez-tradeyiwu@hotmail.com<br>${website}</address><div class="credit">Unified Social Credit Code<br>91330782MA2M5L531G</div>
    <img class="qr" src="${qr}" alt="Jahez Trade Co. QR code"></footer>
  </body></html>`;
}

function heading(arabic: string, english: string) {
  return `<th scope="col"><bdi lang="ar" dir="rtl">${arabic}</bdi><span>${english}</span></th>`;
}

function money(currency: string | null, amount: string | null) {
  return currency && amount !== null ? `<bdi>${html(currency)} ${html(amount)}</bdi>` : '';
}

function html(value: string | null | undefined) {
  return (value ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;').replaceAll("'", '&#39;');
}
