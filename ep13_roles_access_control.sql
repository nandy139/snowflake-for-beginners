/* =====================================================================
   Snowflake for Beginners - Ep13 Demo: Roles & access control (RBAC): who can see and do what
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).

   Needs the ORDERS table from Ep 6. No table? Part A rebuilds it.
   No new users or logins: you give the new roles to yourself and switch.
   Cost: tiny, a few seconds of queries.
   ===================================================================== */


/* ---------------------------------------------------------------------
   A. (Only if needed) rebuild the Episode 6 table with the same 12 rows
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
CREATE TABLE IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP.ORDERS (
    order_id NUMBER, order_date DATE, customer_name VARCHAR, city VARCHAR,
    item VARCHAR, quantity NUMBER, unit_price NUMBER(10,2), is_paid BOOLEAN,
    loaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);
-- Fill it only if it is empty
INSERT INTO SNOWFLAKE_BEGINNERS.SHOP.ORDERS
    (order_id, order_date, customer_name, city, item, quantity, unit_price, is_paid)
SELECT * FROM VALUES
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
WHERE (SELECT COUNT(*) FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS) = 0;


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE SECONDARY ROLES ALL;                       -- back to Snowflake's default
DROP ROLE IF EXISTS SHOP_EDITOR;
DROP ROLE IF EXISTS SHOP_VIEWER;
UPDATE SNOWFLAKE_BEGINNERS.SHOP.ORDERS SET is_paid = FALSE WHERE order_id = 1003;
ALTER WAREHOUSE COMPUTE_WH SET WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60;


/* ---------------------------------------------------------------------
   1. Start with the master key and look at the ready-made roles
   PROVES: every account comes with system roles
   Expected: ACCOUNTADMIN, ORGADMIN (or GLOBALORGADMIN), PUBLIC,
             SECURITYADMIN, SYSADMIN, USERADMIN (plus any you made)
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
SHOW ROLES;


/* ---------------------------------------------------------------------
   2. USERADMIN (the HR desk) creates two new roles (badges)
   PROVES: USERADMIN's job is creating users and roles
   Expected: "Role SHOP_VIEWER successfully created." (and SHOP_EDITOR)
   --------------------------------------------------------------------- */
USE ROLE USERADMIN;
CREATE ROLE SHOP_VIEWER COMMENT = 'Can read kirana orders';
CREATE ROLE SHOP_EDITOR COMMENT = 'Can read and update kirana orders';


/* ---------------------------------------------------------------------
   3. SECURITYADMIN (the security office) hands the viewer badge to me
   PROVES: roles are granted to users
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE SECURITYADMIN;
SET my_user = CURRENT_USER();
GRANT ROLE SHOP_VIEWER TO USER IDENTIFIER($my_user);

-- PROVES: no cook, no work - a role needs a warehouse to run queries
GRANT USAGE ON WAREHOUSE COMPUTE_WH TO ROLE SHOP_VIEWER;


/* ---------------------------------------------------------------------
   4. Why your role test can lie: secondary roles
   New users get DEFAULT_SECONDARY_ROLES = ('ALL'), so every other role you
   hold (ACCOUNTADMIN too) stays active in the background.
   --------------------------------------------------------------------- */
USE SECONDARY ROLES ALL;            -- make sure we start from Snowflake's default
USE ROLE SHOP_VIEWER;
USE WAREHOUSE COMPUTE_WH;

-- PROVES: secondary roles quietly lend you their privileges
-- Expected: 12 rows, although SHOP_VIEWER has NO grant on the table
--   (older accounts where the default is not ALL will error here instead: fine, skip to the next line)
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS;

-- Optional: shows which roles are active in the background
SELECT CURRENT_SECONDARY_ROLES();

-- PROVES: with secondary roles off, only SHOP_VIEWER counts
-- Expected ERROR: Object 'SNOWFLAKE_BEGINNERS.SHOP.ORDERS' does not exist or not authorized.
USE SECONDARY ROLES NONE;
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS;


/* ---------------------------------------------------------------------
   5. The table exists, but Snowflake says it doesn't
   The trap: SELECT on the table alone is NOT enough
   --------------------------------------------------------------------- */
-- Expected ERROR: does not exist or not authorized.
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS;

USE ROLE SECURITYADMIN;
GRANT SELECT ON TABLE SNOWFLAKE_BEGINNERS.SHOP.ORDERS TO ROLE SHOP_VIEWER;

USE ROLE SHOP_VIEWER;
-- PROVES: without USAGE on the database and schema, the table stays hidden
-- Expected ERROR: still "does not exist or not authorized."
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS;


/* ---------------------------------------------------------------------
   6. Open the section (database) and the rack (schema)
   PROVES: USAGE on database + USAGE on schema + SELECT on table = read access
   Expected: 12 rows
   --------------------------------------------------------------------- */
USE ROLE SECURITYADMIN;
GRANT USAGE ON DATABASE SNOWFLAKE_BEGINNERS TO ROLE SHOP_VIEWER;
GRANT USAGE ON SCHEMA SNOWFLAKE_BEGINNERS.SHOP TO ROLE SHOP_VIEWER;

USE ROLE SHOP_VIEWER;
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS;

-- PROVES: a viewer can look but not touch
-- Expected ERROR: Insufficient privileges to operate on table 'ORDERS' (0 rows deleted)
DELETE FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS WHERE order_id = 1001;


/* ---------------------------------------------------------------------
   7. Build the editor badge on top of the viewer badge
   PROVES: role inheritance - a role granted to a role passes on its privileges
   Expected: "Statement executed successfully." for each line
   --------------------------------------------------------------------- */
USE ROLE SECURITYADMIN;
GRANT ROLE SHOP_VIEWER TO ROLE SHOP_EDITOR;          -- editor inherits everything the viewer has
GRANT INSERT, UPDATE ON TABLE SNOWFLAKE_BEGINNERS.SHOP.ORDERS TO ROLE SHOP_EDITOR;
GRANT ROLE SHOP_EDITOR TO ROLE SYSADMIN;             -- best practice: custom roles roll up to SYSADMIN
GRANT ROLE SHOP_EDITOR TO USER IDENTIFIER($my_user);


/* ---------------------------------------------------------------------
   8. Wear the editor badge: Arjun has paid for order 1003
   PROVES: the editor can change data
   Expected: number of rows updated = 1
   --------------------------------------------------------------------- */
USE ROLE SHOP_EDITOR;
UPDATE SNOWFLAKE_BEGINNERS.SHOP.ORDERS SET is_paid = TRUE WHERE order_id = 1003;

-- PROVES: the editor can read, though SELECT was only ever granted to the viewer
-- Expected: 1 row, IS_PAID = TRUE
SELECT order_id, customer_name, city, is_paid
FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS
WHERE order_id = 1003;


/* ---------------------------------------------------------------------
   9. See what a badge opens
   PROVES: SHOW GRANTS lists every privilege on a role
   Expected: USAGE on COMPUTE_WH, USAGE on SNOWFLAKE_BEGINNERS,
             USAGE on SHOP, SELECT on ORDERS
   --------------------------------------------------------------------- */
USE ROLE SECURITYADMIN;
SHOW GRANTS TO ROLE SHOP_VIEWER;

-- Who holds the editor badge? Expected: SYSADMIN (role) and you (user)
SHOW GRANTS OF ROLE SHOP_EDITOR;


/* ---------------------------------------------------------------------
   10. Take access back
   PROVES: REVOKE removes a privilege straight away
   Expected ERROR on the SELECT: "does not exist or not authorized."
   --------------------------------------------------------------------- */
REVOKE SELECT ON TABLE SNOWFLAKE_BEGINNERS.SHOP.ORDERS FROM ROLE SHOP_VIEWER;

USE ROLE SHOP_VIEWER;
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.ORDERS;


/* ---------------------------------------------------------------------
   CLEANUP
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE SECONDARY ROLES ALL;                       -- restore the default
DROP ROLE IF EXISTS SHOP_EDITOR;
DROP ROLE IF EXISTS SHOP_VIEWER;
-- Keep ORDERS: later episodes (Data Sharing, Ep 14) use it.
-- Optional: put order 1003 back to unpaid
UPDATE SNOWFLAKE_BEGINNERS.SHOP.ORDERS SET is_paid = FALSE WHERE order_id = 1003;


/* ---------------------------------------------------------------------
   COMMON BEGINNER ERRORS
   - Every query works, even as SHOP_VIEWER (after step 4):
       USE SECONDARY ROLES NONE did not run, so ACCOUNTADMIN is still active.
       Note: USE SECONDARY ROLES is per session. A new worksheet starts at ALL again.
   - "No active warehouse selected" or "does not have USAGE on warehouse":
       grant USAGE ON WAREHOUSE COMPUTE_WH to the role, then USE WAREHOUSE.
   - "Object does not exist or not authorized" after GRANT SELECT:
       the role also needs USAGE on the database AND the schema.
   - "Insufficient privileges" on GRANT:
       you are in the wrong role. Use SECURITYADMIN (or ACCOUNTADMIN).
   - "Requested role 'SHOP_VIEWER' is not assigned to the executing user":
       grant the role to your user first (step 3).
   - IDENTIFIER($my_user) error: replace it with your user name in
       double quotes, e.g. GRANT ROLE SHOP_VIEWER TO USER "NANDY";
       (SELECT CURRENT_USER(); shows the exact name.)
   - CREATE ROLE fails as SECURITYADMIN? It should not: SECURITYADMIN
       inherits USERADMIN. We use USERADMIN here only to show its job.
   ===================================================================== */
