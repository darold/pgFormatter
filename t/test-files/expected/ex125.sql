WITH a AS (
    SELECT
        1
),
b AS (
    SELECT
        count(*) OVER () AS n,
        x
    FROM
        t
    LIMIT 1
)
SELECT
    n,
    x
FROM
    b;

WITH a AS (
    SELECT
        1
),
b AS (
    SELECT
        (gs AT TIME ZONE 'UTC') AS m,
        y
    FROM
        t
    ORDER BY
        (a <> b) DESC,
        c
),
c AS (
    SELECT
        sum(x) OVER (ORDER BY id) AS s,
        (
            SELECT
                max(z)
            FROM
                u) AS mz,
        w
    FROM
        t
    WHERE
        x IN (
            SELECT
                1)
    LIMIT 1
),
d AS (
    SELECT
        count(*) OVER () AS n,
        x
    FROM
        t
)
SELECT
    n,
    x
FROM
    d;

WITH a AS (
    SELECT
        1
),
c AS (
    SELECT
        (
            SELECT
                max(z)
            FROM
                u) AS mz,
        w
    FROM
        t
    WHERE
        x IN (
            SELECT
                1)
    LIMIT 1
)
SELECT
    *
FROM
    c;

WITH vs AS (
    SELECT
        i,
        random() AS v
    FROM
        generate_series(1, 100) AS i
),
s2 AS (
    SELECT
        i,
        SUM(v) OVER (ORDER BY i) AS s
    FROM
        vs
)
SELECT DISTINCT
    s
FROM
    s2;

WITH s2 AS (
    SELECT
        s
    FROM
        vs
)
SELECT DISTINCT
    s
FROM
    s2;

WITH u AS (
    UPDATE
        t
    SET
        a = 1
    RETURNING
        a
),
b AS (
    SELECT
        count(*) OVER () AS n,
        (
            SELECT
                max(a)
            FROM
                u) AS m,
        x
    FROM
        t
)
SELECT
    n,
    m,
    x
FROM
    b;

