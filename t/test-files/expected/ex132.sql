-- PL/pgSQL code written without a dollar-quoted body
CREATE FUNCTION log_function ()
BEGIN
    FOREACH id IN ARRAY ids LOOP
        EXECUTE format('SELECT %I from %I where id = %L', log_field, log_collection, log_collection_id, old_log_fi);
    END LOOP;
END;

SELECT
    1;

-- SQL-standard function body
CREATE FUNCTION f ()
    RETURNS int
    LANGUAGE sql
BEGIN ATOMIC
    SELECT
        1;
    SELECT
        2;
END;

SELECT
    3;

-- quoted function body
CREATE FUNCTION g (int)
    RETURNS int
    LANGUAGE plpgsql
    AS '
BEGIN
    RAISE NOTICE ''g => %'', $1;
    RETURN $1;
END;
';

-- transaction starts are not code blocks
BEGIN READ ONLY;
SELECT
    4;
COMMIT;

BEGIN NOT DEFERRABLE;
SELECT
    5;
COMMIT;

-- DO block with its language first
DO
LANGUAGE plpgsql
$$
BEGIN
    FOR i IN 1..2 LOOP
        PERFORM
            i;
    END LOOP;
END;
$$;

