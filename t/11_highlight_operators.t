use strict;
use warnings;
use Test::More;

use lib 'lib';
use pgFormatter::Beautify;

# Consecutive operators must all be highlighted in the HTML output. The second
# one was missed, queries normalized by pgBadger have a lot of IN (...) lists.
my $formatter = pgFormatter::Beautify->new( format => 'html', colorize => 1 );

$formatter->query("select a from t where b in (...);");
$formatter->beautify();
my $nb = () = $formatter->content() =~ m#<span class="sy0">\.</span>#g;
is( $nb, 3, 'the three dots of a normalized IN list are highlighted' );

$formatter->query("select a from t where b < - c;");
$formatter->beautify();
like( $formatter->content(), qr#<span class="sy0">&lt;</span> <span class="sy0">-</span>#, 'minus sign after another operator is highlighted' );

done_testing();
