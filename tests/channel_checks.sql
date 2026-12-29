-- Run after 08. Compare the Power BI cards with all date and category filters cleared.
-- This mirrors the Power BI line-based measures, including distinct buyers.
SELECT coalesce(channel,'All') AS channel,
       round(sum(line_total),2) AS merchandise,
       count(DISTINCT sales_order_id) AS orders,
       count(DISTINCT customer_id) AS purchasing_customers,
       sum(order_qty) AS units,
       round(sum(line_total)/nullif(count(DISTINCT sales_order_id),0),2) AS avg_order
FROM gold.sales_lines
GROUP BY ROLLUP(channel)
ORDER BY grouping(channel), channel;
