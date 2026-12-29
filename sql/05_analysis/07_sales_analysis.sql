-- RetailScope | Sales analysis, all order statuses, source currency units.
-- Merchandise subtotal excludes tax and freight. No FX conversion.
-- Run using psql after 06_build_sales.sql. Safe to rerun.
\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;

\echo 01 - Pipeline checks
SELECT count(*) AS orders, sum(line_count) AS order_lines, sum(units) AS units,
       count(*) FILTER (WHERE gap_after_rounding IS DISTINCT FROM 0) AS unresolved
FROM gold.order_reconciliation;

\echo 02 - Channel mix and basket size
-- Compute weighted averages from totals, not averages of monthly averages.
SELECT coalesce(channel, 'Overall') AS channel, sum(orders) AS orders,
       round(100 * sum(orders) / (SELECT sum(orders) FROM gold.monthly_sales), 2) AS order_pct,
       sum(units) AS units, round(sum(units) / sum(orders), 2) AS units_per_order,
       round(sum(merchandise_subtotal), 2) AS merchandise,
       round(100 * sum(merchandise_subtotal) /
             nullif((SELECT sum(merchandise_subtotal) FROM gold.monthly_sales), 0), 2) AS merchandise_pct,
       round(sum(merchandise_subtotal) / sum(orders), 2) AS avg_order_subtotal,
       round(sum(total_due), 2) AS total_due
FROM gold.monthly_sales GROUP BY ROLLUP(channel) ORDER BY grouping(channel), channel;

\echo 03 - Monthly growth, excluding both boundary months from comparisons
-- First and last observed months may lack coverage. Skip gaps in calendar months.
WITH monthly AS (
    SELECT month_start, sum(orders) AS orders, sum(merchandise_subtotal) AS amount
    FROM gold.monthly_sales GROUP BY month_start
), trend AS (
    SELECT *, lag(amount) OVER w AS prior_amount, lag(month_start) OVER w AS prior_month,
           min(month_start) OVER () AS first_month, max(month_start) OVER () AS last_month
    FROM monthly WINDOW w AS (ORDER BY month_start)
)
SELECT month_start, orders, round(amount, 2) AS merchandise,
       round(amount / orders, 2) AS avg_order_subtotal,
       CASE WHEN month_start IN (first_month,last_month) THEN 'boundary'
            WHEN prior_month = first_month THEN 'prior boundary'
            WHEN prior_month + interval '1 month' <> month_start THEN 'gap'
            WHEN prior_amount = 0 THEN 'zero base' ELSE 'comparable' END AS comparison,
       CASE WHEN month_start < last_month AND prior_month > first_month
                 AND prior_month + interval '1 month' = month_start
            THEN round(100 * (amount - prior_amount) / nullif(prior_amount, 0), 2)
       END AS mom_pct
FROM trend ORDER BY month_start;

\echo 04 - Product leaders by units and by merchandise amount
WITH ranked AS (
    SELECT *, rank() OVER (ORDER BY units DESC) AS unit_rank,
              rank() OVER (ORDER BY merchandise_amount DESC) AS amount_rank
    FROM gold.product_sales
)
SELECT product_id, orders, units, round(merchandise_amount,2) AS merchandise,
       unit_rank, amount_rank
FROM ranked WHERE unit_rank <= 10 OR amount_rank <= 10
ORDER BY amount_rank, product_id;

\echo 05 - Repeat customers within the observed period
WITH buyers AS (
    SELECT customer_id, count(*) AS orders, sum(sub_total) AS amount
    FROM silver.sales_order_header GROUP BY customer_id
)
SELECT count(*) AS customers, count(*) FILTER (WHERE orders = 1) AS single_order,
       count(*) FILTER (WHERE orders > 1) AS repeat_buyers,
       round(100.0 * count(*) FILTER (WHERE orders > 1) / nullif(count(*),0),2) AS repeat_buyer_pct,
       round(100 * sum(CASE WHEN orders > 1 THEN amount ELSE 0 END) /
             nullif(sum(amount),0),2) AS repeat_buyer_merchandise_pct
FROM buyers;

\echo 06 - Top ten customers by order frequency
SELECT customer_id, count(*) AS orders, round(sum(sub_total),2) AS merchandise
FROM silver.sales_order_header GROUP BY customer_id
ORDER BY orders DESC, merchandise DESC, customer_id LIMIT 10;

\echo 07 - Currency rate coverage by territory and channel
-- Missing rate IDs alone do not establish a currency or an error.
SELECT territory_id, online_order_flag, count(*) AS orders,
       count(*) - count(currency_rate_id) AS missing_rate_ids
FROM silver.sales_order_header GROUP BY territory_id, online_order_flag
ORDER BY territory_id, online_order_flag;
COMMIT;
