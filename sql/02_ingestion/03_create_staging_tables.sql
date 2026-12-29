-- ==================================================
-- Project: RetailScope
-- Script: 03_create_staging_tables.sql
-- Purpose: Create staging tables for raw sales data
-- Database: PostgreSQL
-- ==================================================

-- 1. Sales Order Header

CREATE TABLE IF NOT EXISTS staging.sales_order_header (
    sales_order_id TEXT,
    revision_number TEXT,
    order_date TEXT,
    due_date TEXT,
    ship_date TEXT,
    status TEXT,
    online_order_flag TEXT,
    sales_order_number TEXT,
    purchase_order_number TEXT,
    account_number TEXT,
    customer_id TEXT,
    sales_person_id TEXT,
    territory_id TEXT,
    bill_to_address_id TEXT,
    ship_to_address_id TEXT,
    ship_method_id TEXT,
    credit_card_id TEXT,
    credit_card_approval_code TEXT,
    currency_rate_id TEXT,
    sub_total TEXT,
    tax_amt TEXT,
    freight TEXT,
    total_due TEXT,
    comment TEXT,
    rowguid TEXT,
    modified_date TEXT
);

-- 2. Sales Order Detail

CREATE TABLE IF NOT EXISTS staging.sales_order_detail (

    sales_order_id TEXT,
    sales_order_detail_id TEXT,
    carrier_tracking_number TEXT,
    order_qty TEXT,
    product_id TEXT,
    special_offer_id TEXT,
    unit_price TEXT,
    unit_price_discount TEXT,
    line_total TEXT,
    rowguid TEXT,
    modified_date TEXT

);