/* =====================================================================
   Snowflake for Beginners - Ep24 Demo: Cortex AI basics: call AI models with plain SQL
   YouTube: https://www.youtube.com/@Nandytech
   ---------------------------------------------------------------------
   Runs on a free trial: role ACCOUNTADMIN, warehouse COMPUTE_WH (X-Small).
   Uses the SNOWFLAKE_BEGINNERS database from Ep 6 (created here if missing).

   Data: 12 made-up customer reviews, inserted below (the same rows are in
   data/ep24/customer_reviews.csv).
   Cost: small. AI calls are billed per token on top of the warehouse, so
   try new AI queries on a few rows (LIMIT) before a big table.

   AI function names change often. If something fails, check the docs:
   https://docs.snowflake.com/en/user-guide/snowflake-cortex/aisql
   ===================================================================== */


/* ---------------------------------------------------------------------
   0. START FRESH - run this first. Safe to run again any time.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
CREATE DATABASE IF NOT EXISTS SNOWFLAKE_BEGINNERS;
CREATE SCHEMA IF NOT EXISTS SNOWFLAKE_BEGINNERS.SHOP;
DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.REVIEWS;
DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.REVIEW_INSIGHTS;

-- Check 1: can this account reach the models?
-- Most accounts now default to a same-geography value (e.g. AWS_US, AWS_APJ) or ANY_REGION.
-- If the value is DISABLED and AI_COMPLETE says the model is unavailable, turn it on:
SHOW PARAMETERS LIKE 'CORTEX_ENABLED_CROSS_REGION' IN ACCOUNT;
-- ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';

-- Check 2: permissions. By default PUBLIC already has
-- USE AI FUNCTIONS and SNOWFLAKE.CORTEX_USER, so every user can call AI functions.
-- Only if a non-admin role gets a permission error:
-- GRANT USE AI FUNCTIONS ON ACCOUNT TO ROLE <your_role>;
-- GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER TO ROLE <your_role>;


/* ---------------------------------------------------------------------
   1. Context: role, warehouse, database, schema
   PROVES: AI functions are normal SQL, and still need a warehouse (the cook)
   Expected: "Statement executed successfully."
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH;
USE SCHEMA SNOWFLAKE_BEGINNERS.SHOP;


/* ---------------------------------------------------------------------
   2. AI_COMPLETE - ask a model anything
   PROVES: one line of SQL calls a large language model inside Snowflake
   Expected: one row, one sentence of text (wording changes every run)
   MODEL: Claude Haiku 4.5 is fast and cheap. If it says the model is not available
   in your region, set CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION' (step 0), or try
   'claude-sonnet-4-5', 'llama3.3-70b' or 'mistral-large2'.
   --------------------------------------------------------------------- */
SELECT AI_COMPLETE(
    'claude-haiku-4-5',
    'Explain Snowflake in one sentence to a kirana shop owner.'
) AS answer;


/* ---------------------------------------------------------------------
   3. Our text data: 12 customer reviews
   PROVES: real feedback is messy - happy, angry, Hindi, Hinglish
   Expected: "Table REVIEWS successfully created." then 12 rows inserted
   --------------------------------------------------------------------- */
CREATE TABLE REVIEWS (
    review_id      NUMBER,
    order_id       NUMBER,     -- matches ORDERS.order_id from Ep 6
    review_date    DATE,
    customer_name  VARCHAR,
    city           VARCHAR,
    review_text    VARCHAR
);

INSERT INTO REVIEWS VALUES
    (1, 1001, '2026-11-03', 'Ravi', 'Hyderabad', 'Rice quality is excellent, long grains and very fresh. Will order again.'),
    (2, 1002, '2026-11-03', 'Priya', 'Chennai', 'Dal was fine but delivery came two days late. Nobody informed me.'),
    (3, 1003, '2026-11-04', 'Arjun', 'Bengaluru', 'Oil price is higher than the supermarket near my house. Too costly.'),
    (4, 1004, '2026-11-04', 'Meena', 'Pune', 'The shop owner was very polite and helped me choose the right atta.'),
    (5, 1005, '2026-11-05', 'Kiran', 'Hyderabad', 'Sugar packet was torn when it arrived and half of it spilled in the bag.'),
    (6, 1006, '2026-11-06', 'Fatima', 'Mumbai', 'चाय पत्ती बहुत अच्छी थी, लेकिन डिलीवरी बहुत देर से आई।'),
    (7, 1007, '2026-11-05', 'Suresh', 'Chennai', 'Milk is always fresh and the delivery boy comes on time every morning.'),
    (8, 1008, '2026-11-06', 'Anjali', 'Delhi', 'Good rice, fair price. Nothing special, nothing bad.'),
    (9, 1009, '2026-11-07', 'Vikram', 'Bengaluru', 'Bhai order 3 din late aaya, phone bhi nahi uthaya. Very bad experience.'),
    (10, 1010, '2026-11-07', 'Lakshmi', 'Hyderabad', 'Atta is good but the staff at the counter was rude when I asked for a bill.'),
    (11, 1011, '2026-11-08', 'Rahul', 'Pune', 'Great discount on oil this week. Best price in the area.'),
    (12, 1012, '2026-11-08', 'Divya', 'Mumbai', 'Delivery was quick, but the sugar had small stones in it.');

SELECT * FROM REVIEWS ORDER BY review_id;


/* ---------------------------------------------------------------------
   4. AI_SENTIMENT - how does each customer feel?
   PROVES: the model reads text and returns a feeling
   Expected (4a): a JSON object per row, like
     {"categories":[{"name":"overall","sentiment":"negative"}]}
   --------------------------------------------------------------------- */
-- 4a. Raw output, to see the JSON shape
SELECT review_id, review_text, AI_SENTIMENT(review_text) AS raw_sentiment
FROM REVIEWS
ORDER BY review_id;

-- 4b. Pull out just the overall word (colon path, like semi-structured data)
-- Expected: positive / negative / mixed / neutral for each row
-- AI answers can differ a little from run to run. Likely: 1 positive, 2 negative, 3 negative, 4 positive, 5 negative, 6 mixed,
--         7 positive, 8 neutral, 9 negative, 10 mixed, 11 positive, 12 mixed
SELECT review_id,
       review_text,
       AI_SENTIMENT(review_text):categories[0]:sentiment::STRING AS sentiment
FROM REVIEWS
ORDER BY review_id;
-- NOTE: the docs say the "overall" record is always included and show it first,
-- but do not promise its position. If [0] ever shows a different name, use:
--   SELECT r.review_id, c.value:sentiment::STRING AS sentiment
--   FROM REVIEWS r, LATERAL FLATTEN(input => AI_SENTIMENT(r.review_text):categories) c
--   WHERE c.value:name::STRING = 'overall';


/* ---------------------------------------------------------------------
   5. AI_CLASSIFY - what is each review about?
   PROVES: the model picks one label from YOUR list
   Expected: every row gets Delivery / Product quality / Price / Staff behaviour
   Likely: 2, 6, 7, 9 Delivery; 3, 11 Price; 4, 10 Staff behaviour; rest Product quality
   --------------------------------------------------------------------- */
SELECT review_id,
       review_text,
       AI_CLASSIFY(review_text,
                   ['Delivery', 'Product quality', 'Price', 'Staff behaviour']
       ):labels[0]::STRING AS topic
FROM REVIEWS
ORDER BY review_id;


/* ---------------------------------------------------------------------
   6. AI_FILTER - a WHERE clause in plain English
   PROVES: the model filters by meaning, not keywords
   Expected: 3 rows out of 12 - Priya (2, English), Fatima (6, Hindi), Vikram (9, Hinglish)
   The 12 reviews hold exactly 3 late-delivery complaints (2, 6, 9); 7 and 12 praise delivery.
   --------------------------------------------------------------------- */
SELECT review_id, customer_name, city, review_text
FROM REVIEWS
WHERE AI_FILTER(
    PROMPT('This customer is complaining that the delivery was late: {0}', review_text)
)
ORDER BY review_id;


/* ---------------------------------------------------------------------
   7. AI_TRANSLATE - read the Hindi review
   PROVES: '' as source language = auto-detect. 'en' = English.
   Expected: roughly "The tea leaves were very good, but the delivery came very late."
   (Exact wording can differ a little.)
   --------------------------------------------------------------------- */
SELECT review_id,
       review_text,
       AI_TRANSLATE(review_text, '', 'en') AS in_english
FROM REVIEWS
WHERE review_id = 6;


/* ---------------------------------------------------------------------
   8. AI_SUMMARIZE_AGG - one summary of many rows
   PROVES: works like SUM or COUNT, but for text
   Expected (8a): one paragraph. (8b): one paragraph per city (6 cities)
   --------------------------------------------------------------------- */
-- 8a. Everything customers are saying
SELECT AI_SUMMARIZE_AGG(review_text) AS summary
FROM REVIEWS;

-- 8b. Grouped, just like SUM
SELECT city, COUNT(*) AS reviews, AI_SUMMARIZE_AGG(review_text) AS summary
FROM REVIEWS
GROUP BY city
ORDER BY city;


/* ---------------------------------------------------------------------
   9. Save the AI results once (the professional habit)
   PROVES: call the model once, then reuse the answers for free
   Expected: "Table REVIEW_INSIGHTS successfully created." then a small report
   --------------------------------------------------------------------- */
CREATE TABLE REVIEW_INSIGHTS AS
SELECT review_id,
       customer_name,
       city,
       review_text,
       AI_SENTIMENT(review_text):categories[0]:sentiment::STRING AS sentiment,
       AI_CLASSIFY(review_text,
                   ['Delivery', 'Product quality', 'Price', 'Staff behaviour']
       ):labels[0]::STRING AS topic,
       CURRENT_TIMESTAMP() AS analysed_at
FROM REVIEWS;

-- Plain SQL from here on: no more AI cost
-- Likely: about 4 negative reviews, 2 of them Delivery
-- (your counts can differ a little)
SELECT topic, sentiment, COUNT(*) AS reviews
FROM REVIEW_INSIGHTS
GROUP BY topic, sentiment
ORDER BY topic, reviews DESC;

-- Bonus: join back to ORDERS from Ep 6 - which unhappy customers also have unpaid orders?
-- (skip if ORDERS is empty in this account)
SELECT i.customer_name, i.city, i.topic, o.item, o.is_paid
FROM REVIEW_INSIGHTS i
JOIN REVIEWS r ON r.review_id = i.review_id
JOIN ORDERS  o ON o.order_id  = r.order_id
WHERE i.sentiment = 'negative';


/* ---------------------------------------------------------------------
   10. CLEANUP (optional)
   --------------------------------------------------------------------- */
-- DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.REVIEW_INSIGHTS;
-- DROP TABLE IF EXISTS SNOWFLAKE_BEGINNERS.SHOP.REVIEWS;
-- ALTER WAREHOUSE COMPUTE_WH SUSPEND;
