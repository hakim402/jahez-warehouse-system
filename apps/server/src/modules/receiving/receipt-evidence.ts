// Both the worker manifest and Office approval must agree on the issue target.
// Historical PO requests also accept a delivery-wide attachment for a row issue.
export function issueEvidenceTarget(receipt: string, direct: string) {
  return `((f.entity_type = 'receipt' AND f.entity_id = ${receipt} AND (NOT ${direct} OR i.receipt_line_id IS NULL))
    OR (f.entity_type = 'receipt_line' AND EXISTS (
      SELECT 1 FROM receipt_lines line WHERE line.id = f.entity_id AND line.receipt_id = ${receipt}
        AND ((NOT ${direct} AND i.receipt_line_id IS NULL) OR i.receipt_line_id = line.id))))`;
}
