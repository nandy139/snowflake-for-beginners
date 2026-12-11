-- Snowflake for Beginners · Episode 4 · Multi-cluster warehouses
-- YouTube: https://www.youtube.com/@Nandytech
-- Needs Enterprise edition or higher (a free trial can choose Enterprise).
-- Uses Snowflake's built-in sample data (SNOWFLAKE_SAMPLE_DATA.TPCH_SF100).

-- 1. Role that can create warehouses
USE ROLE ACCOUNTADMIN;

-- 2. Our buffet: X-Small cooks, up to 3 counters
CREATE OR REPLACE WAREHOUSE buffet_wh
  WAREHOUSE_SIZE            = 'XSMALL'
  MIN_CLUSTER_COUNT         = 1          -- 1 counter always open
  MAX_CLUSTER_COUNT         = 3          -- open up to 3 when the crowd comes
  SCALING_POLICY            = 'STANDARD' -- add counters quickly (the default)
  AUTO_SUSPEND              = 60         -- sleep after 60s idle
  AUTO_RESUME               = TRUE
  INITIALLY_SUSPENDED       = TRUE       -- don't start (or bill) yet
  ENABLE_QUERY_ACCELERATION = FALSE      -- extra service, keep it off for this demo
  MAX_CONCURRENCY_LEVEL     = 1;         -- DEMO TRICK: 1 query per cluster, so a crowd forms fast

SHOW WAREHOUSES LIKE 'BUFFET_WH';

-- Show only the columns that matter
SELECT "name", "state", "size",
       "min_cluster_count", "max_cluster_count",
       "started_clusters", "running", "queued",
       "scaling_policy"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));


ALTER SESSION SET USE_CACHED_RESULT = FALSE;  -- force real work, no saved answers

-- Finance dashboard: net revenue and average discount per month
SELECT DATE_TRUNC('month', l_shipdate)                AS ship_month,
       COUNT(*)                                       AS order_lines,
       ROUND(SUM(l_extendedprice * (1 - l_discount))) AS net_revenue,
       ROUND(AVG(l_discount), 3)                      AS avg_discount
FROM snowflake_sample_data.tpch_sf100.lineitem
GROUP BY ship_month
ORDER BY ship_month;

-- Sales dashboard: top 10 customers by revenue since 1997
SELECT c.c_name                                           AS customer,
       n.n_name                                           AS country,
       ROUND(SUM(l.l_extendedprice * (1 - l.l_discount))) AS revenue
FROM snowflake_sample_data.tpch_sf100.orders   o
JOIN snowflake_sample_data.tpch_sf100.lineitem l ON l.l_orderkey  = o.o_orderkey
JOIN snowflake_sample_data.tpch_sf100.customer c ON c.c_custkey   = o.o_custkey
JOIN snowflake_sample_data.tpch_sf100.nation   n ON n.n_nationkey = c.c_nationkey
WHERE o.o_orderdate >= '1997-01-01'
GROUP BY customer, country
ORDER BY revenue DESC
LIMIT 10;

-- Ops dashboard: how many order lines arrived later than promised, by ship mode
SELECT l_shipmode,
       COUNT(*)                                 AS total_lines,
       COUNT_IF(l_receiptdate > l_commitdate)   AS late_lines,
       ROUND(100 * late_lines / total_lines, 1) AS late_pct
FROM snowflake_sample_data.tpch_sf100.lineitem
GROUP BY l_shipmode
ORDER BY late_pct DESC;

-- TIP: select all three dashboard queries and run them together.
--      While they run, open a second worksheet and use the WATCH section
--      at the bottom of this file to see clusters start and queries queue.

-- Put the buffet to sleep first, so changes cost nothing
SHOW WAREHOUSES LIKE 'BUFFET_WH';
ALTER WAREHOUSE buffet_wh SUSPEND;   -- if it's already asleep you'll get an error: that's fine, carry on

-- Economy policy: saves credits, may queue longer
ALTER WAREHOUSE buffet_wh SET SCALING_POLICY = 'ECONOMY';

-- Maximized mode: min = max, so all counters open together whenever it starts
ALTER WAREHOUSE buffet_wh SET MIN_CLUSTER_COUNT = 3 MAX_CLUSTER_COUNT = 3;

SHOW WAREHOUSES LIKE 'BUFFET_WH';
SELECT "name", "state", "min_cluster_count", "max_cluster_count", "scaling_policy"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));


-- ============================================================================
-- WATCH (run in a second worksheet while the three dashboards are running)
-- ============================================================================
USE WAREHOUSE demo_wh;   -- created in Episode 1 (any other warehouse works), so watching doesn't join the crowd
SHOW WAREHOUSES LIKE 'BUFFET_WH';
SELECT "name", "state", "started_clusters", "running", "queued"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));


-- ============================================================================
-- CLEANUP (remove the -- and run when you're done)
-- ============================================================================
-- DROP WAREHOUSE IF EXISTS buffet_wh;
-- ALTER SESSION UNSET USE_CACHED_RESULT;
