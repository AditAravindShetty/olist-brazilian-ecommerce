/* ============================================================
   FLAT REPORTING TABLE
   ------------------------------------------------------------
   One row per order line — the grain of v_fact_order_item.
   112,650 rows.

   Power BI imports this plus two more tables:
     dim_date         (time intelligence needs a real date table)
     sec_user_scope   (row-level security, no relationship)

   READ THE GRAIN WARNINGS BELOW BEFORE WRITING A MEASURE.
   ============================================================ */

IF OBJECT_ID('v_sales_flat') IS NOT NULL DROP VIEW v_sales_flat;
GO

CREATE VIEW v_sales_flat AS
SELECT
    /* ---------- line grain: safe to SUM ---------- */
    oi.order_id,
    oi.order_item_id,
    oi.product_id,
    oi.seller_id,
    oi.customer_unique_id,
    oi.purchase_date,
    oi.shipping_limit_date,
    oi.order_status,
    oi.is_valid_order,
    oi.price,
    oi.freight_value,

    /* ---------- seller ----------
       Joined on oi.seller_id, which is the seller who actually sold
       THIS line. Do not source the seller from v_fact_review_seller
       matched on order_id alone: on a multi-seller order that picks an
       arbitrary one of them and mis-attributes 1,505 rows
       (R$134,551 of revenue).                                        */
    s.seller_state,
    s.seller_city,
    s.seller_region,
    s.seller_zip,
    s.first_sale_date,
    s.cohort_month,

    /* ---------- product ---------- */
    p.category,
    p.category_pt,
    p.product_weight_g,
    p.product_length_cm,
    p.product_height_cm,
    p.product_width_cm,
    p.volume_cm3,
    p.weight_band,
    p.product_photos_qty,
    p.name_length,
    p.description_length,

    /* ---------- customer ---------- */
    c.customer_region,
    c.customer_state,
    c.customer_city,
    c.customer_zip,

    /* ---------- who owns this row ----------
       The city in-charge for the customer's city. Joined on STATE
       AND CITY, which is the composite a Power BI relationship
       cannot express - hence doing it here.

       This single integer is what makes hierarchical RLS work: the
       owner's managers see the row by sitting above them in the
       tree, so one relationship replaces a three-column DAX match. */
    e.employee_id AS owner_employee_id,
    e.full_name   AS owner_name,

    /* ---------- order level: REPEATED ON EVERY LINE ----------
       An order with 3 items appears 3 times. These columns hold the
       SAME value on all 3 rows. SUM them and you triple the answer;
       AVERAGE them and big orders get three votes.
       See the measure patterns at the bottom of this file.          */
    o.approved_date,
    o.shipped_date,
    o.delivered_date,
    o.estimated_date,
    o.delivery_days,
    o.approval_hours,
    o.days_to_ship,
    o.days_vs_promise,
    o.is_late,
    o.item_count,
    o.seller_count,
    o.order_merch_value,
    o.order_freight,
    o.payments_collected,
    o.max_installments,
    o.payment_type_count,
    o.primary_payment_type,

    /* ---------- review: ALSO ORDER LEVEL, same warning ---------- */
    r.review_score,
    r.review_date,
    r.answer_date,
    r.response_days,
    r.sentiment,
    r.has_comment

FROM   v_fact_order_item oi
LEFT   JOIN v_dim_seller   s ON s.seller_id          = oi.seller_id
LEFT   JOIN v_dim_product  p ON p.product_id         = oi.product_id
LEFT   JOIN v_dim_customer c ON c.customer_unique_id = oi.customer_unique_id
LEFT   JOIN v_fact_order   o ON o.order_id           = oi.order_id
LEFT   JOIN v_fact_review  r ON r.order_id           = oi.order_id
LEFT   JOIN sec_user_scope e ON e.scope_level = 'CITY'
                            AND e.state = c.customer_state
                            AND e.city  = c.customer_city;
GO

/* No ORDER BY: a view cannot have one, and Power BI ignores source
   order anyway. Sorting 112,650 rows on every refresh is wasted work. */


/* ---------- verify ---------- */

SELECT COUNT(*) AS rows_,            -- 112,650 exactly. More means a join fanned out.
       COUNT(DISTINCT order_id)   AS orders_,          -- 98,666
       COUNT(DISTINCT seller_id)  AS sellers_,         -- 3,095
       COUNT(DISTINCT product_id) AS products_,        -- 32,951
       CAST(SUM(price) AS DECIMAL(14,2)) AS revenue    -- 13,591,643.70
FROM   v_sales_flat;

/* Every row must have an owner, or those sales are invisible to RLS. Must be 0. */
SELECT COUNT(*) AS rows_with_no_owner FROM v_sales_flat WHERE owner_employee_id IS NULL;

/* The seller on each line must be the seller who sold that line. Must be 0. */
SELECT COUNT(*) AS wrong_seller
FROM   v_sales_flat f
JOIN   order_items oi ON oi.order_id = f.order_id
                     AND oi.order_item_id = f.order_item_id
WHERE  oi.seller_id <> f.seller_id;

/* Order-level columns must be constant within an order. Must be 0. */
SELECT COUNT(*) AS inconsistent_orders FROM (
    SELECT order_id FROM v_sales_flat
    GROUP BY order_id
    HAVING COUNT(DISTINCT payments_collected) > 1
        OR COUNT(DISTINCT review_score) > 1) x;


/* ============================================================
   MEASURE PATTERNS FOR THIS TABLE

   Line-grain columns — SUM normally:

     Revenue    = SUM ( Sales[price] )
     Freight    = SUM ( Sales[freight_value] )
     Items Sold = COUNTROWS ( Sales )

   Counting things — DISTINCTCOUNT, never COUNTROWS:

     Orders         = DISTINCTCOUNT ( Sales[order_id] )
     Customers      = DISTINCTCOUNT ( Sales[customer_unique_id] )
     Active Sellers = DISTINCTCOUNT ( Sales[seller_id] )

   Order-level columns — collapse to one value per order FIRST.
   This is the part that bites. Each of these would be a plain
   SUM or AVERAGE in a star schema:

     Payments Collected =
     SUMX ( VALUES ( Sales[order_id] ),
            CALCULATE ( MAX ( Sales[payments_collected] ) ) )

     Avg Review Score =
     AVERAGEX ( VALUES ( Sales[order_id] ),
                CALCULATE ( MAX ( Sales[review_score] ) ) )

     Avg Delivery Days =
     AVERAGEX ( VALUES ( Sales[order_id] ),
                CALCULATE ( MAX ( Sales[delivery_days] ) ) )

     On-time % =
     VAR Delivered =
         CALCULATE ( DISTINCTCOUNT ( Sales[order_id] ),
                     NOT ISBLANK ( Sales[delivered_date] ) )
     VAR OnTime =
         CALCULATE ( DISTINCTCOUNT ( Sales[order_id] ), Sales[is_late] = 0 )
     RETURN DIVIDE ( OnTime, Delivered )

   MAX inside VALUES is not picking the largest of several values —
   the value is identical on every row of the order. MAX is just how
   you read one of them.

   Sanity check once built: Payments Collected must read
   R$16,008,872, not R$20,187,929. The second number is what you get
   from a plain SUM, and it is R$4.2m of revenue that does not exist.
   ============================================================ */
