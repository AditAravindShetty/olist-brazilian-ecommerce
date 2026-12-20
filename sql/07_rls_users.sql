/* ============================================================
   RLS — EMPLOYEE ROSTER AND ACCESS SCOPE
   ------------------------------------------------------------
   Every tier is GENERATED FROM v_dim_customer, not hardcoded.
   That is deliberate: an earlier version listed 4,303 cities
   as literal INSERTs, built from a separate pass over the raw
   CSVs, and it disagreed with the database by one city —
   because that pass deduplicated customers in file order while
   the view deduplicates by lowest customer_id.

   Generating from the view makes the roster correct by
   construction. It cannot drift, and if the data changes you
   re-run this instead of regenerating a 523 KB script.

   NULL means "everything at this level". That one convention
   is what lets a single table serve all four tiers with no
   branching in the DAX.

   The BI developer (Adit) is deliberately absent. Workspace
   admins bypass RLS, which is how you keep full access without
   writing a rule that grants it.

   PREREQUISITE: 04b_city_cleanse.sql, then 06_views.sql.
   ============================================================ */

IF OBJECT_ID('sec_user_scope') IS NOT NULL DROP TABLE sec_user_scope;

CREATE TABLE sec_user_scope (
    scope_id    INT IDENTITY(1,1) PRIMARY KEY,
    user_email  VARCHAR(200)  NOT NULL,
    full_name   NVARCHAR(100) NOT NULL,
    job_title   NVARCHAR(150) NOT NULL,
    scope_level VARCHAR(10)   NOT NULL,
    zone        VARCHAR(20)   NULL,
    state       CHAR(2)       NULL,
    city        VARCHAR(100)  NULL,
    -- a city grant without a state is the duplicate-city-name bug.
    -- Block it here so a bad row cannot be inserted at all.
    CONSTRAINT CK_city_needs_state CHECK (city IS NULL OR state IS NOT NULL)
);
CREATE INDEX ix_sec_user ON sec_user_scope (user_email);
GO


/* ---------- name pools ----------
   Display name keeps its accents; the email address does not.  */

IF OBJECT_ID('tempdb..##fn') IS NOT NULL DROP TABLE ##fn;
IF OBJECT_ID('tempdb..##ln') IS NOT NULL DROP TABLE ##ln;

SELECT * INTO ##fn FROM (VALUES
        (1,N'Ana','ana'),
        (2,N'João','joao'),
        (3,N'Maria','maria'),
        (4,N'Pedro','pedro'),
        (5,N'Lucas','lucas'),
        (6,N'Juliana','juliana'),
        (7,N'Carlos','carlos'),
        (8,N'Fernanda','fernanda'),
        (9,N'Rafael','rafael'),
        (10,N'Beatriz','beatriz'),
        (11,N'Gabriel','gabriel'),
        (12,N'Camila','camila'),
        (13,N'Bruno','bruno'),
        (14,N'Larissa','larissa'),
        (15,N'Thiago','thiago'),
        (16,N'Mariana','mariana'),
        (17,N'Felipe','felipe'),
        (18,N'Patrícia','patricia'),
        (19,N'Rodrigo','rodrigo'),
        (20,N'Amanda','amanda'),
        (21,N'Diego','diego'),
        (22,N'Letícia','leticia'),
        (23,N'Marcelo','marcelo'),
        (24,N'Vanessa','vanessa'),
        (25,N'André','andre'),
        (26,N'Aline','aline'),
        (27,N'Gustavo','gustavo'),
        (28,N'Priscila','priscila'),
        (29,N'Leonardo','leonardo'),
        (30,N'Carolina','carolina'),
        (31,N'Eduardo','eduardo'),
        (32,N'Natália','natalia'),
        (33,N'Ricardo','ricardo'),
        (34,N'Renata','renata'),
        (35,N'Fábio','fabio'),
        (36,N'Débora','debora'),
        (37,N'Vinícius','vinicius'),
        (38,N'Tatiane','tatiane'),
        (39,N'Alexandre','alexandre'),
        (40,N'Sabrina','sabrina'),
        (41,N'Daniel','daniel'),
        (42,N'Michele','michele'),
        (43,N'Henrique','henrique'),
        (44,N'Jéssica','jessica'),
        (45,N'Caio','caio'),
        (46,N'Bianca','bianca'),
        (47,N'Murilo','murilo'),
        (48,N'Luana','luana'),
        (49,N'Otávio','otavio'),
        (50,N'Simone','simone'),
        (51,N'Matheus','matheus'),
        (52,N'Adriana','adriana'),
        (53,N'Igor','igor'),
        (54,N'Cristiane','cristiane'),
        (55,N'Rogério','rogerio'),
        (56,N'Elaine','elaine'),
        (57,N'Wagner','wagner'),
        (58,N'Viviane','viviane'),
        (59,N'Márcio','marcio'),
        (60,N'Rafaela','rafaela'),
        (61,N'Leandro','leandro'),
        (62,N'Daniele','daniele'),
        (63,N'Sérgio','sergio'),
        (64,N'Kelly','kelly'),
        (65,N'Paulo','paulo'),
        (66,N'Isabela','isabela'),
        (67,N'Antônio','antonio'),
        (68,N'Luciana','luciana'),
        (69,N'Fernando','fernando'),
        (70,N'Mônica','monica'),
        (71,N'Roberto','roberto'),
        (72,N'Sandra','sandra')
    ) v(id, nm, nm_ascii);

SELECT * INTO ##ln FROM (VALUES
        (1,N'Silva','silva'),
        (2,N'Santos','santos'),
        (3,N'Oliveira','oliveira'),
        (4,N'Souza','souza'),
        (5,N'Lima','lima'),
        (6,N'Pereira','pereira'),
        (7,N'Costa','costa'),
        (8,N'Ferreira','ferreira'),
        (9,N'Rodrigues','rodrigues'),
        (10,N'Almeida','almeida'),
        (11,N'Nascimento','nascimento'),
        (12,N'Carvalho','carvalho'),
        (13,N'Araújo','araujo'),
        (14,N'Ribeiro','ribeiro'),
        (15,N'Gomes','gomes'),
        (16,N'Martins','martins'),
        (17,N'Rocha','rocha'),
        (18,N'Barbosa','barbosa'),
        (19,N'Alves','alves'),
        (20,N'Monteiro','monteiro'),
        (21,N'Cardoso','cardoso'),
        (22,N'Dias','dias'),
        (23,N'Teixeira','teixeira'),
        (24,N'Moreira','moreira'),
        (25,N'Correia','correia'),
        (26,N'Mendes','mendes'),
        (27,N'Freitas','freitas'),
        (28,N'Cavalcanti','cavalcanti'),
        (29,N'Ramos','ramos'),
        (30,N'Pinto','pinto'),
        (31,N'Azevedo','azevedo'),
        (32,N'Barros','barros'),
        (33,N'Campos','campos'),
        (34,N'Duarte','duarte'),
        (35,N'Fonseca','fonseca'),
        (36,N'Vieira','vieira'),
        (37,N'Moraes','moraes'),
        (38,N'Castro','castro'),
        (39,N'Nunes','nunes'),
        (40,N'Reis','reis'),
        (41,N'Macedo','macedo'),
        (42,N'Tavares','tavares'),
        (43,N'Borges','borges'),
        (44,N'Farias','farias'),
        (45,N'Antunes','antunes'),
        (46,N'Vasconcelos','vasconcelos'),
        (47,N'Siqueira','siqueira'),
        (48,N'Brito','brito'),
        (49,N'Guimarães','guimaraes'),
        (50,N'Peixoto','peixoto'),
        (51,N'Medeiros','medeiros'),
        (52,N'Sampaio','sampaio'),
        (53,N'Andrade','andrade'),
        (54,N'Bezerra','bezerra'),
        (55,N'Coelho','coelho'),
        (56,N'Xavier','xavier'),
        (57,N'Pacheco','pacheco'),
        (58,N'Rezende','rezende'),
        (59,N'Lacerda','lacerda'),
        (60,N'Magalhães','magalhaes'),
        (61,N'Bastos','bastos'),
        (62,N'Prado','prado'),
        (63,N'Camargo','camargo'),
        (64,N'Figueiredo','figueiredo'),
        (65,N'Novaes','novaes'),
        (66,N'Quadros','quadros'),
        (67,N'Salgado','salgado'),
        (68,N'Drummond','drummond')
    ) v(id, nm, nm_ascii);
GO


/* ---------- every tier, straight out of the view ----------
   One scan builds all four. ROW_NUMBER gives each person a
   slot; the two multipliers are coprime with the pool sizes so
   first and last names cycle out of step instead of repeating
   in lockstep.                                                 */

WITH scopes AS (
    SELECT 'NATIONAL' AS lvl, CAST(NULL AS VARCHAR(20)) AS zone,
           CAST(NULL AS CHAR(2)) AS state, CAST(NULL AS VARCHAR(100)) AS city,
           CAST('National Head' AS NVARCHAR(150)) AS title
    UNION ALL
    SELECT 'ZONE', customer_region, NULL, NULL,
           CAST('Zonal Head - ' + customer_region AS NVARCHAR(150))
    FROM   (SELECT DISTINCT customer_region FROM v_dim_customer) z
    UNION ALL
    SELECT 'STATE', NULL, customer_state, NULL,
           CAST('Regional Head - ' + customer_state AS NVARCHAR(150))
    FROM   (SELECT DISTINCT customer_state FROM v_dim_customer) s
    UNION ALL
    SELECT 'CITY', NULL, customer_state, customer_city,
           CAST('City In-charge - ' + customer_city + ' (' + customer_state + ')'
                AS NVARCHAR(150))
    FROM   (SELECT DISTINCT customer_state, customer_city FROM v_dim_customer) c
),
slotted AS (
    SELECT *, ROW_NUMBER() OVER (
                 ORDER BY CASE lvl WHEN 'NATIONAL' THEN 1 WHEN 'ZONE' THEN 2
                                   WHEN 'STATE' THEN 3 ELSE 4 END,
                          zone, state, city) AS rn
    FROM   scopes
),
named AS (
    SELECT s.*, f.nm AS fn, f.nm_ascii AS fa, l.nm AS ln, l.nm_ascii AS la
    FROM   slotted s
    JOIN   ##fn f ON f.id = (s.rn * 7)  % (SELECT COUNT(*) FROM ##fn) + 1
    JOIN   ##ln l ON l.id = (s.rn * 13) % (SELECT COUNT(*) FROM ##ln) + 1
),
deduped AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY fa, la ORDER BY rn) AS dup
    FROM   named
)
INSERT INTO sec_user_scope (user_email, full_name, job_title, scope_level, zone, state, city)
SELECT fa + '.' + la
         + CASE WHEN dup = 1 THEN '' ELSE CAST(dup - 1 AS VARCHAR(6)) END
         + '@olist.com',
       fn + N' ' + ln,
       title, lvl, zone, state, city
FROM   deduped;
GO

DROP TABLE ##fn;
DROP TABLE ##ln;
GO


/* ---------- verify ---------- */

SELECT scope_level, COUNT(*) AS people
FROM   sec_user_scope GROUP BY scope_level
ORDER  BY CASE scope_level WHEN 'NATIONAL' THEN 1 WHEN 'ZONE' THEN 2
                           WHEN 'STATE' THEN 3 ELSE 4 END;
-- NATIONAL 1 | ZONE 5 | STATE 27 | CITY = however many cities v_dim_customer holds

SELECT COUNT(*) AS duplicate_emails FROM (
    SELECT user_email FROM sec_user_scope
    GROUP BY user_email HAVING COUNT(*) > 1) d;                      -- 0

SELECT COUNT(*) AS city_rows_missing_state
FROM   sec_user_scope WHERE scope_level = 'CITY' AND state IS NULL;  -- 0

/* THE decisive one: every city in the data has exactly one in-charge. */
SELECT COUNT(*) AS cities_without_an_owner
FROM  (SELECT DISTINCT customer_state, customer_city FROM v_dim_customer) g
LEFT   JOIN sec_user_scope s
       ON s.scope_level = 'CITY'
      AND s.state = g.customer_state AND s.city = g.customer_city
WHERE  s.scope_id IS NULL;                                           -- 0

/* And no in-charge owns a city that does not exist. */
SELECT COUNT(*) AS owners_without_a_city
FROM   sec_user_scope s
LEFT   JOIN (SELECT DISTINCT customer_state, customer_city FROM v_dim_customer) g
       ON g.customer_state = s.state AND g.customer_city = s.city
WHERE  s.scope_level = 'CITY' AND g.customer_city IS NULL;           -- 0

SELECT TOP 10 user_email, full_name, job_title, scope_level, zone, state, city
FROM   sec_user_scope ORDER BY scope_id;
