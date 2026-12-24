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

-- ---------------------------------------------------------------------
-- Worked example: one order, three offers
-- ---------------------------------------------------------------------

-- ORDERS_HISTORY
-- +----------+-----------+------+----------+------------+
-- | ORDER_ID | CITY      | ITEM | QUANTITY | UNIT_PRICE |
-- +----------+-----------+------+----------+------------+
-- | 101      | Hyderabad | Rice |    2     |    100     |
-- +----------+-----------+------+----------+------------+

-- CITY_OFFERS
-- +-----------+------+--------------+
-- | CITY      | ITEM | DISCOUNT_PCT |
-- +-----------+------+--------------+
-- | Hyderabad | Rice |      5       |
-- | Hyderabad | Tea  |     10       |
-- | Hyderabad | Oil  |      8       |
-- +-----------+------+--------------+

-- Order Value = 2 x 100 = Rs. 200

-- ---------------------------------------------------------------------
-- CASE 1 : JOIN USING CITY ONLY
-- ---------------------------------------------------------------------

--                     Order 101
--                   Hyderabad, Rice
--                       Rs. 200
--                          |
--              +-----------+-----------+
--              |           |           |
--              v           v           v
--            Rice         Tea         Oil
--             5%          10%          8%
--              |           |           |
--              v           v           v
--           Rs.190      Rs.180      Rs.184
--              |           |           |
--              +-----------+-----------+
--                          |
--                          v
--                  NET_SALES = Rs.554
--                     (Incorrect)


-- ---------------------------------------------------------------------
-- CASE 2 : JOIN USING CITY AND ITEM
-- ---------------------------------------------------------------------

--                     Order 101
--                   Hyderabad, Rice
--                       Rs. 200
--                          |
--                          v
--                        Rice
--                         5%
--                          |
--                          v
--                  NET_SALES = Rs.190
--                      (Correct)

SELECT o.CITY,
       SUM(o.QUANTITY * o.UNIT_PRICE *
           (1 - COALESCE(c.DISCOUNT_PCT,0)/100)) AS NET_SALES
FROM ORDERS_HISTORY o
LEFT JOIN CITY_OFFERS c
    ON o.CITY = c.CITY
   AND o.ITEM = c.ITEM
GROUP BY o.CITY
ORDER BY NET_SALES DESC;

-- ---------------------------------------------------------------------
-- QUERY PROFILE COMPARISON
-- ---------------------------------------------------------------------

--                INCORRECT JOIN       CORRECT JOIN
--
-- Orders            50 Million          50 Million
--                       |                   |
--                       v                   v
-- Join Condition    CITY ONLY          CITY + ITEM
--                       |                   |
--                       v                   v
-- Join Output      150 Million          50 Million
--                       |                   |
--                       v                   v
-- GROUP BY           6 Rows               6 Rows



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


-- ---------------------------------------------------------------------
-- 5. OPTIONAL, SUSPECT 3: spilling
--    A big window function on XSMALL. May show "Bytes spilled to local
--    storage" under Statistics. It may not spill on every
--    account; if not, skip it.
-- ---------------------------------------------------------------------
-- Every warehouse has a limited amount of memory. When a query requires more memory
-- than what's available, Snowflake temporarily moves intermediate data to local disk.
-- If further space is required, it can use remote storage. This process is called spilling,
-- and it can slow down query execution.

-- We can identify this in Query Profile under Bytes spilled to local storage and Bytes
-- spilled to remote storage.

 SELECT CUSTOMER_NAME, ORDER_ID,
        ROW_NUMBER() OVER (PARTITION BY CUSTOMER_NAME ORDER BY ORDER_DATE, ORDER_ID) AS NTH_ORDER
 FROM ORDERS_HISTORY
 ORDER BY CUSTOMER_NAME, NTH_ORDER;

-- ---------------------------------------------------------------------
-- 6. Query Acceleration Service (Enterprise edition or higher)
-- ---------------------------------------------------------------------

-- Query Acceleration Service provides additional computing
-- resources to improve the performance of eligible queries.

-- Example:
-- Our Kirana Store has 5 crore orders.
-- We want to find orders placed by a single customer.

-- Without Query Acceleration
--
--          X-SMALL Warehouse
--                  |
--                  v
--          Scan Orders Table
--                  |
--                  v
--           Customer Orders


-- With Query Acceleration
--
--          X-SMALL Warehouse
--                  |
--        +---------+---------+
--        |                   |
--        v                   v
--    Warehouse          Additional
--     Compute       Serverless Compute
--        |                   |
--        +---------+---------+
--                  |
--                  v
--           Customer Orders


-- ---------------------------------------------------------------------
-- QUERY ACCELERATION SERVICE (QAS)
-- ---------------------------------------------------------------------

-- Example: Scanning 10,000 Micro-partitions

-- WITHOUT QUERY ACCELERATION
--
--              10,000 Micro-partitions
--                         |
--                         v
--                X-SMALL Warehouse
--                         |
--                         v
--                    Final Result
--
--              Execution Time: 60 seconds


-- WITH QUERY ACCELERATION
--
--              10,000 Micro-partitions
--                         |
--          +--------------+--------------+
--          |              |              |
--          v              v              v
--      X-SMALL       Serverless     Serverless
--      Warehouse       Compute        Compute
--          |              |              |
--     4,000 MPs       3,000 MPs      3,000 MPs
--          |              |              |
--          +--------------+--------------+
--                         |
--                         v
--                    Final Result
--
--              Execution Time: 25 seconds

-- MP = Micro-partition
-- Numbers and execution times are illustrative.


-- ---------------------------------------------------------------------
-- HOW DOES SNOWFLAKE IDENTIFY ELIGIBLE QUERIES?
-- ---------------------------------------------------------------------

-- 1. Number of micro-partitions to scan
-- 2. Filter selectivity
-- 3. Possibility of parallel processing
-- 4. Existing warehouse size
-- 5. Expected performance improvement


-- ---------------------------------------------------------------------
-- QAS configuration: this enables acceleration before step 6.1
-- ---------------------------------------------------------------------

ALTER WAREHOUSE EP19_WH SET
    ENABLE_QUERY_ACCELERATION = TRUE
    QUERY_ACCELERATION_MAX_SCALE_FACTOR = 2;

-- Scale Factor 2 = Up to 2x additional compute resources
-- Additional serverless compute is billed separately.
-- QAS requires Enterprise Edition or higher.

-- ---------------------------------------------------------------------
-- 6.1 Check Query Acceleration settings
-- ---------------------------------------------------------------------

SHOW WAREHOUSES LIKE 'EP19_WH';

-- ENABLE_QUERY_ACCELERATION
-- TRUE  = Enabled
-- FALSE = Disabled


-- ---------------------------------------------------------------------
-- 6.2 Execute a customer search
-- ---------------------------------------------------------------------

SELECT ORDER_DATE,
       CITY,
       ITEM,
       QUANTITY,
       UNIT_PRICE
FROM ORDERS_HISTORY
WHERE CUSTOMER_NAME = 'CUST_42';

-- Store the previous query ID

SET SLOW_QID = LAST_QUERY_ID();

SELECT $SLOW_QID;


-- ---------------------------------------------------------------------
-- 6.3 Check Query Acceleration eligibility
-- ---------------------------------------------------------------------

SELECT PARSE_JSON(
    SYSTEM$ESTIMATE_QUERY_ACCELERATION($SLOW_QID)
) AS QAS_ESTIMATE;

-- ELIGIBLE
-- Snowflake estimates that additional compute may help.

-- INELIGIBLE
-- The query does not qualify for acceleration.

-- Example:
-- NO_LARGE_ENOUGH_SCAN
-- The query does not scan enough data to qualify.


-- ---------------------------------------------------------------------
-- 6.4 Enable Query Acceleration
-- Optional | Enterprise Edition or higher
-- Additional compute charges apply when used.
-- ---------------------------------------------------------------------

ALTER WAREHOUSE EP19_WH SET
    ENABLE_QUERY_ACCELERATION = TRUE
    QUERY_ACCELERATION_MAX_SCALE_FACTOR = 2;

-- Scale Factor = Maximum additional computing resources

-- 1 = Up to 1x warehouse size
-- 2 = Up to 2x warehouse size
-- 4 = Up to 4x warehouse size
-- 8 = Up to 8x warehouse size

-- Scale Factor 2 does not guarantee 2x faster execution.


-- ---------------------------------------------------------------------
-- 6.5 Execute the same query again
-- ---------------------------------------------------------------------

SELECT ORDER_DATE,
       CITY,
       ITEM,
       QUANTITY,
       UNIT_PRICE
FROM ORDERS_HISTORY
WHERE CUSTOMER_NAME = 'CUST_42';

-- Query Profile > Profile Overview > Query Acceleration

-- Partitions scanned by service
-- Scans selected for acceleration


-- ---------------------------------------------------------------------
-- 6.6 Disable Query Acceleration
-- ---------------------------------------------------------------------

ALTER WAREHOUSE EP19_WH SET
    ENABLE_QUERY_ACCELERATION = FALSE;

-- ---------------------------------------------------------------------
-- 7. Clean up so nothing keeps costing
-- ---------------------------------------------------------------------
ALTER WAREHOUSE EP19_WH SET ENABLE_QUERY_ACCELERATION = FALSE;
ALTER SESSION UNSET USE_CACHED_RESULT;
USE WAREHOUSE COMPUTE_WH;            -- or your own default warehouse
DROP WAREHOUSE IF EXISTS EP19_WH;
-- ORDERS_HISTORY and CITY_OFFERS are kept on purpose for later episodes.
-- ORDERS_BIG (Ep 8/9) is never touched by this script.
