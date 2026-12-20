use strict;
use warnings;
use utf8;
use Test::More;
use lib 'lib';
use pgFormatter::Beautify;

# The dollar signs belong to the identifier. A matching tag in the
# following string must not be mistaken for a closing delimiter.
my $literal = q{$doc$Étiquette $é$ : First line
   select and from $doc$};
for my $column ( 'price$1$é$', 'price$12$é$', 'price€$é$' ) {
	my $formatter = pgFormatter::Beautify->new();
	$formatter->query("SELECT $column, $literal FROM books;");
	$formatter->beautify();
	like( $formatter->content(), qr/\Q$literal\E/, 'preserve the literal after an identifier' );
}

# A closing delimiter can follow an identifier, parameter or number directly.
for my $body ( '$$SELECT $1$$', '$本文$SELECT 1$本文$', '$本文$SELECT price$net$本文$', '$本文$SELECT 1 -- returns 1$本文$' ) {
	my $formatter = pgFormatter::Beautify->new();
	$formatter->query("CREATE FUNCTION f(price\$net int) RETURNS int AS $body LANGUAGE sql;\nSELECT $literal;");
	$formatter->beautify();
	like( $formatter->content(), qr/\Q$literal\E/, 'preserve the literal after a function' );
}

done_testing();
