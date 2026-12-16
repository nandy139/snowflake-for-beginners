/* =====================================================================
   Snowflake for Beginners - Ep9 Demo: Caching: metadata, warehouse and result cache
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).

   Reuses ORDERS_BIG from Ep 8 (100 million made-up orders). If you skipped
   Ep 8, the setup below builds it for you.
   Cost: tiny on X-Small. Building ORDERS_BIG takes a few minutes, once.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. SETUP - run once
   Makes sure Ep 8's SNOWFLAKE_BEGINNERS.SHOP.ORDERS_BIG exists.
   CREATE TABLE IF NOT EXISTS: if Ep 8's table is there, nothing changes
   (Expected: "ORDERS_BIG already exists, statement succeeded.").
   If it is missing, this rebuilds it exactly as Ep 8 did: 100 million
   orders, 2020-01-01 to 2026-11-29, sorted by date, 8 cities.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE;
USE WAREHOUSE COMPUTE_WH;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- If you are about to build it (first time only), size up for speed:
-- ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'SMALL';
CREATE TABLE IF NOT EXISTS ORDERS_BIG AS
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
FROM TABLE(GENERATOR(ROWCOUNT => 100000000))
ORDER BY order_date;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL';


/* ---------------------------------------------------------------------
   START FRESH - run right before step 1
   Empties the warehouse cache and turns the result cache back on.
   --------------------------------------------------------------------- */
ALTER SESSION SET USE_CACHED_RESULT = TRUE;
DELETE FROM ORDERS_BIG WHERE order_id = 999999999;  -- removes the row added in step 4, if you did this before
ALTER WAREHOUSE COMPUTE_WH SUSPEND;                 -- errors if it is already suspended; that is fine
-- Wait until Snowsight shows COMPUTE_WH as Suspended, then start step 1.


USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   1. METADATA CACHE - "the labels on every box"
   PROVES: row counts and min/max are answered from micro-partition
           metadata, without reading data or waking the warehouse
   Expected: 100,000,000 | 2020-01-01 | 2026-11-29, in well under a second
             COMPUTE_WH still shows Suspended (Admin > Warehouses, or the
             warehouse picker in the worksheet)
             Query Profile: a single "Metadata-based result" box
   --------------------------------------------------------------------- */
SELECT COUNT(*)        AS total_orders,
       MIN(order_date) AS first_order,
       MAX(order_date) AS last_order
FROM ORDERS_BIG;


/* ---------------------------------------------------------------------
   2. WAREHOUSE (LOCAL DISK) CACHE - "the cook's counter"
   First switch the result cache off, so it cannot hide the effect.
   --------------------------------------------------------------------- */
ALTER SESSION SET USE_CACHED_RESULT = FALSE;

-- Run 1 (cold)
-- PROVES: an empty counter, everything read from remote storage
-- Expected: 8 rows, one per city. The warehouse resumes.
--           Query Profile > TableScan: "Percentage scanned from cache" = 0%
SELECT city,
       SUM(quantity * unit_price) AS total_sales,
       COUNT(*)                   AS orders
FROM ORDERS_BIG
WHERE order_date >= '2026-01-01'
GROUP BY city
ORDER BY total_sales DESC;

-- Run 2 (warm): run the SAME query again (select it above and run, or
-- run this identical copy)
-- PROVES: the warehouse reuses the data already on its local disk
-- Expected: same 8 rows, usually faster.
--           "Percentage scanned from cache" close to 100%
SELECT city,
       SUM(quantity * unit_price) AS total_sales,
       COUNT(*)                   AS orders
FROM ORDERS_BIG
WHERE order_date >= '2026-01-01'
GROUP BY city
ORDER BY total_sales DESC;


/* ---------------------------------------------------------------------
   3. RESULT CACHE - "the manager's notebook"
   --------------------------------------------------------------------- */
ALTER SESSION SET USE_CACHED_RESULT = TRUE;

-- Run it twice. The first run may compute (and save) the result.
-- PROVES: an identical query on unchanged data returns the saved answer
-- Expected on the 2nd run: a few milliseconds.
--           Query Profile: a single "Query Result Reuse" box, 0 bytes scanned
SELECT city,
       SUM(quantity * unit_price) AS total_sales,
       COUNT(*)                   AS orders
FROM ORDERS_BIG
WHERE order_date >= '2026-01-01'
GROUP BY city
ORDER BY total_sales DESC;

-- Send the cook home
ALTER WAREHOUSE COMPUTE_WH SUSPEND;

-- PROVES: the result cache lives in cloud services, not in the warehouse
-- Expected: instant answer, and COMPUTE_WH STAYS Suspended
SELECT city,
       SUM(quantity * unit_price) AS total_sales,
       COUNT(*)                   AS orders
FROM ORDERS_BIG
WHERE order_date >= '2026-01-01'
GROUP BY city
ORDER BY total_sales DESC;


/* ---------------------------------------------------------------------
   4. BREAK THE RESULT CACHE
   PROVES: changed data = the saved answer is no longer trusted
   Expected: "number of rows inserted: 1", then the query runs on the
             warehouse again (no "Query Result Reuse" box), and Mumbai's
             orders count goes up by 1
   --------------------------------------------------------------------- */
INSERT INTO ORDERS_BIG
VALUES (999999999, '2026-11-29', 'Mumbai', 'Atta 10kg', 1, 420);

SELECT city,
       SUM(quantity * unit_price) AS total_sales,
       COUNT(*)                   AS orders
FROM ORDERS_BIG
WHERE order_date >= '2026-01-01'
GROUP BY city
ORDER BY total_sales DESC;

-- Good to know: query text must match EXACTLY.
-- Lower-case keywords make it a "new" query, so it is computed again.
-- select city, sum(quantity * unit_price) as total_sales, count(*) as orders
-- from ORDERS_BIG where order_date >= '2026-01-01' group by city order by total_sales desc;


/* ---------------------------------------------------------------------
   WHERE TO FIND THE PROOF IN SNOWSIGHT
   - Query Profile: in the results pane, click the "..." (or "View Query
     Profile"), or Monitoring > Query History > click the query > Query Profile.
   - "Percentage scanned from cache": click the TableScan box; it is in
     the Statistics panel on the right, under IO.
   - Warehouse state: the warehouse picker at the top right of the
     worksheet, or Admin > Warehouses.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - "Object 'ORDERS_BIG' does not exist or not authorized"
       Run step 0 first, or USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
   - ALTER WAREHOUSE ... SUSPEND fails with "Invalid state. Warehouse
     cannot be suspended."
       It is already suspended (AUTO_SUSPEND = 60). Nothing to do.
   - The 2nd run in step 2 shows "Query Result Reuse" instead of a scan
       USE_CACHED_RESULT is still TRUE. Run the ALTER SESSION ... FALSE line.
       Note: it is a SESSION setting; a new worksheet is a new session.
   - Step 3 never shows "Query Result Reuse"
       The text differs (spaces, case, alias) or the table changed in
       between. Run the identical query twice in a row.
   - Step 1 wakes the warehouse
       You added a WHERE clause or a column that needs real data. Keep
       it to COUNT(*), MIN and MAX on the whole table.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   Keeps ORDERS_BIG (Ep 8's table, reused later). Removes only the one
   row step 4 added, so the table is back to exactly 100 million rows.
   --------------------------------------------------------------------- */
ALTER SESSION SET USE_CACHED_RESULT = TRUE;
DELETE FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS_BIG WHERE order_id = 999999999;
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
