--@ test: date minus date: the PostgreSQL form has no TRUNC, and now's day is CURRENT_DATE
--@ rules: default
SELECT TRUNC((TRUNC(SYSDATE) - TRUNC(o.order_date)) / 7) weeks_open,
       TRUNC(o.due_date) - o.order_date days_allowed,
       o.shipped_date - o.order_date days_to_ship
FROM orders o
--@ expect
SELECT TRUNC((TRUNC(LOCALTIMESTAMP) /* TODO PG: CURRENT_DATE */ - TRUNC(o.order_date) /* TODO PG: date - date is days in Oracle, an interval for timestamps in PG: CURRENT_DATE - (o.order_date)::date for whole days */) / 7) weeks_open,
       TRUNC(o.due_date) /* TODO PG: date_trunc('day', o.due_date) */ - o.order_date /* TODO PG: date - date is days in Oracle, an interval for timestamps in PG: (o.due_date)::date - (o.order_date)::date for whole days */ days_allowed,
       o.shipped_date - o.order_date /* TODO PG: date - date is days in Oracle, an interval for timestamps in PG: (o.shipped_date)::date - (o.order_date)::date for whole days */ days_to_ship
FROM orders o
--@ notes
SYSDATE → LOCALTIMESTAMP: 1. The date and time now. Left as SYSDATE where a date is subtracted from it (that's flagged).
TODO PG TRUNC of a date: 2 marked.
TODO PG date arithmetic to check: 3 marked. date - date (days in Oracle, an interval in PG), more than 99 days, or fractions of a day: left as it is, with the PG form in a TODO PG comment.
