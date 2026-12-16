/* =====================================================================
   Snowflake for Beginners - Ep23 Demo: Snowpark (Python) + a Python function you can call from SQL
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   This demo has two files:
     ep23_snowpark_python.sql      -> this file, in a SQL worksheet
     ep23_snowpark_worksheet.py    -> in a Python worksheet
   Order:
     1. Run step 0 here (puts ORDERS back to the 12 Ep 6 orders)
     2. Run the Python file
     3. Come back here for steps 1-5
   Cost: tiny, a few seconds of queries.
   ===================================================================== */


USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;


/* ---------------------------------------------------------------------
   0. START FRESH - run this first, before the Python file
   Puts ORDERS back to exactly the 12 Ep 6 orders, without dropping it
   (Ep 21's dynamic tables read ORDERS, so we never replace the table).
   Removes extra rows from other episodes (e.g. Ep 21's 2101-2104).
   Expected: COUNT = 12, UNPAID = 3
   --------------------------------------------------------------------- */
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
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


/* ---------------------------------------------------------------------
   1. The table Python made (run the Python worksheet first)
   PROVES: a Snowpark result is a normal table anyone can query in SQL
   Expected: 6 cities, Hyderabad on top with 1682.00
   --------------------------------------------------------------------- */
SELECT * FROM CITY_TOTALS ORDER BY TOTAL_SALES DESC;


/* ---------------------------------------------------------------------
   2. The SQL that Snowpark wrote for us
   PROVES: Python was turned into SQL and ran on our warehouse
   (Also visible in Monitoring > Query History)
   --------------------------------------------------------------------- */
SELECT start_time, query_text
FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY(RESULT_LIMIT => 50))
WHERE query_text ILIKE '%TOTAL_SALES%'
  AND query_text NOT ILIKE '%QUERY_HISTORY%'   -- skip this query itself
ORDER BY start_time DESC
LIMIT 5;


/* ---------------------------------------------------------------------
   3. Our own Python function, callable from SQL (a Python UDF)
   Expected: "Function ORDER_SIZE successfully created."
   --------------------------------------------------------------------- */
CREATE OR REPLACE FUNCTION ORDER_SIZE(amount FLOAT)
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
HANDLER = 'order_size'
AS
$$
def order_size(amount):
    if amount is None:
        return 'Unknown'
    if amount >= 500:
        return 'Big'
    if amount >= 200:
        return 'Medium'
    return 'Small'
$$;


/* ---------------------------------------------------------------------
   4. Use it like any built-in function
   Expected: 12 rows. Big = 1008, 1010, 1001. Small = 1005, 1009. Rest Medium.
   --------------------------------------------------------------------- */
SELECT order_id,
       city,
       quantity * unit_price              AS amount,
       ORDER_SIZE(quantity * unit_price)  AS order_size
FROM ORDERS
ORDER BY amount DESC;


/* ---------------------------------------------------------------------
   5. Optional: how many orders of each size?
   Expected: Medium 7, Big 3, Small 2
   --------------------------------------------------------------------- */
SELECT ORDER_SIZE(quantity * unit_price) AS order_size, COUNT(*) AS orders
FROM ORDERS
GROUP BY 1
ORDER BY 2 DESC;


/* ---------------------------------------------------------------------
   CLEANUP (optional). Keeps ORDERS.
   --------------------------------------------------------------------- */
-- DROP TABLE IF EXISTS CITY_TOTALS;   -- not CITY_SALES: that is Ep 21's dynamic table
-- DROP FUNCTION IF EXISTS ORDER_SIZE(FLOAT);
