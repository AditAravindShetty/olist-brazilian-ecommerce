/* ============================================================
   OLIST — REPAIR
   ------------------------------------------------------------
   Picks up from a partial run of 02_model.sql. Fixes:
     - geolocation empty (BULK INSERT path had quotes in it)
     - 3 composite primary keys missing
     - 6 foreign keys missing
     - zip prefixes still INT, losing the leading zero

   DECISION: the id columns stay NVARCHAR(50) rather than
   CHAR(32). Changing them now means dropping every primary key,
   foreign key and index first and rebuilding them. They are
   consistent across all tables, so the foreign keys work, and
   the waste is a few MB. Not worth the churn.

   Run section by section and check the output of each.
   ============================================================ */


/* ---------- 1. GEOLOCATION ----------
   BEFORE RUNNING: copy the CSV to C:\temp\

   BULK INSERT runs as the SQL Server service account, which
   normally cannot read C:\Users\<someone>\... — and a file in
   OneDrive may be a cloud placeholder rather than a real local
   file. C:\temp\ avoids both.

   Single quotes around the path. No double quotes inside them.  */

TRUNCATE TABLE geolocation;

BULK INSERT geolocation
FROM 'C:\temp\olist_geolocation_dataset.csv'
WITH (FORMAT          = 'CSV',
      FIRSTROW        = 2,
      FIELDTERMINATOR = ',',
      ROWTERMINATOR   = '0x0a',
      CODEPAGE        = '65001',
      TABLOCK);
GO

SELECT COUNT(*) AS rows_,
       SUM(CASE WHEN geolocation_lat > 0 THEN 1 ELSE 0 END) AS northern_hemisphere
FROM   geolocation;
-- expect 1,000,163 and 1,336

/* Remove the 42 coordinates that are wrong in the source itself:
   Portugal, Argentina, Texas, the Canaries, and one at longitude
   +121 which is in China.                                        */

DELETE FROM geolocation
WHERE  geolocation_lat NOT BETWEEN -33.75 AND 5.27
   OR  geolocation_lng NOT BETWEEN -73.99 AND -34.79;
-- expect 42 rows
GO


/* ---------- 2. ZIP PREFIXES TO VARCHAR(5) ----------
   24% of Brazilian CEP prefixes start with a zero. As INT,
   01037 has silently become 1037.

   geolocation already loaded as VARCHAR(5) in section 1, since
   that table was recreated. These two are still INT.            */

ALTER TABLE customers ALTER COLUMN customer_zip_code_prefix VARCHAR(5) NULL;
UPDATE customers SET customer_zip_code_prefix = RIGHT('00000' + customer_zip_code_prefix, 5);
ALTER TABLE customers ALTER COLUMN customer_zip_code_prefix VARCHAR(5) NOT NULL;

ALTER TABLE sellers ALTER COLUMN seller_zip_code_prefix VARCHAR(5) NULL;
UPDATE sellers SET seller_zip_code_prefix = RIGHT('00000' + seller_zip_code_prefix, 5);
ALTER TABLE sellers ALTER COLUMN seller_zip_code_prefix VARCHAR(5) NOT NULL;
GO

SELECT 'customers'   AS t, COUNT(*) AS with_leading_zero FROM customers   WHERE LEFT(customer_zip_code_prefix,1)   = '0'
UNION ALL SELECT 'sellers',     COUNT(*) FROM sellers     WHERE LEFT(seller_zip_code_prefix,1)      = '0'
UNION ALL SELECT 'geolocation', COUNT(*) FROM geolocation WHERE LEFT(geolocation_zip_code_prefix,1) = '0';
-- expect roughly 23,995 / 1,027 / 245,700


/* ---------- 3. DROP THE INDEXES THAT BLOCK THE NEXT STEP ----------
   A primary key needs NOT NULL columns, and ALTER COLUMN fails
   while an index references the column — including as an
   INCLUDE column. That is the 'Msg 5074 ... is dependent on
   column' error. Drop, alter, rebuild.                          */

DROP INDEX ix_items_seller  ON order_items;
DROP INDEX ix_reviews_order ON order_reviews;
GO


/* ---------- 4. NOT NULL ON THE FUTURE KEY COLUMNS ----------
   The wizard made everything nullable. None of these actually
   contain NULLs, so this succeeds.                              */

ALTER TABLE order_items    ALTER COLUMN order_id           NVARCHAR(50) NOT NULL;
ALTER TABLE order_items    ALTER COLUMN order_item_id      TINYINT      NOT NULL;
ALTER TABLE order_items    ALTER COLUMN product_id         NVARCHAR(50) NOT NULL;
ALTER TABLE order_items    ALTER COLUMN seller_id          NVARCHAR(50) NOT NULL;

ALTER TABLE order_payments ALTER COLUMN order_id           NVARCHAR(50) NOT NULL;
ALTER TABLE order_payments ALTER COLUMN payment_sequential INT          NOT NULL;

ALTER TABLE order_reviews  ALTER COLUMN review_id          NVARCHAR(50) NOT NULL;
ALTER TABLE order_reviews  ALTER COLUMN order_id           NVARCHAR(50) NOT NULL;

ALTER TABLE orders         ALTER COLUMN customer_id        NVARCHAR(50) NOT NULL;
GO


/* ---------- 5. THE THREE COMPOSITE PRIMARY KEYS ----------
   No single column identifies a row in any of these:

     order_items     order_id repeats across 112,650 rows, and
                     order_item_id is just a line number, 1 to 21
     order_payments  payment_sequential is a line number too
     order_reviews   814 duplicate review_ids AND 551 duplicate
                     order_ids — neither one works alone         */

ALTER TABLE order_items
      ADD CONSTRAINT PK_order_items    PRIMARY KEY (order_id, order_item_id);

ALTER TABLE order_payments
      ADD CONSTRAINT PK_order_payments PRIMARY KEY (order_id, payment_sequential);

ALTER TABLE order_reviews
      ADD CONSTRAINT PK_order_reviews  PRIMARY KEY (review_id, order_id);
GO


/* ---------- 6. THE SIX MISSING FOREIGN KEYS ----------
   FK_orders_customers already exists. All seven were tested
   against the raw CSVs with zero orphans.                       */

ALTER TABLE order_items ADD CONSTRAINT FK_items_orders
      FOREIGN KEY (order_id) REFERENCES orders(order_id);

ALTER TABLE order_items ADD CONSTRAINT FK_items_products
      FOREIGN KEY (product_id) REFERENCES products(product_id);

ALTER TABLE order_items ADD CONSTRAINT FK_items_sellers
      FOREIGN KEY (seller_id) REFERENCES sellers(seller_id);

ALTER TABLE order_payments ADD CONSTRAINT FK_payments_orders
      FOREIGN KEY (order_id) REFERENCES orders(order_id);

ALTER TABLE order_reviews ADD CONSTRAINT FK_reviews_orders
      FOREIGN KEY (order_id) REFERENCES orders(order_id);

ALTER TABLE products ADD CONSTRAINT FK_products_category
      FOREIGN KEY (product_category_name)
      REFERENCES category_translation(product_category_name);
GO

/* If FK_products_category fails, the 610 products with no
   category are still empty strings rather than NULL:

     UPDATE products SET product_category_name = NULLIF(product_category_name,'');
*/


/* ---------- 7. REBUILD THE DROPPED INDEXES ---------- */

CREATE INDEX ix_items_seller  ON order_items (seller_id)
       INCLUDE (order_id, product_id, price, freight_value);
CREATE INDEX ix_reviews_order ON order_reviews (order_id) INCLUDE (review_score);
GO


/* ---------- 8. REBUILD geo_zip ----------
   It currently has 0 rows because it was built from the empty
   geolocation table.                                            */

IF OBJECT_ID('geo_zip') IS NOT NULL DROP TABLE geo_zip;

SELECT geolocation_zip_code_prefix AS zip_prefix,
       AVG(geolocation_lat)        AS lat,
       AVG(geolocation_lng)        AS lng,
       MIN(geolocation_state)      AS state,
       COUNT(*)                    AS points
INTO   geo_zip
FROM   geolocation
GROUP  BY geolocation_zip_code_prefix;

ALTER TABLE geo_zip ALTER COLUMN zip_prefix VARCHAR(5) NOT NULL;
ALTER TABLE geo_zip ADD CONSTRAINT PK_geo_zip PRIMARY KEY (zip_prefix);
GO

/* Join customers and sellers to geo_zip, never to geolocation
   itself — the raw table averages ~50 coordinate points per
   prefix and would multiply every row.                          */


/* ---------- 9. VERIFY ---------- */

SELECT 'customers' AS t, COUNT(*) AS rows_,   99441 AS expected FROM customers
UNION ALL SELECT 'orders',              COUNT(*),   99441 FROM orders
UNION ALL SELECT 'order_items',         COUNT(*),  112650 FROM order_items
UNION ALL SELECT 'order_payments',      COUNT(*),  103886 FROM order_payments
UNION ALL SELECT 'order_reviews',       COUNT(*),   99224 FROM order_reviews
UNION ALL SELECT 'products',            COUNT(*),   32951 FROM products
UNION ALL SELECT 'sellers',             COUNT(*),    3095 FROM sellers
UNION ALL SELECT 'geolocation',         COUNT(*), 1000121 FROM geolocation
UNION ALL SELECT 'geo_zip',             COUNT(*),   19015 FROM geo_zip
UNION ALL SELECT 'category_translation',COUNT(*),      73 FROM category_translation;

SELECT t.name AS table_name, kc.name AS pk_name
FROM   sys.tables t
LEFT   JOIN sys.key_constraints kc
       ON kc.parent_object_id = t.object_id AND kc.type = 'PK'
ORDER  BY t.name;
-- expect a PK on everything except geolocation

SELECT fk.name AS foreign_key,
       OBJECT_NAME(fk.parent_object_id)     AS child_table,
       OBJECT_NAME(fk.referenced_object_id) AS parent_table,
       fk.is_not_trusted
FROM   sys.foreign_keys fk ORDER BY child_table;
-- expect 7 rows, is_not_trusted = 0 on all of them
