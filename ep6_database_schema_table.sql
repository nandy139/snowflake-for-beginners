/* =====================================================================
   Snowflake for Beginners - Ep6 Demo: Database, schema, table + your first CSV upload
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).

   File to download: data/ep6/kirana_orders.csv (12 made-up kirana shop orders)
   Cost: tiny, a few seconds of queries.

   Keep SNOWFLAKE_BEGINNERS after this demo: the next episodes build on it.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START OVER (optional) - skip this the first time
   The DROP line deletes the WHOLE SNOWFLAKE_BEGINNERS database, including
   tables from later episodes. Remove the -- only if you really want that.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
-- DROP DATABASE IF EXISTS SNOWFLAKE_BEGINNERS;   -- removes the database, its schemas and tables
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;


/* ---------------------------------------------------------------------
   1. Pick the role and warehouse
   PROVES: a warehouse (Ep 3) is the "cook" that runs our SQL
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;


/* ---------------------------------------------------------------------
   2. Create the database (the storeroom section)
   PROVES: a database is the biggest container
   Expected: "Database SNOWFLAKE_BEGINNERS successfully created."
   --------------------------------------------------------------------- */
CREATE DATABASE SNOWFLAKE_BEGINNERS;

-- PROVES: Snowflake creates the PUBLIC schema for us automatically
-- Expected: PUBLIC and INFORMATION_SCHEMA appear in the list
SHOW SCHEMAS IN DATABASE SNOWFLAKE_BEGINNERS;


/* ---------------------------------------------------------------------
   3. Create a schema (the rack)
   PROVES: a schema is a folder inside a database
   Expected: "Schema SHOP successfully created."
   --------------------------------------------------------------------- */
CREATE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- Tell Snowflake where we are working, so we can use short names
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   4. Create a table (the labelled container)
   PROVES: every column needs a data type
   Expected: "Table ORDERS successfully created."
   --------------------------------------------------------------------- */
CREATE TABLE ORDERS (
    order_id       NUMBER,          -- a whole number: 1001
    order_date     DATE,            -- a calendar date: 2026-11-01
    customer_name  VARCHAR,         -- text: Ravi
    city           VARCHAR,         -- text: Hyderabad
    item           VARCHAR,         -- text: Basmati Rice 5kg
    quantity       NUMBER,          -- a whole number: 2
    unit_price     NUMBER(10,2),    -- a number with 2 decimals: 145.50
    is_paid        BOOLEAN,         -- yes or no: TRUE / FALSE
    loaded_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP()  -- date + time; the default applies when a load or INSERT leaves this column out
);

-- PROVES: the table exists and is empty
-- Expected: one row with COUNT = 0
SELECT COUNT(*) FROM ORDERS;

-- PROVES: the column names and data types we chose
-- Expected: 9 rows, one per column, with their types
DESCRIBE TABLE ORDERS;


/* ---------------------------------------------------------------------
   5. Load kirana_orders.csv through Snowsight (clicks, no SQL)
   PROVES: you can load a small file from your laptop with a few clicks

   1. Left menu: Ingestion > Add Data
   2. Choose "Load data into a Table"
   3. Drag in kirana_orders.csv (or click Browse)
   4. Pick database SNOWFLAKE_BEGINNERS, schema SHOP, table ORDERS > Next
   5. File format: CSV, and set the header option so the first line is
      read as column names (the exact label may differ slightly)
   6. Check the Edit Schema tab: each file column should match a table
      column. LOADED_AT has no column in the file, so leave it unmatched.
   7. Click Load
   Expected: a success message saying 12 rows were loaded

   PLAN B: if the Load screen gives you trouble, remove the -- below and
   run this INSERT instead. It puts in the same 12 rows.
   --------------------------------------------------------------------- */
-- INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid) VALUES
--  (1001,'2026-11-01','Ravi','Hyderabad','Basmati Rice 5kg',1,650.00,TRUE),
--  (1002,'2026-11-01','Priya','Chennai','Toor Dal 1kg',2,160.00,TRUE),
--  (1003,'2026-11-02','Arjun','Bengaluru','Sunflower Oil 1L',3,145.50,FALSE),
--  (1004,'2026-11-02','Meena','Pune','Atta 10kg',1,420.00,TRUE),
--  (1005,'2026-11-03','Kiran','Hyderabad','Sugar 1kg',4,48.00,TRUE),
--  (1006,'2026-11-03','Fatima','Mumbai','Tea Powder 500g',1,275.00,FALSE),
--  (1007,'2026-11-04','Suresh','Chennai','Milk 1L',6,62.00,TRUE),
--  (1008,'2026-11-04','Anjali','Delhi','Basmati Rice 5kg',2,650.00,TRUE),
--  (1009,'2026-11-05','Vikram','Bengaluru','Toor Dal 1kg',1,160.00,FALSE),
--  (1010,'2026-11-05','Lakshmi','Hyderabad','Atta 10kg',2,420.00,TRUE),
--  (1011,'2026-11-06','Rahul','Pune','Sunflower Oil 1L',2,145.50,TRUE),
--  (1012,'2026-11-06','Divya','Mumbai','Sugar 1kg',5,48.00,TRUE);


/* ---------------------------------------------------------------------
   6. Check the data
   PROVES: the file is now a real table we can query
   Expected: 12
   --------------------------------------------------------------------- */
SELECT COUNT(*) FROM ORDERS;

-- Expected: all 12 rows. LOADED_AT is NULL: the file has no such column and the
-- load screen matches columns by name, so the default is not applied.
SELECT * FROM ORDERS ORDER BY order_id;

-- PROVES: the fully qualified name works from anywhere
-- Expected: the same 12 rows
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS;

-- PROVES: data types matter. Because quantity and unit_price are NUMBER,
-- Snowflake can do maths on them.
-- Expected: one row per city, Hyderabad highest at 1,682.00
SELECT city,
       SUM(quantity * unit_price) AS total_sales
FROM ORDERS
GROUP BY city
ORDER BY total_sales DESC;

-- PROVES: BOOLEAN works as a yes / no filter
-- Expected: 3 unpaid orders (1003, 1006, 1009)
SELECT order_id, customer_name, item
FROM ORDERS
WHERE is_paid = FALSE;


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - "Object 'ORDERS' does not exist or not authorized"
       You are in the wrong database or schema. Run step 3's USE SCHEMA,
       or use the full name SNOWFLAKE_BEGINNERS.SHOP.ORDERS.
   - "No active warehouse selected in the current session"
       Run USE WAREHOUSE COMPUTE_WH;
   - Load fails with "Numeric value 'order_id' is not recognized"
       The header line was loaded as data. Turn on the header option
       in the file format step and load again.
   - Load fails on is_paid or order_date
       Check the CSV was not re-saved by Excel, which can change dates
       (e.g. 01-11-2026) or TRUE/FALSE text. Use the original file.
   - Loaded 24 rows instead of 12
       You clicked Load twice. Run TRUNCATE TABLE ORDERS; and load once.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   Keep SNOWFLAKE_BEGINNERS and its ORDERS table: the next episodes use it.
   --------------------------------------------------------------------- */
-- DROP DATABASE IF EXISTS SNOWFLAKE_BEGINNERS;   -- only if you stop following the series
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
-- ALTER WAREHOUSE COMPUTE_WH SUSPEND;  -- optional; errors if it is already suspended
