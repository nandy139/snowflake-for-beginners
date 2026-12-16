/* =====================================================================
   Snowflake for Beginners - Ep16 Demo: JSON & semi-structured data: VARIANT, nested fields, FLATTEN
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   File to download: data/ep16/online_orders.json (6 made-up app orders)
   Cost: tiny, a few seconds of queries.
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
DROP VIEW        IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ONLINE_ORDER_ITEMS;
DROP TABLE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ONLINE_ORDERS_RAW;
DROP STAGE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ONLINE_ORDERS_STAGE;
DROP FILE FORMAT IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.JSON_FORMAT;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;


/* ---------------------------------------------------------------------
   1. Role, warehouse, and where we work
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   2. One order, written inline
   PROVES: PARSE_JSON turns JSON text into a VARIANT that Snowflake
           understands as an object, not as plain text
   Expected: one row. ONE_ORDER shows the JSON (click the cell to see it
             formatted). WHAT_IS_IT = OBJECT.
   --------------------------------------------------------------------- */
SELECT PARSE_JSON('{
          "order_id": 2001,
          "customer": {"name": "Ravi", "city": "Hyderabad"},
          "payment":  {"mode": "UPI", "paid": true},
          "items": [ {"name": "Basmati Rice 5kg", "qty": 1, "price": 650.00},
                     {"name": "Toor Dal 1kg",     "qty": 2, "price": 160.00} ]
       }') AS one_order,
       TYPEOF(one_order) AS what_is_it;


/* ---------------------------------------------------------------------
   3. A file format for JSON
   PROVES: loading JSON is the same COPY INTO as Ep 7; we only change
           the file type
   STRIP_OUTER_ARRAY = TRUE: the file is one big [ ... ] list of orders.
   This removes the outer brackets so each order becomes its own row.
   Expected: "File format JSON_FORMAT successfully created."
   --------------------------------------------------------------------- */
CREATE FILE FORMAT JSON_FORMAT
    TYPE = JSON
    STRIP_OUTER_ARRAY = TRUE;


/* ---------------------------------------------------------------------
   4. A stage (the waiting area for files) and the upload
   Expected: "Stage area ONLINE_ORDERS_STAGE successfully created."
   --------------------------------------------------------------------- */
CREATE STAGE ONLINE_ORDERS_STAGE
    FILE_FORMAT = JSON_FORMAT;

/* Upload online_orders.json with clicks (no SQL):
   1. Left menu: Ingestion > Add Data > "Load files into a Stage"
   2. Drag in online_orders.json
   3. Pick database SNOWFLAKE_BEGINNERS, schema SHOP, stage ONLINE_ORDERS_STAGE
   4. Click Upload
   Another way: Catalog > SNOWFLAKE_BEGINNERS > SHOP > Stages >
   ONLINE_ORDERS_STAGE > "+ Files" button. (Menu labels may differ slightly.) */

-- PROVES: the file is sitting in the stage
-- Expected: one row, name like online_orders_stage/online_orders.json
LIST @ONLINE_ORDERS_STAGE;


/* ---------------------------------------------------------------------
   5. A table with ONE column of type VARIANT
   PROVES: VARIANT is the container that takes any shape.
           No item_1, item_2, item_3 columns needed.
   Expected: "Table ONLINE_ORDERS_RAW successfully created."
   --------------------------------------------------------------------- */
CREATE TABLE ONLINE_ORDERS_RAW (
    raw  VARIANT          -- the whole order, exactly as the app sent it
);


/* ---------------------------------------------------------------------
   6. Load the file
   PROVES: semi-structured data loads as it is, with no cleaning first
   Expected: status LOADED, rows_loaded = 6
   --------------------------------------------------------------------- */
COPY INTO ONLINE_ORDERS_RAW
FROM @ONLINE_ORDERS_STAGE
FILE_FORMAT = (FORMAT_NAME = 'JSON_FORMAT');

-- Expected: 6 rows, each one a full order (packet and all)
SELECT * FROM ONLINE_ORDERS_RAW;


/* ---------------------------------------------------------------------
   7. Read inside: colon for the first level, dot to go deeper
   PROVES: you can reach any field, even nested ones, with plain SQL
   Expected: 6 rows. Text values show WITH double quotes ("Ravi"),
             because they are still VARIANT values.
   --------------------------------------------------------------------- */
SELECT raw:order_id,
       raw:customer.name,
       raw:customer.city
FROM ONLINE_ORDERS_RAW;

-- PROVES: casting with :: gives clean, typed columns
-- Expected: 6 rows, no double quotes. 2001 Ravi Hyderabad ... 2006 Sana Mumbai
SELECT raw:order_id::NUMBER        AS order_id,
       raw:customer.name::VARCHAR  AS customer_name,
       raw:customer.city::VARCHAR  AS city
FROM ONLINE_ORDERS_RAW
ORDER BY order_id;

-- PROVES: JSON field names are case sensitive (column names are not)
-- Expected: NO error, but CUSTOMER_NAME is NULL on all 6 rows,
--           because the file says "customer", not "Customer"
SELECT raw:order_id::NUMBER        AS order_id,
       raw:Customer.name::VARCHAR  AS customer_name
FROM ONLINE_ORDERS_RAW
ORDER BY order_id;

-- PROVES: nested objects + optional fields. A missing field is just NULL.
-- Expected: 6 rows. Only 2003 (Arjun) has COUPON = WELCOME50, the rest NULL.
--           Unpaid: 2002 (Priya, COD) and 2006 (Sana, COD).
SELECT raw:order_id::NUMBER         AS order_id,
       raw:customer.name::VARCHAR   AS customer_name,
       raw:payment.mode::VARCHAR    AS pay_mode,
       raw:payment.paid::BOOLEAN    AS is_paid,
       raw:coupon::VARCHAR          AS coupon,
       raw:status::VARCHAR          AS status
FROM ONLINE_ORDERS_RAW
ORDER BY order_id;


/* ---------------------------------------------------------------------
   8. FLATTEN: empty the bag, one row per item
   PROVES: LATERAL FLATTEN turns an array into rows. Each row keeps
           its order's fields. The item comes back in the VALUE column.
   Expected: 10 rows (6 orders -> 10 items). Order 2006 is NOT there.
   --------------------------------------------------------------------- */
SELECT o.raw:order_id::NUMBER        AS order_id,
       o.raw:customer.name::VARCHAR  AS customer_name,
       o.raw:customer.city::VARCHAR  AS city,
       i.value:name::VARCHAR         AS item,
       i.value:qty::NUMBER           AS qty,
       i.value:price::NUMBER(10,2)   AS price
FROM ONLINE_ORDERS_RAW o,
     LATERAL FLATTEN(INPUT => o.raw:items) i
ORDER BY order_id, item;

-- PROVES the trap: an empty array gives zero rows, so the order vanishes
-- Expected: ORDERS = 5 (not 6), ITEM_ROWS = 10
SELECT COUNT(DISTINCT o.raw:order_id) AS orders,
       COUNT(*)                       AS item_rows
FROM ONLINE_ORDERS_RAW o,
     LATERAL FLATTEN(INPUT => o.raw:items) i;


/* ---------------------------------------------------------------------
   9. The fix: OUTER => TRUE
   PROVES: OUTER keeps rows whose array is empty, with NULL item values
   Expected: ORDERS = 6, ITEM_ROWS = 11
   --------------------------------------------------------------------- */
SELECT COUNT(DISTINCT o.raw:order_id) AS orders,
       COUNT(*)                       AS item_rows
FROM ONLINE_ORDERS_RAW o,
     LATERAL FLATTEN(INPUT => o.raw:items, OUTER => TRUE) i;

-- Expected: 11 rows; 2006 Sana Mumbai CANCELLED with ITEM, QTY, PRICE = NULL
SELECT o.raw:order_id::NUMBER        AS order_id,
       o.raw:customer.name::VARCHAR  AS customer_name,
       o.raw:status::VARCHAR         AS status,
       i.value:name::VARCHAR         AS item,
       i.value:qty::NUMBER           AS qty,
       i.value:price::NUMBER(10,2)   AS price
FROM ONLINE_ORDERS_RAW o,
     LATERAL FLATTEN(INPUT => o.raw:items, OUTER => TRUE) i
ORDER BY order_id, item;


-- PROVES: after casting with ::NUMBER, the numbers work for maths like any table
-- Expected: Hyderabad 1,730.00 | Pune 594.00 | Bengaluru 420.00 | Chennai 339.00
SELECT o.raw:customer.city::VARCHAR                              AS city,
       SUM(i.value:qty::NUMBER * i.value:price::NUMBER(10,2))    AS total_sales
FROM ONLINE_ORDERS_RAW o,
     LATERAL FLATTEN(INPUT => o.raw:items) i
GROUP BY city
ORDER BY total_sales DESC;
-- (Mumbai has no items, so it does not appear here.)


/* ---------------------------------------------------------------------
   10. Save it as a view
   PROVES: anyone can now query clean rows without knowing JSON
   Expected: "View ONLINE_ORDER_ITEMS successfully created.", then 11 rows
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW ONLINE_ORDER_ITEMS AS
SELECT o.raw:order_id::NUMBER                    AS order_id,
       o.raw:order_time::TIMESTAMP_NTZ           AS order_time,
       o.raw:status::VARCHAR                     AS status,
       o.raw:customer.name::VARCHAR              AS customer_name,
       o.raw:customer.city::VARCHAR              AS city,
       o.raw:payment.mode::VARCHAR               AS pay_mode,
       o.raw:payment.paid::BOOLEAN               AS is_paid,
       o.raw:coupon::VARCHAR                     AS coupon,
       i.value:name::VARCHAR                     AS item,
       i.value:qty::NUMBER                       AS qty,
       i.value:price::NUMBER(10,2)               AS price
FROM ONLINE_ORDERS_RAW o,
     LATERAL FLATTEN(INPUT => o.raw:items, OUTER => TRUE) i;

SELECT * FROM ONLINE_ORDER_ITEMS ORDER BY order_id, item;

-- Bonus: the best-selling item by quantity
-- Expected: Milk 1L, 4
SELECT item, SUM(qty) AS total_qty
FROM ONLINE_ORDER_ITEMS
WHERE item IS NOT NULL
GROUP BY item
ORDER BY total_qty DESC
LIMIT 1;


/* ---------------------------------------------------------------------
   PLAN B - no file upload (if the stage upload gives you trouble)
   Loads the same 6 orders with INSERT ... SELECT PARSE_JSON.
   Note: PARSE_JSON goes in a SELECT, not in a VALUES list.
   Run it INSTEAD OF steps 3, 4 and 6 (after step 5 creates the table).
   Expected: number of rows inserted = 6
   --------------------------------------------------------------------- */
-- INSERT INTO ONLINE_ORDERS_RAW (raw)
-- SELECT value
-- FROM TABLE(FLATTEN(INPUT => PARSE_JSON('[
--  {"order_id":2001,"order_time":"2026-12-01 09:15:00","status":"DELIVERED","customer":{"name":"Ravi","city":"Hyderabad"},"payment":{"mode":"UPI","paid":true},"items":[{"name":"Basmati Rice 5kg","qty":1,"price":650.00},{"name":"Toor Dal 1kg","qty":2,"price":160.00}]},
--  {"order_id":2002,"order_time":"2026-12-01 11:40:00","status":"DELIVERED","customer":{"name":"Priya","city":"Chennai"},"payment":{"mode":"COD","paid":false},"items":[{"name":"Sunflower Oil 1L","qty":2,"price":145.50},{"name":"Sugar 1kg","qty":1,"price":48.00}]},
--  {"order_id":2003,"order_time":"2026-12-02 08:05:00","status":"DELIVERED","customer":{"name":"Arjun","city":"Bengaluru"},"payment":{"mode":"UPI","paid":true},"coupon":"WELCOME50","items":[{"name":"Atta 10kg","qty":1,"price":420.00}]},
--  {"order_id":2004,"order_time":"2026-12-02 18:30:00","status":"DELIVERED","customer":{"name":"Meena","city":"Pune"},"payment":{"mode":"CARD","paid":true},"items":[{"name":"Tea Powder 500g","qty":1,"price":280.00},{"name":"Milk 1L","qty":4,"price":56.00},{"name":"Biscuits","qty":3,"price":30.00}]},
--  {"order_id":2005,"order_time":"2026-12-03 10:10:00","status":"DELIVERED","customer":{"name":"Kiran","city":"Hyderabad"},"payment":{"mode":"UPI","paid":true},"items":[{"name":"Ghee 1L","qty":1,"price":610.00},{"name":"Jaggery 1kg","qty":2,"price":75.00}]},
--  {"order_id":2006,"order_time":"2026-12-03 19:45:00","status":"CANCELLED","customer":{"name":"Sana","city":"Mumbai"},"payment":{"mode":"COD","paid":false},"items":[]}
-- ]')));


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - COPY loads 1 row instead of 6, and SELECT shows one giant [ ... ] list
       STRIP_OUTER_ARRAY was not set. Recreate the file format with
       STRIP_OUTER_ARRAY = TRUE, TRUNCATE TABLE ONLINE_ORDERS_RAW; and COPY again.
   - A field comes back NULL everywhere, with no error
       Wrong case or a typo in the field name. "customer" is not "Customer".
       Copy field names exactly from the file.
   - Text shows with double quotes ("Ravi")
       Not an error. It is still a VARIANT. Add ::VARCHAR.
   - Sorting, comparing or maths gives odd results
       You are working on raw VARIANT values. Cast first: ::NUMBER for
       numbers, ::VARCHAR for text, ::BOOLEAN for true / false.
   - After FLATTEN, an order is missing
       Its array is empty. Use FLATTEN(INPUT => ..., OUTER => TRUE).
   - "Invalid expression [PARSE_JSON(...)] in VALUES clause"
       Use INSERT INTO ... SELECT PARSE_JSON(...), not VALUES (see Plan B).
   - COPY says "0 files processed" or LOADED 0 the second time
       COPY skips files it has already loaded. That is a feature (Ep 7).
       For a fresh run, use step 0 at the top.
   - "Error parsing JSON"
       The file was edited and has a missing comma or bracket. Use the
       original online_orders.json.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP (keeps the database and your other tables)
   --------------------------------------------------------------------- */
DROP VIEW        IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ONLINE_ORDER_ITEMS;
DROP TABLE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ONLINE_ORDERS_RAW;
DROP STAGE       IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.ONLINE_ORDERS_STAGE;
DROP FILE FORMAT IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.JSON_FORMAT;
-- The warehouse suspends itself after 60 seconds idle (AUTO_SUSPEND = 60).
