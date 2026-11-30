/* ============================================================
   ЧАСТЬ 3: ИНКРЕМЕНТАЛЬНОЕ ОБНОВЛЕНИЕ ВИТРИНЫ ПО ЗАКАЗЧИКАМ
   ============================================================ */

WITH dwh_delta AS (
    -- Определяем дельту изменений
    SELECT dcust.customer_id                                AS customer_id,
           dcust.customer_name                              AS customer_name,
           dcust.customer_address                           AS customer_address,
           dcust.customer_birthday                          AS customer_birthday,
           dcust.customer_email                             AS customer_email,
           fo.order_id                                      AS order_id,
           dp.product_id                                    AS product_id,
           dp.product_price                                 AS product_price,
           dp.product_type                                  AS product_type,
           fo.craftsman_id                                  AS craftsman_id,
           fo.order_completion_date - fo.order_created_date AS diff_order_date,
           fo.order_status                                  AS order_status,
           TO_CHAR(fo.order_created_date, 'yyyy-mm')        AS report_period,
           crd.customer_id                                  AS exist_customer_id,
           dcust.load_dttm                                  AS customer_load_dttm,
           dp.load_dttm                                     AS product_load_dttm,
           fo.load_dttm                                     AS order_load_dttm
    FROM dwh.f_order fo
             INNER JOIN dwh.d_customer dcust ON fo.customer_id = dcust.customer_id
             INNER JOIN dwh.d_product dp ON fo.product_id = dp.product_id
             LEFT JOIN dwh.customer_report_datamart crd
                       ON dcust.customer_id = crd.customer_id
                           AND TO_CHAR(fo.order_created_date, 'yyyy-mm') = crd.report_period
    WHERE (fo.load_dttm > (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart))
       OR (dcust.load_dttm >
           (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart))
       OR (dp.load_dttm >
           (SELECT COALESCE(MAX(load_dttm), '1900-01-01') FROM dwh.load_dates_customer_report_datamart))),

     dwh_update_delta AS (
         -- Заказчики с изменениями — нужно обновить
         SELECT DISTINCT dd.exist_customer_id AS customer_id
         FROM dwh_delta dd
         WHERE dd.exist_customer_id IS NOT NULL),

     dwh_update_source AS (SELECT dcust.customer_id,
                                  dcust.customer_name,
                                  dcust.customer_address,
                                  dcust.customer_birthday,
                                  dcust.customer_email,
                                  fo.order_id,
                                  dp.product_id,
                                  dp.product_price,
                                  dp.product_type,
                                  fo.craftsman_id,
                                  fo.order_completion_date - fo.order_created_date AS diff_order_date,
                                  fo.order_status,
                                  TO_CHAR(fo.order_created_date, 'yyyy-mm')        AS report_period
                           FROM dwh.f_order fo
                                    INNER JOIN dwh.d_customer dcust ON fo.customer_id = dcust.customer_id
                                    INNER JOIN dwh.d_product dp ON fo.product_id = dp.product_id
                                    INNER JOIN dwh_update_delta ud ON fo.customer_id = ud.customer_id),

     dwh_delta_insert_result AS (
         -- Расчёт по НОВЫМ данным (INSERT)
         SELECT T4.customer_id,
                T4.customer_name,
                T4.customer_address,
                T4.customer_birthday,
                T4.customer_email,
                T4.customer_money,
                T4.platform_money,
                T4.count_order,
                T4.avg_price_order,
                T4.median_time_order_completed,
                T4.product_type AS top_product_category,
                T4.craftsman_id AS top_craftsman_id,
                T4.count_order_created,
                T4.count_order_in_progress,
                T4.count_order_delivery,
                T4.count_order_done,
                T4.count_order_not_done,
                T4.report_period
         FROM (SELECT T2.*,
                      T3_prod.product_type,
                      T3_craft.craftsman_id
               FROM (SELECT T1.customer_id,
                            T1.customer_name,
                            T1.customer_address,
                            T1.customer_birthday,
                            T1.customer_email,
                            SUM(T1.product_price)                                            AS customer_money,
                            SUM(T1.product_price) * 0.1                                      AS platform_money,
                            COUNT(T1.order_id)                                               AS count_order,
                            AVG(T1.product_price)                                            AS avg_price_order,
                            PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY T1.diff_order_date)  AS median_time_order_completed,
                            SUM(CASE WHEN T1.order_status = 'created' THEN 1 ELSE 0 END)     AS count_order_created,
                            SUM(CASE WHEN T1.order_status = 'in progress' THEN 1 ELSE 0 END) AS count_order_in_progress,
                            SUM(CASE WHEN T1.order_status = 'delivery' THEN 1 ELSE 0 END)    AS count_order_delivery,
                            SUM(CASE WHEN T1.order_status = 'done' THEN 1 ELSE 0 END)        AS count_order_done,
                            SUM(CASE WHEN T1.order_status != 'done' THEN 1 ELSE 0 END)       AS count_order_not_done,
                            T1.report_period
                     FROM dwh_delta AS T1
                     WHERE T1.exist_customer_id IS NULL
                     GROUP BY T1.customer_id, T1.customer_name, T1.customer_address,
                              T1.customer_birthday, T1.customer_email, T1.report_period) AS T2
                        INNER JOIN (SELECT dd.customer_id       AS customer_id_for_product,
                                           dd.report_period,
                                           dd.product_type,
                                           COUNT(dd.product_id) AS count_product,
                                           ROW_NUMBER() OVER (
                                               PARTITION BY dd.customer_id, dd.report_period
                                               ORDER BY COUNT(dd.product_id) DESC, dd.product_type
                                               )                AS rank_count_product
                                    FROM dwh_delta AS dd
                                    GROUP BY dd.customer_id, dd.report_period, dd.product_type) AS T3_prod
                                   ON T2.customer_id = T3_prod.customer_id_for_product
                                       AND T2.report_period = T3_prod.report_period
                                       AND T3_prod.rank_count_product = 1
                        INNER JOIN (SELECT dd.customer_id     AS customer_id_for_craftsman,
                                           dd.report_period,
                                           dd.craftsman_id,
                                           COUNT(dd.order_id) AS count_craftsman,
                                           ROW_NUMBER() OVER (
                                               PARTITION BY dd.customer_id, dd.report_period
                                               ORDER BY COUNT(dd.order_id) DESC, dd.craftsman_id
                                               )              AS rank_count_craftsman
                                    FROM dwh_delta AS dd
                                    GROUP BY dd.customer_id, dd.report_period, dd.craftsman_id) AS T3_craft
                                   ON T2.customer_id = T3_craft.customer_id_for_craftsman
                                       AND T2.report_period = T3_craft.report_period
                                       AND T3_craft.rank_count_craftsman = 1) AS T4),

     dwh_delta_update_result AS (
         -- Перерасчёт для СУЩЕСТВУЮЩИХ записей (UPDATE)
         SELECT T4.customer_id,
                T4.customer_name,
                T4.customer_address,
                T4.customer_birthday,
                T4.customer_email,
                T4.customer_money,
                T4.platform_money,
                T4.count_order,
                T4.avg_price_order,
                T4.median_time_order_completed,
                T4.product_type AS top_product_category,
                T4.craftsman_id AS top_craftsman_id,
                T4.count_order_created,
                T4.count_order_in_progress,
                T4.count_order_delivery,
                T4.count_order_done,
                T4.count_order_not_done,
                T4.report_period
         FROM (SELECT T2.*,
                      T3_prod.product_type,
                      T3_craft.craftsman_id
               FROM (SELECT T1.customer_id,
                            T1.customer_name,
                            T1.customer_address,
                            T1.customer_birthday,
                            T1.customer_email,
                            SUM(T1.product_price)                                            AS customer_money,
                            SUM(T1.product_price) * 0.1                                      AS platform_money,
                            COUNT(T1.order_id)                                               AS count_order,
                            AVG(T1.product_price)                                            AS avg_price_order,
                            PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY T1.diff_order_date)  AS median_time_order_completed,
                            SUM(CASE WHEN T1.order_status = 'created' THEN 1 ELSE 0 END)     AS count_order_created,
                            SUM(CASE WHEN T1.order_status = 'in progress' THEN 1 ELSE 0 END) AS count_order_in_progress,
                            SUM(CASE WHEN T1.order_status = 'delivery' THEN 1 ELSE 0 END)    AS count_order_delivery,
                            SUM(CASE WHEN T1.order_status = 'done' THEN 1 ELSE 0 END)        AS count_order_done,
                            SUM(CASE WHEN T1.order_status != 'done' THEN 1 ELSE 0 END)       AS count_order_not_done,
                            T1.report_period
                     FROM dwh_update_source AS T1
                     GROUP BY T1.customer_id, T1.customer_name, T1.customer_address,
                              T1.customer_birthday, T1.customer_email, T1.report_period) AS T2
                        INNER JOIN (SELECT uds.customer_id       AS customer_id_for_product,
                                           uds.report_period,
                                           uds.product_type,
                                           COUNT(uds.product_id) AS count_product,
                                           ROW_NUMBER() OVER (
                                               PARTITION BY uds.customer_id, uds.report_period
                                               ORDER BY COUNT(uds.product_id) DESC, uds.product_type
                                               )                 AS rank_count_product
                                    FROM dwh_update_source AS uds
                                    GROUP BY uds.customer_id, uds.report_period, uds.product_type) AS T3_prod
                                   ON T2.customer_id = T3_prod.customer_id_for_product
                                       AND T2.report_period = T3_prod.report_period
                                       AND T3_prod.rank_count_product = 1
                        INNER JOIN (SELECT uds.customer_id     AS customer_id_for_craftsman,
                                           uds.report_period,
                                           uds.craftsman_id,
                                           COUNT(uds.order_id) AS count_craftsman,
                                           ROW_NUMBER() OVER (
                                               PARTITION BY uds.customer_id, uds.report_period
                                               ORDER BY COUNT(uds.order_id) DESC, uds.craftsman_id
                                               )               AS rank_count_craftsman
                                    FROM dwh_update_source AS uds
                                    GROUP BY uds.customer_id, uds.report_period, uds.craftsman_id) AS T3_craft
                                   ON T2.customer_id = T3_craft.customer_id_for_craftsman
                                       AND T2.report_period = T3_craft.report_period
                                       AND T3_craft.rank_count_craftsman = 1) AS T4),

     insert_delta AS (
         INSERT INTO dwh.customer_report_datamart (
                                                   customer_id, customer_name, customer_address, customer_birthday,
                                                   customer_email, customer_money, platform_money, count_order,
                                                   avg_price_order, median_time_order_completed, top_product_category,
                                                   top_craftsman_id, count_order_created, count_order_in_progress,
                                                   count_order_delivery, count_order_done, count_order_not_done,
                                                   report_period
             )
             SELECT customer_id,
                    customer_name,
                    customer_address,
                    customer_birthday,
                    customer_email,
                    customer_money,
                    platform_money,
                    count_order,
                    avg_price_order,
                    median_time_order_completed,
                    top_product_category,
                    top_craftsman_id,
                    count_order_created,
                    count_order_in_progress,
                    count_order_delivery,
                    count_order_done,
                    count_order_not_done,
                    report_period
             FROM dwh_delta_insert_result),

     update_delta AS (
         UPDATE dwh.customer_report_datamart SET
             customer_name = upd.customer_name,
             customer_address = upd.customer_address,
             customer_birthday = upd.customer_birthday,
             customer_email = upd.customer_email,
             customer_money = upd.customer_money,
             platform_money = upd.platform_money,
             count_order = upd.count_order,
             avg_price_order = upd.avg_price_order,
             median_time_order_completed = upd.median_time_order_completed,
             top_product_category = upd.top_product_category,
             top_craftsman_id = upd.top_craftsman_id,
             count_order_created = upd.count_order_created,
             count_order_in_progress = upd.count_order_in_progress,
             count_order_delivery = upd.count_order_delivery,
             count_order_done = upd.count_order_done,
             count_order_not_done = upd.count_order_not_done,
             report_period = upd.report_period
             FROM (SELECT customer_id,
                          customer_name,
                          customer_address,
                          customer_birthday,
                          customer_email,
                          customer_money,
                          platform_money,
                          count_order,
                          avg_price_order,
                          median_time_order_completed,
                          top_product_category,
                          top_craftsman_id,
                          count_order_created,
                          count_order_in_progress,
                          count_order_delivery,
                          count_order_done,
                          count_order_not_done,
                          report_period
                   FROM dwh_delta_update_result) AS upd
             WHERE dwh.customer_report_datamart.customer_id = upd.customer_id
                 AND dwh.customer_report_datamart.report_period = upd.report_period),

     insert_load_date AS (
         INSERT INTO dwh.load_dates_customer_report_datamart (load_dttm)
             SELECT GREATEST(
                            COALESCE(MAX(customer_load_dttm), NOW()),
                            COALESCE(MAX(product_load_dttm), NOW()),
                            COALESCE(MAX(order_load_dttm), NOW())
                    )
             FROM dwh_delta)

SELECT 'increment customer datamart' AS result;
