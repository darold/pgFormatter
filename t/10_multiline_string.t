use strict;
use warnings;
use Test::More;
use lib 'lib';
use pgFormatter::Beautify;

sub format_sql
{
	my $beautifier = pgFormatter::Beautify->new();
	$beautifier->query(shift);
	$beautifier->beautify();
	return $beautifier->content();
}

# The clean up of the parentheses must not change the strings.
my %strings = (
	'polygon'         => "'POLYGON((0 0, 0 9,\n    9 9, 0 0))'",
	'multipolygon'    => "'MULTIPOLYGON(((0 0,3 0,3 1,0 1,0 0)),\n    ((5 0,9 0,9 1,5 1,5 0)))'",
	'escaped quote'   => "'it''s ((a))\nand ((b))'",
	'escape string'   => "E'it\\'s ((a))\nand ((b))'",
	'separate lines'  => "'MULTIPOLYGON(\n  ((0 0,5 10,10 0,0 0)),\n  (\n    (0 20,5 10,10 20,0 20)\n  )\n)'",
	'CHECK in a text' => "'a\n CHECK (  b )'",
);
foreach my $name ( sort keys %strings ) {
	my $str = $strings{$name};
	like( format_sql("SELECT ST_Area($str) FROM t;\n"), qr/\Q$str\E/, "$name in the select list" );
	like( format_sql("INSERT INTO t (c)\nSELECT $str;\n"), qr/\Q$str\E/, "$name in an INSERT" );
	like( format_sql("DO \$\$\nBEGIN\n    PERFORM f($str);\nEND\n\$\$;\n"), qr/\Q$str\E/, "$name in plpgsql code" );
}

# An apostrophe in a comment is not the start of a string.
like( format_sql("-- doesn't ((a))\nSELECT $strings{'polygon'}, ((b)) FROM t;\n"),
	qr/^-- doesn't \(\(a\)\)\n.*\Q$strings{'polygon'}\E,\n    \(b\)\n/s, 'string after a comment with an apostrophe' );
like( format_sql("SELECT a, \"f((x))\" /* ((b)) */ FROM t;\n"),
	qr/"f\(\(x\)\)"\s+\/\* \(\(b\)\) \*\//, 'quoted identifier and comment' );

# The parentheses out of the strings are still collapsed.
like( format_sql("SELECT ((a)), 'x\n((b))' FROM t;\n"), qr/^    \(a\),$/m, 'collapsed before a string' );
like( format_sql("CREATE FUNCTION f() RETURNS bigint AS 'SELECT count((a)) FROM t' LANGUAGE sql;\n"),
	qr/count\(a\)/, 'collapsed in the code of a function between single quotes' );

# The text of a string must not be wrapped like a comment.
sub wrap_sql
{
	my $beautifier = pgFormatter::Beautify->new( 'wrap_limit' => 40 );
	$beautifier->query(shift);
	$beautifier->beautify();
	$beautifier->wrap_lines(1);
	return $beautifier->content();
}
my $long = 'it explains all of the available options';
foreach my $str ( "'a\nsee -- $long'", "'a\n-- b\n\n\nc'", "'a\n/* b */\n\n\nc'", "E'it\\'s\nsee -- $long'" ) {
	like( wrap_sql("SELECT $str, b FROM t;\n"), qr/\Q$str\E/, 'string with the start of a comment is not wrapped' );
}
like( wrap_sql("SELECT 'a\n-- b'; -- note, $long\n"),
	qr/'a\n-- b';\n\n-- note, it explains all of the available\n-- options\n/, 'comment after a string is wrapped' );

done_testing();
