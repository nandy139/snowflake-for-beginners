/* =====================================================================
   Snowflake for Beginners - Ep21 Demo: Dynamic tables: pipelines that keep themselves up to date
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   No files needed: step 1 rebuilds ORDERS from Ep 6 if it is missing.
   Cost: small, but dynamic tables keep refreshing on their own.
   SUSPEND them at the end (step 8) so they stop using credits.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   Removes only this episode's objects. ORDERS is kept.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
DROP DYNAMIC TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.CITY_SALES;
DROP DYNAMIC TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.CLEAN_ORDERS;
DELETE FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS WHERE order_id BETWEEN 2101 AND 2104;  -- this episode's new orders only
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;
-- (On a brand-new account the DELETE fails because ORDERS doesn't exist yet. That's fine: skip it.)


/* ---------------------------------------------------------------------
   1. Context, and the base table (catch-up for anyone who skipped Ep 6)
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA   IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

CREATE TABLE IF NOT EXISTS ORDERS (
    order_id       NUMBER,
    order_date     DATE,
    customer_name  VARCHAR,
    city           VARCHAR,
    item           VARCHAR,
    quantity       NUMBER,
    unit_price     NUMBER(10,2),
    is_paid        BOOLEAN,
    loaded_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);

-- The 12 rows from kirana_orders.csv (Ep 6). Inserted ONLY if ORDERS is empty.
INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid)
SELECT * FROM VALUES
    (1001, '2026-11-01'::DATE, 'Ravi',    'Hyderabad', 'Basmati Rice 5kg', 1, 650.00, TRUE),
    (1002, '2026-11-01'::DATE, 'Priya',   'Chennai',   'Toor Dal 1kg',     2, 160.00, TRUE),
    (1003, '2026-11-02'::DATE, 'Arjun',   'Bengaluru', 'Sunflower Oil 1L', 3, 145.50, FALSE),
    (1004, '2026-11-02'::DATE, 'Meena',   'Pune',      'Atta 10kg',        1, 420.00, TRUE),
    (1005, '2026-11-03'::DATE, 'Kiran',   'Hyderabad', 'Sugar 1kg',        4,  48.00, TRUE),
    (1006, '2026-11-03'::DATE, 'Fatima',  'Mumbai',    'Tea Powder 500g',  1, 275.00, FALSE),
    (1007, '2026-11-04'::DATE, 'Suresh',  'Chennai',   'Milk 1L',          6,  62.00, TRUE),
    (1008, '2026-11-04'::DATE, 'Anjali',  'Delhi',     'Basmati Rice 5kg', 2, 650.00, TRUE),
    (1009, '2026-11-05'::DATE, 'Vikram',  'Bengaluru', 'Toor Dal 1kg',     1, 160.00, FALSE),
    (1010, '2026-11-05'::DATE, 'Lakshmi', 'Hyderabad', 'Atta 10kg',        2, 420.00, TRUE),
    (1011, '2026-11-06'::DATE, 'Rahul',   'Pune',      'Sunflower Oil 1L', 2, 145.50, TRUE),
    (1012, '2026-11-06'::DATE, 'Divya',   'Mumbai',    'Sugar 1kg',        5,  48.00, TRUE)
WHERE (SELECT COUNT(*) FROM ORDERS) = 0;

-- Expected: the kirana orders (12 rows if you start from Ep 6 data)
SELECT * FROM ORDERS ORDER BY order_id;


/* ---------------------------------------------------------------------
   2. Pipeline step 1: CLEAN_ORDERS
   PROVES: a dynamic table is just a SELECT that Snowflake keeps filled
   TARGET_LAG = DOWNSTREAM: no clock of its own; it refreshes only when
   a table that reads from it needs fresh data.
   Expected: "Table CLEAN_ORDERS successfully created."
   --------------------------------------------------------------------- */
CREATE OR REPLACE DYNAMIC TABLE CLEAN_ORDERS
    TARGET_LAG = DOWNSTREAM
    WAREHOUSE  = COMPUTE_WH
AS
SELECT
    order_id,
    order_date,
    INITCAP(TRIM(city))       AS city,         -- tidy: " hyderabad " -> "Hyderabad"
    item,
    quantity,
    unit_price,
    quantity * unit_price     AS line_total,
    is_paid
FROM ORDERS;


/* ---------------------------------------------------------------------
   3. Pipeline step 2: CITY_SALES (our live scoreboard)
   PROVES: target lag is a freshness promise. 1 minute is the minimum.
   Expected: "Table CITY_SALES successfully created."
   --------------------------------------------------------------------- */
CREATE OR REPLACE DYNAMIC TABLE CITY_SALES
    TARGET_LAG = '1 minute'
    WAREHOUSE  = COMPUTE_WH
AS
SELECT
    city,
    COUNT(*)                            AS orders,
    SUM(line_total)                     AS total_sales,
    SUM(IFF(is_paid, 0, line_total))    AS unpaid_amount
FROM CLEAN_ORDERS
GROUP BY city;

-- PROVES: it is filled straight away (first refresh runs on create)
-- Expected (Ep 6 data): Hyderabad top at 1,682.00; Delhi 1,300.00;
--   Pune 711.00; Chennai 692.00; Bengaluru 596.50 (all unpaid); Mumbai 515.00
SELECT * FROM CITY_SALES ORDER BY total_sales DESC;

-- Expected: both dynamic tables, with their target lag and warehouse
SHOW DYNAMIC TABLES IN SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   4. The magic moment: add orders to the BASE table only
   PROVES: we never touch CITY_SALES, yet it catches up by itself
   Expected: "number of rows inserted: 4"
   --------------------------------------------------------------------- */
INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid) VALUES
    (2101, CURRENT_DATE(), 'Function Hall Caterers', 'Bengaluru', 'Basmati Rice 25kg', 4, 2200.00, FALSE),
    (2102, CURRENT_DATE(), 'Rahul M',                'Bengaluru', 'Toor Dal 1kg',      5,  160.00, TRUE),
    (2103, CURRENT_DATE(), 'Kavya',                  'Bengaluru', 'Ghee 1L',           2,  620.00, FALSE),
    (2104, CURRENT_DATE(), 'Nikhil',                 'Bengaluru', 'Tea Powder 500g',   1,  275.00, TRUE);

-- CITY_SALES may not have refreshed yet. Wait about a minute, then run this.
-- Expected: Bengaluru jumps to the top: 6 orders, 11,711.50 total, 10,636.50 unpaid
SELECT * FROM CITY_SALES ORDER BY total_sales DESC;


/* ---------------------------------------------------------------------
   5. Proof: the refresh history
   PROVES: Snowflake did the refreshes, and tells you how
   Expected: rows for CLEAN_ORDERS and CITY_SALES; REFRESH_ACTION shows
   INCREMENTAL, FULL or NO_DATA
   --------------------------------------------------------------------- */
SELECT name, state, refresh_action, refresh_trigger,
       data_timestamp, refresh_start_time, refresh_end_time
FROM TABLE(INFORMATION_SCHEMA.DYNAMIC_TABLE_REFRESH_HISTORY())
WHERE name IN ('CLEAN_ORDERS', 'CITY_SALES')
ORDER BY refresh_start_time DESC;

-- Snowsight (clicks): open CITY_SALES in the database explorer, then the
-- Graph tab, to see ORDERS -> CLEAN_ORDERS -> CITY_SALES.


/* ---------------------------------------------------------------------
   6. Try to change it by hand (fails ON PURPOSE)
   PROVES: a dynamic table's rows only ever come from its query
   Expected: an error, because you can't INSERT into a dynamic table
   --------------------------------------------------------------------- */
INSERT INTO CITY_SALES VALUES ('Mumbai', 1, 100000, 0);   -- a fake one-lakh row


/* ---------------------------------------------------------------------
   7. Don't want to wait? Refresh right now
   Expected: "Statement executed successfully." then the latest numbers
   --------------------------------------------------------------------- */
ALTER DYNAMIC TABLE CITY_SALES REFRESH;
SELECT * FROM CITY_SALES ORDER BY total_sales DESC;


/* ---------------------------------------------------------------------
   8. Save credits: pause the pipeline (DO NOT SKIP)
   Expected: "Statement executed successfully." (twice)
   --------------------------------------------------------------------- */
ALTER DYNAMIC TABLE CITY_SALES   SUSPEND;
ALTER DYNAMIC TABLE CLEAN_ORDERS SUSPEND;

-- To start again later:
-- ALTER DYNAMIC TABLE CLEAN_ORDERS RESUME;
-- ALTER DYNAMIC TABLE CITY_SALES   RESUME;

-- Optional clean-up (keeps ORDERS for other episodes):
-- DROP DYNAMIC TABLE IF EXISTS CITY_SALES;
-- DROP DYNAMIC TABLE IF EXISTS CLEAN_ORDERS;
-- DELETE FROM ORDERS WHERE order_id BETWEEN 2101 AND 2104;
