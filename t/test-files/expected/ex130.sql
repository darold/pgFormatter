CREATE FUNCTION pg_temp.f1 ()
    RETURNS int
    AS $本文$
    SELECT
        1
$本文$
LANGUAGE sql;

SELECT
    pg_temp.f1 (),
    $doc$a
   select and from $doc$;

CREATE FUNCTION pg_temp.f2 ()
    RETURNS int
    AS $本文$
    SELECT
        1 -- returns 1
$本文$
LANGUAGE sql;

SELECT
    pg_temp.f2 (),
    $doc$a
   select and from $doc$;

CREATE FUNCTION pg_temp.f3 (price$net int)
    RETURNS int
    AS $本文$
    SELECT
        price$net
$本文$
LANGUAGE sql;

SELECT
    pg_temp.f3 (3),
    $doc$a
   select and from $doc$;

SELECT
    $€$x
y$€$ AS v;

SELECT
    $٣$x
y$٣$ AS v;

SELECT
    $a€$x
y$a€$ AS v;

