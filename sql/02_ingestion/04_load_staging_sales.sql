-- ==================================================
-- Project: RetailScope
-- Script: 04_load_staging_sales.sql
-- Purpose: Load AdventureWorks sales data
-- ==================================================

\set ON_ERROR_STOP on

BEGIN;

-- Prevent duplicate loads

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM staging.sales_order_header
    ) OR EXISTS (
        SELECT 1 FROM staging.sales_order_detail
    ) THEN
        RAISE EXCEPTION 'Staging tables already contain data';
    END IF;
END
$$;

-- Load sales order header

\copy staging.sales_order_header FROM 'data/raw/AdventureWorks-oltp-install-script/SalesOrderHeader.csv' WITH (FORMAT csv, DELIMITER E'\t', HEADER false, NULL '', ENCODING 'UTF8')

-- Load sales order detail

\copy staging.sales_order_detail FROM 'data/raw/AdventureWorks-oltp-install-script/SalesOrderDetail.csv' WITH (FORMAT csv, DELIMITER E'\t', HEADER false, NULL '', ENCODING 'UTF8')

-- Validate imported row counts

DO $$
BEGIN
    IF (SELECT COUNT(*) FROM staging.sales_order_header) <> 31465
       OR
       (SELECT COUNT(*) FROM staging.sales_order_detail) <> 121317
    THEN
        RAISE EXCEPTION 'Source and destination row counts differ';
    END IF;
END
$$;

COMMIT;