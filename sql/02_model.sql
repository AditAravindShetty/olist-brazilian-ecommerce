/* ============================================================
   OLIST — DATA MODEL
   ============================================================
   Run 01_category_translation.sql first.

   The Import Flat File wizard creates tables but cannot set
   types, nullability, keys or constraints — and it guessed three
   things wrong that matter. This fixes all of it.

   Sections run in order. Section 0 is read-only.
   ============================================================ */


/* ---------- 0. WHAT THE WIZARD ACTUALLY CREATED  (read-only) ---------- */

SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE,
       CHARACTER_MAXIMUM_LENGTH AS maxlen, NUMERIC_PRECISION AS prec, IS_NULLABLE
FROM   INFORMATION_SCHEMA.COLUMNS
ORDER  BY TABLE_NAME, ORDINAL_POSITION;

/* Three things to look for:
     - zip_code_prefix as INT        -> section 3 (24% have a leading zero)
     - date columns as VARCHAR       -> section 4
     - review_comment_message short  -> section 4 (needs 208 chars)
   Skip any ALTER below that the wizard already got right.        */


/* ---------- 1. BLANKS TO NULL ----------
   The wizard loads empty CSV fields as empty strings, not NULL.
   Nothing in section 4 converts until these are real NULLs.      */

UPDATE orders SET order_approved_at             = NULLIF(order_approved_at,'');
UPDATE orders SET order_delivered_carrier_date  = NULLIF(order_delivered_carrier_date,'');
UPDATE orders SET order_delivered_customer_date = NULLIF(order_delivered_customer_date,'');

UPDATE order_reviews SET review_comment_title   = NULLIF(review_comment_title,'');
UPDATE order_reviews SET review_comment_message = NULLIF(review_comment_message,'');

UPDATE products SET product_category_name      = NULLIF(product_category_name,'');
UPDATE products SET product_name_lenght        = NULLIF(product_name_lenght,'');
UPDATE products SET product_description_lenght = NULLIF(product_description_lenght,'');
UPDATE products SET product_photos_qty         = NULLIF(product_photos_qty,'');
UPDATE products SET product_weight_g           = NULLIF(product_weight_g,'');
UPDATE products SET product_length_cm          = NULLIF(product_length_cm,'');
UPDATE products SET product_height_cm          = NULLIF(product_height_cm,'');
UPDATE products SET product_width_cm           = NULLIF(product_width_cm,'');
GO

/* Expected blank counts:
     order_approved_at                160      review_comment_title   87,656
     order_delivered_carrier_date   1,783      review_comment_message 58,247
     order_delivered_customer_date  2,965      product_category_name     610
     product dimensions                 2      the three *_lenght cols   610
   Skip any UPDATE whose column the wizard already typed as a date
   or a number — it will error on NULLIF against a non-string.     */


/* ---------- 2. RELOAD GEOLOCATION ----------
   The wizard nulled 1,336 rows: every row with a POSITIVE latitude.
   The first one does not appear until row 387,565, so its type
   inference sampled the start of the file, saw only southern-
   hemisphere negatives, and nulled everything north of the equator
   later on. Those rows are Amapá (659) and Roraima (646) — the two
   Brazilian states above the equator. Real data, silently lost.

   BULK INSERT skips inference entirely, so it cannot happen.
   Adjust the file path. BULK INSERT reads from the SQL Server
   machine's filesystem, not yours.                               */

IF OBJECT_ID('geolocation') IS NOT NULL DROP TABLE geolocation;

CREATE TABLE geolocation (
    geolocation_zip_code_prefix VARCHAR(5)   NOT NULL,
    geolocation_lat             FLOAT        NOT NULL,
    geolocation_lng             FLOAT        NOT NULL,
    geolocation_city            NVARCHAR(50) NOT NULL,
    geolocation_state           CHAR(2)      NOT NULL
);

BULK INSERT geolocation
FROM 'C:\your\path\olist_geolocation_dataset.csv'
WITH (FORMAT          = 'CSV',      -- handles the mixed quoting
      FIRSTROW        = 2,
      FIELDTERMINATOR = ',',
      ROWTERMINATOR   = '0x0a',     -- the file is LF, not CRLF
      CODEPAGE        = '65001',    -- UTF-8: 73,442 accented city names
      TABLOCK);
GO

SELECT COUNT(*) AS rows_,
       SUM(CASE WHEN geolocation_lat > 0 THEN 1 ELSE 0 END) AS northern_hemisphere
FROM   geolocation;
-- expect 1,000,163 and 1,336.  If northern_hemisphere is 0, it happened again.

/* 42 coordinates are wrong in the source itself — not an import
   problem. They land in Portugal, Argentina, Texas, the Canaries,
   and one at longitude +121 which is China. 21 zip prefixes.      */

DELETE FROM geolocation
WHERE  geolocation_lat NOT BETWEEN -33.75 AND 5.27
   OR  geolocation_lng NOT BETWEEN -73.99 AND -34.79;
-- expect 42 rows affected
GO


/* ---------- 3. ZIP CODE PREFIXES ----------
   Brazilian CEP prefixes are 5-digit strings and about a quarter
   begin with a zero: geolocation 24.6%, customers 24.1%,
   sellers 33.2%. As INT, 01037 silently becomes 1037.

   All three columns must be the same type or every join needs a
   cast. VARCHAR(5) is what the data actually is.

   Skip whichever the wizard already made a string.                */

ALTER TABLE customers ALTER COLUMN customer_zip_code_prefix VARCHAR(5);
UPDATE customers SET customer_zip_code_prefix = RIGHT('00000' + customer_zip_code_prefix, 5);

ALTER TABLE sellers ALTER COLUMN seller_zip_code_prefix VARCHAR(5);
UPDATE sellers SET seller_zip_code_prefix = RIGHT('00000' + seller_zip_code_prefix, 5);
GO

SELECT 'customers' AS t, SUM(CASE WHEN LEFT(customer_zip_code_prefix,1)='0' THEN 1 ELSE 0 END) AS leading_zero FROM customers
UNION ALL SELECT 'sellers',  SUM(CASE WHEN LEFT(seller_zip_code_prefix,1)='0' THEN 1 ELSE 0 END) FROM sellers
UNION ALL SELECT 'geolocation', SUM(CASE WHEN LEFT(geolocation_zip_code_prefix,1)='0' THEN 1 ELSE 0 END) FROM geolocation;
-- expect 23,995 / 1,027 / 245,733 (geolocation slightly lower after the 42 deletes)


/* ---------- 4. COLUMN TYPES ----------
   Every id in this dataset is exactly 32 characters.              */

ALTER TABLE customers ALTER COLUMN customer_id        CHAR(32)    NOT NULL;
ALTER TABLE customers ALTER COLUMN customer_unique_id CHAR(32)    NOT NULL;
ALTER TABLE customers ALTER COLUMN customer_city      VARCHAR(50) NOT NULL;
ALTER TABLE customers ALTER COLUMN customer_state     CHAR(2)     NOT NULL;
GO

ALTER TABLE orders ALTER COLUMN order_id                      CHAR(32)     NOT NULL;
ALTER TABLE orders ALTER COLUMN customer_id                   CHAR(32)     NOT NULL;
ALTER TABLE orders ALTER COLUMN order_status                  VARCHAR(15)  NOT NULL;
ALTER TABLE orders ALTER COLUMN order_purchase_timestamp      DATETIME2(0) NOT NULL;
ALTER TABLE orders ALTER COLUMN order_approved_at             DATETIME2(0) NULL;
ALTER TABLE orders ALTER COLUMN order_delivered_carrier_date  DATETIME2(0) NULL;
ALTER TABLE orders ALTER COLUMN order_delivered_customer_date DATETIME2(0) NULL;
ALTER TABLE orders ALTER COLUMN order_estimated_delivery_date DATETIME2(0) NOT NULL;
GO

ALTER TABLE order_items ALTER COLUMN order_id            CHAR(32)      NOT NULL;
ALTER TABLE order_items ALTER COLUMN order_item_id       SMALLINT      NOT NULL;
ALTER TABLE order_items ALTER COLUMN product_id          CHAR(32)      NOT NULL;
ALTER TABLE order_items ALTER COLUMN seller_id           CHAR(32)      NOT NULL;
ALTER TABLE order_items ALTER COLUMN shipping_limit_date DATETIME2(0)  NOT NULL;
ALTER TABLE order_items ALTER COLUMN price               DECIMAL(10,2) NOT NULL;
ALTER TABLE order_items ALTER COLUMN freight_value       DECIMAL(10,2) NOT NULL;
GO

ALTER TABLE order_payments ALTER COLUMN order_id             CHAR(32)      NOT NULL;
ALTER TABLE order_payments ALTER COLUMN payment_sequential   SMALLINT      NOT NULL;
ALTER TABLE order_payments ALTER COLUMN payment_type         VARCHAR(15)   NOT NULL;
ALTER TABLE order_payments ALTER COLUMN payment_installments SMALLINT      NOT NULL;
ALTER TABLE order_payments ALTER COLUMN payment_value        DECIMAL(10,2) NOT NULL;
GO

ALTER TABLE order_reviews ALTER COLUMN review_id               CHAR(32)      NOT NULL;
ALTER TABLE order_reviews ALTER COLUMN order_id                CHAR(32)      NOT NULL;
ALTER TABLE order_reviews ALTER COLUMN review_score            TINYINT       NOT NULL;
ALTER TABLE order_reviews ALTER COLUMN review_comment_title    NVARCHAR(50)  NULL;
ALTER TABLE order_reviews ALTER COLUMN review_comment_message  NVARCHAR(500) NULL;
ALTER TABLE order_reviews ALTER COLUMN review_creation_date    DATETIME2(0)  NOT NULL;
ALTER TABLE order_reviews ALTER COLUMN review_answer_timestamp DATETIME2(0)  NOT NULL;
GO

ALTER TABLE products ALTER COLUMN product_id                 CHAR(32)    NOT NULL;
ALTER TABLE products ALTER COLUMN product_category_name      VARCHAR(50) NULL;
ALTER TABLE products ALTER COLUMN product_name_lenght        SMALLINT    NULL;
ALTER TABLE products ALTER COLUMN product_description_lenght INT         NULL;
ALTER TABLE products ALTER COLUMN product_photos_qty         SMALLINT    NULL;
ALTER TABLE products ALTER COLUMN product_weight_g           INT         NULL;
ALTER TABLE products ALTER COLUMN product_length_cm          SMALLINT    NULL;
ALTER TABLE products ALTER COLUMN product_height_cm          SMALLINT    NULL;
ALTER TABLE products ALTER COLUMN product_width_cm           SMALLINT    NULL;
GO

ALTER TABLE sellers ALTER COLUMN seller_id    CHAR(32)    NOT NULL;
ALTER TABLE sellers ALTER COLUMN seller_city  VARCHAR(50) NOT NULL;
ALTER TABLE sellers ALTER COLUMN seller_state CHAR(2)     NOT NULL;
GO

ALTER TABLE customers   ALTER COLUMN customer_zip_code_prefix VARCHAR(5) NOT NULL;
ALTER TABLE sellers     ALTER COLUMN seller_zip_code_prefix   VARCHAR(5) NOT NULL;
GO


/* ---------- 5. PRIMARY KEYS ----------
   One primary key per table. Three of them span two columns,
   because no single column identifies a row:

     order_items     order_id repeats (98,666 of 112,650 rows) and
                     order_item_id is a line number, 1 to 21
     order_payments  payment_sequential is a line number too
     order_reviews   814 duplicate review_ids AND 551 duplicate
                     order_ids — neither works alone             */

ALTER TABLE customers      ADD CONSTRAINT PK_customers      PRIMARY KEY (customer_id);
ALTER TABLE orders         ADD CONSTRAINT PK_orders         PRIMARY KEY (order_id);
ALTER TABLE order_items    ADD CONSTRAINT PK_order_items    PRIMARY KEY (order_id, order_item_id);
ALTER TABLE order_payments ADD CONSTRAINT PK_order_payments PRIMARY KEY (order_id, payment_sequential);
ALTER TABLE order_reviews  ADD CONSTRAINT PK_order_reviews  PRIMARY KEY (review_id, order_id);
ALTER TABLE products       ADD CONSTRAINT PK_products       PRIMARY KEY (product_id);
ALTER TABLE sellers        ADD CONSTRAINT PK_sellers        PRIMARY KEY (seller_id);
GO

/* geolocation gets none. 1,000,163 rows, 19,015 zip prefixes, and
   280,009 rows duplicate even on (zip, lat, lng). There is no
   candidate key in it. Section 7 reduces it to something joinable. */


/* ---------- 6. FOREIGN KEYS ----------
   All seven tested against the raw CSVs with zero orphan rows.
   The products one holds because 01_category_translation.sql
   added the two missing categories, and the other 610 are NULL
   after section 1 — a foreign key permits NULLs.                 */

ALTER TABLE orders ADD CONSTRAINT FK_orders_customers
      FOREIGN KEY (customer_id) REFERENCES customers(customer_id);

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


/* ---------- 7. GEOLOCATION, REDUCED TO ONE ROW PER PREFIX ---------- */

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

/* ~19,015 rows. Join customers and sellers to THIS, never to the
   raw table — joining raw multiplies every customer row by however
   many coordinate points share their prefix, roughly 50x.         */


/* ---------- 8. INDEXES FOR THE ANALYSIS ---------- */

CREATE INDEX ix_orders_customer  ON orders (customer_id);
CREATE INDEX ix_orders_purchase  ON orders (order_purchase_timestamp)
       INCLUDE (order_status, order_delivered_customer_date, order_estimated_delivery_date);
CREATE INDEX ix_items_seller     ON order_items (seller_id)
       INCLUDE (order_id, product_id, price, freight_value);
CREATE INDEX ix_items_product    ON order_items (product_id);
CREATE INDEX ix_reviews_order    ON order_reviews (order_id) INCLUDE (review_score);
CREATE INDEX ix_customers_unique ON customers (customer_unique_id);
GO

/* ix_items_seller matters most — the seller panel groups 112,650
   rows by seller_id, repeatedly.                                  */


/* ---------- 9. VERIFY ---------- */

SELECT 'customers' AS t, COUNT(*) AS rows_,   99441 AS expected FROM customers
UNION ALL SELECT 'orders',             COUNT(*),   99441 FROM orders
UNION ALL SELECT 'order_items',        COUNT(*),  112650 FROM order_items
UNION ALL SELECT 'order_payments',     COUNT(*),  103886 FROM order_payments
UNION ALL SELECT 'order_reviews',      COUNT(*),   99224 FROM order_reviews
UNION ALL SELECT 'products',           COUNT(*),   32951 FROM products
UNION ALL SELECT 'sellers',            COUNT(*),    3095 FROM sellers
UNION ALL SELECT 'geolocation',        COUNT(*), 1000121 FROM geolocation
UNION ALL SELECT 'geo_zip',            COUNT(*),   19015 FROM geo_zip
UNION ALL SELECT 'category_translation',COUNT(*),     73 FROM category_translation;

/* geolocation is 1,000,121 — the original million less the 42
   out-of-country coordinates. geo_zip may be a few below 19,015
   if a prefix had nothing but bad points.                        */

SELECT fk.name AS foreign_key,
       OBJECT_NAME(fk.parent_object_id)     AS child_table,
       OBJECT_NAME(fk.referenced_object_id) AS parent_table,
       fk.is_not_trusted
FROM   sys.foreign_keys fk ORDER BY child_table;

/* is_not_trusted = 0 everywhere means SQL Server checked the data
   against each constraint rather than taking it on trust.        */

SELECT t.name AS table_name, i.name AS index_name, i.type_desc, i.is_primary_key
FROM   sys.indexes i JOIN sys.tables t ON t.object_id = i.object_id
WHERE  i.type > 0 ORDER BY t.name, i.is_primary_key DESC;
