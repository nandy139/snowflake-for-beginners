/* =====================================================================
   Snowflake for Beginners - Ep12 Demo: Zero-copy cloning: instant copies, even of the past
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   No files needed: step 0 fills ORDERS with the 12 orders from Ep 6.
   Cost: tiny, a few seconds of queries.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first, then wait a few minutes
   Refills SNOWFLAKE_BEGINNERS.SHOP.ORDERS with Ep 6's 12 rows, so this
   demo works even if earlier episodes changed it. Your other
   tables in SNOWFLAKE_BEGINNERS are not touched.
   (Waiting a few minutes means the table already has some Time Travel
   history, so the OFFSET option in step 7 works too.)
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;
USE WAREHOUSE COMPUTE_WH;

DROP DATABASE IF EXISTS SNOWFLAKE_BEGINNERS_DEV;   -- the clone we make in step 5

CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

DROP TABLE IF EXISTS ORDERS_DEV;      -- made in step 2
DROP TABLE IF EXISTS ORDERS_RESCUE;   -- made in step 7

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

DELETE FROM ORDERS;   -- back to exactly Ep 6's 12 rows
INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid) VALUES
 (1001, '2026-11-01', 'Ravi',    'Hyderabad', 'Basmati Rice 5kg', 1, 650.00, TRUE),
 (1002, '2026-11-01', 'Priya',   'Chennai',   'Toor Dal 1kg',     2, 160.00, TRUE),
 (1003, '2026-11-02', 'Arjun',   'Bengaluru', 'Sunflower Oil 1L', 3, 145.50, FALSE),
 (1004, '2026-11-02', 'Meena',   'Pune',      'Atta 10kg',        1, 420.00, TRUE),
 (1005, '2026-11-03', 'Kiran',   'Hyderabad', 'Sugar 1kg',        4,  48.00, TRUE),
 (1006, '2026-11-03', 'Fatima',  'Mumbai',    'Tea Powder 500g',  1, 275.00, FALSE),
 (1007, '2026-11-04', 'Suresh',  'Chennai',   'Milk 1L',          6,  62.00, TRUE),
 (1008, '2026-11-04', 'Anjali',  'Delhi',     'Basmati Rice 5kg', 2, 650.00, TRUE),
 (1009, '2026-11-05', 'Vikram',  'Bengaluru', 'Toor Dal 1kg',     1, 160.00, FALSE),
 (1010, '2026-11-05', 'Lakshmi', 'Hyderabad', 'Atta 10kg',        2, 420.00, TRUE),
 (1011, '2026-11-06', 'Rahul',   'Pune',      'Sunflower Oil 1L', 2, 145.50, TRUE),
 (1012, '2026-11-06', 'Divya',   'Mumbai',    'Sugar 1kg',        5,  48.00, TRUE);
-- Expected: "number of rows inserted: 12"


/* ---------------------------------------------------------------------
   1. Set the context and look at the original table
   PROVES: we start from one normal table with 12 orders
   Expected: 12 rows, total_sales = 5496.50
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

SELECT COUNT(*)                     AS order_count,
       SUM(quantity * unit_price)   AS total_sales
FROM ORDERS;


/* ---------------------------------------------------------------------
   2. Clone the table
   PROVES: a full copy takes one line and finishes almost at once
   Expected: "Table ORDERS_DEV successfully created."
             Watch the query time at the bottom of the results: well under a second here.
   --------------------------------------------------------------------- */
CREATE TABLE ORDERS_DEV CLONE ORDERS;

-- PROVES: the clone has all the data
-- Expected: 12
SELECT COUNT(*) FROM ORDERS_DEV;


/* ---------------------------------------------------------------------
   3. Show that the clone shares storage with the original
   PROVES: clone and original belong to one "clone group" (same micro-partitions)
   Expected: 2 rows. ORDERS_DEV has a different ID, but its CLONE_GROUP_ID
             equals the ID of ORDERS.
   Note: ID and CLONE_GROUP_ID show at once. The byte columns can take
   1-2 hours to update, so don't worry if ACTIVE_BYTES looks old.
   --------------------------------------------------------------------- */
SELECT table_name,
       id,
       clone_group_id
FROM SNOWFLAKE_BEGINNERS.INFORMATION_SCHEMA.TABLE_STORAGE_METRICS
WHERE table_schema = 'SHOP'
  AND table_name IN ('ORDERS', 'ORDERS_DEV')
  AND table_dropped IS NULL
ORDER BY table_name;


/* ---------------------------------------------------------------------
   4. Change the clone only
   PROVES: the clone is independent. Changing it does not touch the original.
   Expected: "number of rows updated: 12"
   --------------------------------------------------------------------- */
UPDATE ORDERS_DEV
SET unit_price = unit_price * 1.10;      -- test a 10% price increase

-- Expected: ORDERS     5496.50   (unchanged)
--           ORDERS_DEV 6046.15   (10% higher)
SELECT 'ORDERS' AS table_name, SUM(quantity * unit_price) AS total_sales FROM ORDERS
UNION ALL
SELECT 'ORDERS_DEV',           SUM(quantity * unit_price)                FROM ORDERS_DEV;


/* ---------------------------------------------------------------------
   5. Clone a whole database
   PROVES: one line copies every schema and table inside
   Expected: "Database SNOWFLAKE_BEGINNERS_DEV successfully created."
             SHOW TABLES lists every table in SHOP: ORDERS, ORDERS_DEV,
             Ep 8's ORDERS_BIG (100,000,000 rows) and any later tables.
             Look at the "rows" column of ORDERS_BIG: 100 million rows
             cloned in seconds, zero data copied. (Skipped Ep 8? Then
             ORDERS_BIG is simply not in the list.)
   --------------------------------------------------------------------- */
CREATE DATABASE SNOWFLAKE_BEGINNERS_DEV CLONE SNOWFLAKE_BEGINNERS;

SHOW TABLES IN SCHEMA SNOWFLAKE_BEGINNERS_DEV.SHOP;

-- CREATE DATABASE ... CLONE also switches the worksheet to the new database.
-- Switch back, so the next steps change the real ORDERS table.
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   6. Make a classic mistake (on purpose): UPDATE with no WHERE
   PROVES: nothing yet. This sets up the rescue.
   Run the UPDATE and the SET together, one after the other, with no
   other query in between: LAST_QUERY_ID() must point at the UPDATE.
   Expected: "number of rows updated: 12", then "Statement executed successfully."
   --------------------------------------------------------------------- */
UPDATE ORDERS
SET is_paid = TRUE;                      -- oops: we forgot WHERE order_id = 1003

SET bad_query = LAST_QUERY_ID();         -- remember the ID of the bad UPDATE

-- Expected: 0  (we lost who still owes money)
SELECT COUNT(*) AS unpaid_orders FROM ORDERS WHERE is_paid = FALSE;


/* ---------------------------------------------------------------------
   7. Clone the table as it was just BEFORE the mistake
   PROVES: Time Travel + cloning = a copy of the past, in one line
   Expected: "Table ORDERS_RESCUE successfully created."
   --------------------------------------------------------------------- */
CREATE TABLE ORDERS_RESCUE CLONE ORDERS
  BEFORE (STATEMENT => $bad_query);

-- Other ways to say "from the past" (for reference):
--   CLONE ORDERS AT (OFFSET => -60*5);                                 -- 5 minutes ago
--   CLONE ORDERS AT (TIMESTAMP => '2026-12-12 18:00:00'::TIMESTAMP_LTZ);  -- an exact time

-- Expected: 3 unpaid orders (1003, 1006, 1009)
SELECT order_id, customer_name, item
FROM ORDERS_RESCUE
WHERE is_paid = FALSE
ORDER BY order_id;


/* ---------------------------------------------------------------------
   8. Put the good data back
   PROVES: the rescue clone can replace the broken table in one line
   Expected: "Statement executed successfully."
             then 3 unpaid orders in ORDERS again
   --------------------------------------------------------------------- */
ALTER TABLE ORDERS SWAP WITH ORDERS_RESCUE;   -- names swap: ORDERS now holds the good data

SELECT COUNT(*) AS unpaid_orders FROM ORDERS WHERE is_paid = FALSE;   -- Expected: 3

-- ORDERS_RESCUE now holds the broken version. Drop it.
DROP TABLE ORDERS_RESCUE;


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - "Object 'ORDERS' does not exist or not authorized"
       Wrong database or schema. Run USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
       (CREATE DATABASE ... CLONE in step 5 switches you to the new database.)
   - "Session variable '$BAD_QUERY' does not exist"
       The SET in step 6 was not run, or the worksheet session was reset.
       Use the OFFSET version in step 7 instead.
   - Step 7 gives 0 unpaid orders instead of 3
       Another query ran between the UPDATE and the SET, so $bad_query points
       at the wrong query. Copy the UPDATE's query ID from Query History and use
       BEFORE (STATEMENT => '<query id>'), or use the OFFSET version.
   - "Time travel data is not available for table ORDERS" (error 000707)
       The time you asked for is older than the table, or older than the Time
       Travel retention (1 day by default). Pick a more recent time.
   - "Object 'ORDERS_DEV' already exists"
       You ran step 2 twice. Use CREATE OR REPLACE TABLE ORDERS_DEV CLONE ORDERS;
   - Step 3 returns no rows
       You are not using ACCOUNTADMIN. Other roles get no rows from this view.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   --------------------------------------------------------------------- */
DROP DATABASE IF EXISTS SNOWFLAKE_BEGINNERS_DEV;
DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ORDERS_DEV;
-- ORDERS stays (later episodes use it). Never drop SNOWFLAKE_BEGINNERS.
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
