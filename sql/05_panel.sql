/* ============================================================
   OLIST — SELLER INACTIVITY PANEL
   ------------------------------------------------------------
   Question: which active sellers stop selling in the next
             60 days?

   Grain:    one row per seller per monthly anchor.

   Anchors:  13 month-ends, 2017-06-30 .. 2018-06-30.
             The first needs 180 days of history behind it.
             The last needs 60 days of observable future ahead
             of it, and the data ends 2018-08-31.

   Active:   >= 1 order in the 90 days BEFORE the anchor.
   Target:   0 orders in the 60 days AFTER the anchor.

   THE RULE THAT MATTERS: every feature is built only from
   events that had already happened at the anchor. Not events
   about orders placed before the anchor — events that had
   happened. Those are different things, and section 5 is where
   the difference bites.
   ============================================================ */


/* ---------- 1. ANCHORS ----------
   A control table rather than 13 hard-coded dates, so the
   anchor list lives in one place and the split is declared
   next to it instead of in the Python.                       */

IF OBJECT_ID('tempdb..#anchors') IS NOT NULL DROP TABLE #anchors;
CREATE TABLE #anchors (anchor_date DATE PRIMARY KEY, split VARCHAR(5) NOT NULL);

INSERT INTO #anchors (anchor_date, split) VALUES
    ('2017-06-30','train'), ('2017-07-31','train'), ('2017-08-31','train'),
    ('2017-09-30','train'), ('2017-10-31','train'), ('2017-11-30','train'),
    ('2017-12-31','train'), ('2018-01-31','train'), ('2018-02-28','train'),
    ('2018-03-31','test'),  ('2018-04-30','test'),  ('2018-05-31','test'),
    ('2018-06-30','test');
GO


/* ---------- 2. THE BASE FACT ----------
   One row per seller per order. Built once, because every
   feature below reads it and the underlying join is the most
   expensive thing in the script.

   order_status 'unavailable' is dropped: the order never
   existed commercially. 'canceled' is KEPT, because a
   cancelled order still means the seller was trading that
   day, which is what we are measuring.                       */

IF OBJECT_ID('tempdb..#so') IS NOT NULL DROP TABLE #so;

SELECT oi.seller_id,
       o.order_id,
       o.order_purchase_timestamp          AS ts,
       CAST(SUM(oi.price) AS DECIMAL(12,2)) AS revenue,
       COUNT(*)                            AS items,
       COUNT(DISTINCT oi.product_id)       AS products
INTO   #so
FROM   order_items oi
JOIN   orders o ON o.order_id = oi.order_id
WHERE  o.order_status <> 'unavailable'
GROUP  BY oi.seller_id, o.order_id, o.order_purchase_timestamp;

CREATE CLUSTERED INDEX ix_so ON #so (seller_id, ts);
GO

SELECT COUNT(*) AS seller_order_rows, COUNT(DISTINCT seller_id) AS sellers FROM #so;
-- expect roughly 100,000 rows and 3,095 sellers


/* ---------- 3. WHO IS ACTIVE AT EACH ANCHOR ----------
   The anchor day itself counts as "before". DATEADD(DAY,1,...)
   rather than CAST(ts AS DATE) so the index on #so is still
   usable — a CAST on the left of a comparison forces a scan.  */

IF OBJECT_ID('tempdb..#active') IS NOT NULL DROP TABLE #active;

SELECT a.anchor_date,
       a.split,
       s.seller_id
INTO   #active
FROM   #anchors a
JOIN   #so s
       ON s.ts >= DATEADD(DAY, -89, a.anchor_date)
      AND s.ts <  DATEADD(DAY,   1, a.anchor_date)
GROUP  BY a.anchor_date, a.split, s.seller_id;

ALTER TABLE #active ADD PRIMARY KEY (anchor_date, seller_id);
GO

SELECT anchor_date, split, COUNT(*) AS active_sellers
FROM   #active GROUP BY anchor_date, split ORDER BY anchor_date;


/* ---------- 4. ACTIVITY FEATURES ----------
   Rolling counts and revenue over four windows, plus tenure
   and recency. All strictly at or before the anchor.

   mom_ratio is the momentum feature: last 30 days against the
   average 30 days of the last 90. Below 1 means slowing down.
   NULLIF guards the divide — a seller with zero orders in 90
   days cannot be here, but the optimiser does not know that. */

IF OBJECT_ID('tempdb..#f_act') IS NOT NULL DROP TABLE #f_act;

SELECT v.anchor_date,
       v.seller_id,

       SUM(CASE WHEN s.ts >= DATEADD(DAY, -29,  v.anchor_date) THEN 1 ELSE 0 END) AS orders_30d,
       SUM(CASE WHEN s.ts >= DATEADD(DAY, -59,  v.anchor_date) THEN 1 ELSE 0 END) AS orders_60d,
       SUM(CASE WHEN s.ts >= DATEADD(DAY, -89,  v.anchor_date) THEN 1 ELSE 0 END) AS orders_90d,
       SUM(CASE WHEN s.ts >= DATEADD(DAY, -179, v.anchor_date) THEN 1 ELSE 0 END) AS orders_180d,

       CAST(SUM(CASE WHEN s.ts >= DATEADD(DAY, -29, v.anchor_date) THEN s.revenue ELSE 0 END) AS DECIMAL(12,2)) AS rev_30d,
       CAST(SUM(CASE WHEN s.ts >= DATEADD(DAY, -89, v.anchor_date) THEN s.revenue ELSE 0 END) AS DECIMAL(12,2)) AS rev_90d,
       CAST(SUM(CASE WHEN s.ts >= DATEADD(DAY,-179, v.anchor_date) THEN s.revenue ELSE 0 END) AS DECIMAL(12,2)) AS rev_180d,

       SUM(CASE WHEN s.ts >= DATEADD(DAY, -89, v.anchor_date) THEN s.items ELSE 0 END) AS items_90d,

       COUNT(DISTINCT CASE WHEN s.ts >= DATEADD(DAY, -89, v.anchor_date)
                           THEN CONVERT(CHAR(7), s.ts, 126) END)                   AS active_months_90d,
       COUNT(DISTINCT CASE WHEN s.ts >= DATEADD(DAY,-179, v.anchor_date)
                           THEN CONVERT(CHAR(7), s.ts, 126) END)                   AS active_months_180d,

       DATEDIFF(DAY, MAX(s.ts), v.anchor_date)                                     AS days_since_last,
       DATEDIFF(DAY, MIN(s.ts), v.anchor_date)                                     AS tenure_days
INTO   #f_act
FROM   #active v
JOIN   #so s
       ON s.seller_id = v.seller_id
      AND s.ts < DATEADD(DAY, 1, v.anchor_date)      -- all history, not just 180d
GROUP  BY v.anchor_date, v.seller_id;

ALTER TABLE #f_act ADD PRIMARY KEY (anchor_date, seller_id);
GO


/* ---------- 5. REVIEW AND DELIVERY FEATURES ----------
   THIS IS THE LEAKAGE TRAP.

   A review belongs to an order. The order may have been placed
   before the anchor while the review was written after it. Use
   review_creation_date, not the order's date, or the model is
   reading the future.

   Same for delivery: filter on order_delivered_customer_date,
   because an order placed on the 20th and delivered on the 5th
   of next month tells you nothing you knew at the month end.

   Both are LEFT JOINed - plenty of sellers have no delivered
   order or no review inside the window, and that absence is
   itself informative, so it must survive as NULL rather than
   dropping the seller's row.                                  */

IF OBJECT_ID('tempdb..#f_rev') IS NOT NULL DROP TABLE #f_rev;

SELECT v.anchor_date,
       v.seller_id,

       COUNT(r.review_id)                                            AS reviews_90d,
       CAST(AVG(CAST(r.review_score AS DECIMAL(4,2))) AS DECIMAL(4,2)) AS avg_score_90d,
       SUM(CASE WHEN r.review_score <= 2 THEN 1 ELSE 0 END)          AS bad_reviews_90d
INTO   #f_rev
FROM   #active v
JOIN   #so s ON s.seller_id = v.seller_id
JOIN   order_reviews r ON r.order_id = s.order_id
WHERE  r.review_creation_date >= DATEADD(DAY, -89, v.anchor_date)
  AND  r.review_creation_date <  DATEADD(DAY,   1, v.anchor_date)
GROUP  BY v.anchor_date, v.seller_id;

ALTER TABLE #f_rev ADD PRIMARY KEY (anchor_date, seller_id);
GO


IF OBJECT_ID('tempdb..#f_del') IS NOT NULL DROP TABLE #f_del;

SELECT v.anchor_date,
       v.seller_id,

       COUNT(*)                                                      AS delivered_90d,
       CAST(AVG(CAST(DATEDIFF(DAY, o.order_purchase_timestamp,
                              o.order_delivered_customer_date) AS DECIMAL(8,2)))
            AS DECIMAL(8,2))                                         AS avg_delivery_days_90d,
       SUM(CASE WHEN o.order_delivered_customer_date
                     > o.order_estimated_delivery_date THEN 1 ELSE 0 END) AS late_90d
INTO   #f_del
FROM   #active v
JOIN   #so s ON s.seller_id = v.seller_id
JOIN   orders o ON o.order_id = s.order_id
WHERE  o.order_delivered_customer_date >= DATEADD(DAY, -89, v.anchor_date)
  AND  o.order_delivered_customer_date <  DATEADD(DAY,   1, v.anchor_date)
GROUP  BY v.anchor_date, v.seller_id;

ALTER TABLE #f_del ADD PRIMARY KEY (anchor_date, seller_id);
GO


/* ---------- 6. SELLER PROFILE ----------
   seller_state is fixed and known at every anchor, so it is
   safe. The category mix is taken only from pre-anchor orders.
   ROW_NUMBER picks the single biggest category by revenue -
   the same as-of pattern as a point-in-time lookup.           */

IF OBJECT_ID('tempdb..#f_cat') IS NOT NULL DROP TABLE #f_cat;

WITH cat AS (
    SELECT v.anchor_date,
           v.seller_id,
           p.product_category_name,
           SUM(oi.price) AS rev,
           ROW_NUMBER() OVER (PARTITION BY v.anchor_date, v.seller_id
                              ORDER BY SUM(oi.price) DESC,
                                       p.product_category_name) AS rn,
           COUNT(*) OVER (PARTITION BY v.anchor_date, v.seller_id) AS n_cats
    FROM   #active v
    JOIN   #so s ON s.seller_id = v.seller_id
                AND s.ts < DATEADD(DAY, 1, v.anchor_date)
    JOIN   order_items oi ON oi.order_id = s.order_id AND oi.seller_id = s.seller_id
    JOIN   products p ON p.product_id = oi.product_id
    WHERE  p.product_category_name IS NOT NULL
    GROUP  BY v.anchor_date, v.seller_id, p.product_category_name
)
SELECT anchor_date, seller_id,
       product_category_name AS top_category,
       n_cats                AS n_categories
INTO   #f_cat
FROM   cat
WHERE  rn = 1;

ALTER TABLE #f_cat ADD PRIMARY KEY (anchor_date, seller_id);
GO


/* ---------- 7. THE TARGET ----------
   Zero orders in the 60 days after the anchor. Counted, not
   flagged, so the measurement is visible and a different
   threshold can be tried without rebuilding the panel.        */

IF OBJECT_ID('tempdb..#tgt') IS NOT NULL DROP TABLE #tgt;

SELECT v.anchor_date,
       v.seller_id,
       COUNT(s.order_id) AS orders_next_60d
INTO   #tgt
FROM   #active v
LEFT   JOIN #so s
       ON s.seller_id = v.seller_id
      AND s.ts >= DATEADD(DAY,  1, v.anchor_date)
      AND s.ts <  DATEADD(DAY, 61, v.anchor_date)
GROUP  BY v.anchor_date, v.seller_id;

ALTER TABLE #tgt ADD PRIMARY KEY (anchor_date, seller_id);
GO


/* ---------- 8. THE PANEL ---------- */

IF OBJECT_ID('seller_panel') IS NOT NULL DROP TABLE seller_panel;

SELECT v.anchor_date,
       v.split,
       v.seller_id,
       sl.seller_state,

       f.orders_30d, f.orders_60d, f.orders_90d, f.orders_180d,
       f.rev_30d,    f.rev_90d,    f.rev_180d,
       f.items_90d,
       f.active_months_90d, f.active_months_180d,
       f.days_since_last,   f.tenure_days,

       CAST(f.orders_30d / NULLIF(f.orders_90d / 3.0, 0) AS DECIMAL(8,3)) AS mom_orders,
       CAST(f.rev_30d    / NULLIF(f.rev_90d    / 3.0, 0) AS DECIMAL(8,3)) AS mom_rev,
       CAST(f.rev_90d    / NULLIF(f.orders_90d, 0)       AS DECIMAL(12,2)) AS aov_90d,

       ISNULL(r.reviews_90d, 0)     AS reviews_90d,
       r.avg_score_90d,
       ISNULL(r.bad_reviews_90d, 0) AS bad_reviews_90d,

       ISNULL(d.delivered_90d, 0)   AS delivered_90d,
       d.avg_delivery_days_90d,
       ISNULL(d.late_90d, 0)        AS late_90d,

       c.top_category,
       ISNULL(c.n_categories, 0)    AS n_categories,

       t.orders_next_60d,
       CASE WHEN t.orders_next_60d = 0 THEN 1 ELSE 0 END AS target
INTO   seller_panel
FROM   #active v
JOIN   #f_act  f  ON f.anchor_date  = v.anchor_date AND f.seller_id  = v.seller_id
JOIN   #tgt    t  ON t.anchor_date  = v.anchor_date AND t.seller_id  = v.seller_id
JOIN   sellers sl ON sl.seller_id   = v.seller_id
LEFT   JOIN #f_rev r ON r.anchor_date = v.anchor_date AND r.seller_id = v.seller_id
LEFT   JOIN #f_del d ON d.anchor_date = v.anchor_date AND d.seller_id = v.seller_id
LEFT   JOIN #f_cat c ON c.anchor_date = v.anchor_date AND c.seller_id = v.seller_id;

ALTER TABLE seller_panel ADD CONSTRAINT PK_seller_panel
      PRIMARY KEY (anchor_date, seller_id);
GO


/* ---------- 9. CHECK THE PANEL BEFORE TRUSTING IT ---------- */

-- 9a. Base rate per anchor. A target rate that swings wildly
--     between anchors means the anchors are not comparable.
SELECT anchor_date, split,
       COUNT(*)                                  AS sellers,
       SUM(target)                               AS went_quiet,
       CAST(100.0 * SUM(target) / COUNT(*) AS DECIMAL(5,2)) AS pct
FROM   seller_panel
GROUP  BY anchor_date, split
ORDER  BY anchor_date;

-- 9b. Train / test shape.
SELECT split, COUNT(*) AS rows_, COUNT(DISTINCT seller_id) AS sellers,
       SUM(target) AS positives
FROM   seller_panel GROUP BY split;

-- 9c. No feature may be NULL where it should not be. days_since_last
--     must be 0-89 by construction: anything outside that means the
--     active window and the feature window disagree.
SELECT MIN(days_since_last) AS min_recency,
       MAX(days_since_last) AS max_recency,
       SUM(CASE WHEN orders_90d = 0 THEN 1 ELSE 0 END) AS impossible_rows
FROM   seller_panel;

-- 9d. The sanity check that the whole thing rests on: a seller who
--     already looks dormant at the anchor should go quiet far more
--     often than a busy one. If these two columns are flat, the
--     features carry no signal and nothing downstream will fix it.
SELECT CASE WHEN orders_90d = 1 THEN '1'
            WHEN orders_90d <= 3 THEN '2-3'
            WHEN orders_90d <= 9 THEN '4-9'
            WHEN orders_90d <= 29 THEN '10-29'
            ELSE '30+' END                        AS orders_90d_band,
       COUNT(*)                                   AS sellers,
       CAST(100.0 * SUM(target) / COUNT(*) AS DECIMAL(5,2)) AS pct_went_quiet
FROM   seller_panel
GROUP  BY CASE WHEN orders_90d = 1 THEN '1'
               WHEN orders_90d <= 3 THEN '2-3'
               WHEN orders_90d <= 9 THEN '4-9'
               WHEN orders_90d <= 29 THEN '10-29'
               ELSE '30+' END
ORDER  BY MIN(orders_90d);
