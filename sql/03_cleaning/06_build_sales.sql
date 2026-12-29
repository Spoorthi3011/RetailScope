-- RetailScope | Run after 05_validate_staging_sales.sql using psql -X -f
-- One-time snapshot. Existing objects cause an error instead of being replaced.
-- The whole build rolls back on error when launched with the supplied command.
\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL REPEATABLE READ;

-- Bronze preserves all imported fields, including NULLs, as received in staging.
CREATE TABLE bronze.sales_order_header AS
SELECT s.*, transaction_timestamp() AS captured_at,
       'SalesOrderHeader.csv'::text AS source_file
FROM staging.sales_order_header s;

CREATE TABLE bronze.sales_order_detail AS
SELECT s.*, transaction_timestamp() AS captured_at,
       'SalesOrderDetail.csv'::text AS source_file
FROM staging.sales_order_detail s;

-- Silver selects analytical columns only. Avoid carrying card fields into reports.
CREATE TABLE silver.sales_order_header (
    sales_order_id bigint PRIMARY KEY,
    customer_id bigint NOT NULL,
    territory_id integer,
    order_date timestamp NOT NULL,
    due_date timestamp,
    ship_date timestamp,
    status smallint,
    online_order_flag boolean NOT NULL,
    sales_person_id bigint,
    currency_rate_id bigint,
    sub_total numeric NOT NULL,
    tax_amt numeric NOT NULL,
    freight numeric NOT NULL,
    total_due numeric NOT NULL,
    CHECK (ship_date >= order_date),
    CHECK (due_date >= order_date),
    CHECK (total_due = sub_total + tax_amt + freight)
);

INSERT INTO silver.sales_order_header
SELECT sales_order_id::bigint, customer_id::bigint, territory_id::integer,
       order_date::timestamp, due_date::timestamp, ship_date::timestamp,
       status::smallint,
       CASE online_order_flag WHEN '1' THEN true WHEN '0' THEN false END,
       sales_person_id::bigint, currency_rate_id::bigint,
       sub_total::numeric, tax_amt::numeric, freight::numeric, total_due::numeric
FROM bronze.sales_order_header;

CREATE TABLE silver.sales_order_detail (
    sales_order_id bigint REFERENCES silver.sales_order_header,
    sales_order_detail_id bigint,
    product_id bigint NOT NULL,
    order_qty integer NOT NULL CHECK (order_qty > 0),
    unit_price numeric NOT NULL CHECK (unit_price >= 0),
    unit_price_discount numeric NOT NULL CHECK (unit_price_discount BETWEEN 0 AND 1),
    line_total numeric NOT NULL CHECK (line_total >= 0),
    PRIMARY KEY (sales_order_id, sales_order_detail_id),
    CHECK (line_total = round(order_qty * unit_price * (1 - unit_price_discount), 6))
);

INSERT INTO silver.sales_order_detail
SELECT sales_order_id::bigint, sales_order_detail_id::bigint,
       product_id::bigint, order_qty::integer, unit_price::numeric,
       unit_price_discount::numeric, line_total::numeric
FROM bronze.sales_order_detail;

-- Aggregate before joining so an order total is counted exactly once.
CREATE VIEW gold.order_reconciliation AS
WITH lines AS (
    SELECT sales_order_id, count(*) AS line_count, sum(order_qty) AS units,
           sum(line_total) AS line_sum
    FROM silver.sales_order_detail GROUP BY sales_order_id
)
SELECT h.sales_order_id, h.sub_total, l.line_count, l.units, l.line_sum,
       h.sub_total - l.line_sum AS raw_gap,
       h.sub_total - round(l.line_sum, 4) AS gap_after_rounding
FROM silver.sales_order_header h LEFT JOIN lines l USING (sales_order_id);

-- These counts and precision limit belong to this AdventureWorks snapshot.
DO $$
BEGIN
    IF (SELECT count(*) FROM silver.sales_order_header) <> 31465
       OR (SELECT count(*) FROM silver.sales_order_detail) <> 121317 THEN
        RAISE EXCEPTION 'Unexpected snapshot counts. Check staging.';
    END IF;
    IF EXISTS (SELECT FROM gold.order_reconciliation
               WHERE line_count IS NULL OR abs(raw_gap) > 0.000050) THEN
        RAISE EXCEPTION 'Missing lines or subtotal gap beyond observed precision.';
    END IF;
END $$;

-- All order statuses. Use recorded subtotals for merchandise amounts.
-- Source amounts only. No FX conversion or revenue recognition is assumed.
CREATE VIEW gold.monthly_sales AS
SELECT date_trunc('month', h.order_date)::date AS month_start,
       CASE WHEN h.online_order_flag THEN 'Online' ELSE 'Offline' END AS channel,
       count(*) AS orders, count(DISTINCT h.customer_id) AS customers,
       sum(r.units) AS units, sum(h.sub_total) AS merchandise_subtotal,
       sum(h.tax_amt) AS tax, sum(h.freight) AS freight,
       sum(h.total_due) AS total_due, round(avg(h.sub_total), 2) AS avg_order_subtotal
FROM silver.sales_order_header h
JOIN gold.order_reconciliation r USING (sales_order_id)
GROUP BY 1, 2;

CREATE VIEW gold.product_sales AS
SELECT product_id, count(DISTINCT sales_order_id) AS orders,
       sum(order_qty) AS units, sum(line_total) AS merchandise_amount
FROM silver.sales_order_detail GROUP BY product_id;

SELECT count(*) AS orders, sum(line_count) AS order_lines,
       count(*) FILTER (WHERE raw_gap = 0) AS exact_matches,
       count(*) FILTER (WHERE raw_gap <> 0) AS small_gaps,
       count(*) FILTER (WHERE gap_after_rounding <> 0) AS still_different,
       max(abs(raw_gap)) AS largest_gap
FROM gold.order_reconciliation;

SELECT sales_order_id, sub_total, line_sum, raw_gap, gap_after_rounding
FROM gold.order_reconciliation WHERE gap_after_rounding <> 0
ORDER BY abs(gap_after_rounding) DESC, sales_order_id LIMIT 10;

SELECT channel, sum(orders) AS orders, sum(units) AS units,
       sum(merchandise_subtotal) AS merchandise_subtotal,
       sum(total_due) AS total_due
FROM gold.monthly_sales GROUP BY channel ORDER BY channel;

SELECT * FROM gold.product_sales ORDER BY units DESC, product_id LIMIT 10;
COMMIT;
