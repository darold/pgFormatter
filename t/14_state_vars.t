use strict;
use warnings;
use Test::More;
use lib 'lib';
use pgFormatter::Beautify;

# All the variables of the formatter state must be declared in @STATE_VARS
# so that they are initialized at each call of beautify() and, for the
# statement related ones, reset at the end of each statement. A variable
# that is not declared keeps its value from a previous statement or call,
# and a misspelled name is never reset.

# Internal variables that are not part of the formatting state
my %not_state = (
	'_tokens'               => 'tokens of the query, set by tokenize_sql()',
	'_word_set'             => 'cache of keyword lookups',
	'_anonymization_cache'  => 'cache of anonymize()',
	'_stmt_start_offset'    => 'set by set_defaults() and _add_token()',
	'_stmt_started'         => 'set by set_defaults() and _add_token()',
);

my %declared = ();
foreach my $var (@pgFormatter::Beautify::STATE_VARS) {
	my ( $name, $value, $scope, $category ) = @$var;
	ok( !$declared{$name}, "$name declared once" );
	like( $scope, qr/^(?:call|statement)$/, "scope of $name" );
	ok( defined $category
		  && exists $pgFormatter::Beautify::STATE_CATEGORIES{$category},
		"category of $name" );
	ok( !defined $value || !ref($value) || ref($value) eq 'ARRAY',
		"default value of $name" );
	$declared{$name} = 1;
}

open( my $fh, '<', 'lib/pgFormatter/Beautify.pm' ) or die "FATAL: $!\n";
my $src = do { local $/; <$fh> };
close($fh);

my %used = ();
while ( $src =~ /\$self->\{\s*'?(_\w+)'?\s*\}/g ) {
	$used{$1} = 1;
}

foreach my $name ( sort keys %used ) {
	next if ( exists $not_state{$name} );
	ok( $declared{$name}, "$name is declared in \@STATE_VARS" );
}
foreach my $name ( sort grep { /^_/ } keys %declared ) {
	ok( $used{$name}, "$name is used" );
}

done_testing();
