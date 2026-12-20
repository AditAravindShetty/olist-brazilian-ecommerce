/* ============================================================
   RLS — EMPLOYEE HIERARCHY
   ------------------------------------------------------------
   Replaces the flat scope table. Each employee now has an
   employee_id and a manager_id, so the roster is an org tree:

       National Head
         └─ Zonal Head          x5    (one per region)
              └─ Regional Head  x27   (one per state)
                   └─ City In-charge  (one per city)

   WHY THE TREE IS BETTER THAN THE FLAT VERSION

   The flat table matched three columns (zone/state/city) in
   DAX with no relationship, because a hierarchy with NULLs and
   a composite city key cannot be expressed as a Power BI
   relationship.

   With a tree, every sale is OWNED by exactly one city
   in-charge. That is a single integer key, so it IS a real
   relationship. Everyone above the owner sees the row by
   sitting above them in the tree - PATHCONTAINS does the work.

   It also survives reorganisation: moving a state to another
   zone is one UPDATE to manager_id, not a rewrite of grants.

   PREREQUISITE: 04b_city_cleanse.sql, then 06_views.sql.
   ============================================================ */

IF OBJECT_ID('v_sales_flat') IS NOT NULL DROP VIEW v_sales_flat;   -- depends on this table
IF OBJECT_ID('sec_user_scope') IS NOT NULL DROP TABLE sec_user_scope;

CREATE TABLE sec_user_scope (
    employee_id INT IDENTITY(1,1) PRIMARY KEY,
    user_email  VARCHAR(200)  NOT NULL UNIQUE,
    full_name   NVARCHAR(100) NOT NULL,
    job_title   NVARCHAR(150) NOT NULL,
    scope_level VARCHAR(10)   NOT NULL,
    manager_id  INT           NULL,     -- NULL only for the National Head
    zone        VARCHAR(20)   NULL,
    state       CHAR(2)       NULL,
    city        VARCHAR(100)  NULL,
    CONSTRAINT CK_city_needs_state CHECK (city IS NULL OR state IS NOT NULL)
);
GO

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


/* ---------- tiers, inserted top-down so employee_id ranks ----------
   Four separate INSERTs, in order. IDENTITY then assigns 1 to the
   National Head, 2-6 to the zones, 7-33 to the states, 34+ to the
   cities. A single INSERT would not guarantee that order.          */

-- tier 1
INSERT INTO sec_user_scope (user_email, full_name, job_title, scope_level, zone, state, city)
SELECT 'national.head@olist.com', N'Mariana Macedo', 'National Head', 'NATIONAL', NULL, NULL, NULL;

-- tier 2
WITH z AS (SELECT DISTINCT customer_region AS zone FROM v_dim_customer),
     n AS (SELECT z.zone, ROW_NUMBER() OVER (ORDER BY z.zone) AS rn FROM z)
INSERT INTO sec_user_scope (user_email, full_name, job_title, scope_level, zone, state, city)
SELECT f.nm_ascii + '.' + l.nm_ascii + '.z' + CAST(n.rn AS VARCHAR(4)) + '@olist.com',
       f.nm + N' ' + l.nm, 'Zonal Head - ' + n.zone, 'ZONE', n.zone, NULL, NULL
FROM   n
JOIN   ##fn f ON f.id = (n.rn * 7)  % (SELECT COUNT(*) FROM ##fn) + 1
JOIN   ##ln l ON l.id = (n.rn * 13) % (SELECT COUNT(*) FROM ##ln) + 1;

-- tier 3
WITH s AS (SELECT DISTINCT customer_state AS st FROM v_dim_customer),
     n AS (SELECT s.st, ROW_NUMBER() OVER (ORDER BY s.st) AS rn FROM s)
INSERT INTO sec_user_scope (user_email, full_name, job_title, scope_level, zone, state, city)
SELECT f.nm_ascii + '.' + l.nm_ascii + '.' + LOWER(n.st) + '@olist.com',
       f.nm + N' ' + l.nm, 'Regional Head - ' + n.st, 'STATE', NULL, n.st, NULL
FROM   n
JOIN   ##fn f ON f.id = ((n.rn + 5) * 7)  % (SELECT COUNT(*) FROM ##fn) + 1
JOIN   ##ln l ON l.id = ((n.rn + 5) * 13) % (SELECT COUNT(*) FROM ##ln) + 1;

-- tier 4
WITH c AS (SELECT DISTINCT customer_state AS st, customer_city AS ct FROM v_dim_customer),
     n AS (SELECT c.st, c.ct, ROW_NUMBER() OVER (ORDER BY c.st, c.ct) AS rn FROM c),
     d AS (SELECT n.*, f.nm, f.nm_ascii AS fa, l.nm AS lnm, l.nm_ascii AS la,
                  ROW_NUMBER() OVER (PARTITION BY f.nm_ascii, l.nm_ascii
                                     ORDER BY n.rn) AS dup
           FROM   n
           JOIN   ##fn f ON f.id = ((n.rn + 32) * 7)  % (SELECT COUNT(*) FROM ##fn) + 1
           JOIN   ##ln l ON l.id = ((n.rn + 32) * 13) % (SELECT COUNT(*) FROM ##ln) + 1)
INSERT INTO sec_user_scope (user_email, full_name, job_title, scope_level, zone, state, city)
SELECT fa + '.' + la + CAST(dup AS VARCHAR(6)) + '@olist.com',
       nm + N' ' + lnm,
       'City In-charge - ' + ct + ' (' + st + ')', 'CITY', NULL, st, ct
FROM   d;
GO

DROP TABLE ##fn;  DROP TABLE ##ln;
GO


/* ---------- wire up the reporting lines ---------- */

-- zonal heads -> national head
UPDATE sec_user_scope
SET    manager_id = (SELECT employee_id FROM sec_user_scope WHERE scope_level = 'NATIONAL')
WHERE  scope_level = 'ZONE';

-- regional heads -> the zonal head of their state's region
UPDATE s
SET    manager_id = z.employee_id
FROM   sec_user_scope s
JOIN   (SELECT DISTINCT customer_state, customer_region FROM v_dim_customer) m
       ON m.customer_state = s.state
JOIN   sec_user_scope z ON z.scope_level = 'ZONE' AND z.zone = m.customer_region
WHERE  s.scope_level = 'STATE';

-- city in-charges -> the regional head of their state
UPDATE c
SET    manager_id = st.employee_id
FROM   sec_user_scope c
JOIN   sec_user_scope st ON st.scope_level = 'STATE' AND st.state = c.state
WHERE  c.scope_level = 'CITY';
GO


/* ---------- verify the tree ---------- */

SELECT scope_level, COUNT(*) AS people,
       SUM(CASE WHEN manager_id IS NULL THEN 1 ELSE 0 END) AS no_manager
FROM   sec_user_scope GROUP BY scope_level
ORDER  BY CASE scope_level WHEN 'NATIONAL' THEN 1 WHEN 'ZONE' THEN 2
                           WHEN 'STATE' THEN 3 ELSE 4 END;
-- exactly ONE row may have no_manager = 1, and it must be NATIONAL

SELECT COUNT(*) AS orphans
FROM   sec_user_scope c
LEFT   JOIN sec_user_scope m ON m.employee_id = c.manager_id
WHERE  c.scope_level <> 'NATIONAL' AND m.employee_id IS NULL;     -- 0

SELECT COUNT(*) AS self_managed
FROM   sec_user_scope WHERE employee_id = manager_id;             -- 0

/* Walk the tree. Every city in-charge must be exactly 4 levels deep. */
WITH tree AS (
    SELECT employee_id, manager_id, scope_level, 1 AS depth
    FROM   sec_user_scope WHERE manager_id IS NULL
    UNION ALL
    SELECT s.employee_id, s.manager_id, s.scope_level, t.depth + 1
    FROM   sec_user_scope s JOIN tree t ON t.employee_id = s.manager_id)
SELECT scope_level, MIN(depth) AS min_depth, MAX(depth) AS max_depth, COUNT(*) AS people
FROM   tree GROUP BY scope_level
ORDER  BY MIN(depth)
OPTION (MAXRECURSION 0);
-- NATIONAL 1 | ZONE 2 | STATE 3 | CITY 4, and the total must equal the roster

SELECT TOP 8 employee_id, manager_id, scope_level, job_title, full_name, user_email
FROM   sec_user_scope ORDER BY employee_id;
