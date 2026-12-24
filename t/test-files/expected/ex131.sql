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

