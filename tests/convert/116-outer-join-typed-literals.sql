--@ test: TIMESTAMP and INTERVAL literals in filters on the optional table
--@ rules: default
SELECT e.emp_id, o.order_id
FROM employees e, orders o
WHERE e.emp_id = o.sales_rep_id(+)
  AND o.created_at(+) >= TIMESTAMP '2025-01-01 00:00:00'
  AND o.ship_by(+) < o.created_at(+) + INTERVAL '7' DAY
--@ expect
SELECT e.emp_id, o.order_id
FROM employees e LEFT JOIN orders o ON e.emp_id = o.sales_rep_id AND o.created_at >= TIMESTAMP '2025-01-01 00:00:00' AND o.ship_by < o.created_at + INTERVAL '7' DAY
--@ notes
(+) outer joins → LEFT JOIN ... ON: 1.
Converted: e, o: 1 LEFT JOIN
