# Hisab Sathi — Financial Reporting Logic

## 1. Authoritative Data Source

All metrics in `DriftReportRepository.buildPersonalReport` and `DriftTransactionRepository.loadDashboardSummary` are computed directly from persisted local SQLite records via Drift.

---

## 2. Date Period Boundaries

`DateRangeFilter.fromPreset` computes exact local calendar boundaries converted to UTC `[startInclusive, endExclusive)`:

* **Today:** `[00:00:00 today, 00:00:00 tomorrow)`
* **This Week:** `[Monday 00:00:00, +7 days)`
* **This Month:** `[1st of month 00:00:00, 1st of next month 00:00:00)`
* **This Year:** `[Jan 1 00:00:00, Jan 1 next year 00:00:00)`
* **Custom:** `[customStart 00:00:00, customEnd + 1 day 00:00:00)`

---

## 3. Aggregation & Exclusions

* **Included:** `status == 'posted'` AND `reversed_transaction_id IS NULL` AND `deleted_at IS NULL`.
* **Excluded:**
  * `draft` transactions (unconfirmed/unposted).
  * `reversed` originals and their `reversal` counter-entries (so a mistakenly entered and reversed expense nets to zero without inflating income).
  * `transfer` transactions (moving money between own accounts is neither income nor expense).

---

## 4. Report Outputs

1. **Totals:** `totalIncomePaisa`, `totalExpensePaisa`, `netSavingsPaisa = totalIncomePaisa - totalExpensePaisa`.
2. **Donut Chart:** Proportional breakdown of `Income`, `Expense`, and positive `Savings`.
3. **Category-wise Expenses & Income Sources:** Grouped by `category_id` with exact integer paisa totals and integer percentage shares (`(categoryPaisa * 100) ~/ totalPaisa`), sorted descending.
4. **Trend Series (`PeriodTrendPoint`):** Bucketed by hour (`Today`), weekday (`This Week`), day of month (`This Month`), month (`This Year`), or calendar day (`Custom`).
5. **Account Balances & Budget Performance:** Active account balances and period budget utilization.
