/* ============================================================
   CITY NAME CLEANSE
   ------------------------------------------------------------
   The same city appears under two spellings in the same state:
   stray apostrophes, double spaces, and a few rows where the
   state code was typed into the city field ('sao paulo - sp').

   Left alone these break any city-level grouping, and they
   break city-level row-level security silently -- the city
   head simply never sees the misspelled rows.

   Canonical spelling = the one used by the most rows, with the
   apostrophe form winning a tie because it is correct
   Portuguese. In every case here the majority spelling and the
   correct spelling agree.

   Run AFTER 04_types.sql and BEFORE 06_views.sql.
   ============================================================ */

/* ---------- before ---------- */
SELECT 'customers' AS t, COUNT(*) AS distinct_city_pairs
FROM  (SELECT DISTINCT customer_state, customer_city FROM customers) x
UNION ALL SELECT 'sellers', COUNT(*)
FROM  (SELECT DISTINCT seller_state, seller_city FROM sellers) y;
-- expect 4,310 and 636
GO

/* ---------- customers ---------- */
UPDATE customers SET customer_city = 'arraial d''ajuda'
 WHERE customer_state = 'BA' AND customer_city = 'arraial d ajuda';   -- 1 row(s)
UPDATE customers SET customer_city = 'dias d''avila'
 WHERE customer_state = 'BA' AND customer_city = 'dias d avila';   -- 1 row(s)
UPDATE customers SET customer_city = 'brasilia'
 WHERE customer_state = 'DF' AND customer_city = 'brasilia df';   -- 1 row(s)
UPDATE customers SET customer_city = 'andira'
 WHERE customer_state = 'PR' AND customer_city = 'andira-pr';   -- 1 row(s)
UPDATE customers SET customer_city = 'sao jose dos pinhais'
 WHERE customer_state = 'PR' AND customer_city = 'sao  jose dos pinhais';   -- 1 row(s)
UPDATE customers SET customer_city = 'angra dos reis'
 WHERE customer_state = 'RJ' AND customer_city = 'angra dos reis rj';   -- 1 row(s)
UPDATE customers SET customer_city = 'ji-parana'
 WHERE customer_state = 'RO' AND customer_city = 'ji parana';   -- 1 row(s)
UPDATE customers SET customer_city = 'lages'
 WHERE customer_state = 'SC' AND customer_city = 'lages - sc';   -- 1 row(s)
UPDATE customers SET customer_city = 'embu-guacu'
 WHERE customer_state = 'SP' AND customer_city = 'embu guacu';   -- 1 row(s)
UPDATE customers SET customer_city = 'estrela d''oeste'
 WHERE customer_state = 'SP' AND customer_city = 'estrela d oeste';   -- 1 row(s)
UPDATE customers SET customer_city = 'ferraz de vasconcelos'
 WHERE customer_state = 'SP' AND customer_city = 'ferraz de  vasconcelos';   -- 1 row(s)
UPDATE customers SET customer_city = 'mogi mirim'
 WHERE customer_state = 'SP' AND customer_city = 'mogi-mirim';   -- 2 row(s)
UPDATE customers SET customer_city = 'mogi-guacu'
 WHERE customer_state = 'SP' AND customer_city = 'mogi guacu';   -- 8 row(s)
UPDATE customers SET customer_city = 'palmeira d''oeste'
 WHERE customer_state = 'SP' AND customer_city = 'palmeira d oeste';   -- 1 row(s)
UPDATE customers SET customer_city = 'santa barbara d''oeste'
 WHERE customer_state = 'SP' AND customer_city = 'santa barbara d oeste';   -- 6 row(s)
UPDATE customers SET customer_city = 'sao paulo'
 WHERE customer_state = 'SP' AND customer_city = 'sao  paulo';   -- 1 row(s)
UPDATE customers SET customer_city = 'sao paulo'
 WHERE customer_state = 'SP' AND customer_city = 'sao paulo - sp';   -- 3 row(s)
UPDATE customers SET customer_city = 'sao paulo'
 WHERE customer_state = 'SP' AND customer_city = 'sao paulo sp';   -- 1 row(s)
GO

/* ---------- sellers ---------- */
UPDATE sellers SET seller_city = 'arraial d''ajuda'
 WHERE seller_state = 'BA' AND seller_city = 'arraial d ajuda';
UPDATE sellers SET seller_city = 'dias d''avila'
 WHERE seller_state = 'BA' AND seller_city = 'dias d avila';
UPDATE sellers SET seller_city = 'brasilia'
 WHERE seller_state = 'DF' AND seller_city = 'brasilia df';
UPDATE sellers SET seller_city = 'andira'
 WHERE seller_state = 'PR' AND seller_city = 'andira-pr';
UPDATE sellers SET seller_city = 'sao jose dos pinhais'
 WHERE seller_state = 'PR' AND seller_city = 'sao  jose dos pinhais';
UPDATE sellers SET seller_city = 'angra dos reis'
 WHERE seller_state = 'RJ' AND seller_city = 'angra dos reis rj';
UPDATE sellers SET seller_city = 'ji-parana'
 WHERE seller_state = 'RO' AND seller_city = 'ji parana';
UPDATE sellers SET seller_city = 'lages'
 WHERE seller_state = 'SC' AND seller_city = 'lages - sc';
UPDATE sellers SET seller_city = 'embu-guacu'
 WHERE seller_state = 'SP' AND seller_city = 'embu guacu';
UPDATE sellers SET seller_city = 'estrela d''oeste'
 WHERE seller_state = 'SP' AND seller_city = 'estrela d oeste';
UPDATE sellers SET seller_city = 'ferraz de vasconcelos'
 WHERE seller_state = 'SP' AND seller_city = 'ferraz de  vasconcelos';
UPDATE sellers SET seller_city = 'mogi mirim'
 WHERE seller_state = 'SP' AND seller_city = 'mogi-mirim';
UPDATE sellers SET seller_city = 'mogi-guacu'
 WHERE seller_state = 'SP' AND seller_city = 'mogi guacu';
UPDATE sellers SET seller_city = 'palmeira d''oeste'
 WHERE seller_state = 'SP' AND seller_city = 'palmeira d oeste';
UPDATE sellers SET seller_city = 'santa barbara d''oeste'
 WHERE seller_state = 'SP' AND seller_city = 'santa barbara d oeste';
UPDATE sellers SET seller_city = 'sao paulo'
 WHERE seller_state = 'SP' AND seller_city = 'sao  paulo';
UPDATE sellers SET seller_city = 'sao paulo'
 WHERE seller_state = 'SP' AND seller_city = 'sao paulo - sp';
UPDATE sellers SET seller_city = 'sao paulo'
 WHERE seller_state = 'SP' AND seller_city = 'sao paulo sp';
GO

/* ---------- after ---------- */
SELECT 'customers' AS t, COUNT(*) AS distinct_city_pairs
FROM  (SELECT DISTINCT customer_state, customer_city FROM customers) x
UNION ALL SELECT 'sellers', COUNT(*)
FROM  (SELECT DISTINCT seller_state, seller_city FROM sellers) y;
-- expect 4,303 and 631

/* No spelling should collide with another after normalising. Must be 0. */
SELECT COUNT(*) AS remaining_collisions FROM (
    SELECT state, n FROM (
        SELECT customer_state AS state, customer_city AS city,
               LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(customer_city,'''',' '),'-',' '),'  ',' '))) AS n
        FROM customers
        UNION
        SELECT seller_state, seller_city,
               LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(seller_city,'''',' '),'-',' '),'  ',' ')))
        FROM sellers) a
    GROUP BY state, n HAVING COUNT(DISTINCT city) > 1) b;

/* Customers and sellers must now spell shared cities identically. Must be 0. */
SELECT COUNT(*) AS spelling_mismatches
FROM (SELECT DISTINCT seller_state s, seller_city c FROM sellers) se
WHERE NOT EXISTS (SELECT 1 FROM customers
                  WHERE customer_state = se.s AND customer_city = se.c)
  AND EXISTS (SELECT 1 FROM customers WHERE customer_state = se.s
              AND REPLACE(REPLACE(customer_city,'''',' '),'-',' ')
                = REPLACE(REPLACE(se.c,'''',' '),'-',' '));
