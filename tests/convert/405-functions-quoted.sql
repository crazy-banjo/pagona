--@ test: a function called through a quoted schema or package is listed and marked
--@ rules: default
SELECT "SALES".code_of(c.customer_id) code, "SALES"."ORDER_PKG".open_total(c.customer_id) open_total
FROM customers c
--@ expect
SELECT "SALES".code_of(c.customer_id) /* TODO PG: SALES.CODE_OF: PostgreSQL needs its own version */ code, "SALES"."ORDER_PKG".open_total(c.customer_id) /* TODO PG: SALES.ORDER_PKG.OPEN_TOTAL: PostgreSQL needs its own version */ open_total
FROM customers c
--@ notes
SALES functions: 2 function(s), 2 call(s), marked TODO PG (one note per function per statement).
