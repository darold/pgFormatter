INSERT INTO docs (body)
    VALUES ($body$First paragraph of text.
Second line with select and from words.
$body$);

UPDATE
    settings
SET
    value = $$line one
line two$$
WHERE
    key = 'motd';

INSERT INTO docs (body)
    VALUES ($étiquette$First paragraph of text.
Second line with select and from words.
$étiquette$);

UPDATE
    settings
SET
    value = $本文$line one
line two$本文$
WHERE
    key = 'motd';

INSERT INTO t
    VALUES ($q$it's a 'quoted' word, select "x" AS "Alias", ''esc'' and ""dq""
second   line  from   where$q$, 'it''s');

COMMENT ON TABLE t IS $$Multi
line   comment with $1 and select$$;

-- a comment with $$ inside
SELECT
    1
    /* $tag$ in a C comment */
;

SELECT
    $$$$ AS empty,
    $a$x$a$ AS one,
    'str with $$' AS s;

DO $$
BEGIN
    EXECUTE $sql$ SELECT 1
     FROM t $sql$;
    INSERT INTO t
        VALUES ($v$ keep this $v$);
END
$$;

DO
LANGUAGE plpgsql
$body$
BEGIN
    PERFORM
        1;

END $body$;

CREATE FUNCTION f (int)
    RETURNS int
    AS $f$
    SELECT
        $1
$f$
LANGUAGE sql;

SELECT
    $x$after
functions$x$;

