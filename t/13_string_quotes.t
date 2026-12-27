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

done_testing();
