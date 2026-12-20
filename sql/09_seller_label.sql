/* ============================================================
   ADD seller_label TO v_sales_flat
   ------------------------------------------------------------
   Olist anonymised the sellers — there are no names in the
   source and no lookup to recover them. A 32-character hash on
   a chart axis is unreadable, so this builds a short handle:

       SP - 4869f7a5

   A LABEL, deliberately, not an invented company name. Made-up
   names sitting beside real revenue figures read as either not
   noticing the data was anonymised, or as padding. This says
   plainly that it is a handle, and it adds the seller's state,
   which the hash alone did not tell you.

   Eight hex characters keeps all 3,095 sellers distinct with
   room to spare.

   ALTER VIEW, not CREATE — the view exists, and a view has to
   be redefined whole. Everything below is unchanged from
   08_flat_table.sql except the one new line, marked NEW.
   ============================================================ */

ALTER VIEW v_sales_flat AS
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

    /* ---------- seller ---------- */
    s.seller_state,
    s.seller_city,
    s.seller_region,
    s.seller_zip,
    s.first_sale_date,
    s.cohort_month,

    -- NEW: readable handle for chart axes. ISNULL guards the LEFT JOIN:
    -- without it one missing seller would make the whole string NULL.
    ISNULL(s.seller_state, '??') + ' - ' + LEFT(oi.seller_id, 8) AS seller_label,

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

    /* ---------- who owns this row (RLS) ---------- */
    e.employee_id AS owner_employee_id,
    e.full_name   AS owner_name,

    /* ---------- order level: REPEATED ON EVERY LINE ----------
       SUM these and you multiply by the item count. Use
       SUMX ( VALUES ( order_id ), ... ) instead.               */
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

    /* ---------- review: ALSO ORDER LEVEL ---------- */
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


/* ---------- verify: nothing else may have changed ---------- */

SELECT COUNT(*) AS rows_,                               -- 112,650
       COUNT(DISTINCT order_id)        AS orders_,      -- 98,666
       COUNT(DISTINCT seller_id)       AS sellers_,     -- 3,095
       COUNT(DISTINCT seller_label)    AS labels_,      -- 3,095 — must match sellers_
       CAST(SUM(price) AS DECIMAL(14,2)) AS revenue     -- 13,591,643.70
FROM   v_sales_flat;

/* labels_ must equal sellers_. If it is lower, two sellers share the
   first 8 characters of their id and one would vanish from every
   chart keyed on the label. Widen LEFT(...) to 10 and re-run.      */

SELECT COUNT(*) AS rows_with_no_owner                   -- 0
FROM   v_sales_flat WHERE owner_employee_id IS NULL;

SELECT TOP 5 seller_label, seller_id, seller_state
FROM   v_sales_flat ORDER BY seller_label;
-- e.g.  AC - 8b321bb6 | 8b321bb669a1cfbe...  | AC


/* ---------- optional: the same for the Pareto table ----------
   Only needed if you want labels on the Pareto's tooltips. The
   Pareto chart itself hides its axis labels, so skip unless you
   want them on hover.                                            */

-- ALTER VIEW v_seller_pareto AS
-- ... add to the final SELECT:
--     ISNULL(s.seller_state,'??') + ' - ' + LEFT(r.seller_id, 8) AS seller_label
-- ... and join v_dim_seller s ON s.seller_id = r.seller_id
