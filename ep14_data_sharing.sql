/* =====================================================================
   Snowflake for Beginners - Ep14 Demo: Data sharing: share live data without copying it
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).

   No files needed: step 0 refills ORDERS with the 12 orders from Ep 6.
   The consumer is a READER ACCOUNT that you create (no second sign-up).

   You need two browser windows:
     Window A = KIRANA (provider)   -> your normal account
     Window B = SUPPLIER (consumer) -> the reader account, in a private /
                incognito window so both logins stay open

   Cost: tiny. Two X-Small warehouses for a few seconds. The reader
   account's compute is billed to YOUR (provider) account, so run the
   CLEANUP when you finish.
   ===================================================================== */


/* ---------------------------------------------------------------------
   PREP - run ONCE in Window A
   A new reader account can take up to 5 minutes to be ready.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;

CREATE MANAGED ACCOUNT SUPPLIER_READER
    ADMIN_NAME     = supplier_admin,
    ADMIN_PASSWORD = '<choose-a-strong-password>',   -- type your own and keep it private
    TYPE           = READER;
-- Expected: one row of JSON with accountName, accountLocator, url,
--           accountLocatorUrl. Save the url and the accountLocator.

-- If you lost the output, this shows the locator and URL again:
SHOW MANAGED ACCOUNTS;

-- Then: open the url in an incognito window, log in as supplier_admin,
-- and set a new password if asked. Leave that window logged in.


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   --------------------------------------------------------------------- */

-- ---- Window B (SUPPLIER): remove the old imported database ----------
-- USE ROLE ACCOUNTADMIN;
-- DROP DATABASE IF EXISTS KIRANA_FROM_PARTNER;

-- ---- Window A (KIRANA) ----------------------------------------------
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;

DROP SHARE IF EXISTS KIRANA_SHARE;

-- Refill ORDERS with exactly 12 rows, so your counts match the expected ones.
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA   IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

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

DELETE FROM ORDERS;   -- back to exactly Ep 6's 12 rows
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

DROP VIEW IF EXISTS SUPPLIER_SALES;
DROP VIEW IF EXISTS SUPPLIER_SALES_PLAIN;


/* ---------------------------------------------------------------------
   1. Window A (KIRANA). Pick the role and warehouse
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   2. The surprise: you are already a consumer
   PROVES: SNOWFLAKE_SAMPLE_DATA arrives in your account through a share
   Expected: a row with kind = INBOUND, owner_account SFC_SAMPLES...,
             name SAMPLE_DATA, database_name SNOWFLAKE_SAMPLE_DATA
   (Most trial accounts have it. If yours has no SNOWFLAKE_SAMPLE_DATA,
    skip this step.)
   --------------------------------------------------------------------- */
SHOW SHARES;


/* ---------------------------------------------------------------------
   3. Look at what we own
   PROVES: ORDERS holds private columns (customer_name, is_paid)
   Expected: 12 rows
   --------------------------------------------------------------------- */
SELECT * FROM ORDERS ORDER BY order_id;


/* ---------------------------------------------------------------------
   4. Create a SECURE view: only what the supplier needs
   PROVES: we choose the columns; customer names and payment stay private
   Expected: "View SUPPLIER_SALES successfully created."
   --------------------------------------------------------------------- */
CREATE SECURE VIEW SUPPLIER_SALES AS
SELECT order_id, order_date, city, item, quantity, unit_price
FROM ORDERS;


/* ---------------------------------------------------------------------
   5. Create the share (the empty envelope)
   PROVES: a share is just a named object
   Expected: "Share KIRANA_SHARE successfully created."
   --------------------------------------------------------------------- */
CREATE SHARE KIRANA_SHARE
    COMMENT = 'Daily sales for our rice supplier';


/* ---------------------------------------------------------------------
   6. Put grants into the share (WHAT they can see)
   PROVES: same GRANT command as Ep 13, but TO SHARE instead of TO ROLE
   Expected: "Statement executed successfully." x3
   --------------------------------------------------------------------- */
GRANT USAGE  ON DATABASE SNOWFLAKE_BEGINNERS                    TO SHARE KIRANA_SHARE;
GRANT USAGE  ON SCHEMA   SNOWFLAKE_BEGINNERS.SHOP               TO SHARE KIRANA_SHARE;
GRANT SELECT ON VIEW     SNOWFLAKE_BEGINNERS.SHOP.SUPPLIER_SALES TO SHARE KIRANA_SHARE;


/* ---------------------------------------------------------------------
   7. The common mistake: a normal (non-secure) view
   PROVES: by default a share accepts secure objects only
   Expected: an ERROR saying a non-secure object can only be granted to a
             share whose SECURE_OBJECTS_ONLY property is FALSE
             (exact wording may differ slightly)
   --------------------------------------------------------------------- */
CREATE VIEW SUPPLIER_SALES_PLAIN AS
SELECT order_id, order_date, city, item, quantity, unit_price
FROM ORDERS;

GRANT SELECT ON VIEW SNOWFLAKE_BEGINNERS.SHOP.SUPPLIER_SALES_PLAIN TO SHARE KIRANA_SHARE;


/* ---------------------------------------------------------------------
   8. Check what is inside the envelope
   Expected: 3 rows - USAGE on the database, USAGE on the schema,
             SELECT on SUPPLIER_SALES (the plain view is NOT there)
   --------------------------------------------------------------------- */
SHOW GRANTS TO SHARE KIRANA_SHARE;


/* ---------------------------------------------------------------------
   9. Address the envelope (WHO can see it)
   PROVES: sharing is one command; no file, no upload, no copy
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
SHOW MANAGED ACCOUNTS;      -- copy the locator of SUPPLIER_READER

ALTER SHARE KIRANA_SHARE ADD ACCOUNTS = <reader_account_locator>;   -- e.g. AB12345

-- Expected: one row naming the reader account
SHOW GRANTS OF SHARE KIRANA_SHARE;


/* ---------------------------------------------------------------------
   10. Window B (SUPPLIER). Give the consumer a cook
   PROVES: the consumer runs queries with its own warehouse
   Expected: "Warehouse READER_WH successfully created."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
CREATE WAREHOUSE IF NOT EXISTS READER_WH
    WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE;
USE WAREHOUSE READER_WH;


/* ---------------------------------------------------------------------
   11. Window B. The share has arrived
   Expected: a row with kind = INBOUND, name KIRANA_SHARE, and the
             provider in owner_account. database_name is empty for now.
   --------------------------------------------------------------------- */
SHOW SHARES;


/* ---------------------------------------------------------------------
   12. Window B. The one consumer step
   PROVES: shared data shows up as a normal-looking, read-only database
   Use YOUR main account's locator, then a dot, then KIRANA_SHARE.
   Get the locator in Window A: SELECT CURRENT_ACCOUNT();
   (This <locator>.<share> form is the one Snowflake's reader-account docs
    use. The owner_account value from SHOW SHARES works too.)
   Expected: "Database KIRANA_FROM_PARTNER successfully created."
   --------------------------------------------------------------------- */
CREATE DATABASE KIRANA_FROM_PARTNER
    FROM SHARE <provider_locator>.KIRANA_SHARE;   -- e.g. AB12345.KIRANA_SHARE


/* ---------------------------------------------------------------------
   13. Window B. Read the shared data
   PROVES: the consumer sees our live data, only the columns we chose
   Expected: 12 rows, columns ORDER_ID ... UNIT_PRICE, no customer names
   --------------------------------------------------------------------- */
SELECT * FROM KIRANA_FROM_PARTNER.SHOP.SUPPLIER_SALES ORDER BY order_id;

-- PROVES: hidden columns really are hidden
-- Expected: ERROR "invalid identifier 'CUSTOMER_NAME'"
SELECT customer_name FROM KIRANA_FROM_PARTNER.SHOP.SUPPLIER_SALES;

-- PROVES: shared data is read only
-- Expected: an ERROR (the consumer cannot change shared data;
--           exact wording varies)
DELETE FROM KIRANA_FROM_PARTNER.SHOP.SUPPLIER_SALES;


/* ---------------------------------------------------------------------
   14. Window A (KIRANA). Add a new order
   Expected: "number of rows inserted: 1"
   --------------------------------------------------------------------- */
INSERT INTO SNOWFLAKE_BEGINNERS.SHOP.ORDERS
    (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid)
VALUES
    (1013, '2026-11-07', 'Sana', 'Hyderabad', 'Basmati Rice 5kg', 3, 650.00, TRUE);


/* ---------------------------------------------------------------------
   15. Window B (SUPPLIER). The payoff: same query, live data
   PROVES: nothing was copied; the consumer reads the provider's data
   Expected: 13 rows, the last one is 1013 Hyderabad, Basmati Rice 5kg
   --------------------------------------------------------------------- */
SELECT * FROM KIRANA_FROM_PARTNER.SHOP.SUPPLIER_SALES ORDER BY order_id;


/* ---------------------------------------------------------------------
   16. Window A (KIRANA). Close the window
   PROVES: the provider stays in control and can revoke at any time
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
ALTER SHARE KIRANA_SHARE REMOVE ACCOUNTS = <reader_account_locator>;


/* ---------------------------------------------------------------------
   17. Window B (SUPPLIER). Access is gone
   Expected: an ERROR saying the shared database is no longer available
             (exact wording may differ)
   --------------------------------------------------------------------- */
SELECT * FROM KIRANA_FROM_PARTNER.SHOP.SUPPLIER_SALES ORDER BY order_id;


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - CREATE MANAGED ACCOUNT fails with a password error
       The password must be strong: at least 8 characters with upper case,
       lower case and a number.
   - "Insufficient privileges to operate on account" / "share"
       You are not ACCOUNTADMIN. Run USE ROLE ACCOUNTADMIN;
   - Reader account login page does not load, or SHOW SHARES is empty there
       A new reader account can take up to 5 minutes. Wait and retry.
   - "Share ... does not exist or not authorized" in Window B
       Either ALTER SHARE ... ADD ACCOUNTS was not run, or the provider
       part of the name is wrong. Copy owner_account from SHOW SHARES.
   - "No active warehouse selected" in Window B
       The reader account has no warehouse of its own. Run step 10.
   - Non-secure view error in step 7
       That error is the point of step 7. Use the SECURE view instead.
   - Ran the wrong command in the wrong window
       Check the account name in the bottom-left of Snowsight before
       running. Give the two windows different browser themes if it helps.
   --------------------------------------------------------------------- */


/* ---------------------------------------------------------------------
   CLEANUP
   --------------------------------------------------------------------- */
-- Window B (SUPPLIER), optional because dropping the reader account
-- removes everything inside it:
-- DROP DATABASE IF EXISTS KIRANA_FROM_PARTNER;
-- DROP WAREHOUSE IF EXISTS READER_WH;

-- Window A (KIRANA)
USE ROLE ACCOUNTADMIN;
DROP SHARE IF EXISTS KIRANA_SHARE;
DROP VIEW  IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.SUPPLIER_SALES_PLAIN;
DROP VIEW  IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.SUPPLIER_SALES;
DELETE FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS WHERE order_id = 1013;  -- back to 12 rows for Ep 15

-- Drop the reader account only when you are fully done with this episode.
-- A dropped reader account still counts toward the limit for 7 days.
DROP MANAGED ACCOUNT SUPPLIER_READER;
