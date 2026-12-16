/* =====================================================================
   Snowflake for Beginners - Ep10 Demo: Time Travel & Fail-safe: undo a bad UPDATE, undrop a table
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).

   No files needed. We practise in our own schema (TIME_TRAVEL), so the
   mistakes we make on purpose never touch your other tables.
   Cost: tiny, a few seconds of queries.

   Timing (matters for the "2 minutes ago" query in step 4):
     - Run step 0, then wait at least 5 minutes before step 1.
       Time Travel cannot go back to a moment before the table existed.
     - Do steps 3 and 4 within 2 minutes. If you are slower, change -60*2
       to a bigger number, but never bigger than the table's age.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first, then wait 5 minutes
   Drops and rebuilds only the TIME_TRAVEL schema, so SHOW TABLES HISTORY
   in step 6 shows only one ORDERS entry. The SHOP schema is left alone.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;
USE WAREHOUSE COMPUTE_WH;

CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;   -- keeps everything already in it
DROP SCHEMA IF EXISTS SNOWFLAKE_BEGINNERS.TIME_TRAVEL;
CREATE SCHEMA SNOWFLAKE_BEGINNERS.TIME_TRAVEL;
USE SCHEMA SNOWFLAKE_BEGINNERS.TIME_TRAVEL;

CREATE TABLE ORDERS (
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

-- Same 12 rows as kirana_orders.csv from Ep 6
INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid) VALUES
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
 (1012,'2026-11-06','Divya','Mumbai','Sugar 1kg',5,48.00,TRUE);

-- ...now wait at least 5 minutes before step 1.


/* ---------------------------------------------------------------------
   1. Set the scene
   PROVES: we start from the familiar kirana ORDERS table
   Expected: "Statement executed successfully." for each USE
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.TIME_TRAVEL;

-- Expected: 12
SELECT COUNT(*) FROM ORDERS;

-- Expected: 3 unpaid orders (1003, 1006, 1009)
SELECT order_id, customer_name, item, is_paid
FROM ORDERS
WHERE is_paid = FALSE;


/* ---------------------------------------------------------------------
   2. How long does Snowflake remember?
   PROVES: every table has a Time Travel retention period, 1 day by default
   Expected: one row; the "retention_time" column shows 1
   (Enterprise edition allows up to 90 days, Standard edition 1 day.
   Any number of 1 or more works for this demo.)
   --------------------------------------------------------------------- */
SHOW TABLES LIKE 'ORDERS';


/* ---------------------------------------------------------------------
   3. Make a mistake on purpose: UPDATE without WHERE
   Goal was to mark ONLY order 1003 as paid.
   PROVES: one missing WHERE changes every row
   Expected: number of rows updated = 12
   --------------------------------------------------------------------- */
UPDATE ORDERS SET is_paid = TRUE;      -- oops, no WHERE

-- Save the bad query's ID straight away (our "receipt number")
-- Run this IMMEDIATELY after the UPDATE: LAST_QUERY_ID() means
-- "the query I ran just before this one".
SET bad_query = LAST_QUERY_ID();

-- Expected: 0 rows. The shop has lost track of who owes money.
SELECT order_id, customer_name, item, is_paid
FROM ORDERS
WHERE is_paid = FALSE;


/* ---------------------------------------------------------------------
   4. Look into the past
   PROVES: AT (OFFSET => seconds) shows the table as it was N seconds ago
   Expected: the 3 unpaid orders again (1003, 1006, 1009)
   If you get "Time travel data is not available for table ORDERS", the
   offset reaches back before the table was created: wait, or use a
   smaller number.
   --------------------------------------------------------------------- */
SELECT order_id, customer_name, item, is_paid
FROM ORDERS AT (OFFSET => -60*2)       -- 2 minutes ago
WHERE is_paid = FALSE;

-- PROVES: BEFORE (STATEMENT => query id) shows the table just before
-- one exact query ran. The most precise way to undo a mistake.
-- Expected: the same 3 unpaid orders
SELECT order_id, customer_name, item, is_paid
FROM ORDERS BEFORE (STATEMENT => $bad_query)
WHERE is_paid = FALSE;


/* ---------------------------------------------------------------------
   5. Fix the mistake using the past
   PROVES: you can use Time Travel data inside a normal UPDATE
   Expected: number of rows updated = 3
   --------------------------------------------------------------------- */
UPDATE ORDERS
SET is_paid = FALSE
WHERE order_id IN (
    SELECT order_id
    FROM ORDERS BEFORE (STATEMENT => $bad_query)
    WHERE is_paid = FALSE
);

-- Now do what we meant to do in the first place
-- Expected: number of rows updated = 1
UPDATE ORDERS SET is_paid = TRUE WHERE order_id = 1003;

-- Expected: 2 unpaid orders (1006, 1009)
SELECT order_id, customer_name, item, is_paid
FROM ORDERS
WHERE is_paid = FALSE;


/* ---------------------------------------------------------------------
   6. A bigger mistake: drop the whole table
   PROVES: a dropped table is gone from normal queries...
   Expected: "ORDERS successfully dropped."
   --------------------------------------------------------------------- */
DROP TABLE ORDERS;

-- Expected ERROR: "Object 'ORDERS' does not exist or not authorized."
SELECT COUNT(*) FROM ORDERS;

-- PROVES: ...but Snowflake still remembers it
-- Expected: one ORDERS row with today's date/time in the "dropped_on" column
SHOW TABLES HISTORY LIKE 'ORDERS';


/* ---------------------------------------------------------------------
   7. Bring it back
   PROVES: UNDROP restores a dropped table, with all its data,
   as long as it is still inside the retention period
   Expected: "Table ORDERS successfully restored."
   --------------------------------------------------------------------- */
UNDROP TABLE ORDERS;

-- Expected: 12
SELECT COUNT(*) FROM ORDERS;

-- Expected: 2 unpaid orders (1006, 1009). Even our fix from step 5 came back.
SELECT order_id, customer_name, item, is_paid
FROM ORDERS
WHERE is_paid = FALSE;


/* ---------------------------------------------------------------------
   FAIL-SAFE - there is nothing to run, on purpose
   Fail-safe is a fixed 7 days after Time Travel ends. You cannot query
   it, clone from it or UNDROP from it. Only Snowflake Support can try
   to recover data from it (best effort; hours to days).
   Optional: ACCOUNTADMIN can see Fail-safe storage in
   Snowsight > Admin > Cost Management > Consumption > Storage.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - "Time travel data is not available for table ORDERS..."
       The time you asked for is before the table was created, or older
       than the retention period. Run step 0 earlier, or use a smaller
       OFFSET.
   - "Session variable '$BAD_QUERY' does not exist"
       You ran step 4 or 5 in a new session, or never ran the SET.
       Find the UPDATE's Query ID in Monitoring > Query History and use
       it in quotes: BEFORE (STATEMENT => '01b2...').
   - BEFORE (STATEMENT => $bad_query) shows 0 unpaid orders
       The SET ran after some other query, so LAST_QUERY_ID() caught the
       wrong one. Use the Query ID from Query History instead.
   - "Object 'ORDERS' already exists" on UNDROP
       A table with that name exists now (maybe you re-ran CREATE).
       Rename it first: ALTER TABLE ORDERS RENAME TO ORDERS_NEW;
   - "Object 'ORDERS' does not exist" on UNDROP
       You are in a different schema. Run USE SCHEMA SNOWFLAKE_BEGINNERS.TIME_TRAVEL;
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   Drops only this episode's schema. SHOP and its tables stay.
   The dropped schema stays in Time Travel, then Fail-safe (7 days).
   That is tiny storage for 12 rows.
   --------------------------------------------------------------------- */
DROP SCHEMA IF EXISTS SNOWFLAKE_BEGINNERS.TIME_TRAVEL;
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
