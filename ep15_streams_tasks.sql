/* =====================================================================
   Snowflake for Beginners - Ep15 Demo: Streams & tasks: a small pipeline that runs itself
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   No files needed. ORDERS is put back to its 12 Ep 6 orders in step 0.
   Cost: tiny. The task runs every minute while it is on, so ALWAYS do
   step 10 (suspend) or the CLEANUP when you stop.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   Tables from other episodes are not touched.
   It removes only Ep 15's own objects and puts ORDERS back to Ep 6's
   12 rows (it creates and fills ORDERS if it is missing or empty).
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;
USE WAREHOUSE COMPUTE_WH;

CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- This demo's own objects, if you ran it before
DROP TASK   IF EXISTS ORDERS_TASK;
DROP STREAM IF EXISTS ORDERS_STREAM;
DROP TABLE  IF EXISTS ORDER_LOG;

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

-- Undo an earlier run: remove the Ep 15 orders, and Arjun has not paid yet
DELETE FROM ORDERS WHERE order_id BETWEEN 1013 AND 1017;
UPDATE ORDERS SET is_paid = FALSE WHERE order_id = 1003;

-- Fill in Ep 6's 12 orders, only if the table is empty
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
WHERE (SELECT COUNT(*) FROM ORDERS) = 0;
-- Expected: 12 rows inserted on a fresh account, 0 if ORDERS was already filled

-- Expected: 12. If you see more, another episode's demo rows are still in
-- ORDERS. The demo still works, your counts will just be higher.
SELECT COUNT(*) FROM ORDERS;


/* ---------------------------------------------------------------------
   1. Pick the role, warehouse and schema, and check our starting data
   PROVES: we start from the Ep 6 table, nothing new yet
   Expected: 12
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

SELECT COUNT(*) FROM ORDERS;


/* ---------------------------------------------------------------------
   2. Create the stream (the bookmark)
   PROVES: a stream starts empty. It sees only changes made AFTER it exists.
   Expected: "Stream ORDERS_STREAM successfully created."
             then the SELECT returns no rows ("Query produced no results")
   --------------------------------------------------------------------- */
CREATE STREAM ORDERS_STREAM ON TABLE ORDERS;

SELECT * FROM ORDERS_STREAM;


/* ---------------------------------------------------------------------
   3. Make some changes: 3 new orders + 1 update
   PROVES: the stream catches inserts AND updates
   Expected: "number of rows inserted: 3", then "number of rows updated: 1"
   --------------------------------------------------------------------- */
INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid) VALUES
 (1013,'2026-11-07','Sneha','Hyderabad','Tea Powder 500g',2,275.00,TRUE),
 (1014,'2026-11-07','Imran','Delhi','Atta 10kg',1,420.00,FALSE),
 (1015,'2026-11-07','Gopal','Chennai','Basmati Rice 5kg',1,650.00,TRUE);

-- Arjun finally pays for his sunflower oil
UPDATE ORDERS SET is_paid = TRUE WHERE order_id = 1003;


/* ---------------------------------------------------------------------
   4. Read the stream
   PROVES: an UPDATE shows as a DELETE (old row) + INSERT (new row) pair,
           both with METADATA$ISUPDATE = TRUE
   Expected: 5 rows
     1003  is_paid FALSE  DELETE  TRUE
     1003  is_paid TRUE   INSERT  TRUE
     1013                 INSERT  FALSE
     1014                 INSERT  FALSE
     1015                 INSERT  FALSE
   --------------------------------------------------------------------- */
SELECT order_id, customer_name, item, is_paid,
       METADATA$ACTION   AS change_type,
       METADATA$ISUPDATE AS is_update
FROM ORDERS_STREAM
ORDER BY order_id, change_type;

-- PROVES: a plain SELECT does NOT move the bookmark. Run the same query again.
-- Expected: the same 5 rows
SELECT order_id, customer_name, item, is_paid,
       METADATA$ACTION   AS change_type,
       METADATA$ISUPDATE AS is_update
FROM ORDERS_STREAM
ORDER BY order_id, change_type;

-- Expected: TRUE
SELECT SYSTEM$STREAM_HAS_DATA('ORDERS_STREAM');


/* ---------------------------------------------------------------------
   5. Create the target table
   Expected: "Table ORDER_LOG successfully created."
   --------------------------------------------------------------------- */
CREATE TABLE ORDER_LOG (
    order_id       NUMBER,
    customer_name  VARCHAR,
    city           VARCHAR,
    item           VARCHAR,
    amount         NUMBER(10,2),    -- quantity x unit_price
    is_paid        BOOLEAN,
    change_type    VARCHAR,         -- INSERT or DELETE (from METADATA$ACTION)
    is_update      BOOLEAN,         -- TRUE if the change came from an UPDATE
    processed_at   TIMESTAMP        -- when the change was copied
);


/* ---------------------------------------------------------------------
   6. Use the stream by hand, once
   PROVES: using the stream in an INSERT moves the bookmark forward
   Expected: "number of rows inserted: 5"
   --------------------------------------------------------------------- */
INSERT INTO ORDER_LOG
SELECT order_id, customer_name, city, item,
       quantity * unit_price,
       is_paid,
       METADATA$ACTION,
       METADATA$ISUPDATE,
       CURRENT_TIMESTAMP()
FROM ORDERS_STREAM;

-- Expected: no rows. The stream is empty again.
SELECT * FROM ORDERS_STREAM;

-- Expected: FALSE
SELECT SYSTEM$STREAM_HAS_DATA('ORDERS_STREAM');

-- Expected: 5 rows
SELECT * FROM ORDER_LOG ORDER BY order_id, change_type;


/* ---------------------------------------------------------------------
   7. Create the task (the alarm clock)
   PROVES: a task is saved SQL with a warehouse, a schedule and a condition
   Full names are used inside the task so it never depends on the
   worksheet's current database or schema.
   Expected: "Task ORDERS_TASK successfully created."
   --------------------------------------------------------------------- */
CREATE TASK ORDERS_TASK
  WAREHOUSE = COMPUTE_WH            -- leave this line out for a serverless task
  SCHEDULE  = '1 MINUTE'            -- or 'USING CRON 0 22 * * * Asia/Kolkata' for 10 PM IST daily
  WHEN SYSTEM$STREAM_HAS_DATA('SNOWFLAKE_BEGINNERS.SHOP.ORDERS_STREAM')
AS
  INSERT INTO SNOWFLAKE_BEGINNERS.SHOP.ORDER_LOG
  SELECT order_id, customer_name, city, item,
         quantity * unit_price,
         is_paid,
         METADATA$ACTION,
         METADATA$ISUPDATE,
         CURRENT_TIMESTAMP()
  FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS_STREAM;

-- PROVES: a new task is created SUSPENDED
-- Expected: one row, state = suspended
SHOW TASKS LIKE 'ORDERS_TASK';


/* ---------------------------------------------------------------------
   8. Turn the task on
   Expected: "Statement executed successfully.", then state = started
   --------------------------------------------------------------------- */
ALTER TASK ORDERS_TASK RESUME;

SHOW TASKS LIKE 'ORDERS_TASK';


/* ---------------------------------------------------------------------
   9. New orders arrive. Touch nothing, wait about 1 minute.
   PROVES: the task copies the changes on its own
   Expected: "number of rows inserted: 2"
   --------------------------------------------------------------------- */
INSERT INTO ORDERS (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid) VALUES
 (1016,'2026-11-08','Pooja','Pune','Milk 1L',4,62.00,TRUE),
 (1017,'2026-11-08','Naveen','Bengaluru','Sugar 1kg',3,48.00,FALSE);

-- ...wait ~60-90 seconds...
-- (Short on time? EXECUTE TASK ORDERS_TASK; runs it once, right now.)

-- Expected: 7 rows. 1016 and 1017 have a later processed_at than the first 5.
SELECT * FROM ORDER_LOG ORDER BY processed_at, order_id;

-- Expected: no rows. The task moved the bookmark.
SELECT * FROM ORDERS_STREAM;

-- PROVES: the task's own run history
-- Expected: SUCCEEDED for the run that copied 1016-1017. Runs that found
-- no new data show as SKIPPED, and runs still to come as SCHEDULED.
-- Times are in your session time zone (trial default: America/Los_Angeles).
SELECT name, state, scheduled_time, completed_time, error_message
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'ORDERS_TASK'))
ORDER BY scheduled_time DESC
LIMIT 10;


/* ---------------------------------------------------------------------
   10. Turn the task off - do not skip this
   Expected: "Statement executed successfully.", then state = suspended
   --------------------------------------------------------------------- */
ALTER TASK ORDERS_TASK SUSPEND;

SHOW TASKS LIKE 'ORDERS_TASK';


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - The task never runs / ORDER_LOG never grows
       The task is still suspended. Run ALTER TASK ORDERS_TASK RESUME;
       Also wait a full minute: the first run is one interval after RESUME.
   - "Cannot execute task, EXECUTE TASK privilege must be granted to owner role"
       You created the task with a role that lacks it. Use ACCOUNTADMIN, or
       as ACCOUNTADMIN run: GRANT EXECUTE TASK ON ACCOUNT TO ROLE <your_role>;
   - The stream shows nothing after CREATE STREAM
       Correct! A stream only shows changes made after it was created.
   - "I selected from the stream and the rows are still there"
       Also correct. Only an INSERT / MERGE / CTAS that reads the stream and
       commits moves the bookmark.
   - EXECUTE TASK ran but ORDER_LOG did not change
       The stream was already empty, so the WHEN condition was false and the
       run was skipped. Insert a new order first, then run it.
   - "Stream ... has become stale"
       Nobody read the stream for longer than the table's data retention
       (Snowflake extends it up to 14 days by default for an unread stream).
       Recreate the stream: CREATE OR REPLACE STREAM ORDERS_STREAM ON TABLE ORDERS;
   - TASK_HISTORY times look hours off
       They are shown in the session time zone (default Pacific time).
       ALTER SESSION SET TIMEZONE = 'Asia/Kolkata'; to see IST.
   - "SQL compilation error: Object does not exist" inside the task
       Use full names (DATABASE.SCHEMA.OBJECT) in the task body and in
       SYSTEM$STREAM_HAS_DATA, as in step 7.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   Removes only Ep 15's objects and puts ORDERS back to its 12 Ep 6 rows.
   The database and other episodes' tables stay.
   --------------------------------------------------------------------- */
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
ALTER TASK IF EXISTS ORDERS_TASK SUSPEND;
DROP TASK   IF EXISTS ORDERS_TASK;
DROP STREAM IF EXISTS ORDERS_STREAM;
DROP TABLE  IF EXISTS ORDER_LOG;
DELETE FROM ORDERS WHERE order_id BETWEEN 1013 AND 1017;
UPDATE ORDERS SET is_paid = FALSE WHERE order_id = 1003;
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
