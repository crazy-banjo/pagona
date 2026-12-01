--@ test: PostgreSQL: array literals and subscripts keep their brackets tight
--@ dialect: postgresql
select c.customer_id, c.tags[1] first_tag, c.grid[1][2] cell, (array['a','b'])[2] second from customers c where c.tags @> array['priority', 'vip']
--@ expect
SELECT
    c.customer_id,
    c.tags[1] first_tag,
    c.grid[1][2] cell,
    (array['a', 'b'])[2] second
FROM customers c
WHERE c.tags @> array['priority', 'vip']
--@ notes
left alone: 0
