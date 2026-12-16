# Snowflake for Beginners — Demo SQL

Free, simple Snowflake tutorials for anyone starting out: non-IT folks, managers, and engineers preparing for interviews.

▶️ **Watch the series:** [youtube.com/@Nandytech](https://www.youtube.com/@Nandytech)
New episodes every Tuesday & Saturday.

## Episodes

| Ep | Topic | Demo SQL | Sample files |
|---|---|---|---|
| 1 | What is a data warehouse? | [ep1_data_warehouse.sql](ep1_data_warehouse.sql) | |
| 2 | Snowflake architecture: 3 layers | [ep2_architecture.sql](ep2_architecture.sql) | |
| 3 | Virtual warehouses: sizes, credits & auto-suspend | [ep3_virtual_warehouses.sql](ep3_virtual_warehouses.sql) | |
| 4 | Multi-cluster warehouses: scale up vs scale out | [ep4_multi_cluster_warehouses.sql](ep4_multi_cluster_warehouses.sql) | |
| 5 | Resource monitors: stop surprise bills | [ep5_resource_monitors.sql](ep5_resource_monitors.sql) | |
| 6 | Databases, schemas, tables + your first CSV upload | [ep6_database_schema_table.sql](ep6_database_schema_table.sql) | [data/ep6](data/ep6) |
| 7 | Loading data properly: stages & COPY INTO | [ep7_stages_copy_into.sql](ep7_stages_copy_into.sql) | [data/ep7](data/ep7) |
| 8 | Micro-partitions & pruning: why Snowflake is fast | [ep8_micro_partitions.sql](ep8_micro_partitions.sql) | |
| 9 | Caching: metadata, warehouse & result cache | [ep9_caching.sql](ep9_caching.sql) | |
| 10 | Time Travel & Fail-safe | [ep10_time_travel_fail_safe.sql](ep10_time_travel_fail_safe.sql) | |
| 11 | Table types: permanent vs transient vs temporary | [ep11_table_types.sql](ep11_table_types.sql) | |
| 12 | Zero-copy cloning | [ep12_zero_copy_cloning.sql](ep12_zero_copy_cloning.sql) | |
| 13 | Roles & access control (RBAC) | [ep13_roles_access_control.sql](ep13_roles_access_control.sql) | |
| 14 | Data sharing without copying | [ep14_data_sharing.sql](ep14_data_sharing.sql) | |
| 15 | Streams & tasks: a pipeline that runs itself | [ep15_streams_tasks.sql](ep15_streams_tasks.sql) | |
| 16 | JSON & semi-structured data | [ep16_json_semi_structured.sql](ep16_json_semi_structured.sql) | [data/ep16](data/ep16) |
| 17 | Snowpipe: load files automatically | [ep17_snowpipe.sql](ep17_snowpipe.sql) | [data/ep17](data/ep17) |
| 18 | Clustering keys: when they help | [ep18_clustering_keys.sql](ep18_clustering_keys.sql) | |
| 19 | Query Profile: why is my query slow? | [ep19_query_profile.sql](ep19_query_profile.sql) | |
| 20 | Masking policies: hide personal data | [ep20_masking_policies.sql](ep20_masking_policies.sql) | |
| 21 | Dynamic tables | [ep21_dynamic_tables.sql](ep21_dynamic_tables.sql) | |
| 22 | Budgets: watch serverless costs | [ep22_budgets.sql](ep22_budgets.sql) | |
| 23 | Snowpark (Python) | [ep23_snowpark_python.sql](ep23_snowpark_python.sql) | [ep23_snowpark_worksheet.py](ep23_snowpark_worksheet.py) |
| 24 | Cortex AI basics: AI with plain SQL | [ep24_cortex_ai.sql](ep24_cortex_ai.sql) | [data/ep24](data/ep24) |

New videos come out one by one. The demo files for upcoming episodes are already here, so you can practise ahead.

## How to use

1. Sign up for a free Snowflake trial (choose **Enterprise** edition: Ep 4 and Ep 20 need it, and a few steps in other episodes use it).
2. Open a new SQL worksheet in Snowsight. From Ep 6 on, the demos build on one practice database, `SNOWFLAKE_BEGINNERS`.
3. Paste the episode's file and run it **step by step** (not all at once) while watching the video. Some steps fail on purpose, and the comments tell you which.
4. If the episode has sample files, open the folder in the table above, click the file, then **Download raw file**.
5. Run the clean-up section at the end so nothing keeps running.

All demos use Snowflake's free built-in sample data (`SNOWFLAKE_SAMPLE_DATA`) or made-up data we create ourselves. They use X-Small warehouses (Small for a few minutes in Ep 8 and Ep 18) to keep credit use low.

## About

Made by Nandy, a Senior Data Engineer working with Snowflake, Databricks and dbt every day.
Questions or ideas for the next episode? Leave a comment on the video.
