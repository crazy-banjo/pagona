--@ test: ROWNUM over a subquery with ORDER BY (top-N) is marked, not converted
--@ rules: default
SELECT * FROM (SELECT p.product_id, p.list_price FROM products p ORDER BY p.list_price DESC) WHERE ROWNUM <= 10;

SELECT * FROM (SELECT p.product_id, p.list_price FROM products p) WHERE ROWNUM <= 10;
--@ expect
SELECT * FROM (SELECT p.product_id, p.list_price FROM products p ORDER BY p.list_price DESC) sub1 WHERE ROWNUM /* TODO PG: ROWNUM: the rows come from a subquery with ORDER BY: Oracle numbers them in that order, PostgreSQL doesn't promise to keep it (put the ORDER BY on this query, then FETCH FIRST); PG has no ROWNUM: ROW_NUMBER() OVER (...) or FETCH FIRST */ <= 10;

SELECT * FROM (SELECT p.product_id, p.list_price FROM products p) sub1 FETCH FIRST 10 ROWS ONLY;
--@ notes
WHERE ROWNUM <= n → FETCH FIRST n ROWS ONLY: 1. Only where it means the same: no ORDER BY, GROUP BY, DISTINCT or aggregate in that query (Oracle applies ROWNUM before those).
Names for subqueries in FROM: 2. PostgreSQL before 16 requires one.
TODO PG ROWNUM that can't convert: 1 marked. ROWNUM in a query with ORDER BY, GROUP BY or DISTINCT, or outside a WHERE limit: PG has no ROWNUM.
