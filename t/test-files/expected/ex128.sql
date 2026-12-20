UPDATE
    settings
SET
    value = $本文$line one
line two$本文$
WHERE
    key = 'motd';

SELECT
    $écrit$a
b$écrit$,
    $€$x
y$€$;

CREATE FUNCTION f ()
    RETURNS int
    AS $корпус$
BEGIN
    RETURN 1;
END;
$корпус$
LANGUAGE plpgsql;

