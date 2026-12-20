/* ============================================================
   OLIST — TYPE RECONCILIATION
   ------------------------------------------------------------
   The database is half-converted: child tables hold CHAR(32)
   ids, parent tables hold NVARCHAR(50). Five of the seven
   foreign keys cannot be created until both sides agree.

   Target: every id column CHAR(32) NOT NULL, and
   product_category_name VARCHAR(50) on both sides.

   Only 7 columns move. The children are already correct.

   Keys and indexes have to come off before a column can be
   altered and go back on afterwards, so the order below is
   not optional:

     drop FKs -> drop indexes -> drop PKs -> ALTER
              -> add PKs -> add FKs -> create indexes

   Run section by section.
   ============================================================ */


/* ---------- 0. PRE-FLIGHT ----------
   Converting NVARCHAR to CHAR truncates anything longer than
   32 characters and mangles anything non-ASCII. Check before
   altering, not after.                                        */

SELECT 'customers.customer_id' AS col, MAX(LEN(customer_id)) AS max_len, MIN(LEN(customer_id)) AS min_len FROM customers
UNION ALL SELECT 'orders.order_id',    MAX(LEN(order_id)),    MIN(LEN(order_id))    FROM orders
UNION ALL SELECT 'orders.customer_id', MAX(LEN(customer_id)), MIN(LEN(customer_id)) FROM orders
UNION ALL SELECT 'order_items.order_id', MAX(LEN(order_id)),  MIN(LEN(order_id))    FROM order_items
UNION ALL SELECT 'products.product_id',  MAX(LEN(product_id)), MIN(LEN(product_id)) FROM products
UNION ALL SELECT 'sellers.seller_id',    MAX(LEN(seller_id)),  MIN(LEN(seller_id))  FROM sellers;
-- every row must read 32 / 32. If anything differs, STOP.

SELECT COUNT(*) AS non_ascii_categories
FROM   products
WHERE  product_category_name COLLATE Latin1_General_BIN
       <> CAST(product_category_name AS VARCHAR(50)) COLLATE Latin1_General_BIN;
-- must be 0

SELECT COUNT(*) AS orders_with_null_customer FROM orders WHERE customer_id IS NULL;
-- must be 0, because it becomes NOT NULL below


/* ---------- 1. DROP EVERY FOREIGN KEY ----------
   Generated rather than hand-listed, so it cannot miss one.
   PRINT first, read what it is about to do, then EXEC.        */

DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql = @sql
     + 'ALTER TABLE ' + QUOTENAME(OBJECT_NAME(parent_object_id))
     + ' DROP CONSTRAINT ' + QUOTENAME(name) + ';' + CHAR(13) + CHAR(10)
FROM   sys.foreign_keys;

PRINT @sql;
EXEC sp_executesql @sql;
GO


/* ---------- 2. DROP EVERY NON-CLUSTERED INDEX ----------
   Same pattern. The PRINT output is the authoritative list of
   what you had — keep it, and compare against section 8.      */

DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql = @sql
     + 'DROP INDEX ' + QUOTENAME(i.name)
     + ' ON ' + QUOTENAME(OBJECT_NAME(i.object_id)) + ';' + CHAR(13) + CHAR(10)
FROM   sys.indexes i
WHERE  i.type = 2                    -- non-clustered
  AND  i.is_primary_key = 0
  AND  i.is_unique_constraint = 0
  AND  OBJECT_SCHEMA_NAME(i.object_id) = 'dbo';

PRINT @sql;
EXEC sp_executesql @sql;
GO


/* ---------- 3. DROP THE FIVE PRIMARY KEYS IN THE WAY ----------
   PK_order_payments and PK_order_reviews stay: their columns
   are already CHAR(32). PK_category_translation and PK_geo_zip
   are untouched.                                               */

ALTER TABLE customers      DROP CONSTRAINT PK_customers;
ALTER TABLE orders         DROP CONSTRAINT PK_orders;
ALTER TABLE products       DROP CONSTRAINT PK_products;
ALTER TABLE sellers        DROP CONSTRAINT PK_sellers;
ALTER TABLE order_items    DROP CONSTRAINT PK_order_items;
GO


/* ---------- 4. THE SEVEN COLUMNS ---------- */

ALTER TABLE customers   ALTER COLUMN customer_id           CHAR(32)    NOT NULL;
ALTER TABLE orders      ALTER COLUMN order_id              CHAR(32)    NOT NULL;
ALTER TABLE orders      ALTER COLUMN customer_id           CHAR(32)    NOT NULL;
ALTER TABLE order_items ALTER COLUMN order_id              CHAR(32)    NOT NULL;
ALTER TABLE products    ALTER COLUMN product_id            CHAR(32)    NOT NULL;
ALTER TABLE sellers     ALTER COLUMN seller_id             CHAR(32)    NOT NULL;
ALTER TABLE products    ALTER COLUMN product_category_name VARCHAR(50)     NULL;
GO


/* ---------- 5. THE 610 PRODUCTS WITH NO CATEGORY ----------
   They are empty strings, not NULL. An empty string is not a
   value in category_translation, so FK_products_category
   would fail. NULL is allowed by a foreign key; '' is not.    */

UPDATE products
SET    product_category_name = NULLIF(product_category_name, '');
-- expect 610 rows
GO


/* ---------- 6. PUT THE PRIMARY KEYS BACK ---------- */

ALTER TABLE customers   ADD CONSTRAINT PK_customers   PRIMARY KEY (customer_id);
ALTER TABLE orders      ADD CONSTRAINT PK_orders      PRIMARY KEY (order_id);
ALTER TABLE products    ADD CONSTRAINT PK_products    PRIMARY KEY (product_id);
ALTER TABLE sellers     ADD CONSTRAINT PK_sellers     PRIMARY KEY (seller_id);
ALTER TABLE order_items ADD CONSTRAINT PK_order_items PRIMARY KEY (order_id, order_item_id);
GO


/* ---------- 7. ALL SEVEN FOREIGN KEYS ----------
   Every one of these was tested against the raw CSVs with zero
   orphan rows, so none should fail now that the types agree.  */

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


/* ---------- 8. REBUILD THE INDEXES ----------
   Compare this against the list section 2 printed. If a name
   you had is missing here, say so.

   No index on order_items(order_id), order_payments(order_id)
   or order_reviews(review_id): each is already the leading
   column of that table's primary key, so a second index on it
   would be dead weight.                                        */

CREATE INDEX ix_orders_customer ON orders (customer_id);

CREATE INDEX ix_orders_purchase ON orders (order_purchase_timestamp)
       INCLUDE (order_status);

CREATE INDEX ix_items_product   ON order_items (product_id)
       INCLUDE (order_id, price);

CREATE INDEX ix_items_seller    ON order_items (seller_id)
       INCLUDE (order_id, product_id, price, freight_value);

CREATE INDEX ix_reviews_order   ON order_reviews (order_id)
       INCLUDE (review_score);

CREATE INDEX ix_products_cat    ON products (product_category_name);
GO


/* ---------- 9. VERIFY ---------- */

SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE
FROM   INFORMATION_SCHEMA.COLUMNS
WHERE  COLUMN_NAME IN ('product_id','seller_id','order_id','customer_id',
                       'review_id','product_category_name')
ORDER  BY COLUMN_NAME, TABLE_NAME;
-- every id column: char 32 NO. both product_category_name: varchar 50.

SELECT fk.name AS foreign_key,
       OBJECT_NAME(fk.parent_object_id)     AS child_table,
       OBJECT_NAME(fk.referenced_object_id) AS parent_table,
       fk.is_not_trusted
FROM   sys.foreign_keys fk
ORDER  BY child_table, foreign_key;
-- expect 7 rows, is_not_trusted = 0 on every one

SELECT t.name AS table_name, kc.name AS pk_name
FROM   sys.tables t
LEFT   JOIN sys.key_constraints kc
       ON kc.parent_object_id = t.object_id AND kc.type = 'PK'
ORDER  BY t.name;
-- a PK on all nine except geolocation
