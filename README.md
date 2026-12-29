# RetailScope | Sales performance

**Spoorthi Jolakula Suresh** · PostgreSQL 19 · Power BI Desktop · DAX

Why did merchandise sales fall by 63.47% in May 2025 when order volume fell by only 2.68%? I used Microsoft's AdventureWorks sample data to trace that change to the mix of recorded orders.

![Power BI executive overview with sales trends, channel mix and product rankings](documentation/executive-overview.webp)

## What changed in May?

| Customer group | April orders | May orders | April merchandise | May merchandise |
|---|---:|---:|---:|---:|
| Store-linked | 181 | 0 | 3,416,763.86 | 0.00 |
| Individual only | 2,098 | 2,218 | 1,805,994.88 | 1,908,059.49 |
| **Total** | **2,279** | **2,218** | **5,222,758.74** | **1,908,059.49** |

Individual purchases grew by 102,064.61 in value. The absence of recorded store-linked orders more than offset that gain. Before acting on the decline, I would check whether the source contains the full May store order history. The data alone cannot establish why those orders disappeared.

## Sales and customers

Across 31,465 orders, 19,119 purchasing customers bought 274,914 units. Merchandise subtotals reached 109,846,381.40 before tax and freight. The average order subtotal was 3,491.07.

- **Channel mix.** Offline orders accounted for 12.10% of orders and 73.27% of merchandise value. Their average subtotal was 21,147.58, compared with 1,061.45 online.
- **Customer concentration.** The 635 store-linked buyers represented 3.32% of buyers and 73.27% of merchandise value. Across both groups, 7,470 buyers placed multiple orders during the period. These buyers accounted for 93.84% of merchandise value.
- **Product mix.** AWC Logo Cap led by volume with 8,311 units. Mountain-200 Black, 38 led by merchandise value at 4,400,592.80.

## Data quality and model

Six source files supplied 173,147 rows, including 31,465 headers and 121,317 lines. The sales pipeline loads text into staging, preserves source fields in Bronze, applies types and constraints in Silver, and exposes Gold views for reporting. The four reference files load separately into Bronze through temporary tables.

| Check | Observed result |
|---|---|
| Duplicate order IDs and duplicate order-line keys | 0 groups in both checks |
| Orphan lines and orders without lines | 0 in each direction |
| Salesperson IDs | All 27,659 missing IDs occurred on online orders |
| Header subtotals versus summed lines | 30,770 exact matches and 695 differences of at most 0.000050. All matched after rounding line sums to four decimals |
| Product and customer joins | 121,317 lines retained, 0 uncategorised lines |

The fact table has one row per order line. The dashboard sums line totals and counts distinct orders. SQL aggregates lines before joining to headers to avoid double counting. The line sum and header total can differ slightly before rounding.

## Reproduce the analysis

Install PostgreSQL with psql. Create an empty database named retailscope. Download the [Microsoft AdventureWorks OLTP installation scripts](https://github.com/microsoft/sql-server-samples/tree/master/samples/databases/adventure-works) and extract the headerless tab-separated CSVs to `data/raw/AdventureWorks-oltp-install-script/`. Use SalesOrderHeader, SalesOrderDetail, Product, ProductCategory, ProductSubcategory and Customer. The checks target the snapshot above. Other releases may have different dates, layouts or counts.

From the repository root, run these commands in PowerShell against a fresh database. The load and build scripts protect existing data and are designed for a single initial run.

```powershell
$scripts = @(
  'sql/01_setup/01_create_schemas.sql'
  'sql/01_setup/02_validate_schemas.sql'
  'sql/02_ingestion/03_create_staging_tables.sql'
  'sql/02_ingestion/04_load_staging_sales.sql'
  'sql/02_ingestion/05_validate_staging_sales.sql'
  'sql/03_cleaning/06_build_sales.sql'
  'sql/05_analysis/07_sales_analysis.sql'
  'sql/04_modelling/08_enrich_sales.sql'
  'tests/channel_checks.sql'
)
foreach ($script in $scripts) {
    psql -X -U postgres -d retailscope -v ON_ERROR_STOP=1 -P pager=off -f $script
    if ($LASTEXITCODE -ne 0) { throw "Stopped at $script" }
}
```

Review the validation outputs against the table above. A successful command exit confirms execution only.

## Power BI

Import gold.sales_lines, gold.dim_product and gold.dim_customer as FactSales, DimProduct and DimCustomer. Connect the dimensions to FactSales by product_id and customer_id. Connect a daily calendar to order_date. Use active one-to-many relationships with single-direction filtering. See [dashboard checks](documentation/dashboard-checks.md) for the measures and validation steps.

## Scope

This analysis covers all recorded order statuses from 30 May 2022 to 29 June 2025. Monthly comparisons exclude the two boundary months. Amounts use the source values without currency conversion. Currency rate IDs are absent from 17,489 orders, so no currency symbol is assumed. Repeat purchase is measured within the observed window.
