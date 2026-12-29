use strict;
use warnings;

use Test::More;
use File::Temp qw( tempfile );

# The input can be a part of a statement, for example lines selected in an
# editor or a query cut with --maxlength. It must be formatted without error.
my @parts = (
	'select a, b,',
	'create table t (a int,',
	'insert into t values (1, 2),',
	'select * from f() as',
	'select rank() over (partition by a order',
	'select count(',
	'select * from t where id in (',
	'select case when x then (',
	'select a from t join u on',
	'a > 1 order',
	'end',
	'with',
	'select * from f() with',
	'with a as materialized',
	'with x as (',
	'create function f() returns',
	'create function f() returns int as',
	"create function f() returns int as ';'",
	"create function f() returns int as '0'",
	"create function f() returns int as ''",
	'create function f() returns int as $$',
	"create function f() returns int as 'select 1;'",
	'create function f() returns int as :lib,',
	'create function f() returns int as $$ select case when true then 1 else 0 end',
	'create procedure p() as',
	'create procedure p() as;',
	'do',
	'do $$',
	'do $$ begin return',
	'do $$ begin null; end',
	'do $$ declare c cursor for',
	'insert into t values (1) on conflict (a) do update',
	'delete from foo using',
	'update t set b = default where',
	'create operator === (leftarg = box, rightarg = box, function = area_equal)',
	'create table if not',
	'create table t (a int generated',
	'create table t (a int, constraint c primary',
	'vacuum (truncate',
	'create sequence s',
	'create sequence s no',
	'comment',
	'alter table t add',
	'alter table t add exclude',
	'comment on',
);

foreach my $part (@parts)
{
	my ( $fh, $file ) = tempfile( UNLINK => 1 );
	print $fh "$part\n";
	close($fh);

	my $output = `$^X ./pg_format -X $file 2>&1`;
	$output =~ s/\s+//g;
	( my $expected = $part ) =~ s/\s+//g;
	is( lc($output), $expected, "part of a statement: $part" );
}

# Same with a query cut in the middle
my ( $fh, $file ) = tempfile( UNLINK => 1 );
print $fh "select a, b, c from t group by a, b, c;\n";
close($fh);
is( `$^X ./pg_format -X -m 9 $file 2>&1`, "SELECT\n    a,\n", 'query cut with --maxlength' );
is( `$^X ./pg_format -X -t -m 27 $file 2>&1`, "SELECT\n    a,\n    b,\n    c\nFROM\n    t\nGROUP\n",
	'query cut after GROUP with alternate formatting' );

# A complete body starting on the next line must keep its contents.
my ( $body_fh, $body_file ) = tempfile( UNLINK => 1 );
my $python = "'\nif x > 1:\n    return 1\nreturn 2'";
my $sql = "'\nselect ''a;b'''";
print $body_fh "create function f(x int) returns int as $python language plpython3u;\n";
print $body_fh "create function g() returns text as $sql language sql;\n";
print $body_fh "do language plpython3u \$\$\npass # ' comment\n\$\$;\nselect 2,3;\n";
close($body_fh);
my $output = `$^X ./pg_format -X $body_file 2>&1`;
like( $output, qr/\Q$python\E/, 'keep indentation in a PL/Python body' );
like( $output, qr/\Q$sql\E/, 'keep a semicolon inside a string in an SQL body' );

like( $output, qr/\$\$;\n\nSELECT\n    2,\n    3;/, 'format the statement after a quote in a DO body' );

done_testing();
