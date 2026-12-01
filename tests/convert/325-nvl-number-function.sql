--@ test: NVL of a number function with text is marked; number with number converts
--@ rules: default
SELECT NVL(LENGTH(c.nickname), 'none') mixed,
       NVL(COUNT(o.order_id), 'no orders') mixed_too,
       NVL(LENGTH(c.nickname), 0) fine,
       NVL(ROUND(SUM(oi.unit_price), 2), 0) fine_too
FROM customers c, orders o, order_items oi
GROUP BY c.nickname
--@ expect
SELECT NVL(LENGTH(c.nickname), 'none') /* TODO PG: NVL kept: COALESCE needs one type on both sides, e.g. COALESCE(CAST(LENGTH(c.nickname) AS VARCHAR(40)), 'none') or a number for 'none' */ mixed,
       NVL(COUNT(o.order_id), 'no orders') /* TODO PG: NVL kept: COALESCE needs one type on both sides, e.g. COALESCE(CAST(COUNT(o.order_id) AS VARCHAR(40)), 'no orders') or a number for 'no orders' */ mixed_too,
       COALESCE(LENGTH(c.nickname), 0) fine,
       COALESCE(ROUND(SUM(oi.unit_price), 2), 0) fine_too
FROM customers c, orders o, order_items oi
GROUP BY c.nickname
--@ notes
NVL → COALESCE: 2.
TODO PG NVL with two types: 2 marked. NVL converts one side to the other's type; COALESCE needs both the same, on Oracle too. Left as NVL.
