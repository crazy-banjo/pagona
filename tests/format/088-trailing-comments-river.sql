--@ test: river style: comments stay on their columns' lines
--@ dialect: oracle
--@ options: river
select 'H' line_type, -- Line type
       c.customer_id, -- Customer number
       null, -- Filler
       c.last_name -- Last name
  from customers c, -- the customer list
       orders o -- their orders
 where o.customer_id = c.customer_id -- joined
--@ expect
SELECT 'H' line_type, -- Line type
       c.customer_id, -- Customer number
       NULL, -- Filler
       c.last_name -- Last name
  FROM customers c, -- the customer list
       orders o -- their orders
 WHERE o.customer_id = c.customer_id -- joined
