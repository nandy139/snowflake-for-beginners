-- Snowflake for Beginners · Episode 1 · What is a data warehouse?
-- YouTube: https://www.youtube.com/@Nandytech
-- Safe to run on a Snowflake free trial.

-- 1. Role that can create things
USE ROLE ACCOUNTADMIN;

-- 2. Our "cooks": smallest compute, sleeps after 60s idle
CREATE WAREHOUSE IF NOT EXISTS demo_wh
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;
USE WAREHOUSE demo_wh;

-- 3. Our own mini data warehouse
CREATE DATABASE IF NOT EXISTS learn_db;
CREATE SCHEMA IF NOT EXISTS learn_db.sales;

-- 4. Copy ~1.5M orders from Snowflake's free sample data
CREATE OR REPLACE TABLE learn_db.sales.orders AS
  SELECT * FROM snowflake_sample_data.tpch_sf1.orders;

-- 5. The big question: sales by year
SELECT YEAR(o_orderdate)          AS order_year,
       COUNT(*)                   AS total_orders,
       ROUND(SUM(o_totalprice))   AS total_sales
FROM learn_db.sales.orders
GROUP BY order_year
ORDER BY order_year;

-- 6. Send the cooks home... data is still safe
ALTER WAREHOUSE demo_wh SUSPEND;
SHOW TABLES IN SCHEMA learn_db.sales;


-- -----------------------------------------------------
-- CLEANUP (optional: remove the -- and run when you're done)
-- Tip: keep demo_wh if you're following the series.
--      Episode 4 uses it to watch another warehouse.
-- -----------------------------------------------------
-- DROP DATABASE  IF EXISTS learn_db;
-- DROP WAREHOUSE IF EXISTS demo_wh;
