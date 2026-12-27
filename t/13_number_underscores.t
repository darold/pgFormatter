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

# Digit separators, PostgreSQL 16 and later
foreach my $n (qw( .000_005 .1_0e5 .5e-1_0 1_000 1_000.000_5 1_0e-1_0 1_0.5e+1_0 1_0.e-5 )) {
	like( format_sql("SELECT $n, a - $n, ${n}::int;\n"), qr/^\s+\Q$n\E,\n\s+a - \Q$n\E,\n\s+\Q$n\E::int;/m, $n );
}

done_testing();
