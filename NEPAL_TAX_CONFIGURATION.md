# Nepal Tax Configuration & Invoice Compliance Notes

## 1. Configurable Settings (`WorkspaceSettings` & `BusinessSettingsScreen`)
Each business workspace maintains isolated configuration fields:
- `panNumber`: Optional Permanent Account Number (PAN).
- `vatNumber`: Optional VAT Registration Number.
- `defaultTaxRateBps`: Configurable tax rate in integer basis points (`0` = 0%, `500` = 5%, `1300` = 13%, or any custom integer rate `0..10000` bps).
- `isTaxInclusive`: Supports both tax-exclusive (tax added on top of unit price) and tax-inclusive (tax backed out using integer basis points rounding) pricing.
- Per-line `isTaxable` toggle on Products and Invoice Line Items supports mixed taxable and non-taxable items on a single invoice.

## 2. Invoice Layout & Tax Breakdown
`InvoiceDetailScreen` and `InvoicePdfService.buildInvoicePdfBytes` display:
- Business Name, Address, Phone, Email, Optional Logo, and PAN/VAT Registration numbers (when configured).
- Party details, Invoice Number, Issue Date, Due Date, Itemized Qty/Rate/Discount/Tax/Total, Grand Total, Paid Amount, Remaining Due, and Payment Terms.

## 3. Statutory Disclaimer
No tax rate is hardcoded as universally applicable across all Nepali enterprises. Generated PDF invoices and Tax Summary reports are operational accounting tools; businesses must independently verify applicable **Nepal Inland Revenue Department (IRD)** VAT, PAN, e-billing, and statutory invoicing requirements for their registration threshold and business category.
