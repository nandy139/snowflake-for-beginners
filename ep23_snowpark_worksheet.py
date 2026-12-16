# =====================================================================
# Snowflake for Beginners - Ep23 Demo: Snowpark (Python worksheet)
# YouTube: https://www.youtube.com/@Nandytech
# ---------------------------------------------------------------------
# First run step 0 of ep23_snowpark_python.sql (puts ORDERS back to 12 orders).
# Then in Snowsight: Create (+) > Python Worksheet, and paste this file.
#   Warehouse COMPUTE_WH, database SNOWFLAKE_BEGINNERS, schema SHOP
#   Handler = main, return type = Table() (both are the defaults)
# Result: a new table, CITY_TOTALS.
# Expected: 3 unpaid orders, and Hyderabad on top of CITY_TOTALS (1682.00).
# =====================================================================

import snowflake.snowpark as snowpark
from snowflake.snowpark.functions import col, sum as sum_


def main(session: snowpark.Session):
    # 1. Read the table as a DataFrame. Nothing runs yet: Snowpark is lazy.
    orders = session.table("SNOWFLAKE_BEGINNERS.SHOP.ORDERS")
    orders.show(12)  # all 12 orders in the Output tab (show() alone prints only 10)

    # 2. Which orders are not paid yet?
    unpaid = orders.filter(col("IS_PAID") == False)
    print("Unpaid orders:", unpaid.count())  # Output tab

    # 3. Sales by city, biggest first
    city_totals = (
        orders.with_column("AMOUNT", col("QUANTITY") * col("UNIT_PRICE"))
        .group_by("CITY")
        .agg(sum_("AMOUNT").alias("TOTAL_SALES"))
        .sort(col("TOTAL_SALES").desc())
    )

    # 4. Save it as a real table that anyone can query with SQL
    city_totals.write.save_as_table("SNOWFLAKE_BEGINNERS.SHOP.CITY_TOTALS", mode="overwrite")

    # 5. Whatever main returns is shown in the Results pane
    return city_totals
