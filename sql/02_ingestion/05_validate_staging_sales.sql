-- ============================================================
-- PROJECT       : RetailScope
-- SCRIPT        : 05_validate_staging_sales.sql
-- DATABASE      : PostgreSQL
-- AUTHOR        : Spoorthi Jolakula Suresh
-- PURPOSE       : Validate staging sales data quality
-- ============================================================
\set ON_ERROR_STOP on

-- ============================================================
-- 01. HEADER DUPLICATE DETECTION
-- Expected: 0 rows
-- ============================================================

SELECT
    sales_order_id,
    COUNT(*) AS occurrence_count
FROM staging.sales_order_header
GROUP BY sales_order_id
HAVING COUNT(*) > 1
ORDER BY occurrence_count DESC;


-- ============================================================
-- 02. DETAIL DUPLICATE DETECTION
-- Validate composite key uniqueness
-- Expected: 0 rows
-- ============================================================

SELECT
    sales_order_id,
    sales_order_detail_id,
    COUNT(*) AS occurrence_count
FROM staging.sales_order_detail
GROUP BY
    sales_order_id,
    sales_order_detail_id
HAVING COUNT(*) > 1
ORDER BY occurrence_count DESC;


-- ============================================================
-- 03. HEADER UNIQUENESS VALIDATION
-- ============================================================

SELECT
    COUNT(*) AS total_records,

    COUNT(DISTINCT sales_order_id)
        AS unique_orders,

    COUNT(sales_order_id)
        - COUNT(DISTINCT sales_order_id)
        AS duplicate_excess_records,

    COUNT(*) - COUNT(sales_order_id)
        AS missing_order_ids

FROM staging.sales_order_header;


-- ============================================================
-- 04. HEADER NULL VALIDATION
-- ============================================================

SELECT
    COUNT(*) AS total_records,

    COUNT(*) - COUNT(sales_order_id)
        AS missing_order_ids,

    COUNT(*) - COUNT(customer_id)
        AS missing_customer_ids,

    COUNT(*) - COUNT(order_date)
        AS missing_order_dates,

    COUNT(*) - COUNT(sales_person_id)
        AS missing_salesperson_ids,

    COUNT(*) - COUNT(currency_rate_id)
        AS missing_currency_rates,

    COUNT(*) - COUNT(sub_total)
        AS missing_subtotals,

    COUNT(*) - COUNT(tax_amt)
        AS missing_tax_amounts,

    COUNT(*) - COUNT(freight)
        AS missing_freight,

    COUNT(*) - COUNT(total_due)
        AS missing_total_due

FROM staging.sales_order_header;


-- ============================================================
-- 05. DETAIL NULL VALIDATION
-- ============================================================

SELECT
    COUNT(*) AS total_records,

    COUNT(*) - COUNT(sales_order_id)
        AS missing_order_ids,

    COUNT(*) - COUNT(sales_order_detail_id)
        AS missing_detail_ids,

    COUNT(*) - COUNT(product_id)
        AS missing_product_ids,

    COUNT(*) - COUNT(order_qty)
        AS missing_quantity,

    COUNT(*) - COUNT(unit_price)
        AS missing_unit_price,

    COUNT(*) - COUNT(unit_price_discount)
        AS missing_discounts,

    COUNT(*) - COUNT(line_total)
        AS missing_line_total

FROM staging.sales_order_detail;


-- ============================================================
-- 06. SALES CHANNEL INVESTIGATION
-- Investigate missing salesperson IDs
-- ============================================================

SELECT
    online_order_flag,

    COUNT(*) AS total_orders,

    COUNT(sales_person_id)
        AS with_salesperson,

    COUNT(*) - COUNT(sales_person_id)
        AS without_salesperson,

    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE sales_person_id IS NULL
        ) / COUNT(*),
        2
    ) AS missing_salesperson_percentage

FROM staging.sales_order_header
GROUP BY online_order_flag
ORDER BY online_order_flag;


-- ============================================================
-- 07. REFERENTIAL INTEGRITY
-- Identify order lines without matching headers
-- Expected: 0
-- ============================================================

SELECT
    COUNT(*) AS orphan_order_lines

FROM staging.sales_order_detail AS d

LEFT JOIN staging.sales_order_header AS h
    ON d.sales_order_id = h.sales_order_id

WHERE h.sales_order_id IS NULL;


-- ============================================================
-- 08. ORDERS WITHOUT ORDER LINES
-- Expected: 0
-- ============================================================

SELECT
    COUNT(*) AS orders_without_details

FROM staging.sales_order_header AS h

LEFT JOIN staging.sales_order_detail AS d
    ON h.sales_order_id = d.sales_order_id

WHERE d.sales_order_id IS NULL;


-- ============================================================
-- 09. NUMERIC FORMAT VALIDATION
-- Identify invalid or non-finite numeric values
-- Expected: 0 invalid records
-- ============================================================

SELECT
    'sales_order_header' AS table_name,

    COUNT(*) AS invalid_numeric_records

FROM staging.sales_order_header

WHERE sub_total !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
   OR tax_amt !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
   OR freight !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
   OR total_due !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'

UNION ALL

SELECT
    'sales_order_detail',

    COUNT(*)

FROM staging.sales_order_detail

WHERE order_qty !~ '^[+-]?[0-9]+$'
   OR unit_price !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
   OR unit_price_discount !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
   OR line_total !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$';


-- Stop before calculations if numeric formats are invalid.

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM staging.sales_order_header
        WHERE sub_total !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
           OR tax_amt !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
           OR freight !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
           OR total_due !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
    )
    OR EXISTS (
        SELECT 1
        FROM staging.sales_order_detail
        WHERE order_qty !~ '^[+-]?[0-9]+$'
           OR unit_price !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
           OR unit_price_discount !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
           OR line_total !~ '^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$'
    )
    THEN
        RAISE EXCEPTION 'Invalid numeric values detected. Review validation 09.';
    END IF;
END
$$;


-- ============================================================
-- 10. HEADER FINANCIAL RECONCILIATION
-- Total Due = Subtotal + Tax + Freight
-- Expected: 0 mismatches
-- ============================================================

SELECT
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE total_due::NUMERIC IS DISTINCT FROM
        (
            sub_total::NUMERIC
            + tax_amt::NUMERIC
            + freight::NUMERIC
        )
    ) AS financial_mismatches,

    MAX(
        ABS(
            total_due::NUMERIC
            - (
                sub_total::NUMERIC
                + tax_amt::NUMERIC
                + freight::NUMERIC
            )
        )
    ) AS maximum_difference

FROM staging.sales_order_header;


-- ============================================================
-- 11. DETAIL FINANCIAL RECONCILIATION
-- Line Total = Quantity * Unit Price * (1 - Discount)
-- Expected: 0 mismatches
-- ============================================================

SELECT
    COUNT(*) AS total_order_lines,

    COUNT(*) FILTER (
        WHERE line_total::NUMERIC IS DISTINCT FROM
        ROUND(
            order_qty::NUMERIC
            * unit_price::NUMERIC
            * (1 - unit_price_discount::NUMERIC),
            6
        )
    ) AS line_total_mismatches

FROM staging.sales_order_detail;


-- ============================================================
-- 12. HEADER VS DETAIL SUBTOTAL RECONCILIATION
-- Aggregate order lines before joining to prevent double counting
-- ============================================================

WITH detail_totals AS (

    SELECT
        sales_order_id,

        SUM(line_total::NUMERIC)
            AS calculated_subtotal

    FROM staging.sales_order_detail

    GROUP BY sales_order_id

),

reconciliation AS (

    SELECT
        h.sales_order_id,

        h.sub_total::NUMERIC AS recorded_subtotal,

        d.calculated_subtotal,

        ABS(
            h.sub_total::NUMERIC
            - d.calculated_subtotal
        ) AS difference

    FROM staging.sales_order_header AS h

    LEFT JOIN detail_totals AS d
        ON h.sales_order_id = d.sales_order_id

)

SELECT
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE difference = 0
    ) AS exact_matches,

    COUNT(*) FILTER (
        WHERE difference > 0
          AND difference <= 0.01
    ) AS minor_differences,

    COUNT(*) FILTER (
        WHERE difference > 0.01
    ) AS differences_above_one_cent,

    COUNT(*) FILTER (
        WHERE difference IS NULL
    ) AS unable_to_reconcile,

    MAX(difference) AS maximum_difference

FROM reconciliation;


-- ============================================================
-- 13. DATE VALIDATION
-- Identify invalid timestamps and chronological inconsistencies
-- ============================================================

WITH validated_dates AS (

    SELECT

        CASE
            WHEN pg_input_is_valid(order_date, 'timestamp')
            THEN order_date::TIMESTAMP
        END AS order_date,

        CASE
            WHEN pg_input_is_valid(due_date, 'timestamp')
            THEN due_date::TIMESTAMP
        END AS due_date,

        CASE
            WHEN pg_input_is_valid(ship_date, 'timestamp')
            THEN ship_date::TIMESTAMP
        END AS ship_date,

        order_date IS NOT NULL
            AND NOT pg_input_is_valid(order_date, 'timestamp')
            AS invalid_order_date,

        due_date IS NOT NULL
            AND NOT pg_input_is_valid(due_date, 'timestamp')
            AS invalid_due_date,

        ship_date IS NOT NULL
            AND NOT pg_input_is_valid(ship_date, 'timestamp')
            AS invalid_ship_date

    FROM staging.sales_order_header

)

SELECT
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE invalid_order_date
    ) AS invalid_order_dates,

    COUNT(*) FILTER (
        WHERE invalid_due_date
    ) AS invalid_due_dates,

    COUNT(*) FILTER (
        WHERE invalid_ship_date
    ) AS invalid_ship_dates,

    COUNT(*) FILTER (
        WHERE ship_date < order_date
    ) AS shipped_before_order,

    COUNT(*) FILTER (
        WHERE due_date < order_date
    ) AS due_before_order,

    COUNT(*) FILTER (
        WHERE ship_date > due_date
    ) AS late_shipments,

    MIN(order_date) AS earliest_order,

    MAX(order_date) AS latest_order

FROM validated_dates;


-- ============================================================
-- 14. BUSINESS RULE VALIDATION
-- ============================================================

SELECT
    COUNT(*) AS total_order_lines,

    COUNT(*) FILTER (
        WHERE order_qty::NUMERIC <= 0
    ) AS non_positive_quantity,

    COUNT(*) FILTER (
        WHERE unit_price::NUMERIC < 0
    ) AS negative_unit_prices,

    COUNT(*) FILTER (
        WHERE unit_price_discount::NUMERIC < 0
           OR unit_price_discount::NUMERIC > 1
    ) AS invalid_discounts,

    COUNT(*) FILTER (
        WHERE line_total::NUMERIC < 0
    ) AS negative_line_totals,

    COUNT(*) FILTER (
        WHERE unit_price::NUMERIC = 0
    ) AS zero_price_items

FROM staging.sales_order_detail;


-- ============================================================
-- 15. FINAL RECORD COUNT SUMMARY
-- Compare staging records with original source line counts
-- ============================================================

WITH record_counts AS (

    SELECT
        'sales_order_header' AS table_name,
        31465 AS expected_records,
        COUNT(*) AS actual_records
    FROM staging.sales_order_header

    UNION ALL

    SELECT
        'sales_order_detail',
        121317,
        COUNT(*)
    FROM staging.sales_order_detail

)

SELECT
    table_name,
    expected_records,
    actual_records,

    actual_records - expected_records AS difference,

    CASE
        WHEN expected_records = actual_records
        THEN 'PASS'
        ELSE 'FAIL'
    END AS validation_status

FROM record_counts

ORDER BY table_name;


-- ============================================================
-- END OF STAGING SALES VALIDATION
-- ============================================================