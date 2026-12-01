--@ test: a report: a comment on every column, a heading comment on its own line, an UPDATE SET list
--@ dialect: oracle
select o.order_no, -- Order number
       o.order_date, -- Order date
       -- the customer
       c.customer_name, -- Name
       c.phone, -- Phone
       nvl(o.total, 0) total, /* the amount */
       case when o.paid = 'Y' then 'Paid' else 'Open' end paid_text -- Payment
  from orders o, customers c
 where c.customer_id = o.customer_id;
update orders set status = 'S', -- shipped
       shipped_on = sysdate -- today
 where order_no = 1
--@ expect
SELECT
    o.order_no, -- Order number
    o.order_date, -- Order date
    -- the customer
    c.customer_name, -- Name
    c.phone, -- Phone
    nvl(o.total, 0) total, /* the amount */
    CASE
        WHEN o.paid = 'Y' THEN 'Paid'
        ELSE 'Open'
    END paid_text -- Payment
FROM orders o,
    customers c
WHERE c.customer_id = o.customer_id;

UPDATE orders
SET status = 'S', -- shipped
    shipped_on = sysdate -- today
WHERE order_no = 1
