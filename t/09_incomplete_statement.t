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
	'select count(',
	'select a from t join u on',
	'a > 1 order',
	'end',
	'with x as (',
	'create function f() returns',
	'alter table t add',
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
print $fh "select a, b, c from t;\n";
close($fh);
is( `$^X ./pg_format -X -m 9 $file 2>&1`, "SELECT\n    a,\n", 'query cut with --maxlength' );

done_testing();
