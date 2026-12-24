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

# The text of a COMMENT inside of a string or of dynamic code must be kept as is.
my %strings = (
	'single quotes'    => "'COMMENT ON TABLE t IS ''Orders of the shop'';'",
	'dollar quotes'    => "\$\$ COMMENT ON TABLE t IS 'Orders of the shop'; \$\$",
	'tagged quotes'    => "\$q\$\n  COMMENT ON TABLE t IS 'Orders';\n  COMMENT ON COLUMN t.a IS\n    'It''s the ((number))';\n\$q\$",
	'nested code'      => "'SELECT f(''EXECUTE \$\$COMMENT ON TABLE t IS ''''Orders'''';\$\$'')'",
	'case and spaces'  => "'comment on table t is  ''Orders'' ;'",
	'end of a word'    => "'ignore this ''%'';'",
);
foreach my $name ( sort keys %strings ) {
	my $str = $strings{$name};
	like( format_sql("DO \$do\$\nBEGIN\n    EXECUTE $str;\nEND\n\$do\$;\n"), qr/EXECUTE \Q$str\E;/, "$name after EXECUTE" );
	like( format_sql("SELECT dblink_exec('dbname=x', $str);\n"), qr/'dbname=x', \Q$str\E\);/, "$name in a function call" );
}

foreach my $str ( "'COMMENT ON TABLE %I IS ''Orders'';'", "\$\$COMMENT ON TABLE %I IS 'Orders';\$\$" ) {
	like( format_sql("DO \$do\$\nBEGIN\n    EXECUTE format($str, a);\nEND\n\$do\$;\n"), qr/format\(\Q$str\E, a\);/, "$str in format()" );
}

# Several texts, inside and outside of the dynamic code.
is( format_sql("COMMENT ON TABLE a IS 'first';\nSELECT 'COMMENT ON TABLE b IS ''second'';';\ncomment on table c is\n 'third' ;\n"),
	"COMMENT ON TABLE a IS 'first';\n\nSELECT\n    'COMMENT ON TABLE b IS ''second'';';\n\nCOMMENT ON TABLE c IS 'third';\n\n",
	'comments around a string' );

done_testing();
