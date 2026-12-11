-- Snowflake for Beginners · Episode 2 · Snowflake architecture: 3 layers
-- YouTube: https://www.youtube.com/@Nandytech
-- Safe to run on a Snowflake free trial.

-- =====================================================
-- SNOWFLAKE ARCHITECTURE: 3 LAYERS
--   STORAGE         = Storeroom      (keeps the data)
--   COMPUTE         = Cooks          (virtual warehouses do the work)
--   CLOUD SERVICES  = Event manager  (security, planning, coordination)
--
-- Remember: The manager plans. The cooks cook. The storeroom stores.
--
-- Safe to run on a free trial. Cleanup SQL is at the bottom.
-- =====================================================


-- -----------------------------------------------------
-- CLOUD SERVICES (event manager)
-- PROVES: Before anything else, Snowflake checks WHO you are
--         and WHAT you are allowed to do.
-- -----------------------------------------------------

-- Pick a role (a role decides what you can access)
USE ROLE SYSADMIN;

-- Snowflake confirms your user and role
SELECT CURRENT_USER(), CURRENT_ROLE();
-- Expected: your username | SYSADMIN


-- -----------------------------------------------------
-- STORAGE (storeroom)
-- PROVES: You can create a place for data without any warehouse.
--         This is only planning and paperwork, no cooking.
-- -----------------------------------------------------

-- Database = the building
CREATE OR REPLACE DATABASE ep2_demo;

-- Schema = a room inside the building
CREATE OR REPLACE SCHEMA ep2_demo.shop;

-- Table = a shelf in that room (empty for now)
CREATE OR REPLACE TABLE ep2_demo.shop.sales (
  order_id   INT,
  order_date DATE,
  city       STRING,
  amount     NUMBER(10,2)
);
-- Expected: Table SALES successfully created.


-- -----------------------------------------------------
-- COMPUTE (cooks)
-- PROVES: You can have many cook teams, each fully independent.
--         One for Finance, one for Marketing. They never share a stove.
-- -----------------------------------------------------

-- Finance team's warehouse (smallest size, sleeps after 60 sec idle)
CREATE OR REPLACE WAREHOUSE finance_wh
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

-- Marketing team's warehouse (same settings, fully separate)
CREATE OR REPLACE WAREHOUSE marketing_wh
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

-- See both warehouses
SHOW WAREHOUSES;


-- -----------------------------------------------------
-- COMPUTE + STORAGE working together
-- PROVES: The cooks (finance_wh) put data into the storeroom (sales table).
-- -----------------------------------------------------

-- Give the cooks a job
USE WAREHOUSE finance_wh;

-- Start with an empty shelf (removes the test row, if it got in earlier)
TRUNCATE TABLE ep2_demo.shop.sales;

-- Load 10 sales orders from 4 cities
INSERT INTO ep2_demo.shop.sales VALUES
  (1,  '2026-10-02', 'Chennai',   1200),
  (2,  '2026-10-05', 'Bengaluru', 2500),
  (3,  '2026-10-07', 'Chennai',    800),
  (4,  '2026-10-10', 'Hyderabad', 1500),
  (5,  '2026-10-12', 'Kochi',      600),
  (6,  '2026-10-15', 'Bengaluru', 1800),
  (7,  '2026-10-18', 'Chennai',   2000),
  (8,  '2026-10-22', 'Hyderabad',  900),
  (9,  '2026-10-25', 'Kochi',     1100),
  (10, '2026-10-28', 'Bengaluru',  700);
-- Expected: number of rows inserted = 10


-- -----------------------------------------------------
-- STORAGE IS SEPARATE FROM COMPUTE
-- PROVES: Two warehouses, ONE table, ONE copy of the data.
--         (Interview trap: two warehouses do NOT mean two copies)
-- -----------------------------------------------------

-- Make Snowflake really run each query (don't reuse an old answer)
ALTER SESSION SET USE_CACHED_RESULT = FALSE;

-- Finance cooks answer: Chennai sales last month
USE WAREHOUSE finance_wh;

SELECT SUM(amount) AS chennai_sales
FROM ep2_demo.shop.sales
WHERE city = 'Chennai'
  AND order_date BETWEEN '2026-10-01' AND '2026-10-31';
-- Expected: 4000.00

-- Marketing cooks answer the SAME question from the SAME table
USE WAREHOUSE marketing_wh;

SELECT SUM(amount) AS chennai_sales
FROM ep2_demo.shop.sales
WHERE city = 'Chennai'
  AND order_date BETWEEN '2026-10-01' AND '2026-10-31';
-- Expected: 4000.00  (same data, different cooks)


-- -----------------------------------------------------
-- ALL 3 LAYERS IN ONE VIEW
-- planning   = Cloud services (event manager planned the query)
-- cooking    = Compute (warehouse did the work)
-- storage_bytes = Storage (data the cooks read from the storeroom)
-- PROVES: Two different warehouses, both reading the SAME table.
-- -----------------------------------------------------

SELECT warehouse_name,
       compilation_time AS planning_ms,
       execution_time   AS cooking_ms,
       bytes_scanned    AS storage_bytes
FROM TABLE(ep2_demo.information_schema.query_history_by_session(RESULT_LIMIT => 50))
WHERE query_text ILIKE 'SELECT SUM(amount)%'
ORDER BY start_time;
-- Expected: 2 rows, FINANCE_WH and MARKETING_WH (your numbers will differ)


-- -----------------------------------------------------
-- COMPUTE can stop. STORAGE stays.
-- PROVES: Send the finance cooks home (no work, no cost).
--         The data is still safe in the storeroom.
-- -----------------------------------------------------

-- Stop the finance warehouse
ALTER WAREHOUSE finance_wh SUSPEND;

-- Check the state
SHOW WAREHOUSES LIKE 'FINANCE_WH';
-- Expected: state = SUSPENDED

-- Is the data still there? Ask marketing
USE WAREHOUSE marketing_wh;

SELECT COUNT(*) FROM ep2_demo.shop.sales;
-- Expected: 10  (nothing lost)


-- -----------------------------------------------------
-- COMPUTE wakes up on its own
-- PROVES: Use finance again and Snowflake restarts it automatically.
-- -----------------------------------------------------

USE WAREHOUSE finance_wh;

-- Total sales by city
SELECT city, SUM(amount) AS total_sales
FROM ep2_demo.shop.sales
GROUP BY city
ORDER BY total_sales DESC;
-- Expected: Bengaluru 5000 | Chennai 4000 | Hyderabad 2400 | Kochi 1700

-- Check the state again
SHOW WAREHOUSES LIKE 'FINANCE_WH';
-- Expected: state = STARTED  (woke up by itself)


-- =====================================================
-- WHAT WE PROVED
--   CLOUD SERVICES checked who we are and planned every query.
--   COMPUTE did the work, and can stop and start without losing data.
--   STORAGE kept ONE copy, shared by every warehouse.
--
-- The manager plans. The cooks cook. The storeroom stores.
-- =====================================================


-- -----------------------------------------------------
-- CLEANUP (run when you're done, so nothing is left behind)
-- -----------------------------------------------------
-- DROP DATABASE  IF EXISTS ep2_demo;
-- DROP WAREHOUSE IF EXISTS finance_wh;
-- DROP WAREHOUSE IF EXISTS marketing_wh;
-- ALTER SESSION UNSET USE_CACHED_RESULT;
