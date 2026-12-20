/* ============================================================
   OLIST — STAR SCHEMA FOR POWER BI
   ------------------------------------------------------------
   One physical table (dim_date) and eight views. Import these
   into Power BI. Do not import the nine raw tables.

   Why views: the raw tables have the wrong grain in three
   places, Portuguese category names, and a million-row
   geolocation table that multiplies every fact row by ~50 if
   you connect it. Fixing that here keeps it reviewable in
   source control instead of buried in DAX.

   Grain is stated on every object. If you ever write a measure
   that aggregates across two of them, read the grain first.
   ============================================================ */


/* ============================================================
   dim_date   —   grain: one row per calendar day
   ------------------------------------------------------------
   A physical TABLE, not a view. Date dimensions are always
   materialised: Power BI needs a continuous, gap-free range,
   and generating it on every refresh is pointless work.

   is_in_window flags 2017-01-01 .. 2018-08-31. Use it as the
   default page filter rather than hardcoding dates in twelve
   places. Outside that window the data is 4 orders a month and
   every trend line falls off a cliff.
   ============================================================ */

IF OBJECT_ID('dim_date') IS NOT NULL DROP TABLE dim_date;

WITH d AS (
    SELECT CAST('2016-09-01' AS DATE) AS dt
    UNION ALL
    SELECT DATEADD(DAY, 1, dt) FROM d WHERE dt < '2018-10-31'
)
SELECT
    dt                                                   AS date_key,
    YEAR(dt)                                             AS [year],
    DATEPART(QUARTER, dt)                                AS [quarter],
    'Q' + CAST(DATEPART(QUARTER, dt) AS CHAR(1))         AS quarter_name,
    MONTH(dt)                                            AS month_no,
    DATENAME(MONTH, dt)                                  AS month_name,
    LEFT(DATENAME(MONTH, dt), 3)                         AS month_short,
    CONVERT(CHAR(7), dt, 126)                            AS year_month,
    LEFT(DATENAME(MONTH, dt), 3) + ' ' + CAST(YEAR(dt) AS CHAR(4)) AS month_year_label,
    DATEPART(WEEKDAY, dt)                                AS day_of_week_no,
    DATENAME(WEEKDAY, dt)                                AS day_name,
    CAST(CASE WHEN DATENAME(WEEKDAY, dt) IN ('Saturday','Sunday')
              THEN 1 ELSE 0 END AS BIT)                  AS is_weekend,
    CAST(CASE WHEN dt BETWEEN '2017-01-01' AND '2018-08-31'
              THEN 1 ELSE 0 END AS BIT)                  AS is_in_window
INTO dim_date
FROM d
OPTION (MAXRECURSION 1000);            -- 791 days; default limit is 100

ALTER TABLE dim_date ALTER COLUMN date_key DATE NOT NULL;
ALTER TABLE dim_date ADD CONSTRAINT PK_dim_date PRIMARY KEY (date_key);
GO

SELECT COUNT(*) AS days, MIN(date_key) AS from_, MAX(date_key) AS to_,
       SUM(CAST(is_in_window AS INT)) AS in_window
FROM   dim_date;
-- expect 791 days, 608 in window
GO


/* ============================================================
   v_dim_customer   —   grain: one row per PERSON
   ------------------------------------------------------------
   THE TRAP IN THIS DATASET. customers.customer_id is one row
   per ORDER. customer_unique_id is the person: 99,441 rows
   resolve to 96,096 people.

   Build the dimension at customer_unique_id or your Customers
   card will permanently equal your Orders card.

   A person can appear under several customer_id rows with
   different zips. ROW_NUMBER picks one deterministically so
   the grain is guaranteed, rather than letting a GROUP BY
   silently invent a combination that never existed.
   ============================================================ */

IF OBJECT_ID('v_dim_customer') IS NOT NULL DROP VIEW v_dim_customer;
GO
CREATE VIEW v_dim_customer AS
WITH pick AS (
    SELECT c.customer_unique_id,
           c.customer_zip_code_prefix,
           c.customer_city,
           c.customer_state,
           ROW_NUMBER() OVER (PARTITION BY c.customer_unique_id
                              ORDER BY c.customer_id) AS rn,
           COUNT(*) OVER (PARTITION BY c.customer_unique_id) AS customer_id_count
    FROM   customers c
)
SELECT
    p.customer_unique_id,
    p.customer_zip_code_prefix                           AS customer_zip,
    p.customer_city,
    p.customer_state,
    CASE p.customer_state
        WHEN 'AC' THEN 'North'        WHEN 'AP' THEN 'North'
        WHEN 'AM' THEN 'North'        WHEN 'PA' THEN 'North'
        WHEN 'RO' THEN 'North'        WHEN 'RR' THEN 'North'
        WHEN 'TO' THEN 'North'
        WHEN 'AL' THEN 'Northeast'    WHEN 'BA' THEN 'Northeast'
        WHEN 'CE' THEN 'Northeast'    WHEN 'MA' THEN 'Northeast'
        WHEN 'PB' THEN 'Northeast'    WHEN 'PE' THEN 'Northeast'
        WHEN 'PI' THEN 'Northeast'    WHEN 'RN' THEN 'Northeast'
        WHEN 'SE' THEN 'Northeast'
        WHEN 'DF' THEN 'Central-West' WHEN 'GO' THEN 'Central-West'
        WHEN 'MT' THEN 'Central-West' WHEN 'MS' THEN 'Central-West'
        WHEN 'ES' THEN 'Southeast'    WHEN 'MG' THEN 'Southeast'
        WHEN 'RJ' THEN 'Southeast'    WHEN 'SP' THEN 'Southeast'
        WHEN 'PR' THEN 'South'        WHEN 'RS' THEN 'South'
        WHEN 'SC' THEN 'South'
        ELSE 'Unknown' END                               AS customer_region,
    g.lat                                                AS customer_lat,
    g.lng                                                AS customer_lng,
    p.customer_id_count
FROM   pick p
LEFT   JOIN geo_zip g ON g.zip_prefix = p.customer_zip_code_prefix
WHERE  p.rn = 1;
GO

SELECT COUNT(*) AS people FROM v_dim_customer;
-- expect 96,096
GO


/* ============================================================
   v_dim_seller   —   grain: one row per seller
   ============================================================ */

IF OBJECT_ID('v_dim_seller') IS NOT NULL DROP VIEW v_dim_seller;
GO
CREATE VIEW v_dim_seller AS
SELECT
    s.seller_id,
    s.seller_zip_code_prefix                             AS seller_zip,
    s.seller_city,
    s.seller_state,
    CASE s.seller_state
        WHEN 'AC' THEN 'North'        WHEN 'AP' THEN 'North'
        WHEN 'AM' THEN 'North'        WHEN 'PA' THEN 'North'
        WHEN 'RO' THEN 'North'        WHEN 'RR' THEN 'North'
        WHEN 'TO' THEN 'North'
        WHEN 'AL' THEN 'Northeast'    WHEN 'BA' THEN 'Northeast'
        WHEN 'CE' THEN 'Northeast'    WHEN 'MA' THEN 'Northeast'
        WHEN 'PB' THEN 'Northeast'    WHEN 'PE' THEN 'Northeast'
        WHEN 'PI' THEN 'Northeast'    WHEN 'RN' THEN 'Northeast'
        WHEN 'SE' THEN 'Northeast'
        WHEN 'DF' THEN 'Central-West' WHEN 'GO' THEN 'Central-West'
        WHEN 'MT' THEN 'Central-West' WHEN 'MS' THEN 'Central-West'
        WHEN 'ES' THEN 'Southeast'    WHEN 'MG' THEN 'Southeast'
        WHEN 'RJ' THEN 'Southeast'    WHEN 'SP' THEN 'Southeast'
        WHEN 'PR' THEN 'South'        WHEN 'RS' THEN 'South'
        WHEN 'SC' THEN 'South'
        ELSE 'Unknown' END                               AS seller_region,
    g.lat                                                AS seller_lat,
    g.lng                                                AS seller_lng,
    f.first_sale_date,
    CONVERT(CHAR(7), f.first_sale_date, 126)             AS cohort_month
FROM   sellers s
LEFT   JOIN geo_zip g ON g.zip_prefix = s.seller_zip_code_prefix
LEFT   JOIN ( SELECT oi.seller_id,
                     CAST(MIN(o.order_purchase_timestamp) AS DATE) AS first_sale_date
              FROM   order_items oi
              JOIN   orders o ON o.order_id = oi.order_id
              WHERE  o.order_status <> 'unavailable'
              GROUP  BY oi.seller_id ) f ON f.seller_id = s.seller_id;
GO

SELECT COUNT(*) AS sellers, COUNT(first_sale_date) AS with_a_sale FROM v_dim_seller;
-- expect 3,095 sellers, 3,092 with a sale
GO


/* ============================================================
   v_dim_product   —   grain: one row per product
   ------------------------------------------------------------
   English category names. 'beleza_saude' means nothing to a
   business reader. The Portuguese name stays as a column for
   traceability — hide it in Power BI.

   610 products have no category. They become 'unknown' rather
   than NULL so they appear in a category slicer instead of
   vanishing from it.
   ============================================================ */

IF OBJECT_ID('v_dim_product') IS NOT NULL DROP VIEW v_dim_product;
GO
CREATE VIEW v_dim_product AS
SELECT
    p.product_id,
    ISNULL(p.product_category_name, 'unknown')           AS category_pt,
    ISNULL(t.product_category_name_english, 'unknown')   AS category,
    p.product_weight_g,
    p.product_length_cm,
    p.product_height_cm,
    p.product_width_cm,
    CAST(ISNULL(p.product_length_cm,0) * ISNULL(p.product_height_cm,0)
       * ISNULL(p.product_width_cm,0) AS BIGINT)         AS volume_cm3,
    CASE WHEN p.product_weight_g IS NULL      THEN 'unknown'
         WHEN p.product_weight_g <    500     THEN '1. under 500g'
         WHEN p.product_weight_g <   2000     THEN '2. 500g - 2kg'
         WHEN p.product_weight_g <  10000     THEN '3. 2kg - 10kg'
         ELSE                                      '4. over 10kg' END AS weight_band,
    p.product_photos_qty,
    p.product_name_lenght                                AS name_length,
    p.product_description_lenght                         AS description_length
FROM   products p
LEFT   JOIN category_translation t
       ON t.product_category_name = p.product_category_name;
GO

SELECT COUNT(*) AS products,
       SUM(CASE WHEN category = 'unknown' THEN 1 ELSE 0 END) AS uncategorised
FROM   v_dim_product;
-- expect 32,951 products, 610 uncategorised
GO


/* ============================================================
   v_fact_order   —   grain: ONE ROW PER ORDER
   ------------------------------------------------------------
   Orders, delivery and payments live here. Count orders from
   THIS view, never from the item view: 112,650 item rows sit
   under 99,441 orders, so counting at item grain overstates
   order volume by 13%.

   Five dates per order. purchase_date is the active
   relationship to dim_date; the rest are inactive and
   activated inside measures with USERELATIONSHIP.
   ============================================================ */

IF OBJECT_ID('v_fact_order') IS NOT NULL DROP VIEW v_fact_order;
GO
CREATE VIEW v_fact_order AS
SELECT
    o.order_id,
    c.customer_unique_id,
    o.order_status,
    CAST(CASE WHEN o.order_status IN ('canceled','unavailable')
              THEN 0 ELSE 1 END AS BIT)                  AS is_valid_order,

    CAST(o.order_purchase_timestamp        AS DATE)      AS purchase_date,
    CAST(o.order_approved_at               AS DATE)      AS approved_date,
    CAST(o.order_delivered_carrier_date    AS DATE)      AS shipped_date,
    CAST(o.order_delivered_customer_date   AS DATE)      AS delivered_date,
    CAST(o.order_estimated_delivery_date   AS DATE)      AS estimated_date,

    DATEDIFF(DAY, o.order_purchase_timestamp,
                  o.order_delivered_customer_date)       AS delivery_days,
    DATEDIFF(HOUR, o.order_purchase_timestamp,
                   o.order_approved_at)                  AS approval_hours,
    DATEDIFF(DAY, o.order_purchase_timestamp,
                  o.order_delivered_carrier_date)        AS days_to_ship,
    DATEDIFF(DAY, o.order_delivered_customer_date,
                  o.order_estimated_delivery_date)       AS days_vs_promise,
    CASE WHEN o.order_delivered_customer_date IS NULL THEN NULL
         WHEN o.order_delivered_customer_date
              > o.order_estimated_delivery_date THEN 1 ELSE 0 END AS is_late,

    i.item_count,
    i.seller_count,
    i.order_merch_value,          -- order-level total, for AOV histograms.
    i.order_freight,              -- the canonical Revenue measure still comes
                                  -- from v_fact_order_item. See the plan.
    pm.payments_collected,
    pm.max_installments,
    pm.payment_type_count,
    pm.primary_payment_type
FROM   orders o
JOIN   customers c ON c.customer_id = o.customer_id
LEFT   JOIN ( SELECT oi.order_id,
                     COUNT(*)                            AS item_count,
                     COUNT(DISTINCT oi.seller_id)        AS seller_count,
                     CAST(SUM(oi.price) AS DECIMAL(12,2))AS order_merch_value,
                     CAST(SUM(oi.freight_value) AS DECIMAL(12,2)) AS order_freight
              FROM   order_items oi GROUP BY oi.order_id ) i
       ON i.order_id = o.order_id
LEFT   JOIN ( SELECT p2.order_id,
                     CAST(SUM(p2.payment_value) AS DECIMAL(12,2)) AS payments_collected,
                     MAX(p2.payment_installments)        AS max_installments,
                     COUNT(DISTINCT p2.payment_type)     AS payment_type_count,
                     MAX(CASE WHEN p2.rn = 1 THEN p2.payment_type END) AS primary_payment_type
              FROM ( SELECT op.order_id, op.payment_value, op.payment_installments,
                            op.payment_type,
                            ROW_NUMBER() OVER (PARTITION BY op.order_id
                                               ORDER BY op.payment_value DESC,
                                                        op.payment_type) AS rn
                     FROM   order_payments op ) p2
              GROUP  BY p2.order_id ) pm
       ON pm.order_id = o.order_id;
GO

SELECT COUNT(*) AS orders, COUNT(DISTINCT order_id) AS distinct_orders,
       SUM(CAST(is_valid_order AS INT)) AS valid_orders
FROM   v_fact_order;
-- expect 99,441 / 99,441. orders and distinct_orders MUST match or the grain is broken
GO


/* ============================================================
   v_fact_order_item   —   grain: one row per order line
   ------------------------------------------------------------
   The money fact. Revenue = SUM(price) from here.

   purchase_date and customer_unique_id are deliberately
   DENORMALISED onto this view. Power BI cannot filter one fact
   table through another, so without them "Revenue by month"
   and "Revenue by customer state" are impossible. This is
   normal star-schema practice, not a shortcut.
   ============================================================ */

IF OBJECT_ID('v_fact_order_item') IS NOT NULL DROP VIEW v_fact_order_item;
GO
CREATE VIEW v_fact_order_item AS
SELECT
    oi.order_id,
    oi.order_item_id,
    oi.product_id,
    oi.seller_id,
    c.customer_unique_id,
    CAST(o.order_purchase_timestamp AS DATE)             AS purchase_date,
    CAST(oi.shipping_limit_date     AS DATE)             AS shipping_limit_date,
    o.order_status,
    CAST(CASE WHEN o.order_status IN ('canceled','unavailable')
              THEN 0 ELSE 1 END AS BIT)                  AS is_valid_order,
    CAST(oi.price         AS DECIMAL(12,2))              AS price,
    CAST(oi.freight_value AS DECIMAL(12,2))              AS freight_value
FROM   order_items oi
JOIN   orders o    ON o.order_id    = oi.order_id
JOIN   customers c ON c.customer_id = o.customer_id;
GO

SELECT COUNT(*) AS item_rows,
       CAST(SUM(price) AS DECIMAL(14,2)) AS total_price
FROM   v_fact_order_item;
-- expect 112,650 rows
GO


/* ============================================================
   v_fact_review   —   grain: one row per review per order
   ------------------------------------------------------------
   Overall review metrics and trend come from here.

   The grain is (review_id, order_id), not review_id alone:
   this table has 814 duplicate review_ids AND 551 duplicate
   order_ids, so neither column identifies a row by itself.

   Relate this to dim_date on review_date, not on the order's
   purchase date.
   ============================================================ */

IF OBJECT_ID('v_fact_review') IS NOT NULL DROP VIEW v_fact_review;
GO
CREATE VIEW v_fact_review AS
SELECT
    r.review_id,
    r.order_id,
    r.review_score,
    CAST(r.review_creation_date      AS DATE)            AS review_date,
    CAST(r.review_answer_timestamp   AS DATE)            AS answer_date,
    DATEDIFF(DAY, r.review_creation_date,
                  r.review_answer_timestamp)             AS response_days,
    CASE WHEN r.review_score >= 4 THEN 'Promoter'
         WHEN r.review_score = 3  THEN 'Neutral'
         ELSE                          'Detractor' END   AS sentiment,
    CAST(CASE WHEN r.review_comment_message IS NULL
               OR LTRIM(r.review_comment_message) = ''
              THEN 0 ELSE 1 END AS BIT)                  AS has_comment
FROM   order_reviews r;
GO


/* ============================================================
   v_fact_review_seller   —   grain: review x order x seller
   ------------------------------------------------------------
   "Average review score by seller" cannot be answered from
   v_fact_review, because a review attaches to an ORDER and an
   order can contain several sellers. Power BI cannot hop from
   the review fact to the item fact to reach the seller.

   So: the review repeated once per seller on its order. Use
   this view for review analysis BY SELLER OR BY CATEGORY, and
   v_fact_review for anything about reviews overall.

   Do not put both on the same visual. Counting reviews here
   double-counts any review on a multi-seller order.
   ============================================================ */

IF OBJECT_ID('v_fact_review_seller') IS NOT NULL DROP VIEW v_fact_review_seller;
GO
CREATE VIEW v_fact_review_seller AS
SELECT DISTINCT
    r.review_id,
    r.order_id,
    oi.seller_id,
    r.review_score,
    CAST(r.review_creation_date AS DATE)                 AS review_date
FROM   order_reviews r
JOIN   order_items oi ON oi.order_id = r.order_id;
GO


/* ============================================================
   v_dim_geography   —   grain: one row per zip prefix
   ------------------------------------------------------------
   OPTIONAL. Only needed for a zip-level bubble map. State,
   city and region are already on the customer and seller
   dimensions, which is where the maps and the customer x
   seller matrix should get them.

   Built from geo_zip (19,015 rows), never from geolocation
   (1,000,121 rows, ~50 per prefix — connecting it multiplies
   every fact row by 50).
   ============================================================ */

IF OBJECT_ID('v_dim_geography') IS NOT NULL DROP VIEW v_dim_geography;
GO
CREATE VIEW v_dim_geography AS
SELECT z.zip_prefix, z.state, z.lat, z.lng, z.points AS coordinate_points
FROM   geo_zip z;
GO


/* ============================================================
   VERIFY — run this before opening Power BI
   ============================================================ */

SELECT 'dim_date'             AS object_, COUNT(*) AS rows_,     791 AS expected FROM dim_date
UNION ALL SELECT 'v_dim_customer',        COUNT(*),   96096 FROM v_dim_customer
UNION ALL SELECT 'v_dim_seller',          COUNT(*),    3095 FROM v_dim_seller
UNION ALL SELECT 'v_dim_product',         COUNT(*),   32951 FROM v_dim_product
UNION ALL SELECT 'v_fact_order',          COUNT(*),   99441 FROM v_fact_order
UNION ALL SELECT 'v_fact_order_item',     COUNT(*),  112650 FROM v_fact_order_item
UNION ALL SELECT 'v_fact_review',         COUNT(*),   99224 FROM v_fact_review
UNION ALL SELECT 'v_dim_geography',       COUNT(*),   19015 FROM v_dim_geography;

/* Grain check. Every one of these MUST be 0. A non-zero means a
   join in that view fans out and every measure built on it will
   be silently wrong.                                            */

SELECT 'customer dim'   AS grain_check,
       COUNT(*) - COUNT(DISTINCT customer_unique_id)      AS duplicates FROM v_dim_customer
UNION ALL SELECT 'seller dim',  COUNT(*) - COUNT(DISTINCT seller_id)  FROM v_dim_seller
UNION ALL SELECT 'product dim', COUNT(*) - COUNT(DISTINCT product_id) FROM v_dim_product
UNION ALL SELECT 'order fact',  COUNT(*) - COUNT(DISTINCT order_id)   FROM v_fact_order
UNION ALL SELECT 'date dim',    COUNT(*) - COUNT(DISTINCT date_key)   FROM dim_date;

/* Revenue reconciliation. The three definitions differ on purpose.
   Know the numbers before a business reader asks why.             */

SELECT CAST(SUM(price) AS DECIMAL(14,2))                  AS merch_revenue,
       CAST(SUM(freight_value) AS DECIMAL(14,2))          AS freight,
       CAST(SUM(price + freight_value) AS DECIMAL(14,2))  AS charged_for_goods
FROM   v_fact_order_item;

SELECT CAST(SUM(payments_collected) AS DECIMAL(14,2))     AS cash_collected
FROM   v_fact_order;
