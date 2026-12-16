/* =====================================================================
   Snowflake for Beginners - Ep17 Demo: Snowpipe: load files automatically as they arrive
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   Files to download from data/ep17/:
     orders_0900.csv, orders_1000.csv, orders_1100.csv   good files
     orders_1200_bad.csv                                 broken on purpose
     orders_1200_fixed.csv                               the corrected file
   Result: 15 rows in SHOP.APP_ORDERS, loaded by a pipe, without typing
   COPY INTO yourself.
   Cost: tiny, a few seconds of queries plus a little Snowpipe compute.
   ===================================================================== */


-- 0. Setup ----------------------------------------------------
USE ROLE ACCOUNTADMIN;      -- same role as the earlier episodes
USE WAREHOUSE COMPUTE_WH;   -- only for our checking queries. The pipe does not use it.

CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA   IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- 1. A table for the delivery-app orders ----------------------
--    Same columns as SHOP.ORDERS, plus SOURCE_FILE.
CREATE OR REPLACE TABLE APP_ORDERS (
    order_id       NUMBER,
    order_date     DATE,
    customer_name  VARCHAR,
    city           VARCHAR,
    item           VARCHAR,
    quantity       NUMBER,
    unit_price     NUMBER(10,2),
    is_paid        BOOLEAN,
    source_file    VARCHAR,                               -- which file the row came from
    loaded_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP()  -- filled in automatically
);

-- 2. A file format: CSV, first line is the header ------------
CREATE OR REPLACE FILE FORMAT APP_CSV
    TYPE = CSV
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    TRIM_SPACE = TRUE;

-- 3. The loading area (a named internal stage) -----------------
CREATE OR REPLACE STAGE APP_DROP
    FILE_FORMAT = APP_CSV
    COMMENT = 'Delivery app drops order files here';

-- 4. The pipe: a COPY INTO with a name -------------------------
--    No ON_ERROR here on purpose: Snowpipe's default is SKIP_FILE.
--    Expected: "Pipe ORDERS_PIPE successfully created."
CREATE OR REPLACE PIPE ORDERS_PIPE
    COMMENT = 'Loads delivery-app order files into APP_ORDERS'
AS
COPY INTO APP_ORDERS
    (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid, source_file)
FROM (
    SELECT $1, $2, $3, $4, $5, $6, $7, $8, METADATA$FILENAME
    FROM @APP_DROP
)
FILE_FORMAT = (FORMAT_NAME = 'APP_CSV');

SHOW PIPES;

-- 5. Is the helper at the gate? --------------------------------
SELECT SYSTEM$PIPE_STATUS('ORDERS_PIPE');
-- The same answer, easier to read:
SELECT PARSE_JSON(SYSTEM$PIPE_STATUS('ORDERS_PIPE')):executionState::STRING   AS execution_state,
       PARSE_JSON(SYSTEM$PIPE_STATUS('ORDERS_PIPE')):pendingFileCount::NUMBER AS pending_files;
-- Expected: RUNNING, 0

-- 6. UPLOAD orders_0900.csv (clicks, no SQL) -------------------
--    Snowsight: Ingestion > Add Data > Load files into a Stage
--    > SNOWFLAKE_BEGINNERS / SHOP / APP_DROP > drop the file > Upload
--    (SnowSQL instead:  PUT file:///path/orders_0900.csv @APP_DROP AUTO_COMPRESS = FALSE;)
LIST @APP_DROP;                          -- the file is at the gate
SELECT COUNT(*) FROM APP_ORDERS;         -- 0: nobody rang the bell yet

-- 7. Ring the doorbell ------------------------------------------
ALTER PIPE ORDERS_PIPE REFRESH;          -- orders_0900.csv  SENT
-- wait a few seconds (up to a minute), then:
SELECT COUNT(*) FROM APP_ORDERS;         -- 4
SELECT * FROM APP_ORDERS ORDER BY order_id;

-- 8. UPLOAD orders_1000.csv and orders_1100.csv, then ---------
ALTER PIPE ORDERS_PIPE REFRESH;          -- 2 files SENT
SELECT COUNT(*) FROM APP_ORDERS;         -- 12

-- 9. The register: UPLOAD orders_0900.csv again (same name) ----
ALTER PIPE ORDERS_PIPE REFRESH;          -- nothing sent: already loaded
SELECT COUNT(*) FROM APP_ORDERS;         -- still 12, no duplicates

-- 10. A broken file: UPLOAD orders_1200_bad.csv -----------------
ALTER PIPE ORDERS_PIPE REFRESH;          -- 1 file SENT
SELECT COUNT(*) FROM APP_ORDERS;         -- still 12: the whole file was skipped

-- 11. What happened to each file? ------------------------------
SELECT file_name, status, row_count, first_error_message, last_load_time
FROM TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
        TABLE_NAME => 'APP_ORDERS',
        START_TIME => DATEADD(HOUR, -1, CURRENT_TIMESTAMP())))
ORDER BY last_load_time;
-- Expected: 3 x Loaded, 1 x Load failed
--           (error like: Numeric value 'five' is not recognized)

-- 12. The fix: UPLOAD orders_1200_fixed.csv ---------------------
ALTER PIPE ORDERS_PIPE REFRESH;          -- 1 file SENT
SELECT COUNT(*) FROM APP_ORDERS;         -- 15

SELECT source_file, COUNT(*) AS orders, SUM(quantity * unit_price) AS revenue
FROM APP_ORDERS
GROUP BY source_file
ORDER BY source_file;

-- 13. When you finish practising ------------------------------
ALTER PIPE ORDERS_PIPE SET PIPE_EXECUTION_PAUSED = TRUE;
-- Full cleanup (optional):
-- DROP PIPE  ORDERS_PIPE;
-- DROP STAGE APP_DROP;
-- DROP TABLE APP_ORDERS;

-- =============================================================
-- For reference only (do not run): the real doorbell.
-- Files land in S3, S3 sends an event, the pipe loads by itself.
-- Needs an external stage (with a storage integration) and an
-- S3 event notification pointing at the pipe's SQS queue.
-- =============================================================
-- CREATE PIPE ORDERS_PIPE_S3
--     AUTO_INGEST = TRUE
-- AS
-- COPY INTO APP_ORDERS
--     (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid, source_file)
-- FROM (SELECT $1, $2, $3, $4, $5, $6, $7, $8, METADATA$FILENAME FROM @MY_S3_STAGE)
-- FILE_FORMAT = (FORMAT_NAME = 'APP_CSV');
-- SHOW PIPES;  -- copy notification_channel into the bucket's event notification
