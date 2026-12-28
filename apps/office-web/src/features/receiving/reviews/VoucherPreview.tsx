import { ArrowLeft } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import logo from '../../../assets/jahez-wordmark.png';
import qr from '../../../assets/receipt-voucher-qr.png';
import type { Product } from '../../catalog/catalog-api';
import type { ActualReviewLine } from './review-api';
import { deliveryTotals, type VoucherContact } from './approval-api';
import styles from './ReceiptApproval.module.css';

const terms = [
  'على العميل تحمل توصيل البضائع الى مخازن التحميل ولا تتحمل دفع قيمة البضائع للموردين.',
  'مواعيد الوصول متغيرة بحسب ظروف الشحن الخارجة عن سيطرتا، لذا يفضل عدم الإلتزام للغير بالمواعيد ولا تتحمل مسؤولية ذلك.',
  'الشركة تخلى مسؤوليتها عن أي مصادرة للبضائع المقلدة أو المخالفة من قبل الهيئات الصينية واليمنية وعليه الزبون تحمل المسؤولية عن كافة الخسائر الناتجة عن مصادرتها.',
  'يفضل الالتزام التغليف الجيد للبضائع قبل تسليمها لمستودعاتنا لذا نحن لا نتحمل أي كسر نتيجة القصور في التغليف',
  'في حالة فقدان البضاعة لأسباب خارجة عن ارادتنا كحوادث الغرق والحريق وغيرها فإننا نلتزم بإعادة تكلفة الشحن فقط',
  'الشركة غير مسؤولة عن البضاعة التي لم يتم استلامها من قبل أصحابها خلال مدة ٢٠ يوم من وصولها مستودعاتنا، ويتحمل الزبون تكلفة التخزين في حال استلامها خلال عشرة ايام من وصولها مستودعاتنا.',
  'أي زيادة في اسعار الشحن من قبل الخطوط الملاحية أو زيادة في الرسوم الجمركية من قبل الجهات الرسمية سواء بسبب المخاطر الملاحية أو غيرها بعد اصدار هذه الفاتورة فإنه سيتم اضافة الفارق على الفاتورة عند وصول البضاعة الى مستودعاتنا',
];

const contacts = [
  ['رقم التواصل', 'Contact Number'], ['منطقة الاستلام', 'Receiving Area'], ['المستلم', 'Recipient'], ['المرسل', 'Sender'],
];
const columns = [
  ['نوع البضاعة', 'Description'], ['عدد الكراتين', 'CTN'], ['المقاس', 'Size'],
  ['إجمالي الحجم', 'CBM'], ['الوزن (كجم)', 'Weight (kg)'], ['ملاحظات', 'Notes'],
];

function Headings({ fields }: { fields: string[][] }) {
  return <thead><tr>{fields.map(([ar, en]) => <th scope="col" key={en}><bdi lang="ar" dir="rtl">{ar}</bdi><div>{en}</div></th>)}</tr></thead>;
}

export function VoucherPreview({ receiptNo, arrivedAt, contact, lines, products, direct, rowNotes, charges, unpriced, close }: {
  receiptNo: string; arrivedAt: string; contact: VoucherContact; lines: ActualReviewLine[]; products: Product[];
  direct?: boolean; rowNotes?: Record<string, string>;
  charges?: { rate: string; estimate: string }; unpriced: boolean; close: () => void;
}) {
  const { t } = useTranslation();
  const totals = deliveryTotals(lines);
  const productsById = new Map(products.map(product => [product.id, product]));
  const weight = lines.length && lines.every(line => line.weightKg != null)
    ? lines.reduce((sum, line) => sum + (line.weightKg ?? 0), 0).toFixed(3) : '';
  return <div className={styles.previewLayout}>
    <section className={'surface workspace-panel ' + styles.panel}>
      <div className={styles.heading}><h2>{t('approvalVoucherPreview')}</h2><span className={styles.pill}>{t('approvalDraft')}</span></div>
      <div dir="ltr" lang="en" className={styles.paper}>
        <header className={styles.paperHeader}>
          <strong>JAHEZ<br />TRADE CO.</strong>
          <div><bdi lang="ar" dir="rtl">سند استلام بضائع</bdi><br /><b>GOODS RECEIPT VOUCHER</b>
            <div>No. <bdi>{receiptNo}</bdi><br />Mark <bdi>{contact.shippingMark}</bdi></div></div>
          <img src={logo} alt="Jahez Trade Co." />
        </header>
        <table className={styles.paperTable}>
          <Headings fields={contacts} />
          <tbody><tr>{[contact.whatsAppNumber, contact.receivingArea, contact.recipient, contact.sender].map((value, index) =>
            <td key={contacts[index][1]}><bdi>{value}</bdi></td>)}</tr>
            <tr><td colSpan={4} className={styles.paperText}><bdi lang="ar">العميل</bdi> / Customer <bdi>{contact.customerName}</bdi>
              {' · '}<bdi lang="ar">تاريخ الاستلام</bdi> / Received {arrivedAt.slice(0, 10)}</td></tr>
          </tbody>
        </table>
        <table className={styles.paperTable}>
          <Headings fields={columns} />
          <tbody>{lines.map(line => {
            const product = line.productId ? productsById.get(line.productId) : undefined;
            const dimensions = [line.lengthCm, line.widthCm, line.heightCm];
            const size = dimensions.every(value => value != null) ? dimensions.join(' × ') + ' cm' : '';
            return <tr key={line.receiptLineId}>
              <td className={styles.paperText}>{direct ? <bdi>{line.observedName}</bdi> : <>{product?.nameAr && <div dir="rtl" lang="ar">{product.nameAr}</div>}
                {product?.nameEn && <div>{product.nameEn}</div>}{product?.nameCn && <div lang="zh-Hans">{product.nameCn}</div>}
                {!product && <bdi>{line.observedName}</bdi>}<bdi>{line.modelNo}</bdi></>}</td>
              <td>{line.cartons}</td><td>{size}</td><td>{line.cbm?.toFixed(6)}</td><td>{line.weightKg?.toFixed(3)}</td><td><bdi>{rowNotes?.[line.receiptLineId]}</bdi></td>
            </tr>;
          })}
          <tr><th className={styles.paperTotal} scope="row">Total / الإجمالي</th><td>{totals.cartons}</td><td />
            <td>{totals.cbm?.toFixed(6)}</td><td>{weight}</td><td /></tr></tbody>
        </table>
        <div className={styles.paperCharges}><span><strong>CBM Cost</strong> <bdi>{charges?.rate}</bdi></span>
          <span><strong>Total Cost</strong> <bdi>{charges?.estimate}</bdi>{charges && <> · Estimated</>}</span></div>
        {contact.customerNotes && <p dir="auto">{contact.customerNotes}</p>}
        <section lang="ar" dir="rtl" className={styles.voucherTerms}><strong>الشروط والملاحظات</strong>
          <ul>{terms.map(term => <li key={term}>{term}</li>)}</ul></section>
        <footer className={styles.paperFooter}><strong>JAHEZ TRADE CO.</strong><img src={qr} alt="Jahez Trade Co. QR" /></footer>
      </div>
    </section>
    <aside className={'surface workspace-panel ' + styles.panel}>
      <h2>{t('approvalPreviewDetails')}</h2>
      <p>{t('approvalPreviewHelp')}</p>
      {unpriced && <p><strong>{t('approvalPrice_unpriced')}</strong></p>}
      <button type="button" className="button" onClick={close}><ArrowLeft className="rtl-icon" size={16} aria-hidden="true" />{t('approvalBack')}</button>
    </aside>
  </div>;
}
