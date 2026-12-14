function approvalDetails(overrides = {}) {
  return {
    customerName: 'Synthetic customer',
    whatsAppNumber: '+12025550143',
    sender: 'Synthetic supplier',
    recipient: 'Synthetic receiving contact',
    receivingArea: 'Yiwu',
    shippingMark: 'SYNTHETIC-MARK',
    customerNotes: null,
    pricing: { decision: 'unpriced' },
    ...overrides,
  };
}

module.exports = { approvalDetails };
