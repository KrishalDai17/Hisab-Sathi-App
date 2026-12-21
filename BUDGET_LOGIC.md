# Hisab Sathi — Budget Calculation & Threshold Logic

## 1. Spending Aggregation Formula

Implemented in `DriftBudgetRepository.listBudgetsForPeriod(workspaceId, year, month)`:

1. Queries all non-deleted `budgets` for `(workspace_id, year, month)`.
2. Queries all `transactions` in `[monthStart, nextMonthStart)` matching:
   * `workspace_id = workspaceId`
   * `deleted_at IS NULL`
   * `status = 'posted'`
   * `reversed_transaction_id IS NULL` (excludes reversed pairs)
   * `transaction_type = 'expense'` (excludes income and transfers)
3. Sums `amount_paisa` for either:
   * All workspace expenses when `budget.category_id IS NULL` (overall monthly budget), or
   * Only expenses matching `budget.category_id` (category-specific budget).

```text
remaining_paisa = limit_paisa - spent_paisa
utilization_percent = (spent_paisa * 100) ~/ limit_paisa   (when limit_paisa > 0)
```

---

## 2. Configurable Warning & Danger States

| State | Condition | UI Presentation |
| :--- | :--- | :--- |
| **Normal** | `utilization_percent < warning_threshold_percent` | Forest/income green progress bar; no alert banner |
| **Warning** | `utilization_percent >= warning_threshold_percent && < danger_threshold_percent` | Amber/warning indicator + Dashboard `Expense Alert` banner |
| **Danger / Exceeded** | `utilization_percent >= danger_threshold_percent` | Deep red indicator + Dashboard `Expense Alert` banner |

* **Defaults for user-created budgets:** `warning_threshold_percent = 80`, `danger_threshold_percent = 100` (configurable per budget).
* **No-budget safety rule:** When `budgets.isEmpty` for a selected period, `hasActiveBudget = false` and **no budget warning is displayed**.
* **Historical Periods:** `BudgetsScreen` lets users step backward/forward across months to review previous budget utilization against stored expenses.
