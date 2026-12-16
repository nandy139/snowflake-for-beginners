/* =====================================================================
   Snowflake for Beginners - Ep11 Demo: Table types: permanent vs transient vs temporary
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   Worksheets to open in Snowsight:
     Worksheet A -> everything
     Worksheet B -> only the small query in step 5
   Cost: tiny, a few seconds of queries.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   Keeps ORDERS if it already exists.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;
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

-- Fills ORDERS only if it is empty (same 12 rows as kirana_orders.csv)
INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid)
SELECT column1, column2::DATE, column3, column4, column5, column6, column7, column8
FROM VALUES
  (1001,'2026-11-01','Ravi','Hyderabad','Basmati Rice 5kg',1,650.00,TRUE),
  (1002,'2026-11-01','Priya','Chennai','Toor Dal 1kg',2,160.00,TRUE),
  (1003,'2026-11-02','Arjun','Bengaluru','Sunflower Oil 1L',3,145.50,FALSE),
  (1004,'2026-11-02','Meena','Pune','Atta 10kg',1,420.00,TRUE),
  (1005,'2026-11-03','Kiran','Hyderabad','Sugar 1kg',4,48.00,TRUE),
  (1006,'2026-11-03','Fatima','Mumbai','Tea Powder 500g',1,275.00,FALSE),
  (1007,'2026-11-04','Suresh','Chennai','Milk 1L',6,62.00,TRUE),
  (1008,'2026-11-04','Anjali','Delhi','Basmati Rice 5kg',2,650.00,TRUE),
  (1009,'2026-11-05','Vikram','Bengaluru','Toor Dal 1kg',1,160.00,FALSE),
  (1010,'2026-11-05','Lakshmi','Hyderabad','Atta 10kg',2,420.00,TRUE),
  (1011,'2026-11-06','Rahul','Pune','Sunflower Oil 1L',2,145.50,TRUE),
  (1012,'2026-11-06','Divya','Mumbai','Sugar 1kg',5,48.00,TRUE)
WHERE NOT EXISTS (SELECT 1 FROM ORDERS);

-- Remove this demo's tables if you ran it before
DROP TABLE IF EXISTS ORDERS_STAGING;
DROP TABLE IF EXISTS MY_SCRATCH;
ALTER TABLE ORDERS SET DATA_RETENTION_TIME_IN_DAYS = 1;

-- Expected: 12. If not, see COMMON BEGINNER ERRORS at the bottom.
SELECT COUNT(*) FROM ORDERS;

-- Did this demo before? Open a NEW worksheet for step 1, so no old
-- temporary tables are left in the session.


/* ---------------------------------------------------------------------
   1. Pick the role, warehouse and schema           (Worksheet A)
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   2. PERMANENT table: plain CREATE TABLE
   PROVES: ORDERS (made with CREATE TABLE in Ep 6) is permanent
   Expected: kind = TABLE (that means permanent), retention_time = 1
   --------------------------------------------------------------------- */
SHOW TABLES LIKE 'ORDERS';

-- PROVES: a permanent table can have more than 1 day of Time Travel
-- Expected: "Statement executed successfully."
-- (Enterprise edition allows up to 90 days. On Standard edition this
--  line fails, because the limit there is 1 day. That's fine, carry on.)
ALTER TABLE ORDERS SET DATA_RETENTION_TIME_IN_DAYS = 30;

-- Put it back, so we don't pay for 30 days of history
ALTER TABLE ORDERS SET DATA_RETENTION_TIME_IN_DAYS = 1;


/* ---------------------------------------------------------------------
   3. TRANSIENT table: CREATE TRANSIENT TABLE
   PROVES: one extra word makes a transient table
   Expected: "Table ORDERS_STAGING successfully created."
   --------------------------------------------------------------------- */
CREATE TRANSIENT TABLE ORDERS_STAGING AS
SELECT * FROM ORDERS;

-- Expected: kind = TRANSIENT, retention_time = 1
SHOW TABLES LIKE 'ORDERS_STAGING';

-- PROVES: transient tables cannot have more than 1 day of Time Travel
-- Expected: an ERROR saying 30 is not a valid value for
-- DATA_RETENTION_TIME_IN_DAYS (exact wording may differ). This error is
-- the point of the step.
ALTER TABLE ORDERS_STAGING SET DATA_RETENTION_TIME_IN_DAYS = 30;


/* ---------------------------------------------------------------------
   4. Transient still has Time Travel (just no Fail-safe)
   PROVES: within 1 day, a dropped transient table can come back
   --------------------------------------------------------------------- */
DROP TABLE ORDERS_STAGING;

-- Expected: error "Object 'ORDERS_STAGING' does not exist or not authorized."
SELECT COUNT(*) FROM ORDERS_STAGING;

UNDROP TABLE ORDERS_STAGING;

-- Expected: 12 - it's back
SELECT COUNT(*) FROM ORDERS_STAGING;


/* ---------------------------------------------------------------------
   5. TEMPORARY table: CREATE TEMPORARY TABLE
   PROVES: a temporary table lives only in this session
   Expected: "Table MY_SCRATCH successfully created."
   --------------------------------------------------------------------- */
CREATE TEMPORARY TABLE MY_SCRATCH AS
SELECT city,
       SUM(quantity * unit_price) AS total_sales
FROM ORDERS
GROUP BY city;

-- Expected: 6 cities, Hyderabad on top at 1,682.00
SELECT * FROM MY_SCRATCH ORDER BY total_sales DESC;

-- Expected: kind = TEMPORARY
SHOW TABLES LIKE 'MY_SCRATCH';

/* ----- Now open a NEW worksheet (Worksheet B) and run only this: -----
   USE ROLE ACCOUNTADMIN;
   USE WAREHOUSE COMPUTE_WH;
   SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.MY_SCRATCH;

   Expected: error "Object 'SNOWFLAKE_BEGINNERS.SHOP.MY_SCRATCH' does not
   exist or not authorized." A new worksheet is a new session, so it
   cannot see Worksheet A's temporary table.
   Then go back to Worksheet A.
   ------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   6. THE TRAP: a temporary table with the same name hides the real one
   (Worksheet A)
   PROVES: inside a session, the temporary table wins
   --------------------------------------------------------------------- */
-- First, the real count
-- Expected: 12
SELECT COUNT(*) FROM ORDERS;

CREATE TEMPORARY TABLE ORDERS LIKE SNOWFLAKE_BEGINNERS.SHOP.ORDERS;

-- Expected: 0 (!) - we are now reading the empty temporary ORDERS
SELECT COUNT(*) FROM ORDERS;

-- This drops the TEMPORARY ORDERS, because it wins in this session.
-- Expected: "ORDERS successfully dropped."
DROP TABLE ORDERS;

-- Expected: 12 - the real permanent ORDERS was safe all along
SELECT COUNT(*) FROM ORDERS;


/* ---------------------------------------------------------------------
   7. All three side by side
   PROVES: the kind and retention_time of each table type
   Expected (order may vary):
     MY_SCRATCH      TEMPORARY  1
     ORDERS          TABLE      1
     ORDERS_STAGING  TRANSIENT  1
   (Plus any other tables you made in earlier episodes.)
   --------------------------------------------------------------------- */
SHOW TABLES IN SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

SELECT "name", "kind", "retention_time"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
ORDER BY "name";


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - "Object 'ORDERS' does not exist or not authorized"
       Run step 1's USE SCHEMA, or step 0 if you skipped Ep 6.
   - Step 0 count is not 12
       Earlier episodes may have changed ORDERS. Either carry on (the demo
       still works) or run DROP TABLE ORDERS; and then step 0 again.
   - Step 2 count shows 0 when you expected 12
       A temporary ORDERS from an earlier run is still in this session.
       Run DROP TABLE ORDERS; once (it drops the temporary one), or open a
       new worksheet.
   - UNDROP fails with "already exists"
       A new ORDERS_STAGING was created after the DROP. Run step 0's
       DROP TABLE IF EXISTS ORDERS_STAGING; and redo steps 3 and 4.
   - Worksheet B CAN see MY_SCRATCH
       Both tabs are sharing a session. Close Worksheet B, log out and back
       in, then open a fresh worksheet and try again.
   - Looking for an ALTER to make ORDERS_STAGING permanent?
       There is none: a table's type cannot be changed. Create a new table
       from it instead: CREATE TABLE ORDERS_COPY AS SELECT * FROM ORDERS_STAGING;
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP (keeps ORDERS for the next episodes)
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS ORDERS_STAGING;
DROP TABLE IF EXISTS MY_SCRATCH;   -- temporary tables also vanish on their own when the session ends
ALTER TABLE ORDERS SET DATA_RETENTION_TIME_IN_DAYS = 1;
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
