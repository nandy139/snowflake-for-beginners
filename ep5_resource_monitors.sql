/* =====================================================================
   Snowflake for Beginners - Ep5 Demo: Resource Monitors
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Worksheets to open in Snowsight:
     1_setup  -> Parts 0, 1, 2, 3, 5, 6, 7
     2_work   -> Part 4 (the query that spends credits)

   Cost: X-Small = 1 credit/hour. Whole demo uses ~0.1 credit.

   One-time checks:
     - Your email is set in Snowsight > username > Settings > Profile
       and shows as VERIFIED.
     - Settings > Cost management > "Receive email notifications from
       resource monitors" is ON (while role = ACCOUNTADMIN).
   ===================================================================== */


/* =====================================================================
   PART 0 - RESET (run before you start, so the demo begins fresh)
   A newly created monitor starts with used_credits = 0.
   ===================================================================== */
USE ROLE ACCOUNTADMIN;
DROP WAREHOUSE IF EXISTS budget_wh;
DROP RESOURCE MONITOR IF EXISTS budget_rm;
ALTER SESSION UNSET USE_CACHED_RESULT;


/* =====================================================================
   PART 1 - A WAREHOUSE JUST FOR THIS DEMO   (worksheet: 1_setup)
   Why a new one? So the monitor can't block your other warehouses.
   ===================================================================== */

-- Only ACCOUNTADMIN can create resource monitors
USE ROLE ACCOUNTADMIN;

CREATE OR REPLACE WAREHOUSE budget_wh
  WAREHOUSE_SIZE            = 'XSMALL'  -- smallest cook: 1 credit/hour
  AUTO_SUSPEND              = 60        -- sleep after 60s idle
  AUTO_RESUME               = TRUE      -- wake up when a query arrives
  INITIALLY_SUSPENDED       = TRUE      -- created asleep = no cost yet
  ENABLE_QUERY_ACCELERATION = FALSE;    -- extra service, keep it off


/* =====================================================================
   PART 2 - CREATE THE RESOURCE MONITOR (our "data pack")
   ---------------------------------------------------------------------
   CREDIT_QUOTA : the limit. Decimals get rounded DOWN, so 1 is the
                  smallest useful value.
   FREQUENCY + START_TIMESTAMP : must be set together.
                  Reset happens at midnight UTC = 5:30 AM IST.
   TRIGGERS     : percent of quota -> action
                  1% of 1 credit = 0.01 credit (~36 s on X-Small)
                  3%             = 0.03 credit (~2 min)
                  5%             = 0.05 credit (~3 min)
   In real life you'd use e.g. 100 credits with 75% notify,
   90% suspend, 100% suspend immediately. Tiny numbers = demo only.
   ===================================================================== */
CREATE OR REPLACE RESOURCE MONITOR budget_rm WITH
  CREDIT_QUOTA    = 1
  FREQUENCY       = DAILY
  START_TIMESTAMP = IMMEDIATELY
  TRIGGERS
    ON 1 PERCENT DO NOTIFY              -- the "80% used" SMS: email only
    ON 3 PERCENT DO SUSPEND             -- stop after running queries finish
    ON 5 PERCENT DO SUSPEND_IMMEDIATE;  -- emergency brake: cancels running queries


/* =====================================================================
   PART 3 - THE BEGINNER TRAP: created but NOT assigned
   ===================================================================== */

-- Look at the "level" column -> it is EMPTY (NULL).
-- Empty = the monitor is watching NOTHING. It does nothing yet.
SHOW RESOURCE MONITORS LIKE 'BUDGET_RM';

-- Assign it to our warehouse. Now it actually watches budget_wh.
ALTER WAREHOUSE budget_wh SET RESOURCE_MONITOR = budget_rm;

-- Check again: level should now say WAREHOUSE
SHOW RESOURCE MONITORS LIKE 'BUDGET_RM';
SELECT "name", "credit_quota", "used_credits", "remaining_credits",
       "level", "frequency", "notify_at", "suspend_at", "suspend_immediately_at"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
-- Expected: BUDGET_RM | 1 | 0 | 1 | WAREHOUSE | DAILY | 1% | 3% | 5%
-- (If a column name errors, replace the column list with SELECT *)


/* =====================================================================
   PART 4 - SPEND CREDITS   (worksheet: 2_work)
   Run the report, then run it again, until ~4-5 minutes of total
   run time. Then WAIT ~5 minutes: used_credits is NOT live,
   it updates with a lag of a few minutes.
   ===================================================================== */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE budget_wh;
ALTER SESSION SET USE_CACHED_RESULT = FALSE;  -- force real work every run

-- Finance report from Ep4: net revenue per month, ~600M sample rows
SELECT DATE_TRUNC('month', l_shipdate)                AS ship_month,
       COUNT(*)                                       AS order_lines,
       ROUND(SUM(l_extendedprice * (1 - l_discount))) AS net_revenue
FROM snowflake_sample_data.tpch_sf100.lineitem
GROUP BY ship_month
ORDER BY ship_month;


/* =====================================================================
   PART 5 - CHECK: did the monitor stop it?   (worksheet: 1_setup)
   ===================================================================== */

-- How many credits are used / left?
SHOW RESOURCE MONITORS LIKE 'BUDGET_RM';
SELECT "name", "credit_quota", "used_credits", "remaining_credits"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
-- Expected: used_credits around 0.05-0.10
-- NOTE: it may overshoot the 5% brake (e.g. stop at 0.10, not 0.05).
-- That's the "not an instant brake" point: always leave a buffer.

-- Is the warehouse stopped?
SHOW WAREHOUSES LIKE 'BUDGET_WH';
SELECT "name", "state" FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
-- Expected: SUSPENDED

-- Now go to 2_work and run the report again. Expected error:
--   Warehouse 'BUDGET_WH' cannot be resumed because resource monitor
--   'BUDGET_RM' has exceeded its quota.
-- Note: the message says "exceeded its quota" even at 10% usage,
-- because a SUSPEND trigger fired. Notify only warns; suspend blocks.


/* =====================================================================
   PART 6 - RECHARGE THE PACK (unblock it)
   ---------------------------------------------------------------------
   Rule: used_credits must drop BELOW the suspend thresholds (3%).
   Example: used 0.10
     quota 2  -> 0.10/2  = 5%  -> still blocked  (DON'T use 2)
     quota 10 -> 0.10/10 = 1%  -> unblocked      (use 10)
   If you used more than ~0.25, use 20 instead.
   ===================================================================== */
ALTER RESOURCE MONITOR budget_rm SET CREDIT_QUOTA = 10;

-- Now go to 2_work and run the report again -> it works.


/* =====================================================================
   PART 7 - CLEAN UP (always clean up after a demo)
   ===================================================================== */
DROP WAREHOUSE IF EXISTS budget_wh;
DROP RESOURCE MONITOR IF EXISTS budget_rm;


/* =====================================================================
   QUICK FIXES IF SOMETHING GOES WRONG
   ---------------------------------------------------------------------
   "Insufficient privileges"            -> USE ROLE ACCOUNTADMIN;
   Error on FREQUENCY / START_TIMESTAMP -> set BOTH together
   level empty, nothing happens         -> not assigned: run ALTER WAREHOUSE (Part 3)
   used_credits stays 0                 -> wait ~5 min; check USE_CACHED_RESULT = FALSE
   Warehouse never suspends             -> run the report a few more times
   "exceeded its quota" error           -> working as designed; see Part 6
   No email                             -> wait 10-15 min; check Spam/Promotions;
                                           check Cost management toggle + verified email
   Quota shows 1 when you typed 0.5     -> decimals round down; use whole numbers
   ===================================================================== */
