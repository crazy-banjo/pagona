--@ test: leading commas: a comment stays on its column's line, the comma starts the next
--@ dialect: oracle
--@ options: leadingcommas
select 'H' line_type, -- Line type
       c.customer_id, -- Customer number
       null, -- Filler
       c.last_name -- Last name
  from customers c, -- the customer list
       orders o -- their orders
 where o.customer_id = c.customer_id -- joined
--@ expect
SELECT
    'H' line_type -- Line type
    , c.customer_id -- Customer number
    , NULL -- Filler
    , c.last_name -- Last name
FROM customers c -- the customer list
    , orders o -- their orders
WHERE o.customer_id = c.customer_id -- joined
