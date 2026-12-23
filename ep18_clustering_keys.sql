/* =====================================================================
   Snowflake for Beginners - Ep18 Demo: Clustering keys: when they help, when they waste money
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   No files needed: the big table is generated with SQL.
   Cost: small. Two heavy steps run on a SMALL warehouse for a few minutes.
   Automatic Clustering is switched on only for a moment and suspended
   straight away, so it should cost nothing.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
DROP TABLE IF EXISTS BIG_ORDERS;
DROP TABLE IF EXISTS BIG_ORDERS_SORTED;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;

-- The small ORDERS table from Ep 6. Created and filled only if missing.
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


/* ---------------------------------------------------------------------
   1. Role, warehouse, and where we work
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- Turn off the result cache, so every query really reads the table.
-- PROVES: the numbers we see below come from real work, not from memory
ALTER SESSION SET USE_CACHED_RESULT = FALSE;


/* ---------------------------------------------------------------------
   2. A small table: nothing to prune
   PROVES: a clustering key on a small table is pure waste
   Expected: JSON with "total_partition_count" : 1
   (We pass the column because ORDERS has no clustering key.)
   --------------------------------------------------------------------- */
SELECT COUNT(*) FROM ORDERS;                 -- Expected: 12
SELECT SYSTEM$CLUSTERING_INFORMATION('ORDERS', '(order_date)');


/* ---------------------------------------------------------------------
   3. A big, badly mixed table (shop two: every bill in a random box)
   PROVES: when dates arrive mixed up, every micro-partition holds every date
   1 billion rows, dates picked at random across 2025-01-01 .. 2026-12-31.
   Time: about 1 minute on SMALL in the video (it varies by account).
   If it is too slow, change 1000000000 to 100000000. The lesson is the same,
   with fewer partitions.
   Expected: "Table BIG_ORDERS successfully created."
   --------------------------------------------------------------------- */
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'SMALL';

CREATE OR REPLACE TABLE BIG_ORDERS AS
SELECT
    SEQ8() + 1                                                            AS order_id,
    DATEADD(day, UNIFORM(0, 729, RANDOM()), '2025-01-01'::DATE)           AS order_date,
    GET(ARRAY_CONSTRUCT('Ravi','Priya','Arjun','Meena','Kiran','Fatima',
                        'Suresh','Anjali','Vikram','Lakshmi','Rahul','Divya'),
        UNIFORM(0, 11, RANDOM()))::VARCHAR                                AS customer_name,
    GET(ARRAY_CONSTRUCT('Hyderabad','Chennai','Bengaluru','Pune','Mumbai','Delhi'),
        UNIFORM(0, 5, RANDOM()))::VARCHAR                                 AS city,
    GET(ARRAY_CONSTRUCT('Basmati Rice 5kg','Toor Dal 1kg','Sunflower Oil 1L','Atta 10kg',
                        'Sugar 1kg','Tea Powder 500g','Milk 1L'),
        UNIFORM(0, 6, RANDOM()))::VARCHAR                                 AS item,
    UNIFORM(1, 10, RANDOM())                                              AS quantity,
    (UNIFORM(2000, 65000, RANDOM()) / 100)::NUMBER(10,2)                  AS unit_price,
    UNIFORM(1, 100, RANDOM()) > 15                                        AS is_paid
FROM TABLE(GENERATOR(ROWCOUNT => 1000000000));   -- 1 BILLION ROWS

ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL';

SELECT COUNT(*) FROM BIG_ORDERS;             -- Expected: 1000000000


/* ---------------------------------------------------------------------
   4. One week of sales on the mixed table
   PROVES: pruning cannot skip anything when dates are mixed
   Expected: 6 rows, one per city.
   Then open Query Profile (the "..." next to the result, or Monitoring >
   Query History) and click the TableScan box:
   Partitions scanned is (almost) equal to Partitions total.
   --------------------------------------------------------------------- */
SELECT city, SUM(quantity * unit_price) AS week_sales
FROM BIG_ORDERS
WHERE order_date BETWEEN '2026-03-01' AND '2026-03-07'
GROUP BY city
ORDER BY week_sales DESC;

-- Optional: the same numbers as text, if you prefer SQL to the profile.
-- Run it straight after the query above.
-- Expected: PARTITIONS_SCANNED about the same as PARTITIONS_TOTAL
SELECT operator_statistics:pruning:partitions_scanned::NUMBER AS partitions_scanned,
       operator_statistics:pruning:partitions_total::NUMBER   AS partitions_total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID()))
WHERE operator_type = 'TableScan';


/* ---------------------------------------------------------------------
   5. Snowflake's clustering report on the mixed table
   PROVES: clustering depth measures how mixed the data is
   Expected: "average_depth" is a big number, close to
             "total_partition_count" (every date is in almost every box)
   --------------------------------------------------------------------- */
SELECT SYSTEM$CLUSTERING_INFORMATION('BIG_ORDERS', '(order_date)');


/* ---------------------------------------------------------------------
   6. Ask the price before you buy
   PROVES: you can estimate Automatic Clustering cost without enabling it
   Expected: JSON with "initial" (one-time credits) and "maintenance"
   (credits per day). "maintenance" will be empty or missing here: new
   clustering keys use Optima Clustering (since Sep 2026), which estimates
   only the one-time cost, and this table has no history yet. Estimates
   are best effort and can be off by 100% or more.
   So your numbers can differ from anyone else's.
   --------------------------------------------------------------------- */
SELECT SYSTEM$ESTIMATE_AUTOMATIC_CLUSTERING_COSTS('BIG_ORDERS', '(order_date)');


/* ---------------------------------------------------------------------
   7. Sort it ourselves, once (shop one: one month per box)
   PROVES: the same data, stored in date order, prunes far better
   This is a normal query on our own warehouse, not Automatic Clustering.
   Time: about 2 minutes on SMALL in the video (it varies by account).
   Expected: "Table BIG_ORDERS_SORTED successfully created."
   --------------------------------------------------------------------- */
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'SMALL';

CREATE OR REPLACE TABLE BIG_ORDERS_SORTED AS
SELECT * FROM BIG_ORDERS
ORDER BY order_date;

ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL';


/* ---------------------------------------------------------------------
   8. Same question, on the sorted copy
   PROVES: pruning now skips almost every micro-partition
   Expected: the SAME 6 rows and totals as step 4.
   Query Profile > TableScan: Partitions scanned is now tiny
   (a handful), Partitions total is about the same as step 4.
   --------------------------------------------------------------------- */
SELECT city, SUM(quantity * unit_price) AS week_sales
FROM BIG_ORDERS_SORTED
WHERE order_date BETWEEN '2026-03-01' AND '2026-03-07'
GROUP BY city
ORDER BY week_sales DESC;

-- Optional text version. Expected: PARTITIONS_SCANNED much smaller than PARTITIONS_TOTAL
SELECT operator_statistics:pruning:partitions_scanned::NUMBER AS partitions_scanned,
       operator_statistics:pruning:partitions_total::NUMBER   AS partitions_total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID()))
WHERE operator_type = 'TableScan';

-- PROVES: well-sorted data has a clustering depth close to 1
-- Expected: "average_depth" close to 1 (a small number like 1.0 - 2.0)
SELECT SYSTEM$CLUSTERING_INFORMATION('BIG_ORDERS_SORTED', '(order_date)');


/* ---------------------------------------------------------------------
   9. Add a clustering key, then pause and remove it straight away
   PROVES: the syntax, and how to stop the cost
   Reclustering does not start the moment a key is added; Snowflake starts
   only when it decides the table will benefit. Suspending right away
   means it should spend nothing.
   --------------------------------------------------------------------- */
ALTER TABLE BIG_ORDERS CLUSTER BY (order_date);

-- Expected: column "cluster_by" = LINEAR(ORDER_DATE), "automatic_clustering" = ON
SHOW TABLES LIKE 'BIG_ORDERS';

ALTER TABLE BIG_ORDERS SUSPEND RECLUSTER;
-- Expected: "automatic_clustering" = OFF
SHOW TABLES LIKE 'BIG_ORDERS';

ALTER TABLE BIG_ORDERS DROP CLUSTERING KEY;
-- Expected: "cluster_by" is empty
SHOW TABLES LIKE 'BIG_ORDERS';

-- NOT RUN, shown for reference only:
-- ALTER TABLE BIG_ORDERS CLUSTER BY (is_paid);               -- bad: only 2 values, little to skip
-- ALTER TABLE BIG_ORDERS CLUSTER BY (TO_DATE(loaded_at));    -- good pattern: cut a timestamp down to a date
-- ALTER TABLE BIG_ORDERS CLUSTER BY AUTO;                    -- newest option: Snowflake picks the key


/* ---------------------------------------------------------------------
   10. Check what clustering has cost you
   PROVES: every Automatic Clustering credit is visible
   Expected: no rows for our tables (we never let it run).
   On your own account, check the account-wide view too (it lags up to
   about 3 hours): SNOWFLAKE.ACCOUNT_USAGE.AUTOMATIC_CLUSTERING_HISTORY
   --------------------------------------------------------------------- */
SELECT *
FROM TABLE(INFORMATION_SCHEMA.AUTOMATIC_CLUSTERING_HISTORY(
        DATE_RANGE_START => DATEADD(day, -7, CURRENT_TIMESTAMP())));


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - "Object 'BIG_ORDERS' does not exist or not authorized"
       You are in the wrong schema. Run USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
   - Step 4 and step 8 show the same partition counts
       The result cache answered. Run the ALTER SESSION in step 1 again,
       and check you queried BIG_ORDERS_SORTED in step 8.
   - GET_QUERY_OPERATOR_STATS returns no rows
       Run it straight after the SELECT it measures. LAST_QUERY_ID()
       points at the last query you ran; if you ran something in
       between, use the query ID from Query History instead.
   - Step 3 or 7 is very slow
       Check the warehouse is SMALL, or use 100,000,000 rows.
   - Forgot to run SUSPEND RECLUSTER / DROP CLUSTERING KEY
       Run them now, or just run the cleanup below. Dropping the table
       stops any clustering cost.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BIG_ORDERS;
DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BIG_ORDERS_SORTED;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL';
-- ORDERS stays, so later episodes can use it.
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
