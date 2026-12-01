--@ test: a recursive WITH is marked; a plain WITH isn't
--@ rules: default
WITH chain (emp_id, manager_id, depth) AS (
    SELECT e.emp_id, e.manager_id, 1 FROM employees e WHERE e.manager_id IS NULL
    UNION ALL
    SELECT e.emp_id, e.manager_id, c.depth + 1 FROM employees e, chain c WHERE e.manager_id = c.emp_id
)
SELECT emp_id, depth FROM chain;

WITH totals AS (SELECT o.customer_id, SUM(o.total) total FROM orders o GROUP BY o.customer_id),
     big AS (SELECT t.customer_id FROM totals t WHERE t.total > 1000)
SELECT customer_id FROM big;
--@ expect
WITH /* TODO PG: WITH RECURSIVE */ chain (emp_id, manager_id, depth) AS (
    SELECT e.emp_id, e.manager_id, 1 FROM employees e WHERE e.manager_id IS NULL
    UNION ALL
    SELECT e.emp_id, e.manager_id, c.depth + 1 FROM employees e, chain c WHERE e.manager_id = c.emp_id
)
SELECT emp_id, depth FROM chain;

WITH totals AS (SELECT o.customer_id, SUM(o.total) total FROM orders o GROUP BY o.customer_id),
     big AS (SELECT t.customer_id FROM totals t WHERE t.total > 1000)
SELECT customer_id FROM big;
--@ notes
TODO PG recursive WITH: 1 marked. A WITH query that reads from itself: PostgreSQL needs WITH RECURSIVE, a word Oracle 19c doesn't take.
