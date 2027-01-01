use strict;
use warnings;
use Test::More;
use lib 'lib';
use pgFormatter::Beautify;

sub format_sql
{
	my ( $sql, %options ) = @_;
	my $beautifier = pgFormatter::Beautify->new(%options);
	$beautifier->query($sql);
	$beautifier->beautify();
	return $beautifier->content();
}

# The strings must be kept as is, whatever follows them.
my @strings = (
	"'''a'''",
	"'''a''b'''",
	"E'''a'''",
	"\$\$it's\$\$",
	"\$t\$it's \$\$ a\$t\$",
	"X'1F\n2E'",
	"N'a\nb'",
	"U&''",
	"U&''''",
	"U&'a\nb'",
);
foreach my $str (@strings) {
	like( format_sql("SELECT f(a, $str, 'z');\n"), qr/\Q$str\E,\s+'z'\)/, "$str before a string" );
	like( format_sql("SELECT a FROM t WHERE b = $str AND c = 'z';\n"), qr/b = \Q$str\E\s+AND c = 'z';/, "$str in a WHERE clause" );
	like( format_sql("-- it's\nSELECT /* it's */ $str || 'z';\n"), qr/\Q$str\E \|\| 'z';/, "$str after an apostrophe in a comment" );
}

like( format_sql("CREATE FUNCTION f() RETURNS text AS \$\$ select '''a''', 'z' \$\$ LANGUAGE sql;\n"),
	qr/SELECT\n\s+'''a''',\n\s+'z'/, 'in the code of a function' );

# Issue #455: a string constant whose text ends with escaped quotes, just
# before the closing quote, must not be split into several constants.
my @issue455 = (
	"'a '''''",
	"'a'''''",
	"'a '''''''",
	"'a '''",
	"'a '''' b'",
	"''''''",
	"'it''s '''''",
	"'a ''''' || 'b'",
);
foreach my $str (@issue455) {
	like( format_sql("SELECT $str;\n"), qr/\Q$str\E;/, "constant kept whole: $str" );
	like( format_sql("SELECT $str || 'b';\n"), qr/\Q$str\E \|\| 'b';/, "constant kept whole before an operator: $str" );
	like( format_sql("SELECT f($str, 'b');\n"), qr/\Q$str\E,\s+'b'\)/, "constant kept whole in a function call: $str" );
}
like( format_sql("DO \$\$\nBEGIN\n    EXECUTE 'ALTER TABLE t ADD COLUMN c varchar(5) DEFAULT ''''';\nEND\n\$\$;\n"),
	qr/EXECUTE 'ALTER TABLE t ADD COLUMN c varchar\(5\) DEFAULT ''''';/,
	'EXECUTE with a dynamic statement ending in an empty string constant' );
like( format_sql("SELECT 'aa\n.x;' -- c '''\n,'b';\n"),
	qr/'aa\n\.x;'.*-- c '''/s, 'multiline constant followed by a comment containing quotes' );

done_testing();
