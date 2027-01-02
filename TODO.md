# BizFlo ERP implementation status

Last updated: 2027-01-02

## Implemented on main

- Automotive Phase 1: customer vehicles, vehicle fitments and parts compatibility search.
- Automotive Phase 2: technicians, job cards, assignments, workflow states and inspection checklists.
- Automotive Phase 3: quotations, invoice conversion, POS checkout, stock deduction, payment receipts and retry protection.
- Phase 4: purchase orders, approval, goods receipts with partial delivery quantities, stock counts and controlled stock adjustments.
- Phase 4 returns: customer and supplier return records, approval decisions, quantity checks against original invoice/bill lines, stock restoration/removal and linked draft credit/debit journals.
- Phase 4 security: repaired tenant-scope checks on purchase-order items, goods-receipt items, stock-adjustment items and customer-return items. Added supplier-return tables and RLS policies, plus policy evaluation optimisation.
- Banking: bank-account register linked to the chart of accounts, opening balances, recent bank transaction visibility and draft statement-vs-book balance comparisons.
- Taxes: organisation tax-code register with sales, purchase, withholding and other types, rate and inclusive/exclusive setting.
- HR: employee register, employment status actions, leave requests and approval/rejection.
- Existing Accounting, Budgeting, Setup, Customers, Suppliers, Stock, Workshop and Sales workflows remain available.
- Footer search now includes the newly exposed modules and purchasing/return workflows.
- The live Supabase project has the reconciled automotive Phase 1–3 migrations and Phase 4 procurement/return migrations applied.

## Important workflow boundaries

- Customer and supplier return posting creates a balanced draft journal for the accounting team. Journal approval and final ledger posting remain governed by the existing journal workflow.
- Bank transactions are currently shown from the live bank transaction table. This screen does not fabricate transactions or bypass journal posting.
- Bank statement comparison is saved as a draft reconciliation. Transaction matching and final reconciliation completion still need a dedicated reconciliation-items workflow.
- Tax codes are configuration records only. Tax calculations and returns must use approved organisation-specific tax rules.
- Payroll calculation and posting remain disabled. Zimbabwe statutory deductions, effective dates, currencies, pay frequencies, overtime and allowances must be confirmed by the product owner before calculations can be trusted.
- Employee screens do not expose national ID, bank account or salary details.

## Release verification still required

- Confirm the latest GitHub Actions runs for Flutter tests, Dart analysis, Linux and Windows builds, Android APK packaging and Supabase function checks.
- Verify the APK on the owner's Samsung A24 and test session persistence, sign-out and all newly added screens with accounts that have the corresponding permissions.
- Test partial goods receipts, over-receipt rejection, duplicate posting protection, return quantity limits, stock balances and draft return journals using controlled test records.
- Test cross-organisation access denial for every Phase 4 child table.
- Test bank statement comparison against a known posted ledger balance.
- Validate tax-code setup with the organisation's accountant.
- Confirm payroll statutory rules before implementing payroll calculations.

## Security and data rules

- RLS and database RPCs are the security boundary; hiding UI controls is not authorisation.
- Do not write directly to stock balances or stock movements. Use the stock movement RPC.
- Do not create sample operational transactions or invent balances, tax rates or statutory deductions.
- Never expose service-role or other secret keys in Flutter or public assets.
- Keep all data organisation-scoped and preserve existing business records.
