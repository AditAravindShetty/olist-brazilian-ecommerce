/* ============================================================================
   10_seller_pareto.sql
   ----------------------------------------------------------------------------
   Object : v_seller_pareto
   Grain  : one row per seller (3,095 rows)
   Source : v_sales_flat
   Used by: Power BI table 'Seller Pareto' — imported with NO relationship

   Why this is SQL and not DAX
   ---------------------------
   The equivalent DAX measure re-ranks all 3,095 sellers for every point it
   draws — roughly nine million row evaluations per render. The ranking never
   changes, so a window function computes it once.

   Why no relationship in the model
   --------------------------------
   This view answers "how concentrated is the marketplace", which is a fact
   about the whole business, not about the current slicer selection. Relating
   it would make it re-rank on every click — slowly, and wrongly.
   Consequence: it does not respond to the date or region slicers. Say so in
   the visual's subtitle ("All sellers, full period") or it looks broken.

   Note on the tiebreak
   --------------------
   Both ORDER BY clauses carry ", seller_id". Without it, two sellers on
   identical revenue rank arbitrarily and the numbers move between runs.
   ========================================================================== */

IF OBJECT_ID('v_seller_pareto') IS NOT NULL
    DROP VIEW v_seller_pareto;
GO

CREATE VIEW v_seller_pareto AS
WITH s AS (
    SELECT seller_id,
           CAST(SUM(price) AS DECIMAL(14,2)) AS revenue,
           COUNT(DISTINCT order_id)          AS orders
    FROM   v_sales_flat
    GROUP  BY seller_id
),
r AS (
    SELECT seller_id,
           revenue,
           orders,
           ROW_NUMBER() OVER (ORDER BY revenue DESC, seller_id)   AS seller_rank,
           SUM(revenue) OVER (ORDER BY revenue DESC, seller_id
                              ROWS UNBOUNDED PRECEDING)           AS cum_revenue,
           SUM(revenue) OVER ()                                   AS total_revenue
    FROM   s
)
SELECT seller_id,
       seller_rank,
       revenue,
       orders,
       CAST(cum_revenue / total_revenue AS DECIMAL(9,6))          AS cum_revenue_pct
FROM   r;
GO


/* ---------------------------------------------------------------------------
   VERIFY — all three must match or the Power BI KPIs will disagree with SQL
   ------------------------------------------------------------------------ */

SELECT COUNT(*) AS sellers
FROM   v_seller_pareto;                                   -- expect 3,095

SELECT MIN(seller_rank) AS sellers_for_50pct
FROM   v_seller_pareto
WHERE  cum_revenue_pct >= 0.50;                           -- expect 130

SELECT MIN(seller_rank) AS sellers_for_80pct
FROM   v_seller_pareto
WHERE  cum_revenue_pct >= 0.80;                           -- expect 544

/* Top 10, as a sanity check on the ordering */
SELECT TOP 10 seller_rank, seller_id, revenue, orders, cum_revenue_pct
FROM   v_seller_pareto
ORDER  BY seller_rank;
GO
