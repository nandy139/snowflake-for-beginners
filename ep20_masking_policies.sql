/* =====================================================================
   Snowflake for Beginners - Ep20 Demo: Masking policies: hide personal data by role
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Needs Enterprise edition or higher (a free trial can choose Enterprise).
   Role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small). Run top to bottom.
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   All people, phone numbers and e-mail addresses here are made up.
   Cost: tiny, a few seconds of queries.
   ===================================================================== */


-- 1. Context ------------------------------------------------------------
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;

-- 2. Customer table with PII (made-up people, made-up numbers) ----------
CREATE OR REPLACE TABLE CUSTOMERS (
    CUSTOMER_ID   NUMBER,
    CUSTOMER_NAME VARCHAR,
    CITY          VARCHAR,
    PHONE         VARCHAR,
    EMAIL         VARCHAR
);

INSERT INTO CUSTOMERS VALUES
    (1, 'Ravi Kumar',   'Hyderabad', '0000012345', 'ravi.kumar@example.com'),
    (2, 'Priya Sharma', 'Bengaluru', '0000043210', 'priya.s@example.com'),
    (3, 'Arjun Reddy',  'Hyderabad', '0000056780', 'arjun.reddy@example.com'),
    (4, 'Meena Iyer',   'Chennai',   '0000076655', 'meena.iyer@example.com'),
    (5, 'Sameer Khan',  'Bengaluru', '0000045678', 'sameer.k@example.com'),
    (6, 'Lakshmi Devi', 'Hyderabad', '0000011122', 'lakshmi.d@example.com');

SELECT * FROM CUSTOMERS;   -- everything visible, no masking yet

-- 3. Two badges (roles) -------------------------------------------------
CREATE ROLE IF NOT EXISTS SHOP_MANAGER;
CREATE ROLE IF NOT EXISTS SHOP_STAFF;

GRANT USAGE ON WAREHOUSE COMPUTE_WH TO ROLE SHOP_MANAGER;
GRANT USAGE ON WAREHOUSE COMPUTE_WH TO ROLE SHOP_STAFF;
GRANT USAGE ON DATABASE SNOWFLAKE_BEGINNERS TO ROLE SHOP_MANAGER;
GRANT USAGE ON DATABASE SNOWFLAKE_BEGINNERS TO ROLE SHOP_STAFF;
GRANT USAGE ON SCHEMA SNOWFLAKE_BEGINNERS.SHOP TO ROLE SHOP_MANAGER;
GRANT USAGE ON SCHEMA SNOWFLAKE_BEGINNERS.SHOP TO ROLE SHOP_STAFF;
GRANT SELECT ON TABLE SNOWFLAKE_BEGINNERS.SHOP.CUSTOMERS TO ROLE SHOP_MANAGER;
GRANT SELECT ON TABLE SNOWFLAKE_BEGINNERS.SHOP.CUSTOMERS TO ROLE SHOP_STAFF;

-- Give both roles to me so I can switch between them
SET MY_USER = CURRENT_USER();
GRANT ROLE SHOP_MANAGER TO USER IDENTIFIER($MY_USER);
GRANT ROLE SHOP_STAFF   TO USER IDENTIFIER($MY_USER);

-- 4. The rules (masking policies) ---------------------------------------
-- CURRENT_ROLE() on purpose: it checks only the role you are using now,
-- so switching roles shows the difference clearly. For real projects with
-- role hierarchies, Snowflake recommends IS_ROLE_IN_SESSION().
-- IF NOT EXISTS (not OR REPLACE) so running this twice does not fail on a policy that
-- is still attached. To change a rule's body, run the cleanup in section 9 first.
CREATE MASKING POLICY IF NOT EXISTS PHONE_MASK AS (VAL VARCHAR)
RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('SHOP_MANAGER') THEN VAL
        ELSE 'XXXXXX' || RIGHT(VAL, 4)
    END;

CREATE MASKING POLICY IF NOT EXISTS EMAIL_MASK AS (VAL VARCHAR)
RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('SHOP_MANAGER') THEN VAL
        ELSE '*****' || SUBSTR(VAL, POSITION('@' IN VAL))
    END;

-- 5. Attach the rules to the columns ------------------------------------
ALTER TABLE CUSTOMERS MODIFY COLUMN PHONE SET MASKING POLICY PHONE_MASK;
ALTER TABLE CUSTOMERS MODIFY COLUMN EMAIL SET MASKING POLICY EMAIL_MASK;

-- 6. Moment of truth ----------------------------------------------------
USE ROLE SHOP_STAFF;
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.CUSTOMERS;   -- phones XXXXXX2345, emails *****@example.com

USE ROLE SHOP_MANAGER;
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.CUSTOMERS;   -- full values

USE ROLE ACCOUNTADMIN;
SELECT * FROM SNOWFLAKE_BEGINNERS.SHOP.CUSTOMERS;   -- masked: the admin gets no free pass

-- 7. Staff can still do their job (city is not masked) ------------------
USE ROLE SHOP_STAFF;
SELECT CITY, COUNT(*) AS CUSTOMERS
FROM SNOWFLAKE_BEGINNERS.SHOP.CUSTOMERS
GROUP BY CITY
ORDER BY CUSTOMERS DESC;

-- 8. Which columns are protected? ---------------------------------------
USE ROLE ACCOUNTADMIN;
SELECT POLICY_NAME, POLICY_KIND, REF_COLUMN_NAME
FROM TABLE(SNOWFLAKE_BEGINNERS.INFORMATION_SCHEMA.POLICY_REFERENCES(
    REF_ENTITY_NAME   => 'SNOWFLAKE_BEGINNERS.SHOP.CUSTOMERS',
    REF_ENTITY_DOMAIN => 'table'));

-- 9. Clean up (optional) ------------------------------------------------
-- ALTER TABLE CUSTOMERS MODIFY COLUMN PHONE UNSET MASKING POLICY;
-- ALTER TABLE CUSTOMERS MODIFY COLUMN EMAIL UNSET MASKING POLICY;
-- DROP MASKING POLICY PHONE_MASK;
-- DROP MASKING POLICY EMAIL_MASK;
-- DROP TABLE CUSTOMERS;
-- DROP ROLE SHOP_MANAGER;
-- DROP ROLE SHOP_STAFF;
