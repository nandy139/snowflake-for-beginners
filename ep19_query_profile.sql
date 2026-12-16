/* =====================================================================
   Snowflake for Beginners - Ep19 Demo: Query Profile: find out why a query is slow
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Role ACCOUNTADMIN and its own X-Small warehouse, EP19_WH.
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   No files needed: the 50-million-row table is generated with SQL
   (about 1-2 minutes; it varies by account).
   Step 6 (Query Acceleration) needs Enterprise edition or higher and is
   billed separately. Skip it on Standard edition.
   ===================================================================== */


-- ---------------------------------------------------------------------
-- 0. Setup
-- ---------------------------------------------------------------------
USE ROLE ACCOUNTADMIN;   -- same role as every episode: it owns SNOWFLAKE_BEGINNERS (Ep 6).
                         -- SYSADMIN would fail here: it has no access to that database.

CREATE WAREHOUSE IF NOT EXISTS EP19_WH
  WAREHOUSE_SIZE = XSMALL
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

USE WAREHOUSE EP19_WH;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- Turn OFF the result cache (Ep 9), or re-runs return
-- instantly and the Query Profile shows nothing useful.
ALTER SESSION SET USE_CACHED_RESULT = FALSE;

-- ---------------------------------------------------------------------
-- 1. Build a BIG kirana orders table (50 million rows), Ep 19's own.
--    Named ORDERS_HISTORY so it does NOT replace ORDERS_BIG from Ep 8/9
--    (that one has no CUSTOMER_NAME column and stays untouched).
--    Loaded in ORDER_DATE order, like a shop adding orders day by day,
--    so micro-partitions are naturally grouped by date.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE ORDERS_HISTORY AS
SELECT
    SEQ8() + 1                                                     AS ORDER_ID,
    DATEADD(DAY, FLOOR(SEQ8() / 68500), '2024-01-01'::DATE)::DATE  AS ORDER_DATE,  -- ~730 days
    'CUST_' || UNIFORM(1, 200000, RANDOM())                        AS CUSTOMER_NAME,
    ARRAY_CONSTRUCT('Hyderabad','Bengaluru','Chennai','Mumbai','Pune','Delhi')
        [UNIFORM(0, 5, RANDOM())]::VARCHAR                         AS CITY,
    ARRAY_CONSTRUCT('Rice','Dal','Atta','Sugar','Tea','Oil','Milk','Soap')
        [UNIFORM(0, 7, RANDOM())]::VARCHAR                         AS ITEM,
    UNIFORM(1, 10, RANDOM())                                       AS QUANTITY,
    UNIFORM(20, 500, RANDOM())::NUMBER(10,2)                       AS UNIT_PRICE,
    UNIFORM(0, 9, RANDOM()) > 0                                    AS IS_PAID      -- ~90% paid
FROM TABLE(GENERATOR(ROWCOUNT => 50000000))
ORDER BY ORDER_DATE;

SELECT COUNT(*) AS TOTAL_ORDERS, MIN(ORDER_DATE), MAX(ORDER_DATE) FROM ORDERS_HISTORY;

-- ---------------------------------------------------------------------
-- 2. Small offers table: each city has a discount on 3 items
--    (one offer = one city + one item)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE CITY_OFFERS (CITY VARCHAR, ITEM VARCHAR, DISCOUNT_PCT NUMBER(5,2));
INSERT INTO CITY_OFFERS VALUES
  ('Hyderabad','Rice',5),  ('Hyderabad','Tea',10),  ('Hyderabad','Oil',8),
  ('Bengaluru','Dal',5),   ('Bengaluru','Milk',3),  ('Bengaluru','Soap',12),
  ('Chennai','Rice',6),    ('Chennai','Sugar',4),   ('Chennai','Tea',7),
  ('Mumbai','Atta',5),     ('Mumbai','Oil',9),      ('Mumbai','Soap',10),
  ('Pune','Dal',4),        ('Pune','Tea',8),        ('Pune','Milk',2),
  ('Delhi','Atta',6),      ('Delhi','Sugar',5),     ('Delhi','Rice',7);

-- ---------------------------------------------------------------------
-- 3. SUSPECT 1: the exploding join (WRONG: joins on city only)
--    Each order matches 3 offers, so ~150M rows come out of the Join
--    and NET_SALES is ~3x too big.
--    After running: open Query Profile, check Most Expensive Nodes and
--    the row counts on the arrows into and out of the Join.
-- ---------------------------------------------------------------------
SELECT o.CITY,
       SUM(o.QUANTITY * o.UNIT_PRICE * (1 - COALESCE(c.DISCOUNT_PCT,0)/100)) AS NET_SALES
FROM ORDERS_HISTORY o
LEFT JOIN CITY_OFFERS c
  ON o.CITY = c.CITY                       -- BUG: missing the ITEM condition
GROUP BY o.CITY
ORDER BY NET_SALES DESC;

-- FIXED: join on city AND item. 50M rows in, 50M rows out.
SELECT o.CITY,
       SUM(o.QUANTITY * o.UNIT_PRICE * (1 - COALESCE(c.DISCOUNT_PCT,0)/100)) AS NET_SALES
FROM ORDERS_HISTORY o
LEFT JOIN CITY_OFFERS c
  ON o.CITY = c.CITY
 AND o.ITEM = c.ITEM
GROUP BY o.CITY
ORDER BY NET_SALES DESC;

-- ---------------------------------------------------------------------
-- 4. SUSPECT 2: pruning
--    In the profile, click the TableScan box and compare
--    "Partitions scanned" with "Partitions total".
-- ---------------------------------------------------------------------
-- GOOD pruning: filter on the column the data was loaded by
SELECT COUNT(*) AS ORDERS, SUM(QUANTITY * UNIT_PRICE) AS SALES
FROM ORDERS_HISTORY
WHERE ORDER_DATE = '2025-06-15';

-- BAD pruning: one customer's orders are spread across every partition
SELECT ORDER_DATE, CITY, ITEM, QUANTITY, UNIT_PRICE
FROM ORDERS_HISTORY
WHERE CUSTOMER_NAME = 'CUST_42';

-- Save this query's ID for step 6 (run right after the query above)
SET SLOW_QID = LAST_QUERY_ID();
SELECT $SLOW_QID;

-- ---------------------------------------------------------------------
-- 5. OPTIONAL, SUSPECT 3: spilling
--    A big window function on XSMALL. May show "Bytes spilled to local
--    storage" under Statistics. It may not spill on every
--    account; if not, skip it.
-- ---------------------------------------------------------------------
-- SELECT CUSTOMER_NAME, ORDER_ID,
--        ROW_NUMBER() OVER (PARTITION BY CUSTOMER_NAME ORDER BY ORDER_DATE, ORDER_ID) AS NTH_ORDER
-- FROM ORDERS_HISTORY
-- ORDER BY CUSTOMER_NAME, NTH_ORDER;

-- ---------------------------------------------------------------------
-- 6. Query Acceleration Service (Enterprise edition or higher)
-- ---------------------------------------------------------------------
-- 6a. Would acceleration help the slow customer search? (free to run)
SELECT PARSE_JSON(SYSTEM$ESTIMATE_QUERY_ACCELERATION($SLOW_QID)) AS QAS_ESTIMATE;
--   status "eligible"   : originalQueryTime + estimatedQueryTimes per scale factor
--   status "ineligible" : ineligibleReason, e.g. NO_LARGE_ENOUGH_SCAN
--   50M rows may be too small to qualify. Then you will see "ineligible",
--   and that is a useful answer too: acceleration would not help here.

-- 6b. Is QAS already on? (Snowflake docs: on by default only for NEWLY created
--     Gen2 or multi-cluster warehouses, with scale factor 2. EP19_WH is a standard
--     X-Small warehouse, so expect enable_query_acceleration = false here.)
SHOW WAREHOUSES LIKE 'EP19_WH';

-- 6c. Turn it on, with a small limit
ALTER WAREHOUSE EP19_WH SET
  ENABLE_QUERY_ACCELERATION = TRUE
  QUERY_ACCELERATION_MAX_SCALE_FACTOR = 2;    -- default is 8 when you turn it on yourself

-- 6d. Re-run the slow query, then Query Profile > Profile Overview >
--     Query Acceleration: "Partitions scanned by service",
--     "Scans selected for acceleration"
SELECT ORDER_DATE, CITY, ITEM, QUANTITY, UNIT_PRICE
FROM ORDERS_HISTORY
WHERE CUSTOMER_NAME = 'CUST_42';

-- 6e. (Optional) Which past queries would benefit?
--     ACCOUNT_USAGE views can lag by a few hours.
-- SELECT query_id, warehouse_name, eligible_query_acceleration_time, upper_limit_scale_factor
-- FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_ACCELERATION_ELIGIBLE
-- ORDER BY eligible_query_acceleration_time DESC
-- LIMIT 10;

-- ---------------------------------------------------------------------
-- 7. Clean up so nothing keeps costing
-- ---------------------------------------------------------------------
ALTER WAREHOUSE EP19_WH SET ENABLE_QUERY_ACCELERATION = FALSE;
ALTER SESSION UNSET USE_CACHED_RESULT;
USE WAREHOUSE COMPUTE_WH;            -- or your own default warehouse
DROP WAREHOUSE IF EXISTS EP19_WH;
-- Done practising? Remove the two tables as well:
-- DROP TABLE IF EXISTS ORDERS_HISTORY;
-- DROP TABLE IF EXISTS CITY_OFFERS;
