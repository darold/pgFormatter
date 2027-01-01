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

# The case of the identifiers must not change the strings and the data.
my @kept = (
	"E'It\\'s Ab\\n'",
	"B'0101'",
	"X'1F'",
	"'Ab.Cd.Ef\nGh'",
	'"Ab.Cd.Ef"',
	'"Ab"."Cd.Ef.Gh"',
	"'It''s Ab'",
);
foreach my $case ( 1 .. 3 ) {
	my %opt = ( uc_identifiers => $case );
	foreach my $str (@kept) {
		like( format_sql( "INSERT INTO t\nSELECT f($str);\n", %opt ), qr/\Q$str\E/, "$str with case $case" );
	}
	like( format_sql( "COMMENT ON TABLE t IS 'All Orders';\n", %opt ), qr/ IS 'All Orders';/, "comment with case $case" );
	like( format_sql( "COPY t FROM stdin;\nAb.Cd.Ef\n\\.\n", %opt ), qr/^Ab\.Cd\.Ef$/m, "COPY data with case $case" );
	like( format_sql( "\\set v Ab.Cd.Ef\nSELECT 1;\n", %opt ), qr/^\\set v Ab\.Cd\.Ef$/m, "psql variable with case $case" );
}

like( format_sql( "SELECT T.\"Ab.Cd\".Ef, X.Y;\n", uc_identifiers => 1 ),
	qr/t\."Ab\.Cd"\.ef,\n\s+x\.y;/, 'the unquoted parts are still changed' );

done_testing();
