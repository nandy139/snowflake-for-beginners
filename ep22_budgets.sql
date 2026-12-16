/* =====================================================================
   Snowflake for Beginners - Ep22 Demo: Budgets: watch the costs a resource monitor can't stop
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   Before you start:
     - Replace you@example.com (step 2) with an e-mail you have VERIFIED in
       your Snowsight profile. Budgets only e-mail verified addresses.
     - Budget numbers refresh every few hours (up to ~6.5 h by default), so
       step 5 can be empty right after you activate. Come back later.
   Cost: tiny. One X-Small serverless task run and a few seconds of queries.
   Budgets themselves use a little compute (about 1 credit a month at the
   default refresh, per an example in Snowflake's docs).
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   Removes this episode's own objects, and puts ORDERS back to exactly
   Ep 6's 12 orders. Ep 21 added orders 2101-2104 (Bengaluru); without
   this, Bengaluru would top the summary instead of Hyderabad.
   ORDERS itself is never dropped (Ep 21's dynamic tables read it).
   Expected at the end: ORDERS = 12, UNPAID = 3
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.BUDGETS;
DROP SNOWFLAKE.CORE.BUDGET IF EXISTS SNOWFLAKE_BEGINNERS.BUDGETS.SHOP_BUDGET;
DROP TASK  IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.DAILY_SUMMARY;
DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ORDER_SUMMARY;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

CREATE TABLE IF NOT EXISTS ORDERS (
    order_id NUMBER, order_date DATE, customer_name VARCHAR, city VARCHAR,
    item VARCHAR, quantity NUMBER, unit_price NUMBER(10,2), is_paid BOOLEAN,
    loaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);

DELETE FROM ORDERS WHERE order_id NOT BETWEEN 1001 AND 1012;

MERGE INTO ORDERS o
USING (SELECT * FROM (VALUES
  (1001,'2026-11-01'::DATE,'Ravi','Hyderabad','Basmati Rice 5kg',1,650.00,TRUE),
  (1002,'2026-11-01'::DATE,'Priya','Chennai','Toor Dal 1kg',2,160.00,TRUE),
  (1003,'2026-11-02'::DATE,'Arjun','Bengaluru','Sunflower Oil 1L',3,145.50,FALSE),
  (1004,'2026-11-02'::DATE,'Meena','Pune','Atta 10kg',1,420.00,TRUE),
  (1005,'2026-11-03'::DATE,'Kiran','Hyderabad','Sugar 1kg',4,48.00,TRUE),
  (1006,'2026-11-03'::DATE,'Fatima','Mumbai','Tea Powder 500g',1,275.00,FALSE),
  (1007,'2026-11-04'::DATE,'Suresh','Chennai','Milk 1L',6,62.00,TRUE),
  (1008,'2026-11-04'::DATE,'Anjali','Delhi','Basmati Rice 5kg',2,650.00,TRUE),
  (1009,'2026-11-05'::DATE,'Vikram','Bengaluru','Toor Dal 1kg',1,160.00,FALSE),
  (1010,'2026-11-05'::DATE,'Lakshmi','Hyderabad','Atta 10kg',2,420.00,TRUE),
  (1011,'2026-11-06'::DATE,'Rahul','Pune','Sunflower Oil 1L',2,145.50,TRUE),
  (1012,'2026-11-06'::DATE,'Divya','Mumbai','Sugar 1kg',5,48.00,TRUE)
  ) AS src(order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid)) v
ON o.order_id = v.order_id
WHEN MATCHED THEN UPDATE SET
  order_date = v.order_date, customer_name = v.customer_name, city = v.city, item = v.item,
  quantity = v.quantity, unit_price = v.unit_price, is_paid = v.is_paid
WHEN NOT MATCHED THEN INSERT (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid)
  VALUES (v.order_id, v.order_date, v.customer_name, v.city, v.item, v.quantity, v.unit_price, v.is_paid);

SELECT COUNT(*) AS orders, COUNT_IF(NOT is_paid) AS unpaid FROM ORDERS;

-- (Already activated the account budget? Running ACTIVATE again is harmless.)


/* ---------------------------------------------------------------------
   1. Pick the role and warehouse
   PROVES: budgets are an admin job (ACCOUNTADMIN on a trial)
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE DATABASE SNOWFLAKE_BEGINNERS;
USE SCHEMA SHOP;


/* ---------------------------------------------------------------------
   2. Account budget: watches EVERYTHING in the account
   PROVES: the account budget already exists; we only switch it on
   --------------------------------------------------------------------- */
-- Budgets need these at their defaults:
--   AUTOCOMMIT unset or TRUE; TIMESTAMP_INPUT_FORMAT and DATE_INPUT_FORMAT unset or AUTO
-- Expected: AUTOCOMMIT value = true; the two formats = AUTO
SHOW PARAMETERS LIKE 'AUTOCOMMIT' IN ACCOUNT;
SHOW PARAMETERS LIKE 'TIMESTAMP_INPUT_FORMAT' IN ACCOUNT;
SHOW PARAMETERS LIKE 'DATE_INPUT_FORMAT' IN ACCOUNT;

-- Expected: a success message (the budget is now active)
CALL SNOWFLAKE.LOCAL.ACCOUNT_ROOT_BUDGET!ACTIVATE();

-- PROVES: a budget is a monthly limit counted in credits
-- Expected: success message; GET_SPENDING_LIMIT returns 10
CALL SNOWFLAKE.LOCAL.ACCOUNT_ROOT_BUDGET!SET_SPENDING_LIMIT(10);
CALL SNOWFLAKE.LOCAL.ACCOUNT_ROOT_BUDGET!GET_SPENDING_LIMIT();

-- PROVES: a budget warns early, by email, when it predicts we will cross the limit
-- If this errors, set the email once on Admin > Cost Management > Budgets
-- (Snowsight creates the notification integration for you), then carry on.
CALL SNOWFLAKE.LOCAL.ACCOUNT_ROOT_BUDGET!SET_EMAIL_NOTIFICATIONS('you@example.com');


/* ---------------------------------------------------------------------
   3. A cost a resource monitor can't see: a SERVERLESS task
   PROVES: serverless = Snowflake's own compute, no warehouse involved
   --------------------------------------------------------------------- */
-- Expected: "Table ORDER_SUMMARY successfully created."
CREATE OR REPLACE TABLE ORDER_SUMMARY (
    summary_date  DATE,
    city          VARCHAR,
    total_sales   NUMBER(12,2),
    order_count   NUMBER
);

-- Note: there is NO "WAREHOUSE = ..." line. That is what makes it serverless.
-- Expected: "Task DAILY_SUMMARY successfully created."
CREATE OR REPLACE TASK DAILY_SUMMARY
    SCHEDULE = 'USING CRON 0 6 * * * Asia/Kolkata'        -- 6 AM India time, daily
    USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'    -- starting size for Snowflake's compute
AS
    INSERT INTO ORDER_SUMMARY
    SELECT CURRENT_DATE(), city, SUM(quantity * unit_price), COUNT(*)
    FROM   ORDERS
    GROUP BY city;

-- PROVES: new tasks start suspended (paused)
-- Expected: state = suspended
SHOW TASKS LIKE 'DAILY_SUMMARY';

-- Run it once by hand
-- Expected: "Task DAILY_SUMMARY is scheduled to run immediately."
EXECUTE TASK DAILY_SUMMARY;

-- Wait ~10-30 seconds, then:
-- Expected: newest row has STATE = SUCCEEDED
SELECT name, state, scheduled_time, completed_time
FROM   TABLE(INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'DAILY_SUMMARY'))
ORDER BY scheduled_time DESC
LIMIT 5;

-- Expected: one row per city (Hyderabad on top, as in Ep 6)
SELECT * FROM ORDER_SUMMARY ORDER BY total_sales DESC;


/* ---------------------------------------------------------------------
   4. Custom budget: watches only what we add to it
   PROVES: a custom budget can watch one serverless job
   --------------------------------------------------------------------- */
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.BUDGETS;

-- Permissions to create a budget in that schema (safe to run even if already granted)
GRANT DATABASE ROLE SNOWFLAKE.BUDGET_CREATOR TO ROLE ACCOUNTADMIN;
GRANT CREATE SNOWFLAKE.CORE.BUDGET ON SCHEMA SNOWFLAKE_BEGINNERS.BUDGETS TO ROLE ACCOUNTADMIN;

-- Expected: "SHOP_BUDGET successfully created."
CREATE SNOWFLAKE.CORE.BUDGET SNOWFLAKE_BEGINNERS.BUDGETS.SHOP_BUDGET();

CALL SNOWFLAKE_BEGINNERS.BUDGETS.SHOP_BUDGET!SET_SPENDING_LIMIT(5);

-- Tell it what to watch: our serverless task
CALL SNOWFLAKE_BEGINNERS.BUDGETS.SHOP_BUDGET!ADD_RESOURCE(
    SELECT SYSTEM$REFERENCE('TASK', 'SNOWFLAKE_BEGINNERS.SHOP.DAILY_SUMMARY', 'SESSION', 'applybudget'));

-- Expected: one row, the DAILY_SUMMARY task
CALL SNOWFLAKE_BEGINNERS.BUDGETS.SHOP_BUDGET!GET_LINKED_RESOURCES();


/* ---------------------------------------------------------------------
   5. Where did my credits go?
   PROVES: budgets show warehouse AND serverless spend side by side
   (may be empty for a few hours after you activate; come back to this part later)
   --------------------------------------------------------------------- */
-- Expected: rows per service type, e.g. WAREHOUSE_METERING and SERVERLESS_TASK, with credits
SELECT *
FROM TABLE(SNOWFLAKE.LOCAL.ACCOUNT_ROOT_BUDGET!GET_SERVICE_TYPE_USAGE_V2(
        TO_CHAR(CURRENT_DATE(), 'YYYY-MM'),
        TO_CHAR(CURRENT_DATE(), 'YYYY-MM')));

-- Optional extras: spending over the last 7 days
CALL SNOWFLAKE.LOCAL.ACCOUNT_ROOT_BUDGET!GET_SPENDING_HISTORY(
    TIME_LOWER_BOUND => DATEADD('days', -7, CURRENT_TIMESTAMP()),
    TIME_UPPER_BOUND => CURRENT_TIMESTAMP());

CALL SNOWFLAKE_BEGINNERS.BUDGETS.SHOP_BUDGET!GET_SPENDING_HISTORY(
    TIME_LOWER_BOUND => DATEADD('days', -7, CURRENT_TIMESTAMP()),
    TIME_UPPER_BOUND => CURRENT_TIMESTAMP());


/* ---------------------------------------------------------------------
   6. Good habit: make sure the task never runs on its own
   Expected: state = suspended
   --------------------------------------------------------------------- */
ALTER TASK DAILY_SUMMARY SUSPEND;
SHOW TASKS LIKE 'DAILY_SUMMARY';


/* ---------------------------------------------------------------------
   Common beginner errors
   - "Email ... is not verified": verify it in your Snowsight profile first.
   - "Insufficient privileges ... CREATE SNOWFLAKE.CORE.BUDGET":
       run the two GRANT lines in section 4.
   - "Cannot execute task, EXECUTE MANAGED TASK privilege must be granted":
       GRANT EXECUTE MANAGED TASK ON ACCOUNT TO ROLE ACCOUNTADMIN;
   - "Object 'ORDERS' does not exist": run Ep 6's demo first, or USE SCHEMA SHOP.
   - Section 5 returns no rows: normal right after activating. Try again in a few hours.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   --------------------------------------------------------------------- */
-- DROP SNOWFLAKE.CORE.BUDGET SNOWFLAKE_BEGINNERS.BUDGETS.SHOP_BUDGET;
-- DROP SCHEMA SNOWFLAKE_BEGINNERS.BUDGETS;
-- DROP TASK SNOWFLAKE_BEGINNERS.SHOP.DAILY_SUMMARY;
-- DROP TABLE SNOWFLAKE_BEGINNERS.SHOP.ORDER_SUMMARY;
-- Keep the account budget on: it is a good habit on any account.
-- To switch it off: CALL SNOWFLAKE.LOCAL.ACCOUNT_ROOT_BUDGET!DEACTIVATE();
