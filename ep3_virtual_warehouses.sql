-- Snowflake for Beginners · Episode 3 · Virtual warehouses
-- YouTube: https://www.youtube.com/@Nandytech
-- Safe to run on a Snowflake free trial. Uses Snowflake's free sample data.

-- STEP 1: Use the right role
-- SYSADMIN is the role meant for creating warehouses.
USE ROLE SYSADMIN;

-- STEP 2: Create a tiny warehouse, switched off at the start
CREATE WAREHOUSE demo_ep_3_wh
  WAREHOUSE_SIZE      = XSMALL   -- smallest size: 1 credit/hour (standard rate)
  AUTO_SUSPEND        = 60       -- sleep after 60 sec idle (the default is 600)
  AUTO_RESUME         = TRUE     -- wake up when a query arrives
  INITIALLY_SUSPENDED = TRUE;    -- start switched off, so it costs 0 now

-- STEP 3: Check its status
SHOW WAREHOUSES LIKE 'DEMO_EP_3_WH';

-- STEP 4: Turn off the result cache for this session
-- (otherwise a repeated query returns instantly without using the warehouse)
ALTER SESSION SET USE_CACHED_RESULT = FALSE;

-- STEP 5: Select the warehouse and run a real query -> auto-resume
USE WAREHOUSE demo_ep_3_wh;
SELECT l_returnflag,
       l_linestatus,
       SUM(l_quantity)      AS total_qty,
       SUM(l_extendedprice) AS total_price,
       COUNT(*)             AS line_count
FROM   snowflake_sample_data.tpch_sf1.lineitem   -- about 6 million rows
GROUP  BY l_returnflag, l_linestatus
ORDER  BY l_returnflag, l_linestatus;

-- STEP 6: Prove it woke up by itself
SHOW WAREHOUSES LIKE 'DEMO_EP_3_WH';

-- STEP 7: Resize while it's running -> Small (2 credits/hour)
ALTER WAREHOUSE demo_ep_3_wh SET WAREHOUSE_SIZE = SMALL;

-- STEP 8: Run the SAME query again on Small
SELECT l_returnflag,
       l_linestatus,
       SUM(l_quantity)      AS total_qty,
       SUM(l_extendedprice) AS total_price,
       COUNT(*)             AS line_count
FROM   snowflake_sample_data.tpch_sf1.lineitem
GROUP  BY l_returnflag, l_linestatus
ORDER  BY l_returnflag, l_linestatus;

-- STEP 9: Watch auto-suspend
-- Do nothing for about 60-90 seconds
SHOW WAREHOUSES LIKE 'DEMO_EP_3_WH';

-- STEP 10 (optional): Manual switch-off and switch-on
ALTER WAREHOUSE DEMO_EP_3_WH RESUME IF SUSPENDED;  -- no error if already running
ALTER WAREHOUSE DEMO_EP_3_WH SUSPEND;
SHOW WAREHOUSES LIKE 'DEMO_EP_3_WH';


-- -----------------------------------------------------
-- CLEANUP (remove the -- and run when you're done)
-- -----------------------------------------------------
-- DROP WAREHOUSE IF EXISTS demo_ep_3_wh;
-- ALTER SESSION UNSET USE_CACHED_RESULT;
