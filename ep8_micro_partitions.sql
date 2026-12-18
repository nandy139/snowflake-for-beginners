/* =====================================================================
   Snowflake for Beginners - Ep8 Demo: Micro-partitions & pruning: why Snowflake is fast
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   No files needed: we generate 1 billion made-up kirana orders
   (as in the video). Cost: small. Part 1 builds two big tables on X-Small
   in about 2-4 minutes each (roughly 0.1 credits in all).
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   (IF NOT EXISTS: keeps the database if it is already there.)
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
DROP TABLE IF EXISTS ORDERS_BIG;
DROP TABLE IF EXISTS ORDERS_SHUFFLED;
ALTER SESSION UNSET USE_CACHED_RESULT;


/* ---------------------------------------------------------------------
   1. BUILD the two big tables (takes a few minutes, only once)
   --------------------------------------------------------------------- */

-- The smallest cook is enough (in the video: 2 min 11 s and ~3 min)
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL';

-- PROVES (later): data saved in date order = "the tidy office".
-- Each micro-partition ends up holding a narrow range of dates.
-- Dates run from 2020-01-01 to 2026-11-29 (2,526 days, ~400,000 orders a day).
-- Expected: "Table ORDERS_BIG successfully created." (1-3 minutes)
CREATE OR REPLACE TABLE ORDERS_BIG AS
SELECT
    SEQ8() + 1                                                    AS order_id,
    DATEADD(day, UNIFORM(0, 2525, RANDOM()), '2020-01-01'::DATE)  AS order_date,
    ARRAY_CONSTRUCT('Hyderabad','Chennai','Bengaluru','Pune',
                    'Mumbai','Delhi','Kolkata','Jaipur')
        [UNIFORM(0, 7, RANDOM())]::VARCHAR                        AS city,
    ARRAY_CONSTRUCT('Basmati Rice 5kg','Toor Dal 1kg','Sunflower Oil 1L',
                    'Atta 10kg','Sugar 1kg','Tea Powder 500g')
        [UNIFORM(0, 5, RANDOM())]::VARCHAR                        AS item,
    UNIFORM(1, 5, RANDOM())                                       AS quantity,
    UNIFORM(40, 700, RANDOM())                                    AS unit_price
FROM TABLE(GENERATOR(ROWCOUNT => 1000000000))   -- 1 BILLION RECORDS
ORDER BY order_date;

-- PROVES (later): the same rows in random order = "the careless office".
-- Every micro-partition now holds dates from all seven years.
-- Expected: "Table ORDERS_SHUFFLED successfully created." (1-3 minutes)
CREATE OR REPLACE TABLE ORDERS_SHUFFLED AS
SELECT * FROM ORDERS_BIG
ORDER BY RANDOM();

-- Back to the smallest cook for the demo itself
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;


/* ---------------------------------------------------------------------
   2. Where we are, and how big the table is
   PROVES: we have a "big shop" - far too big for one micro-partition
   Expected: 1000000000
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

SELECT COUNT(*) FROM ORDERS_BIG;


/* ---------------------------------------------------------------------
   3. Switch off the result cache (the topic of Ep 9)
   PROVES: nothing yet - it makes every test fair, so Snowflake really
   runs each query instead of reusing an earlier answer
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
ALTER SESSION SET USE_CACHED_RESULT = FALSE;


/* ---------------------------------------------------------------------
   4. The tidy office: filter on order_date
   PROVES: pruning - Snowflake reads each micro-partition's min/max
   order_date and skips every partition that cannot hold 2026-11-01
   Expected: one row, about 396,000 orders (exact number is random)
   --------------------------------------------------------------------- */
SELECT COUNT(*)                     AS orders,
       SUM(quantity * unit_price)   AS sales_rupees
FROM ORDERS_BIG
WHERE order_date = '2026-11-01';

-- How many micro-partitions did that query open?
-- Run this straight after the query above (it reads the LAST query).
-- Expected: PARTITIONS_SCANNED = 1 or 2, PARTITIONS_TOTAL = the whole
-- table (88 in the video; your number may differ, that's fine)
SELECT operator_statistics:pruning:partitions_scanned::INT AS partitions_scanned,
       operator_statistics:pruning:partitions_total::INT   AS partitions_total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID()))
WHERE operator_type = 'TableScan';

-- Same numbers in the UI: in the results pane open the query details
-- (or Monitoring > Query History > this query) > Query Profile, and read
-- "Partitions scanned" and "Partitions total" under Statistics / Pruning.
-- (Exact labels can move between Snowsight releases.)


/* ---------------------------------------------------------------------
   5. No pruning possible: filter on city
   PROVES: pruning only helps when the tags can rule a box out. Every
   partition contains Hyderabad, so every min/max range says "maybe".
   Expected: one row, about 125 million orders
   --------------------------------------------------------------------- */
SELECT COUNT(*)                     AS orders,
       SUM(quantity * unit_price)   AS sales_rupees
FROM ORDERS_BIG
WHERE city = 'Hyderabad';

-- Expected: PARTITIONS_SCANNED = PARTITIONS_TOTAL (every box opened)
SELECT operator_statistics:pruning:partitions_scanned::INT AS partitions_scanned,
       operator_statistics:pruning:partitions_total::INT   AS partitions_total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID()))
WHERE operator_type = 'TableScan';


/* ---------------------------------------------------------------------
   6. The careless office: same date filter, shuffled table
   PROVES: order matters. Same 1 billion rows, same query, but every partition
   now spans 2020-2026, so nothing can be skipped.
   Expected: the SAME orders and sales_rupees as step 4
   --------------------------------------------------------------------- */
SELECT COUNT(*)                     AS orders,
       SUM(quantity * unit_price)   AS sales_rupees
FROM ORDERS_SHUFFLED
WHERE order_date = '2026-11-01';

-- Expected: PARTITIONS_SCANNED = PARTITIONS_TOTAL (231 of 231 in the video: the shuffled copy
-- compresses less well, so it needs more micro-partitions)
SELECT operator_statistics:pruning:partitions_scanned::INT AS partitions_scanned,
       operator_statistics:pruning:partitions_total::INT   AS partitions_total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID()))
WHERE operator_type = 'TableScan';


/* ---------------------------------------------------------------------
   7. No index anywhere
   PROVES: we never ran CREATE INDEX. The table definition has only
   columns - the "tags" are kept by Snowflake automatically.
   Expected: 6 rows, one per column
   --------------------------------------------------------------------- */
DESCRIBE TABLE ORDERS_BIG;


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - The statistics query returns no rows
       It read the wrong "last query" (e.g. you ran USE or ALTER in
       between), or the answer came from the result cache. Run step 3,
       re-run the SELECT, then immediately run the statistics query.
   - Step 4 shows PARTITIONS_SCANNED = PARTITIONS_TOTAL
       ORDERS_BIG was built without ORDER BY order_date, or you queried
       ORDERS_SHUFFLED. Re-run the CREATE for ORDERS_BIG in step 1.
   - PARTITIONS_TOTAL is very small (like 1-5)
       The table is too small to show pruning. Check COUNT(*) is 1 billion.
   - "No active warehouse selected in the current session"
       Run USE WAREHOUSE COMPUTE_WH;
   - "Object 'ORDERS_BIG' does not exist or not authorized"
       Wrong schema. Run USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
   - The CREATE in step 1 runs for a long time
       2-4 minutes on X-Small is normal for 1 billion rows. Don't go
       bigger than SMALL on a trial.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   KEEPS ORDERS_BIG: Ep 9 (caching) and Ep 12 (cloning) use it.
   Only the shuffled copy is dropped.
   --------------------------------------------------------------------- */
ALTER SESSION UNSET USE_CACHED_RESULT;
DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ORDERS_SHUFFLED;
-- Not following the next episodes? You can drop ORDERS_BIG too:
-- DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ORDERS_BIG;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL';
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
