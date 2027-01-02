import { readFile } from 'node:fs/promises';
import { join } from 'node:path';

const markId = 'purchase-order-mark@jahez.online';
const escapeHtml = (value: string) => value.replace(/[&<>"']/g, char => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]!);

/** Email-safe tables, inline styles and an embedded brand image; no private download URLs. */
export async function renderPurchaseOrderEmail(fileName: string, expense = false) {
  const file = '__JAHEZ_DOCUMENT_FILENAME__';
  const text = [
    expense ? 'Your expense statement is attached.' : 'Your purchase order is attached.',
    expense ? 'Hello,\nPlease review the attached expense statement, amount, category and supporting evidence. If anything needs clarification, simply reply to this email.' : 'Hello,\nPlease review the attached purchase order for the item details, quantities and totals. If anything needs clarification, simply reply to this email.',
    `Attachment: ${fileName}`,
    expense ? 'يرجى مراجعة بيان المصروف المرفق للاطلاع على المبلغ والفئة وصور الإثبات. لأي استفسار، يُرجى الرد على هذا البريد.' : 'يرجى مراجعة أمر الشراء المرفق للاطلاع على تفاصيل المنتجات والكميات والإجمالي. لأي استفسار، يُرجى الرد على هذا البريد.',
    'Thank you for choosing Jahez.\nYiwu Jahez Trade Co., Ltd.',
  ].join('\n\n');
  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Your Jahez purchase order</title>
<style>
@media only screen and (max-width:620px){.outer{padding:20px 10px!important}.pad{padding-left:24px!important;padding-right:24px!important}.headline{font-size:29px!important}.filename{word-break:break-all!important}}
</style></head>
<body style="margin:0;padding:0;background-color:#f4f3f8;color:#211a34;font-family:Arial,Tahoma,sans-serif;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">Your purchase order is attached and ready to review. أمر الشراء مرفق وجاهز للمراجعة.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#f4f3f8;"><tr><td class="outer" align="center" style="padding:40px 20px;">
<!--[if mso]><table role="presentation" width="600" cellpadding="0" cellspacing="0"><tr><td><![endif]-->
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background-color:#ffffff;border:1px solid #e8e3f0;border-radius:20px;">
<tr><td style="height:5px;background-color:#7350e9;border-radius:20px 20px 0 0;font-size:1px;line-height:5px;">&nbsp;</td></tr>
<tr><td class="pad" style="padding:30px 36px 28px;">
<table role="presentation" cellpadding="0" cellspacing="0"><tr>
<td width="46" height="44" align="center" style="background-color:#f2edff;border-radius:12px;"><img src="cid:${markId}" width="29" height="20" alt="" style="display:block;border:0;"></td>
<td style="padding-left:12px;"><strong style="font-size:19px;letter-spacing:-.5px;color:#211a34;">Jahez Trade Co.</strong><br><span style="font-size:10px;letter-spacing:1.4px;color:#82768f;">YIWU · CHINA</span></td>
</tr></table>
</td></tr>
<tr><td class="pad" style="padding:0 36px;">
<span style="font-size:10px;letter-spacing:1.8px;font-weight:bold;color:#7451cb;">PURCHASE ORDER</span>
<h1 class="headline" style="margin:13px 0 18px;font-size:36px;line-height:1.16;letter-spacing:-1.2px;font-weight:700;color:#211a34;">Your order,<br>ready to review.</h1>
<p style="margin:0 0 10px;font-size:15px;line-height:1.75;color:#40384d;">Hello,</p>
<p style="margin:0;font-size:14px;line-height:1.8;color:#746b80;">Please find your purchase order attached. Review the item details, quantities and totals at your convenience.</p>
</td></tr>
<tr><td class="pad" style="padding:25px 36px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#f8f6fe;border:1px solid #e8e0fa;border-radius:13px;"><tr>
<td width="54" valign="top" style="padding:20px 0 20px 18px;"><table role="presentation" width="43" cellpadding="0" cellspacing="0"><tr><td align="center" height="48" style="background-color:#ffffff;border:1px solid #e6def9;border-radius:9px;font-size:10px;font-weight:bold;color:#6741c8;">${fileName.toLowerCase().endsWith('.pdf') ? 'PDF' : 'XLSX'}</td></tr></table></td>
<td style="padding:19px 18px 19px 10px;"><strong style="font-size:14px;color:#35264f;">Purchase order</strong><br>
<span class="filename" dir="ltr" style="font-size:11px;line-height:1.8;color:#82768f;overflow-wrap:anywhere;">${file}</span><br>
<span style="font-size:10px;line-height:2;color:#248063;">&#10003; Attached to this email</span></td>
</tr></table>
</td></tr>
<tr><td class="pad" style="padding:0 36px 24px;">
<p style="margin:0;font-size:13px;line-height:1.8;color:#746b80;">Have a question or need a correction?<br><strong style="color:#46335f;">Simply reply to this email.</strong> We’re here to help.</p>
</td></tr>
<tr><td class="pad" style="padding:0 36px 27px;">
<div lang="ar" dir="rtl" style="padding-top:21px;border-top:1px solid #eee9f5;text-align:right;">
<strong style="font-family:Tahoma,Arial,sans-serif;font-size:16px;line-height:1.8;color:#46335f;">أمر الشراء جاهز للمراجعة</strong>
<p style="margin:7px 0 0;font-family:Tahoma,Arial,sans-serif;font-size:13px;line-height:1.9;color:#82768f;">يرجى مراجعة الملف المرفق للاطلاع على تفاصيل المنتجات والكميات والإجمالي. لأي استفسار أو تعديل، يُرجى الرد على هذا البريد.</p>
</div>
</td></tr>
<tr><td class="pad" style="padding:22px 36px;background-color:#faf9fc;border-top:1px solid #eee9f5;border-radius:0 0 20px 20px;">
<strong style="font-size:12px;color:#62516f;">Thank you for choosing Jahez.</strong>
<p style="margin:7px 0 0;font-size:10px;line-height:1.7;color:#9b91a5;">Yiwu Jahez Trade Co., Ltd.<br>义乌市加赫梓贸易有限公司</p>
</td></tr>
</table>
<!--[if mso]></td></tr></table><![endif]-->
<p style="margin:18px 0 0;font-size:10px;line-height:1.6;color:#a097aa;">Please keep this email with your order records.</p>
</td></tr></table>
</body></html>`;
  const expenseHtml = html.replaceAll('purchase order', 'expense statement').replaceAll('PURCHASE ORDER', 'EXPENSE STATEMENT')
    .replaceAll('Purchase order', 'Expense statement').replace('Your order,<br>ready to review.', 'Your expense,<br>with the evidence.')
    .replace('the item details, quantities and totals', 'the amount, category and supporting evidence')
    .replace('أمر الشراء', 'بيان المصروف').replace('تفاصيل المنتجات والكميات والإجمالي', 'المبلغ والفئة وصور الإثبات')
    .replace('order records', 'expense records');
  return {
    html: (expense ? expenseHtml : html).replace(file, escapeHtml(fileName)),
    text,
    inlineImages: [{ filename: 'jahez-mark.png', content: await readFile(join(__dirname, '../../assets/staff-invitations/jahez-mark.png')),
      contentType: 'image/png', cid: markId }],
  };
}
