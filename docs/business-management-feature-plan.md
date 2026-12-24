# TAJIR AFRIQON — Business management feature plan

This plan uses the user-provided MobiBiz Kenya feature advertisement as a product-capability reference. TAJIR must retain its own name, green/gold identity, agriculture-first workflows, and role-based access. Do not copy MobiBiz branding, artwork, text, or interface assets.

## Product direction

Build one connected TAJIR business workspace across the eight TAJIR account types. General retail tools must be adapted to agricultural produce, farm inputs, tractor services, branches, suppliers, and Harvest Guard. Every screen and action must respect account permissions and branch boundaries.

## Capability mapping

| Reference capability | TAJIR destination | Current source evidence / next work |
|---|---|---|
| Sales and point of sale | TAJIR Trading → Sales | A native sales workspace exists. Verify receipt, payment modes, credit sales, and end-to-end sale posting on device. |
| Inventory and stock alerts | Trading → Stock | Stock balances and pending purchase-quality approval exist. Add configurable low-stock thresholds and alerts after confirming product/branch data rules. |
| Business reports | Business tools → Financial records | Financial records calculate sales, purchase costs, receipts, supplier payments, and outstanding balances. Validate totals against real transactions. |
| Stocktaking | Trading → Stocktake | Not yet verified in source. Add physical-count sessions, expected-vs-counted variance, approval, and audit trail. |
| Customer management and credit | Trading → Customers / Sales | Customer workspace and outstanding customer balances are present. Verify credit limits, statements, and collection workflow. |
| Multi-branch management | TAJIR Branches | Branch-aware stock and branch requests are present. Verify transfers, permissions, and branch-level reporting. |
| Employee management | TAJIR Team | Staff accounts are present. Verify role assignment, branch scope, and account lifecycle. |
| Delivery and rider management | Logistics / Driver | Driver and delivery-related code exists. Verify assignment, proof of delivery, status updates, and owner visibility. |
| Employee targets and commissions | Team performance | Not yet verified in source. Define measurable targets and commission rules before implementing calculations or payouts. |
| Excel / CSV product import | Product catalogue | Not yet verified in source. Add validated import preview, duplicate detection, row-level errors, and an import audit log. |
| Expenses | Business tools + Harvest Guard | Farm expenses are recorded locally in Harvest Guard; purchase costs are used in financial records. A shared business-expense ledger still needs verification/design. |
| AI product photo suggestions | Product catalogue | Not yet verified. Treat as optional assistance; user must approve image and product match before publishing. |
| Online shop | TAJIR Marketplace | Marketplace/product workflows exist. Verify public/invite-only storefront, listing controls, and order lifecycle. |
| Invoices and quotations | Trading documents | Receipt generation and quotation-related code exist. Verify numbering, PDF/share output, and conversion of accepted quote to sale. |
| Suppliers and purchasing | Procurement | Supplier records, offers, purchases, and payment verification exist in financial records. Validate supplier onboarding and purchase lifecycle. |
| Offline POS | Trading offline mode | Offline stock snapshot is present, but this is not proof of offline sale capture or later sync. Implement an idempotent offline sale queue only after backend conflict, stock, and payment rules are defined. |

## Delivery order

1. Protect existing account/branch permissions and preserve TAJIR HARVEST GUARD access for client/farmer accounts.
2. Complete and test core sales, invoices/quotations, customer credit, purchasing, and branch stock transfers.
3. Add stocktaking and low-stock alerts with audit history.
4. Add shared expenses, team targets, and commission calculations with director approval controls.
5. Add CSV import with preview and error handling.
6. Complete driver delivery proof and offline transaction queue with retry/idempotency.
7. Consider AI photo suggestions as an optional assisted catalogue tool.

## Release acceptance

- No feature is marked complete from a screen or button alone; verify the full save, permissions, persistence, and reporting path.
- Offline capabilities must state exactly which actions work offline and which require connectivity.
- Never expose one branch's private records to another branch or another user's private Harvest Guard records.
- Verify on Android hardware and run Flutter analysis, automated tests, release invariants, and signed APK checks before distributing a new installable APK.
