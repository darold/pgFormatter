SELECT
    *
FROM
    t
WHERE
    data @> '{"a":1}';

SELECT
    data @? '$.a',
    path @-@ other
FROM
    t
WHERE
    data::jsonb @> other;

SELECT
    data @@ 'query',
    data[1] @> x,
    1 @> 2,
    price$1 @> x
FROM
    t;

SELECT
    a@b,
    t.email
FROM
    t
WHERE
    email = 'a@b.com';

GRANT SELECT ON t TO root@localhost;

