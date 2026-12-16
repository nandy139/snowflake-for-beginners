/* =====================================================================
   Snowflake for Beginners - Ep7 Demo: Loading data properly with stages & COPY INTO
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   Files to download from data/ep7/ (header row, 4 orders each):
     orders_hyderabad.csv   all good
     orders_chennai.csv     all good
     orders_pune.csv        2 bad rows on purpose:
                            2010 has quantity "two", 2011 has date 2026-11-31
   Cost: tiny, a few seconds of queries.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   Drops ONLY this episode's objects. ORDERS (Ep 6), ORDERS_BIG and
   every other episode's objects are left alone.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
DROP TABLE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BRANCH_ORDERS;  -- also clears its load history
DROP STAGE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BRANCH_STAGE;   -- also removes uploaded files
DROP FILE FORMAT IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BRANCH_CSV;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;


/* ---------------------------------------------------------------------
   1. Role, warehouse, and a new table for the branch files
   PROVES: we have an empty table waiting for data
   Expected: COUNT = 0
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- Same order columns as Ep 6's ORDERS, without LOADED_AT, so each file
-- column lines up one-to-one with a table column. A separate table keeps
-- Ep 6's ORDERS untouched for later episodes.
CREATE TABLE BRANCH_ORDERS (
    order_id       NUMBER,
    order_date     DATE,
    customer_name  VARCHAR,
    city           VARCHAR,
    item           VARCHAR,
    quantity       NUMBER,
    unit_price     NUMBER(10,2),
    is_paid        BOOLEAN
);

SELECT COUNT(*) FROM BRANCH_ORDERS;


/* ---------------------------------------------------------------------
   2. File format (the storekeeper's checklist)
   PROVES: a file format tells Snowflake how to read a file, written once, reused
   Expected: "File format BRANCH_CSV successfully created."
   --------------------------------------------------------------------- */
CREATE FILE FORMAT BRANCH_CSV
    TYPE = 'CSV'
    SKIP_HEADER = 1;      -- first line holds column names, not data


/* ---------------------------------------------------------------------
   3. Named internal stage (the loading area)
   PROVES: a stage is a place where files wait before loading
   Expected: "Stage area BRANCH_STAGE successfully created."
   --------------------------------------------------------------------- */
CREATE STAGE BRANCH_STAGE
    FILE_FORMAT = BRANCH_CSV;


/* ---------------------------------------------------------------------
   4. Upload the 3 files into the stage through Snowsight (clicks, no SQL)
   PROVES: files go into the stage, NOT into the table

   1. Left menu: Ingestion > Add Data
   2. Choose "Load files into a Stage"
   3. Select all three CSV files at once
   4. Database SNOWFLAKE_BEGINNERS, schema SHOP, stage BRANCH_STAGE
   5. Leave the path empty > Upload
   (Snowsight limit: 250 MB per file. Worksheets cannot run PUT; that is
    for SnowSQL / Snowflake CLI, which real pipelines use.)
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   5. Look inside the stage
   PROVES: the files are in the stage, the table is still empty
   Expected: 3 rows (orders_chennai, orders_hyderabad, orders_pune).
             Names may end in .csv or .csv.gz depending on upload.
   --------------------------------------------------------------------- */
LIST @BRANCH_STAGE;

-- Expected: 0
SELECT COUNT(*) FROM BRANCH_ORDERS;

-- PROVES: you can peek at staged files before loading them
-- Expected: 12 rows, with the file each row came from
SELECT METADATA$FILENAME AS file_name,
       $1 AS order_id,
       $2 AS order_date,
       $6 AS quantity
FROM @BRANCH_STAGE (FILE_FORMAT => 'BRANCH_CSV')
ORDER BY 2;


/* ---------------------------------------------------------------------
   6. First load with the default settings
   PROVES: default ON_ERROR = ABORT_STATEMENT. One bad value, zero rows loaded.
   Expected: an ERROR like
     Numeric value 'two' is not recognized  File 'orders_pune.csv', line 3 ...
   (Snowflake reports the first error it hits; if it shows the date error
    instead, the point is the same.)
   --------------------------------------------------------------------- */
COPY INTO BRANCH_ORDERS
FROM @BRANCH_STAGE;

-- Expected: 0  (not even the good Hyderabad and Chennai files went in)
SELECT COUNT(*) FROM BRANCH_ORDERS;


/* ---------------------------------------------------------------------
   7. Dry run
   PROVES: VALIDATION_MODE checks every file and loads nothing
   Expected: 2 rows, both in orders_pune.csv
     Numeric value 'two' is not recognized         (line 3)
     Date '2026-11-31' is not recognized           (line 4)
   --------------------------------------------------------------------- */
COPY INTO BRANCH_ORDERS
FROM @BRANCH_STAGE
VALIDATION_MODE = RETURN_ERRORS;


/* ---------------------------------------------------------------------
   8. Load the good rows, skip the bad ones
   PROVES: ON_ERROR = CONTINUE loads what it can and reports per file
   Expected: 3 result rows, one per file
     orders_hyderabad.csv  LOADED            parsed 4  loaded 4  errors 0
     orders_chennai.csv    LOADED            parsed 4  loaded 4  errors 0
     orders_pune.csv       PARTIALLY_LOADED  parsed 4  loaded 2  errors 2
   --------------------------------------------------------------------- */
COPY INTO BRANCH_ORDERS
FROM @BRANCH_STAGE
ON_ERROR = CONTINUE;

-- Expected: 10  (12 orders arrived, 2 rejected)
SELECT COUNT(*) FROM BRANCH_ORDERS;


/* ---------------------------------------------------------------------
   9. Which rows were rejected, and why?
   PROVES: VALIDATE shows the exact rejected rows from the last COPY
   Expected: 2 rows. Look at ERROR, FILE, LINE and REJECTED_RECORD:
     2010 ... "two" ...        Numeric value 'two' is not recognized
     2011 ... 2026-11-31 ...   Date '2026-11-31' is not recognized
   Run it right after step 8, in the same worksheet.
   --------------------------------------------------------------------- */
SELECT *
FROM TABLE(VALIDATE(BRANCH_ORDERS, JOB_ID => '_last'));


/* ---------------------------------------------------------------------
   10. Run the same load again (the register)
   PROVES: load history skips files already loaded (kept 64 days)
   Expected: "Copy executed with 0 files processed."
   --------------------------------------------------------------------- */
COPY INTO BRANCH_ORDERS
FROM @BRANCH_STAGE
ON_ERROR = CONTINUE;

-- Expected: still 10. No double counting.
SELECT COUNT(*) FROM BRANCH_ORDERS;


/* ---------------------------------------------------------------------
   11. Use the data
   PROVES: the loaded rows are a normal table
   Expected: Chennai 1,609.00 · Hyderabad 1,389.00 · Pune 606.00
   --------------------------------------------------------------------- */
SELECT city,
       SUM(quantity * unit_price) AS total_sales
FROM BRANCH_ORDERS
GROUP BY city
ORDER BY total_sales DESC;


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - "Number of columns in file (8) does not match that of the
      corresponding table (9)"
       You loaded into Ep 6's ORDERS (it has LOADED_AT). Load into
       BRANCH_ORDERS, which has the same 8 columns as the files.
   - Numeric value 'order_id' is not recognized
       The header line was read as data. Check SKIP_HEADER = 1 in the
       file format, and that the stage uses BRANCH_CSV.
   - "Stage 'BRANCH_STAGE' does not exist or not authorized"
       Wrong schema. Run USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;
   - LIST shows nothing
       The files went to a different stage or path. Upload again and
       pick SNOWFLAKE_BEGINNERS > SHOP > BRANCH_STAGE.
   - Writing FROM BRANCH_STAGE without the @
       Snowflake looks for a table called BRANCH_STAGE. Stages need @.
   - VALIDATE returns nothing or an error
       It reads the LAST COPY in this session. Run it right after step 8.
   - Want to reload a file after fixing it?
       Put only the corrected rows in a NEW file (e.g. orders_pune_fix.csv),
       upload it, and run step 8 again. Re-uploading the whole fixed Pune
       file would load 2009 and 2012 a second time. FORCE = TRUE reloads
       every file and creates duplicates; avoid it here.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP (only this episode's objects)
   --------------------------------------------------------------------- */
DROP TABLE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BRANCH_ORDERS;
DROP STAGE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BRANCH_STAGE;   -- removes the uploaded files too
DROP FILE FORMAT IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.BRANCH_CSV;
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
