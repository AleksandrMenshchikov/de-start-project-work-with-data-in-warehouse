/* ============================================================
   ЧАСТЬ 2: DDL ВИТРИНЫ ПО ЗАКАЗЧИКАМ
   ============================================================ */

-- DDL витрины данных по заказчикам
DROP TABLE IF EXISTS dwh.customer_report_datamart;

CREATE TABLE IF NOT EXISTS dwh.customer_report_datamart
(
    id                          BIGINT GENERATED ALWAYS AS IDENTITY NOT NULL,
    customer_id                 BIGINT                              NOT NULL,
    customer_name               VARCHAR                             NOT NULL,
    customer_address            VARCHAR                             NOT NULL,
    customer_birthday           DATE                                NOT NULL,
    customer_email              VARCHAR                             NOT NULL,
    customer_money              NUMERIC(15, 2)                      NOT NULL,
    platform_money              NUMERIC(15, 2)                      NOT NULL,
    count_order                 BIGINT                              NOT NULL,
    avg_price_order             NUMERIC(10, 2)                      NOT NULL,
    median_time_order_completed NUMERIC(10, 1),
    top_product_category        VARCHAR                             NOT NULL,
    top_craftsman_id            BIGINT                              NOT NULL,
    count_order_created         BIGINT                              NOT NULL,
    count_order_in_progress     BIGINT                              NOT NULL,
    count_order_delivery        BIGINT                              NOT NULL,
    count_order_done            BIGINT                              NOT NULL,
    count_order_not_done        BIGINT                              NOT NULL,
    report_period               VARCHAR                             NOT NULL,
    CONSTRAINT customer_report_datamart_pk PRIMARY KEY (id)
);

COMMENT ON TABLE dwh.customer_report_datamart IS 'Инкрементальная витрина с отчётом по заказчикам';
COMMENT ON COLUMN dwh.customer_report_datamart.customer_money IS 'Сумма, которую потратил заказчик за отчётный период';
COMMENT ON COLUMN dwh.customer_report_datamart.platform_money IS 'Сумма, которую заработала платформа (10% от customer_money)';
COMMENT ON COLUMN dwh.customer_report_datamart.top_craftsman_id IS 'Идентификатор самого популярного мастера у заказчика';

-- DDL таблицы инкрементальных загрузок
DROP TABLE IF EXISTS dwh.load_dates_customer_report_datamart;

CREATE TABLE IF NOT EXISTS dwh.load_dates_customer_report_datamart
(
    id        BIGINT GENERATED ALWAYS AS IDENTITY NOT NULL,
    load_dttm DATE                                NOT NULL,
    CONSTRAINT load_dates_customer_report_datamart_pk PRIMARY KEY (id)
);
