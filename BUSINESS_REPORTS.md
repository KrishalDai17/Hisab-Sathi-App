# Business Reports & Analytics

Implemented in `DriftBusinessReportRepository.buildBusinessReports` (`lib/features/business/data/drift_business_report_repository.dart`) and rendered in `BusinessReportsScreen` (`lib/features/business/presentation/screens/business_reports_and_settings_screen.dart`), with PDF export/share via `InvoicePdfService.buildBusinessReportPdfBytes`.

## All 12 Implemented Reports
1. **Profit & Loss Report (Accrual Double-Entry Basis):**
   - Computes `Sales Revenue (4001)` - `Sales Returns (4002)` = `Net Sales`, minus `Cost of Goods Sold (5001)` = `Gross Profit`, minus `Operating Expenses (5200)` = `Net Accounting Profit`.
   - Accurately treats credit sales as revenue when invoiced rather than when cash is collected.
2. **Sales Report:** Posted `sale` invoices in the date filter range.
3. **Purchase Report:** Posted `purchase` bills in the date filter range.
4. **Expense Report:** Business operating expenses in the selected date range (strictly separated from Personal expenses).
5. **Customer Outstanding Report:** Customers with positive `receivableBalancePaisa`.
6. **Supplier Outstanding Report:** Suppliers with positive `payableBalancePaisa`.
7. **Inventory Valuation Report:** Active products valued at `quantityOnHand * weightedAvgCostPaisa`.
8. **Stock Movement Report:** Chronological stock in/out/adjustment audit movements in the date range.
9. **Cash Flow Summary:** Total actual cash/bank/wallet inflows (`Payments.paymentDirection == 'inbound'`) minus outflows (`outbound`), explicitly separated from Accrual Profit.
10. **Tax Summary:** Net taxable sales, output tax collected, net taxable purchases, input tax paid, and net tax position.
11. **Account Ledger:** Posted double-entry `JournalEntries` and their balanced `JournalLines` in the selected period.
12. **Trial Balance:** Cumulative account debits vs credits across all posted journal entries up to `dateRange.endExclusive`. Explicitly labeled as a Trial Balance rather than a complete statutory Balance Sheet.
