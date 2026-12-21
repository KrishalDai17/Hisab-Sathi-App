import 'dart:io';
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../core/utils/npr_formatter.dart';
import '../domain/business_models.dart';

/// Generates Nepali business invoice PDFs and business report PDFs using exact
/// integer paisa amounts (`NPR`) and triggers native preview/print/share sheets.
abstract final class InvoicePdfService {
  static final DateFormat _dateFmt = DateFormat('yyyy-MM-dd');

  static String _money(int paisa) =>
      NprFormatter.format(paisa, symbol: 'NPR', includePaisaIfZero: paisa % 100 != 0);

  /// Built-in PDF Type-1 Helvetica handles Latin-1; sanitize symbols such as
  /// Devanagari or rupee characters if present in free-text fields so PDF
  /// generation never throws on missing glyphs.
  static String _safe(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    return raw
        .replaceAll('रू', 'NPR')
        .replaceAll('₹', 'NPR')
        .replaceAll(RegExp(r'[^\x20-\x7E\xA0-\xFF\n]'), '?');
  }

  static Future<Uint8List> buildInvoicePdfBytes({
    required InvoiceModel invoice,
    required BusinessSettingsModel settings,
  }) async {
    final doc = pw.Document();
    final forest = PdfColor.fromInt(0xFF14593E);
    final subtleBg = PdfColor.fromInt(0xFFF6F7F4);
    final border = PdfColor.fromInt(0xFFDDE3DE);
    final muted = PdfColor.fromInt(0xFF5D6862);

    pw.MemoryImage? logoImg;
    final logoPath = settings.businessLogoPath;
    if (logoPath != null && logoPath.isNotEmpty) {
      final f = File(logoPath);
      if (await f.exists()) {
        try {
          logoImg = pw.MemoryImage(await f.readAsBytes());
        } catch (_) {
          logoImg = null;
        }
      }
    }

    final partyLabel = invoice.invoiceType == InvoiceType.purchase ||
            invoice.invoiceType == InvoiceType.purchaseReturn
        ? 'Supplier'
        : 'Bill To';
    final partyName =
        invoice.customerName ?? invoice.supplierName ?? 'Walk-in Cash Party';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          // Header
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: forest,
              borderRadius: pw.BorderRadius.circular(10),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (logoImg != null) ...[
                        pw.Container(
                          width: 44,
                          height: 44,
                          margin: const pw.EdgeInsets.only(right: 12),
                          child: pw.Image(logoImg, fit: pw.BoxFit.contain),
                        ),
                      ],
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              _safe(settings.businessName),
                              style: pw.TextStyle(
                                color: PdfColors.white,
                                fontSize: 18,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                            if ((settings.businessAddress ?? '').isNotEmpty)
                              pw.Text(
                                _safe(settings.businessAddress),
                                style: const pw.TextStyle(
                                  color: PdfColors.white,
                                  fontSize: 9.5,
                                ),
                              ),
                            if ((settings.businessPhone ?? '').isNotEmpty ||
                                (settings.businessEmail ?? '').isNotEmpty)
                              pw.Text(
                                [
                                  if ((settings.businessPhone ?? '').isNotEmpty)
                                    'Tel: ${_safe(settings.businessPhone)}',
                                  if ((settings.businessEmail ?? '').isNotEmpty)
                                    _safe(settings.businessEmail),
                                ].join('  |  '),
                                style: const pw.TextStyle(
                                  color: PdfColors.white,
                                  fontSize: 9,
                                ),
                              ),
                            if ((settings.panNumber ?? '').isNotEmpty ||
                                (settings.vatNumber ?? '').isNotEmpty)
                              pw.Padding(
                                padding: const pw.EdgeInsets.only(top: 3),
                                child: pw.Text(
                                  [
                                    if ((settings.panNumber ?? '').isNotEmpty)
                                      'PAN: ${_safe(settings.panNumber)}',
                                    if ((settings.vatNumber ?? '').isNotEmpty)
                                      'VAT: ${_safe(settings.vatNumber)}',
                                  ].join('   '),
                                  style: pw.TextStyle(
                                    color: PdfColors.white,
                                    fontSize: 9,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      invoice.invoiceType.label.toUpperCase(),
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 13,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      '#${_safe(invoice.invoiceNumber)}',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      'Status: ${invoice.status.label}',
                      style: const pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          // Party & Dates
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              color: subtleBg,
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: border),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      partyLabel,
                      style: pw.TextStyle(color: muted, fontSize: 9),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      _safe(partyName),
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Date: ${_dateFmt.format(invoice.issuedAt.toLocal())}',
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                    if (invoice.dueAt != null)
                      pw.Text(
                        'Due Date: ${_dateFmt.format(invoice.dueAt!.toLocal())}',
                        style: const pw.TextStyle(fontSize: 10),
                      ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          // Items Table
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: border, width: 0.6),
            headerDecoration: pw.BoxDecoration(color: forest),
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontSize: 9.5,
              fontWeight: pw.FontWeight.bold,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9.5),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 6,
            ),
            headers: const [
              '#',
              'Description',
              'Qty',
              'Rate',
              'Disc',
              'Tax',
              'Total',
            ],
            columnWidths: const {
              0: pw.FixedColumnWidth(24),
              1: pw.FlexColumnWidth(3.2),
              2: pw.FixedColumnWidth(36),
              3: pw.FlexColumnWidth(1.4),
              4: pw.FlexColumnWidth(1.1),
              5: pw.FlexColumnWidth(1.1),
              6: pw.FlexColumnWidth(1.6),
            },
            data: List.generate(invoice.items.length, (i) {
              final item = invoice.items[i];
              return [
                '${i + 1}',
                _safe(item.itemName),
                '${item.quantity}',
                _money(item.unitPricePaisa),
                item.discountPaisa > 0 ? _money(item.discountPaisa) : '-',
                item.taxAmountPaisa > 0 ? _money(item.taxAmountPaisa) : '-',
                _money(item.lineTotalPaisa),
              ];
            }),
          ),
          pw.SizedBox(height: 14),
          // Totals summary
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                flex: 3,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if ((invoice.paymentTerms ?? '').isNotEmpty) ...[
                      pw.Text(
                        'Payment Terms',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        _safe(invoice.paymentTerms),
                        style: pw.TextStyle(fontSize: 9, color: muted),
                      ),
                      pw.SizedBox(height: 6),
                    ],
                    if ((invoice.notes ?? '').isNotEmpty) ...[
                      pw.Text(
                        'Notes',
                        style: pw.TextStyle(
                          fontSize: 9.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Text(
                        _safe(invoice.notes),
                        style: pw.TextStyle(fontSize: 9, color: muted),
                      ),
                    ],
                  ],
                ),
              ),
              pw.SizedBox(width: 24),
              pw.Expanded(
                flex: 2,
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: border),
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.Column(
                    children: [
                      _summaryRow('Subtotal', _money(invoice.subtotalPaisa)),
                      if (invoice.discountPaisa > 0)
                        _summaryRow(
                          'Discount',
                          '- ${_money(invoice.discountPaisa)}',
                        ),
                      if (invoice.taxAmountPaisa > 0)
                        _summaryRow(
                          'Tax (${(invoice.taxRateBasisPoints / 100).toStringAsFixed(invoice.taxRateBasisPoints % 100 == 0 ? 0 : 2)}%${invoice.isTaxInclusive ? ' Incl.' : ''})',
                          _money(invoice.taxAmountPaisa),
                        ),
                      pw.Divider(color: border),
                      _summaryRow(
                        'Grand Total',
                        _money(invoice.totalAmountPaisa),
                        bold: true,
                      ),
                      _summaryRow('Paid', _money(invoice.paidAmountPaisa)),
                      _summaryRow(
                        'Remaining Due',
                        _money(invoice.outstandingAmountPaisa),
                        bold: true,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Text(
            'Generated by Hisab Sathi (Karobar AI). Businesses must independently verify invoice format and statutory tax compliance under applicable Nepal regulations.',
            style: pw.TextStyle(fontSize: 8, color: muted),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static Future<Uint8List> buildBusinessReportPdfBytes({
    required BusinessReportsBundle bundle,
    required BusinessSettingsModel settings,
  }) async {
    final doc = pw.Document();
    final forest = PdfColor.fromInt(0xFF14593E);
    final border = PdfColor.fromInt(0xFFDDE3DE);
    final pnl = bundle.profitAndLoss;
    final tax = bundle.taxSummary;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            '${_safe(settings.businessName)} - Business Financial Report',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: forest,
            ),
          ),
          pw.Text(
            'Period: ${_dateFmt.format(bundle.dateRange.startInclusive.toLocal())} to ${_dateFmt.format(bundle.dateRange.endExclusive.subtract(const Duration(days: 1)).toLocal())}',
            style: const pw.TextStyle(fontSize: 10),
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            '1. Profit & Loss (Accrual Double-Entry Basis)',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          _kvTable([
            ['Sales Revenue', _money(pnl.salesRevenuePaisa)],
            ['Sales Returns', '- ${_money(pnl.salesReturnsPaisa)}'],
            ['Net Sales', _money(pnl.netSalesPaisa)],
            ['Cost of Goods Sold (WAC)', '- ${_money(pnl.costOfGoodsSoldPaisa)}'],
            ['Gross Profit', _money(pnl.grossProfitPaisa)],
            ['Operating Expenses', '- ${_money(pnl.operatingExpensesPaisa)}'],
            ['Net Accounting Profit', _money(pnl.netProfitPaisa)],
          ], border),
          pw.SizedBox(height: 14),
          pw.Text(
            '2. Cash Flow & Tax Summary',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          _kvTable([
            ['Cash & Bank Inflow (Receipts)', _money(bundle.totalCashInPaisa)],
            ['Cash & Bank Outflow (Payments)', _money(bundle.totalCashOutPaisa)],
            [
              'Net Cash Flow',
              _money(bundle.totalCashInPaisa - bundle.totalCashOutPaisa),
            ],
            ['Output Tax (Sales)', _money(tax.outputTaxCollectedPaisa)],
            ['Input Tax (Purchases)', _money(tax.inputTaxPaidPaisa)],
            ['Net Tax Position', _money(tax.netTaxPayablePaisa)],
          ], border),
          pw.SizedBox(height: 14),
          pw.Text(
            '3. Trial Balance (Cumulative Posted Journal)',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: border, width: 0.6),
            headerDecoration: pw.BoxDecoration(color: forest),
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headers: const ['Code', 'Account', 'Kind', 'Debit', 'Credit'],
            data: [
              ...bundle.trialBalance.map(
                (t) => [
                  _safe(t.accountCode),
                  _safe(t.accountName),
                  _safe(t.accountKind),
                  _money(t.debitTotalPaisa),
                  _money(t.creditTotalPaisa),
                ],
              ),
              [
                '',
                'TOTAL',
                '',
                _money(bundle.trialBalanceTotalDebitsPaisa),
                _money(bundle.trialBalanceTotalCreditsPaisa),
              ],
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Note: Trial Balance and Profit & Loss reflect recorded transactions up to the selected end date; this is not labeled as a full statutory balance sheet.',
            style: const pw.TextStyle(fontSize: 8.5),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _summaryRow(
    String label,
    String value, {
    bool bold = false,
  }) {
    final style = pw.TextStyle(
      fontSize: bold ? 10.5 : 9.5,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(value, style: style),
        ],
      ),
    );
  }

  static pw.Widget _kvTable(List<List<String>> rows, PdfColor border) {
    return pw.TableHelper.fromTextArray(
      border: pw.TableBorder.all(color: border, width: 0.6),
      cellStyle: const pw.TextStyle(fontSize: 9.5),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      data: rows,
    );
  }

  static Future<void> printInvoice({
    required InvoiceModel invoice,
    required BusinessSettingsModel settings,
  }) async {
    await Printing.layoutPdf(
      name: '${invoice.invoiceNumber}.pdf',
      onLayout: (_) => buildInvoicePdfBytes(
        invoice: invoice,
        settings: settings,
      ),
    );
  }

  static Future<void> shareInvoice({
    required InvoiceModel invoice,
    required BusinessSettingsModel settings,
  }) async {
    final bytes = await buildInvoicePdfBytes(
      invoice: invoice,
      settings: settings,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${invoice.invoiceNumber}.pdf',
      subject: '${invoice.invoiceType.label} ${invoice.invoiceNumber}',
    );
  }

  static Future<void> printBusinessReport({
    required BusinessReportsBundle bundle,
    required BusinessSettingsModel settings,
  }) async {
    await Printing.layoutPdf(
      name: '${_safe(settings.businessName)}_report.pdf',
      onLayout: (_) => buildBusinessReportPdfBytes(
        bundle: bundle,
        settings: settings,
      ),
    );
  }

  static Future<void> shareBusinessReport({
    required BusinessReportsBundle bundle,
    required BusinessSettingsModel settings,
  }) async {
    final bytes = await buildBusinessReportPdfBytes(
      bundle: bundle,
      settings: settings,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'hisab_sathi_business_report.pdf',
      subject: '${_safe(settings.businessName)} Financial Report',
    );
  }
}
