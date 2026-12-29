-- RetailScope | Run once via psql from the repository root after 06.
-- Read the four headerless tab files without interpreting backslash escapes.
-- Existing target objects are protected by CREATE and a single transaction.
\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE src_product (raw text) ON COMMIT DROP;
CREATE TEMP TABLE src_cat (raw text) ON COMMIT DROP;
CREATE TEMP TABLE src_sub (raw text) ON COMMIT DROP;
CREATE TEMP TABLE src_customer (raw text) ON COMMIT DROP;
\copy src_product FROM 'data/raw/AdventureWorks-oltp-install-script/Product.csv' WITH (FORMAT csv, DELIMITER E'\x1f', QUOTE E'\x01', ENCODING 'UTF8')
\copy src_cat FROM 'data/raw/AdventureWorks-oltp-install-script/ProductCategory.csv' WITH (FORMAT csv, DELIMITER E'\x1f', QUOTE E'\x01', ENCODING 'UTF8')
\copy src_sub FROM 'data/raw/AdventureWorks-oltp-install-script/ProductSubcategory.csv' WITH (FORMAT csv, DELIMITER E'\x1f', QUOTE E'\x01', ENCODING 'UTF8')
\copy src_customer FROM 'data/raw/AdventureWorks-oltp-install-script/Customer.csv' WITH (FORMAT csv, DELIMITER E'\x1f', QUOTE E'\x01', ENCODING 'UTF8')

CREATE TABLE bronze.sales_reference (
    source_name text NOT NULL, fields text[] NOT NULL,
    captured_at timestamptz DEFAULT transaction_timestamp()
);
INSERT INTO bronze.sales_reference (source_name, fields)
SELECT source_name, string_to_array(ltrim(raw,chr(65279)),chr(9),'')
FROM (
    SELECT 'Product' AS source_name, raw FROM src_product
    UNION ALL SELECT 'ProductCategory',raw FROM src_cat
    UNION ALL SELECT 'ProductSubcategory',raw FROM src_sub
    UNION ALL SELECT 'Customer',raw FROM src_customer
) s;
SELECT source_name, cardinality(fields) AS field_count, count(*) AS records
FROM bronze.sales_reference GROUP BY 1,2 ORDER BY 1,2;
DO $$
BEGIN
 IF EXISTS (SELECT FROM bronze.sales_reference WHERE cardinality(fields) <>
   CASE source_name WHEN 'Product' THEN 25 WHEN 'ProductCategory' THEN 4
   WHEN 'ProductSubcategory' THEN 5 WHEN 'Customer' THEN 7 END)
 THEN RAISE EXCEPTION 'Unexpected field count. Inspect the file layout before mapping.';
 END IF;
END $$;

CREATE TABLE silver.product_category (category_id int PRIMARY KEY, category_name text NOT NULL);
INSERT INTO silver.product_category SELECT fields[1]::int,fields[2]
FROM bronze.sales_reference WHERE source_name='ProductCategory';
CREATE TABLE silver.product_subcategory (
 subcategory_id int PRIMARY KEY, category_id int NOT NULL REFERENCES silver.product_category,
 subcategory_name text NOT NULL);
INSERT INTO silver.product_subcategory SELECT fields[1]::int,fields[2]::int,fields[3]
FROM bronze.sales_reference WHERE source_name='ProductSubcategory';
CREATE TABLE silver.product (
 product_id bigint PRIMARY KEY, product_name text NOT NULL, product_number text NOT NULL,
 subcategory_id int REFERENCES silver.product_subcategory);
INSERT INTO silver.product SELECT fields[1]::bigint,fields[2],fields[3],fields[19]::int
FROM bronze.sales_reference WHERE source_name='Product';
CREATE TABLE silver.customer (
 customer_id bigint PRIMARY KEY, person_id bigint, store_id bigint, territory_id int);
INSERT INTO silver.customer SELECT fields[1]::bigint,fields[2]::bigint,fields[3]::bigint,fields[4]::int
FROM bronze.sales_reference WHERE source_name='Customer';

DO $$
BEGIN
 IF EXISTS (SELECT FROM silver.sales_order_detail d LEFT JOIN silver.product p USING(product_id)
            WHERE p.product_id IS NULL)
 OR EXISTS (SELECT FROM silver.sales_order_header h LEFT JOIN silver.customer c USING(customer_id)
            WHERE c.customer_id IS NULL)
 THEN RAISE EXCEPTION 'Unmatched product or customer IDs. Check dataset versions.'; END IF;
END $$;

-- Power BI dimensions. A contact person may also be linked to a store.
CREATE VIEW gold.dim_product AS
SELECT p.product_id,p.product_name,p.product_number,s.subcategory_name,c.category_name
FROM silver.product p LEFT JOIN silver.product_subcategory s USING(subcategory_id)
LEFT JOIN silver.product_category c USING(category_id);
CREATE VIEW gold.dim_customer AS
SELECT customer_id,CASE WHEN store_id IS NOT NULL THEN 'Store-linked'
                        WHEN person_id IS NOT NULL THEN 'Individual only'
                        ELSE 'Unclassified' END AS customer_type
FROM silver.customer;
-- One row per order line. Never repeat header amounts here.
CREATE VIEW gold.sales_lines AS
SELECT d.sales_order_id,d.sales_order_detail_id,h.order_date::date AS order_date,
       h.customer_id,h.territory_id,h.status,
       CASE WHEN h.online_order_flag THEN 'Online' ELSE 'Offline' END AS channel,
       d.product_id,d.order_qty,d.unit_price,d.unit_price_discount,d.line_total
FROM silver.sales_order_detail d JOIN silver.sales_order_header h USING(sales_order_id);

SELECT count(*) AS lines, count(DISTINCT sales_order_id) AS orders,
       sum(order_qty) AS units, count(*) FILTER (WHERE category_name IS NULL) AS uncategorised_lines
FROM gold.sales_lines JOIN gold.dim_customer USING(customer_id) JOIN gold.dim_product USING(product_id);

SELECT product_id,product_name,category_name,units,round(merchandise_amount,2) AS merchandise
FROM gold.product_sales JOIN gold.dim_product USING(product_id)
WHERE product_id IN (712,782) ORDER BY product_id;

-- Is the repeat-customer pattern concentrated among store-linked customers?
WITH buyers AS (
 SELECT customer_type,customer_id,count(*) AS orders,sum(sub_total) AS amount
 FROM silver.sales_order_header JOIN gold.dim_customer USING(customer_id) GROUP BY 1,2
)
SELECT customer_type,count(*) AS buyers,count(*) FILTER (WHERE orders>1) AS repeat_buyers,
       round(sum(amount),2) AS merchandise,
       round(100*sum(CASE WHEN orders>1 THEN amount ELSE 0 END)/nullif(sum(amount),0),2) AS repeat_share_pct
FROM buyers GROUP BY 1 ORDER BY 1;

-- Explain April to May 2025 without combining header totals with detail rows.
SELECT date_trunc('month',order_date)::date AS month_start,online_order_flag,customer_type,
       count(*) AS orders,round(sum(sub_total),2) AS merchandise,round(avg(sub_total),2) AS avg_order
FROM silver.sales_order_header JOIN gold.dim_customer USING(customer_id)
WHERE order_date >= DATE '2025-04-01' AND order_date < DATE '2025-06-01'
GROUP BY 1,2,3 ORDER BY 1,2,3;
COMMIT;
