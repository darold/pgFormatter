-- An empty function body does not leave the formatter in the function code
CREATE PROCEDURE p ()
LANGUAGE sql
AS '';

SELECT
    1;

\pset null ''
DROP TABLE t;

-- ALTER OPERATOR @-@(int4, int4) SET SCHEMA x; -- operator in a comment kept as is
CREATE OPERATOR === (
    LEFTARG = int,
    RIGHTARG = int,
    PROCEDURE = int4eq
);

-- compared by oid's "===" here, the quotes are kept in the comment
DROP OPERATOR IF EXISTS === (int, int);

-- trailing junk after a numeric literal stays in the token, like PostgreSQL
SELECT
    .0a;

-- one block of data for each COPY FROM STDIN chained with \;
copy test3 from stdin\; copy test3 from stdin\; select 1;
1
\.
2
\.
SELECT
    *
FROM
    test3;

