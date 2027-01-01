package pgFormatter::Beautify;

use strict;
use warnings;
use warnings qw( FATAL );
use Encode   qw( decode );
use utf8;

binmode STDIN,  ':utf8';
binmode STDOUT, ':utf8';
binmode STDERR, ':utf8';

use Text::Wrap;

our $DEBUG    = 0;
our $DEBUG_SP = 0;

# PostgreSQL functions that use a FROM clause
our @have_from_clause = qw( extract overlay substring trim );
our @extract_keywords =
  qw(century day decade dow doy epoch hour isodow isoyear microseconds millennium minute month quarter second timezone timezone_minute week year);

our $math_operators =
  qr{^(?:\+|\-|\*|\/|\%|\^|\|\/|\|\|\/|\!|\!\!|\@|\&|\||\#|\~|<<|>>|=|>=|<=)$};

=head1 NAME

pgFormatter::Beautify - Library for pretty-printing SQL queries

=head1 VERSION

Version 5.11

=cut

# Version of pgFormatter
# State of the formatter, see _init_state() and _reset_statement_state().
# Each variable is set to its default value at each call of beautify(),
# the variables of scope 'statement' are also reset at the end of each
# statement. An undefined default value removes the variable, a default
# value [] sets a new empty array. The variables are grouped by category,
# see %STATE_CATEGORIES. A variable of the formatter state must be declared
# here, t/14_state_vars.t checks it.
our %STATE_CATEGORIES = (
	indent       => 'Indentation and position in the output',
	statement    => 'Kind of the current statement',
	clause       => 'Clause of the statement being formatted',
	plpgsql      => 'Code of functions, PL/pgSQL blocks and transactions',
	expression   => 'Expressions: function calls, CASE, casts, subqueries',
	parenthesis  => 'Parenthesis levels',
	json         => 'Layout of json_build_object()',
);
our @STATE_VARS = (

	# Indentation and position in the output
	[ '_level',                      0,      'call',      'indent' ],
	[ '_level_stack',                [],     'call',      'indent' ],
	[ '_level_parenthesis',          [],     'call',      'indent' ],
	[ '_new_line',                   1,      'call',      'indent' ],
	[ '_col_count',                  0,      'statement', 'indent' ],
	[ '_last_is_column',             0,      'call',      'indent' ],
	[ 'no_break',                    0,      'statement', 'indent' ],
	[ '_eol_required',               undef,  'call',      'indent' ],
	[ '_escaped_semicolon',          undef,  'call',      'indent' ],
	[ '_level_parenthesis_function', undef,  'call',      'indent' ],

	# Kind of the current statement
	[ '_current_sql_stmt',           '',     'call',      'statement' ],
	[ '_current_full_sql_stmt',      '',     'statement', 'statement' ],
	[ '_is_in_conversion',           0,      'statement', 'statement' ],
	[ '_is_in_create',               0,      'statement', 'statement' ],
	[ '_is_in_create_table',         0,      'statement', 'statement' ],
	[ '_is_in_create_schema',        0,      'statement', 'statement' ],
	[ '_is_in_rule',                 0,      'statement', 'statement' ],
	[ '_is_in_create_function',      0,      'call',      'statement' ],
	[ '_is_in_drop_function',        0,      'statement', 'statement' ],
	[ '_is_in_alter',                0,      'statement', 'statement' ],
	[ '_is_in_trigger',              0,      'statement', 'statement' ],
	[ '_is_in_publication',          0,      'statement', 'statement' ],
	[ '_is_in_call',                 0,      'statement', 'statement' ],
	[ '_is_in_type',                 0,      'statement', 'statement' ],
	[ '_is_in_domain',               0,      'statement', 'statement' ],
	[ '_is_in_merge',                0,      'statement', 'statement' ],
	[ '_is_in_merge_cte',            0,      'statement', 'statement' ],
	[ '_is_in_statistics',           0,      'statement', 'statement' ],
	[ '_is_in_index',                0,      'statement', 'statement' ],
	[ '_is_in_create_view',          0,      'statement', 'statement' ],
	[ '_is_in_explain',              0,      'statement', 'statement' ],
	[ '_is_in_policy',               0,      'statement', 'statement' ],
	[ '_policy_as_using',            0,      'statement', 'statement' ],
	[ '_is_in_truncate',             0,      'statement', 'statement' ],
	[ '_is_in_drop',                 0,      'statement', 'statement' ],
	[ '_is_in_operator',             0,      'statement', 'statement' ],
	[ '_is_in_fetch',                0,      'statement', 'statement' ],
	[ '_is_in_aggregate',            0,      'statement', 'statement' ],
	[ '_is_in_returns_table',        0,      'statement', 'statement' ],
	[ 'stmt_number',                 1,      'call',      'statement' ],
	[ '_mysql_delimiter',            '',     'call',      'statement' ],
	[ '_is_in_materialized',         0,      'statement', 'statement' ],

	# Clause of the statement being formatted
	[ '_is_in_return_query',         0,      'statement', 'clause' ],
	[ '_is_in_set',                  0,      'statement', 'clause' ],
	[ '_is_in_where',                0,      'statement', 'clause' ],
	[ '_is_in_from',                 0,      'statement', 'clause' ],
	[ '_is_in_join',                 0,      'statement', 'clause' ],
	[ '_is_in_with',                 0,      'statement', 'clause' ],
	[ '_with_paren_base',            0,      'statement', 'clause' ],
	[ '_ctas_paren',                 undef,  'statement', 'clause' ],
	[ '_with_base_level',            0,      'call',      'clause' ],
	[ '_is_in_overlaps',             0,      'statement', 'clause' ],
	[ '_has_order_by',               0,      'statement', 'clause' ],
	[ '_is_in_order_by',             0,      'statement', 'clause' ],
	[ '_has_over_in_join',           0,      'statement', 'clause' ],
	[ '_insert_values',              0,      'call',      'clause' ],
	[ '_is_in_constraint',           0,      'statement', 'clause' ],
	[ '_is_in_distinct',             0,      'statement', 'clause' ],
	[ '_is_in_filter',               0,      'statement', 'clause' ],
	[ '_is_in_within',               0,      'call',      'clause' ],
	[ '_is_in_grouping',             0,      'call',      'clause' ],
	[ '_is_in_partition',            0,      'statement', 'clause' ],
	[ '_is_in_over',                 0,      'statement', 'clause' ],
	[ '_is_in_using',                0,      'statement', 'clause' ],
	[ '_and_level',                  0,      'statement', 'clause' ],
	[ '_is_in_value',                0,      'statement', 'clause' ],
	[ '_has_limit',                  0,      'statement', 'clause' ],
	[ '_cte_subquery_base',          0,      'statement', 'clause' ],
	[ '_is_in_generated',            0,      'statement', 'clause' ],
	[ '_is_in_between',              0,      'statement', 'clause' ],
	[ '_is_in_returning',            0,      'statement', 'clause' ],
	[ '_using_stack_idx',            undef,  'call',      'clause' ],
	[ '_cte_base_level',             undef,  'statement', 'clause' ],
	[ '_cte_base_stack',             undef,  'statement', 'clause' ],

	# Code of functions, PL/pgSQL blocks and transactions
	[ '_fct_code_delimiter',         '',     'call',      'plpgsql' ],
	[ '_language_sql',               0,      'call',      'plpgsql' ],
	[ '_is_in_if',                   0,      'statement', 'plpgsql' ],
	[ '_is_in_declare',              0,      'call',      'plpgsql' ],
	[ '_is_in_block',                -1,     'call',      'plpgsql' ],
	[ '_is_in_bare_block',           0,      'call',      'plpgsql' ],
	[ '_is_in_work',                 0,      'call',      'plpgsql' ],
	[ '_current_function',           '',     'statement', 'plpgsql' ],
	[ '_is_in_procedure',            0,      'call',      'plpgsql' ],
	[ '_is_in_exception',            0,      'call',      'plpgsql' ],
	[ '_begin_level',                [],     'call',      'plpgsql' ],

	# Expressions: function calls, CASE, casts, subqueries
	[ '_celko_ctx',                  [],     'call',      'expression' ],
	[ '_celko_depth',                0,      'call',      'expression' ],
	[ '_first_when_in_case',         0,      'call',      'expression' ],
	[ '_is_in_case',                 undef,  'call',      'expression' ],
	[ '_is_in_function',             0,      'statement', 'expression' ],
	[ '_is_in_cast',                 0,      'statement', 'expression' ],
	[ '_is_in_array',                0,      'statement', 'expression' ],
	[ '_is_in_sub_query',            0,      'statement', 'expression' ],
	[ '_sub_query_paren',            [],     'statement', 'expression' ],
	[ '_not_a_type',                 0,      'statement', 'expression' ],
	[ '_is_subquery',                0,      'statement', 'expression' ],
	[ '_subquery_stack',             [],     'statement', 'expression' ],
	[ '_subq_fix',                   undef,  'statement', 'expression' ],
	[ '_is_closing_function',        0,      'call',      'expression' ],
	[ '_celko_token',                undef,  'call',      'expression' ],
	[ '_subquery_closing',           undef,  'call',      'expression' ],

	# Parenthesis levels
	[ '_parenthesis_level',          0,      'statement', 'parenthesis' ],
	[ '_parenthesis_function_level', 0,      'statement', 'parenthesis' ],
	[ '_parenthesis_filter_level',   0,      'statement', 'parenthesis' ],
	[ '_parenthesis_level_value',    0,      'statement', 'parenthesis' ],
	[ '_parenthesis_with_level',     0,      'statement', 'parenthesis' ],
	[ '_paren_depth',                0,      'statement', 'parenthesis' ],
	[ '_matching_parens',            [],     'call',      'parenthesis' ],
	[ '_paren_state',                undef,  'call',      'parenthesis' ],

	# Layout of json_build_object()
	[ '_jl_depth',                   0,      'call',      'json' ],
	[ '_jl_stack',                   [],     'call',      'json' ],
	[ '_jl_pending_level',           undef,  'call',      'json' ],
	[ '_jl_fix',                     undef,  'call',      'json' ],
	[ '_jl_prev',                    undef,  'call',      'json' ],
);

our $VERSION = '5.11';

# Inclusion of code from Perl package SQL::Beautify
# Copyright (C) 2009 by Jonas Kramer
# Published under the terms of the Artistic License 2.0.

=head1 SYNOPSIS

This module can be used to reformat given SQL query, optionally anonymizing parameters.

Output can be either plain text, or it can be HTML with appropriate styles so that it can be displayed on a web page.

Example usage:

    my $beautifier = pgFormatter::Beautify->new();
    $beautifier->query( 'select a,b,c from d where e = f' );

    $beautifier->beautify();
    my $nice_txt = $beautifier->content();

    $beautifier->format('html');
    $beautifier->beautify();
    my $nice_html = $beautifier->content();

    $beautifier->format('html');
    $beautifier->anonymize();
    $beautifier->beautify();
    my $nice_anonymized_html = $beautifier->content();

    $beautifier->format();
    $beautifier->beautify();
    $beautifier->wrap_lines()
    my $wrapped_txt = $beautifier->content();

=head1 FUNCTIONS

=head2 new

Generic constructor - creates object, sets defaults, and reads config from given hash with options.

Takes options as hash. Following options are recognized:

=over

=item * break - String that is used for linebreaks. Default is "\n".

=item * colorize - if set to false CSS style will not be applied to html output. Used internally to display errors in CGI mode withour style.

=item * comma - set comma at beginning or end of a line in a parameter list

=over

=item end - put comma at end of the list (default)

=item start - put comma at beginning of the list

=back

=item * comma_break - add new-line after each comma in INSERT statements

=item * format - set beautify format to apply to the content (default: text)

=over

=item text - output content as plain/text (command line mode default)

=item html - output text/html with CSS style applied to content (CGI mode default)

=back

=item * functions - list (arrayref) of strings that are function names

=item * keywords - list (arrayref) of strings that are keywords

=item * multiline - use multi-line search for placeholder regex, see placeholder.

=item * no_comments - if set to true comments will be removed from query

=item * no_grouping - if set to true statements will not be grouped in a transaction, an extra newline character will be added between statements like outside a transaction.

=item * placeholder - use the specified regex to find code that must not be changed in the query.

=item * query - query to beautify

=item * rules - hash of rules - uses rule semantics from SQL::Beautify

=item * space - character(s) to be used as space for indentation

=item * spaces - how many spaces to use for indentation

=item * uc_functions - what to do with function names:

=over

=item 0 - do not change

=item 1 - change to lower case

=item 2 - change to upper case

=item 3 - change to Capitalized

=back

=item * separator - string used as dynamic code separator, default is single quote

=item * uc_keywords - what to do with keywords - meaning of value like with uc_functions

=item * uc_types - what to do with data types - meaning of value like with uc_functions

=item * uc_identifiers - what to do with identifiers (schema, table, column and alias names) - meaning of value like with uc_functions. Quoted identifiers are never modified because their case is significant in PostgreSQL.

=item * wrap - wraps given keywords in pre- and post- markup. Specific docs in SQL::Beautify

=item * format_type - try an other formatting

=item * wrap_limit - wrap queries at a certain length

=item * wrap_after - number of column after which lists must be wrapped

=item * wrap_comment - apply wrapping to comments starting with --

=item * numbering - statement numbering as a comment before each query

=item * redshift - add Redshift keywords (obsolete, use --extra-keyword)

=item * no_extra_line - do not add an extra empty line at end of the output

=item * keep_newline - preserve empty line in plpgsql code and around comments

=item * no_space_function - remove space before function call and open parenthesis

=item * compact_clause_body - keep the first element of a clause on the keyword line

=item * isolate_semicolon - place the statement terminating semicolon on its own line
when the statement spans several lines

=item * redundant_parenthesis - do not eliminate redundant parenthesis in DML queries

=item * matching_paren_newline - align multiline closing parentheses with their opening line (text output)

=item * split_in_param - write each value of the list of an IN clause on its own line

=item * backslash_escape - the backslash is an escape character in all strings, not only in the E'' strings, like with standard_conforming_strings off or with MySQL

=item * celko - use the Joe Celko style: the clause keywords of the DML statements are right aligned on a river

=item * vertical_align - vertically align CREATE TABLE column definitions

=back

For defaults, please check function L<set_defaults>.

=cut

sub new {
	my $class   = shift;
	my %options = @_;

	my $self = bless {}, $class;
	$self->set_defaults();

	for my $key (
		qw( query spaces space break wrap keywords functions rules uc_keywords uc_functions uc_types uc_identifiers no_comments no_grouping placeholder multiline separator comma comma_break format colorize format_type wrap_limit wrap_after wrap_comment numbering redshift no_extra_line keep_newline no_space_function compact_clause_body isolate_semicolon redundant_parenthesis vertical_align matching_paren_newline split_in_param celko backslash_escape)
	  )
	{
		$self->{$key} = $options{$key} if defined $options{$key};
	}

	$self->_refresh_functions_re();

	# Make sure "break" is sensible
	$self->{'break'} = ' ' if $self->{'spaces'} == 0;

	# Initialize internal stuff.
	$self->{'_level'} = 0;

	# Storage of the values hidden behind placeholders
	$self->_reset_query_state();

	# Check comma value, when invalid set to default: end
	if ( lc( $self->{'comma'} ) ne 'start' ) {
		$self->{'comma'} = 'end';
	}
	else {
		$self->{'comma'} = lc( $self->{'comma'} );
	}

	$self->{'format'}        //= 'text';
	$self->{'colorize'}      //= 1;
	$self->{'format_type'}   //= 0;
	$self->{'wrap_limit'}    //= 0;
	$self->{'wrap_after'}    //= 0;
	$self->{'wrap_comment'}  //= 0;
	$self->{'no_extra_line'} //= 0;

	return $self;
}

=head2 query

Accessor to query string. Both reads:

    $object->query()

, and writes

    $object->query( $something )

=cut

sub query {
	my $self      = shift;
	my $new_value = shift;

	# A new query: forget the values hidden behind the placeholders of the
	# previous one, the placeholders are numbered from 0 for each query so
	# the old values would be restored in place of the new ones when the
	# same object is used to format several queries.
	if ( defined $new_value ) {
		$self->{'query'} = $new_value;
		$self->_reset_query_state();
		$self->_hide_nested_comments();
	}

	$self->{idx_code} = 0;

	# Hide double quoted identifiers containing a single quote or a doubled
	# double quote, the regexes used below to extract constants and aliases
	# would take their quotes as the start or the end of a string.
	$self->_protect_quoted_identifiers();

	# Replace any COMMENT constant between single quote
	while ( $self->{'query'} =~
		s/(IS\s+)([EU]*'(?:[^;]*)')(\s*;)/$1TEXTVALUE$self->{idx_code}E$3/is )
	{
		$self->{dynamic_code}{ $self->{idx_code} } = $2;
		$self->{dynamic_code}{ $self->{idx_code} } =~
s/([\n\r])\s+([EU]*'(?:[^']*)')/$1 . ($self->{ 'space' } x $self->{ 'spaces' }) . $2/gsei;
		$self->{idx_code}++;
	}

	# Replace any \\ by BSLHPGF
	$self->{'query'} =~ s/\\\\/BSLHPGF/sg;

	# Replace any \' by PGFBSLHQ, only in the E'' strings like PostgreSQL
	# with standard_conforming_strings, the default, unless the backslash is
	# an escape character in all strings (backslash_escape).
	if ( $self->{'backslash_escape'} ) {
		$self->{'query'} =~ s/\\'/PGFBSLHQ/sg;
	}
	elsif ( $self->{'query'} =~ /\\'/ ) {
		$self->_escape_estring_quotes();
	}

	# Replace the '' of the string constants by PGFESCQ1. The query is read
	# from left to right, following the PostgreSQL rules: inside a string
	# constant, '' is an escaped quote and a single ' ends the constant, so
	# a constant whose text ends with escaped quotes, like 'a '''', is never
	# split into several constants. Comments, quoted identifiers and dollar
	# quoted constants are skipped, the quotes they contain are not those of
	# the code. In the code body of a function or of a DO block, after AS or
	# DO, the constants are still searched. The quotes of the dollar quoted
	# constants are hidden, they are restored with the ones of the comments.
	$self->{'query'} = $self->_protect_string_quotes( $self->{'query'} );

	# Replace any "" by PGFESCQ2
	while ( $self->{'query'} =~ s/([^"])""([^"])/$1PGFESCQ2$2/s ) { }

	# Replace aliases using double quote
	my $j = 0;
	$self->{'query'} =~ s/(\s+AS\s*)("+[^"]+"+)/$self->{'alias_constant'}{$j} = $2; "${1}PGFALIAS" . $j++/gise;

	# Escape quote in C style comments, only inside the comments: the strings
	# of the code between two comments must still be found.
	$self->_escape_comment_quotes() if ( index( $self->{'query'}, '/*' ) >= 0 );

	# replace all constant between quote
	$j = 0;
	my $query     = $self->{'query'};
	my %constants = %{ $self->{'keyword_constant'} || {} };
	$self->{'query'} =~ s/('[^'\n\r]+')/$self->{'keyword_constant'}{$j} = $1; 'AAKEYWCONST' . $j++ . 'AA'/ge;
	# Replacing the constants one at a time, each time from the start of the query, gives
	# the same result unless a quote is left right before a replaced constant, as in
	# ''abc': that quote can then start a new constant. Use that slower loop in this case.
	if ( $self->{'query'} =~ /'AAKEYWCONST\d+AA/ ) {
		$self->{'query'}            = $query;
		$self->{'keyword_constant'} = {%constants};
		$j                          = 0;
		while ( $self->{'query'} =~ s/('[^'\n\r]+')/AAKEYWCONST${j}AA/s ) {
			$self->{'keyword_constant'}{$j} = $1;
			$j++;
		}
	}

	# Restore quote in comments
	$self->{'query'} =~ s/SNGLQUOTE/'/gs;
	foreach my $k ( keys %{ $self->{'keyword_constant'} } ) {
		$self->{'keyword_constant'}{$k} =~ s/SNGLQUOTE/'/gs;
	}

	# Fix false positive generated by code above.
	1 while ( $self->{'query'} =~ s/(\s+AS\s+)AAKEYWCONST(\d+)AA/$1 . delete $self->{'keyword_constant'}{$2}/gise );

# Hide content of format() function when the code separator is not a single quote */
	my $i = 0;
	while ( $self->{'query'} =~
		s/\bformat\((\$(?:.*)?\$\s*)([,\)])/format\(CODEPARTB${i}CODEPARTB$2/i )
	{
		push( @{ $self->{'placeholder_values'} }, $1 );
		$i++;
	}
	my %temp_placeholder = ();
	my @temp_content =
	  split( /(CREATE(?:\s+OR\s+REPLACE)?\s+(?:FUNCTION|PROCEDURE)\s+)/i,
		$self->{'query'} );
	if ( $#temp_content > 0 ) {
		for ( my $j = 0 ; $j <= $#temp_content ; $j++ ) {
			next
			  if ( $temp_content[$j] =~ /^CREATE/i or $temp_content[$j] eq '' );

			# Replace single quote code delimiter into $PGFDLM$
			if ( $temp_content[$j] !~
				s/(\s+AS\s+)'(\s+.*?;\s*)'/$1\$PGFDLM\$$2\$PGFDLM\$/is )
			{
				$temp_content[$j] =~
				  s/(\s+AS\s+)'(\s+.*?END[;]*\s*)'/$1\$PGFDLM\$$2\$PGFDLM\$/is;
			}

	  # Fix case where code separator with $ is associated to begin/end keywords
			$temp_content[$j] =~ s/([^\s]+\$)(BEGIN\s)/$1 $2/igs;
			$temp_content[$j] =~ s/(\sEND)(\$[^\s]+)/$1 $2/igs;

			# Search the language and the code separator of the function
			# without the code following a CREATE/DROP LANGUAGE, that code
			# must not be removed from the query.
			my $fct_code = $temp_content[$j];
			$fct_code =~ s/(CREATE|DROP)\s+LANGUAGE\s+[^;]+;.*//is;
			my $fctname = '';
			if ( $fct_code =~ /^([^\s\(]+)/ ) {
				$fctname = lc($1);
			}
			next if ( !$fctname );
			my $language = 'sql';
			if ( $fct_code =~ /\s+LANGUAGE\s+[']*([^'\s;]+)[']*/is ) {
				$language = lc($1);
				if ( $language =~ /AAKEYWCONST(\d+)AA/i ) {
					$language = lc( $self->{'keyword_constant'}{$1} );
					$language =~ s/'//g;
				}
			}

			# The name of an internal function, in a string or a dollar
			# quoted string, must not be changed
			if ( $language =~ /^internal$/i ) {
				if ( $temp_content[$j] =~
					s/AS ('[^\']+'|(\$(?:(?:[A-Za-z_]|[^\x00-\x7F])(?:\w|[^\x00-\x7F])*)?\$)[^\$]*?\2)/AS CODEPARTB${i}CODEPARTB/is )
				{
					push( @{ $self->{'placeholder_values'} }, $1 );
					$i++;
				}
			}

			# C function language with AS obj_file [, link_symbol]
			elsif ( $language =~ /^c$/i ) {
				if ( $temp_content[$j] =~
s/AS ('[^\']+')(?:\s*,\s*('[^\']+'|AAKEYWCONST\d+AA))?/AS CODEPARTB${i}CODEPARTB/is
				  )
				{
					push( @{ $self->{'placeholder_values'} },
						defined $2 ? "$1, $2" : $1 );
					$i++;
				}
			}

			# if the function language is not SQL or PLPGSQL
			elsif ( $language !~ /^(?:plpg)?sql$/ ) {

				# Try to find the code separator
				my $tmp_str = $fct_code;
				while ( $tmp_str =~ s/\s+AS\s+([^\s]+)\s+//is ) {
					my $code_sep = quotemeta($1);
					foreach my $k ( @{ $self->{'keywords'} } ) {
						last if ( $code_sep =~ s/\b$k$//i );
					}
					next if ( !$code_sep );
					if ( $tmp_str =~ /\s+$code_sep[\s;]+/ ) {
						while ( $temp_content[$j] =~
							s/($code_sep(?:.+?)$code_sep)/CODEPART${i}CODEPART/s
						  )
						{
							push( @{ $self->{'placeholder_values'} }, $1 );
							$i++;
						}
						last;
					}
				}
			}
		}
	}
	$self->{'query'} = join( '', @temp_content );

	# Replace all dollar-quoted string constants, $$...$$ or $tag$...$tag$,
	# on one or several lines, by a placeholder so that their content is not
	# changed. The ones that are not string constants are left untouched:
	# the code bodies introduced by AS (function body) or DO (anonymous
	# block, with an optional LANGUAGE clause), the keyword and the opening
	# delimiter can be separated by a newline, and the MySQL DELIMITER $$
	# directive. The query is read from left to right to know which closing
	# delimiter ends a code body, the dollar quotes in comments, quoted
	# strings or identifiers are skipped.
	$self->{'query'} = $self->_hide_dollar_constants( $self->{'query'}, \$j );

        # Store values of code that must not be changed following the given placeholder
	if ( $self->{'placeholder'} ) {
		if ( !$self->{'multiline'} ) {
			while ( $self->{'query'} =~
				s/($self->{ 'placeholder' })/PLACEHOLDER${i}PLACEHOLDER/ )
			{
				push( @{ $self->{'placeholder_values'} }, $1 );
				$i++;
			}
		}
		else {
			while ( $self->{'query'} =~
				s/($self->{ 'placeholder' })/PLACEHOLDER${i}PLACEHOLDER/s )
			{
				push( @{ $self->{'placeholder_values'} }, $1 );
				$i++;
			}
		}
	}

	# Replace dynamic code with placeholder
	$self->_remove_dynamic_code( \$self->{'query'}, $self->{'separator'} );

	# Replace operator with placeholder
	$self->_quote_operator( \$self->{'query'} );

	# Replace comment with not quote delimiter with placeholder
	$self->_quote_comment_stmt( \$self->{'query'} );

	return $self->{'query'};
}

=head2 _protect_string_quotes

Replace the doubled quotes '' inside the string constants of a query by
PGFESCQ1, so that the constants are later recognized as a whole and are
not split into several ones. The query is read from left to right,
following the PostgreSQL rules: inside a string constant opened by a
single quote, '' is an escaped quote and a single ' ends the constant. A
constant whose text ends with escaped quotes, like 'a '''', is therefore
never split. Comments, quoted identifiers and dollar quoted constants are
skipped: the quotes they contain are not those of the code. In the code
body introduced by AS (function body) or DO (anonymous block), the string
constants are still searched. The quotes inside a dollar quoted constant
are hidden by SNGLQUOTE, they are restored with the ones of the comments.

=cut

sub _protect_string_quotes {
	my ( $self, $q, $in_body ) = @_;

	my $out = '';
	my $len = length $q;
	my $i   = 0;
	while ( $i < $len ) {
		my $c = substr( $q, $i, 1 );

		# line comment: hide its quotes, they are not those of the code and
		# are restored with the ones of the dollar quoted constants
		if ( $c eq '-' and substr( $q, $i, 2 ) eq '--' ) {
			my $e = index( $q, "\n", $i );
			$e = $len if $e < 0;
			my $comment = substr( $q, $i, $e - $i );
			$comment =~ s/'/SNGLQUOTE/g;
			$out .= $comment;
			$i = $e;
			next;
		}

		# C style comment
		if ( $c eq '/' and substr( $q, $i, 2 ) eq '/*' ) {
			my $e = index( $q, '*/', $i + 2 );
			$e = ( $e < 0 ) ? $len : $e + 2;
			my $comment = substr( $q, $i, $e - $i );
			$comment =~ s/'/SNGLQUOTE/g;
			$out .= $comment;
			$i = $e;
			next;
		}

		# quoted identifier
		if ( $c eq '"' ) {
			my $e = $i + 1;
			while ( $e < $len and substr( $q, $e, 1 ) ne '"' ) { $e++ }
			$e++ if $e < $len;
			$out .= substr( $q, $i, $e - $i );
			$i = $e;
			next;
		}

		# dollar quote delimiter, not in an identifier (price$net) nor a
		# number (1$f$), and not a MySQL DELIMITER directive
		if ( $c eq '$'
			and ( $i == 0 or substr( $q, $i - 1, 1 ) !~ /[\w\$]/ )
			and substr( $q, $i ) =~ /^(\$(?!\d)\w*\$)/ )
		{
			my $tok   = $1;
			my $close = index( $q, $tok, $i + length($tok) );
			if ( $close < 0 ) {
				$out .= $tok;
				$i += length($tok);
				next;
			}
			my $content = substr( $q, $i + length($tok), $close - $i - length($tok) );

			# code body of a function or of a DO block: its constants are
			# still searched
			if ( $in_body or substr( $out, -200 ) =~ /(?:\bAS|\bDO(?:\s+LANGUAGE\s+\w+)?)\s+\z/is ) {
				$out .= $tok . $self->_protect_string_quotes( $content, 1 ) . $tok;
			}
			else {
				$content =~ s/'/SNGLQUOTE/g;
				$out .= $tok . $content . $tok;
			}
			$i = $close + length($tok);
			next;
		}

		# string constant: '' is an escaped quote, a single ' ends it
		if ( $c eq "'" ) {
			my $start = $i;
			$i++;
			while ( $i < $len ) {
				if ( substr( $q, $i, 1 ) eq "'" ) {
					if ( $i + 1 < $len and substr( $q, $i + 1, 1 ) eq "'" ) {
						$i += 2;
					}
					else {
						$i++;
						last;
					}
				}
				else {
					$i++;
				}
			}
			my $str = substr( $q, $start, $i - $start );
			if ( length($str) >= 2 and substr( $str, -1 ) eq "'" ) {
				my $inner = substr( $str, 1, -1 );
				if ( $inner eq '' ) {

					# empty string constant
					$out .= 'PGFESCQ1';
				}
				else {
					$inner =~ s/''/PGFESCQ1/g;
					$out .= "'" . $inner . "'";
				}
			}
			else {
				$out .= $str;
			}
			next;
		}

		$out .= $c;
		$i++;
	}
	return $out;
}

=head2 _hide_dollar_constants

Replace the dollar-quoted string constants of a query by AAKEYWCONSTnAA
placeholders, the content is stored in $self->{'keyword_constant'}. The
dollar-quoted code bodies of functions and DO blocks are kept, see query().
In a code body, only the constants on a single line are replaced, the ones
on several lines are often dynamic queries that are formatted.
The second parameter is a reference to the counter of the placeholders.

=cut

sub _hide_dollar_constants {
	my ( $self, $str, $count, $in_body ) = @_;

	my $out   = '';
	my $delim = '';    # statement delimiter set by a MySQL DELIMITER
	pos($str) = 0;
	while (
		$str =~ m{\G(.*?)(
			  --[^\n]*                                # comment
			| /\*.*?\*/                               # C style comment
			| '[^']*'                                 # string
			| "[^"]*"                                 # quoted identifier
			| \bDELIMITER[ \t]+\S+                    # MySQL delimiter
			| (?<![\w\$])(?:[A-Za-z_]|[^\x00-\x7F])(?:\w|[^\x00-\x7F])*\$(?:\w|[^\x00-\x7F]|\$)*  # identifier containing a dollar sign
			| (?:(?<![\w\$])|(?<=\$\d)|(?<=\$\d\d))      # not in an identifier,
			  \$(?:(?:[A-Za-z_]|[^\x00-\x7F])(?:\w|[^\x00-\x7F])*)?\$                    # dollar quote delimiter
		)}gcsix
	  )
	{
		my ( $before, $tok ) = ( $1, $2 );
		$out .= $before;
		my $end = pos($str);
		if ( $tok !~ /^\$/ ) {
			if ( $tok =~ /^DELIMITER[ \t]+(\S+)/i ) {
				$delim = ( $1 eq ';' ) ? '' : $1;
			}
			$out .= $tok;
			next;
		}

		# MySQL statement delimiter
		if ( $delim ne '' and $tok eq $delim ) {
			$out .= $tok;
			next;
		}

		# Like PostgreSQL, a dollar-quoted string ends at the first
		# occurrence of its delimiter, whatever precedes it: an identifier
		# (price$net$f$), a number (1$f$) or a comment (-- text$f$).
		my $close = index( $str, $tok, $end );

		# Code body of a function or of a DO block, its content is kept
		# to be formatted, only the constants it contains are replaced.
		if ( $close >= 0
			and substr( $out, -200 ) =~ /(?:\bAS|\bDO(?:\s+LANGUAGE\s+\w+)?)\s+$/is )
		{
			my $body = $self->_hide_dollar_constants( substr( $str, $end, $close - $end ), $count, 1 );

			# The closing delimiter is moved on its own line when it is
			# glued to the code, to not be read as part of a word or of
			# a comment by the tokenizer.
			$body .= "\n" if ( $body =~ /\S\z/ );
			$out .= $tok . $body . $tok;
			pos($str) = $close + length($tok);
			next;
		}

		# String constant, kept as is when it is not terminated. In a code
		# body, a constant on several lines is often a dynamic query, like
		# with EXECUTE or format(), that is formatted: only the constants on
		# a single line are kept.
		if (
			$close < 0
			or (
				$in_body
				and substr( $str, $end, $close - $end ) !~ /^[ ]*\S[^\n\r]*$/
			)
		  )
		{
			$out .= $tok;
			next;
		}
		my $constant = $tok . substr( $str, $end, $close + length($tok) - $end );
		$self->{'keyword_constant'}{$$count} = $constant;
		$out .= 'AAKEYWCONST' . $$count . 'AA';
		$$count++;
		pos($str) = $close + length($tok);
	}
	$out .= substr( $str, pos($str) // 0 );

	return $out;
}

=head2 content

Accessor to content of results. Must be called after $object->beautify().

This can be either plain text or html following the format asked by the
client with the $object->format() method.

=cut

sub content {
	my $self      = shift;
	my $new_value = shift;

	$self->{'content'} = $new_value if defined $new_value;

	# Indentation of the last line started by the json_build_object layout
	$self->_json_layout_indent() if ( !defined $new_value );

	$self->_hide_literal_parentheses();
	$self->{'content'} =~ s/\(\s+\(/\(\(/gs;
	$self->_restore_literal_parentheses();

	# Replace placeholders with their original dynamic code
	$self->_restore_dynamic_code( \$self->{'content'} );

	# Replace placeholders with their original operator
	$self->_restore_operator( \$self->{'content'} );

	# Replace placeholders with their original string
	$self->_restore_comment_stmt( \$self->{'content'} );

	# Replace placeholders by their original values
	if ( $#{ $self->{'placeholder_values'} } >= 0 ) {
		$self->{'content'} =~
		  s/PLACEHOLDER(\d+)PLACEHOLDER/$self->{ 'placeholder_values' }[$1]/igs;
		$self->{'content'} =~
s/CODEPART[B]*(\d+)CODEPART[B]*/$self->{ 'placeholder_values' }[$1]/igs;
	}

	#$self->{'content'} =~ s/PGFALIAS(\d+)/$self->{ 'alias_constant' }{$1}/gs;

	1 while ( $self->{'content'} =~ s/AAKEYWCONST(\d+)AA/delete $self->{'keyword_constant'}{$1}/gse );

	# The text of a COMMENT is hidden before the string or the code around it,
	# its placeholder is only visible now that this string or code is restored
	$self->_restore_dynamic_code( \$self->{'content'} );

	$self->{'content'} =~ s/PGFALIAS(\d+)/$self->{ 'alias_constant' }{$1}/gs;

	# Replace any BSLHPGF by \\
	$self->{'content'} =~ s/BSLHPGF/\\\\/g;

	# Replace any PGFBSLHQ by \'
	$self->{'content'} =~ s/PGFBSLHQ/\\'/g;

	# Replace any $PGFDLM$ by code delimiter '
	$self->{'content'} =~ s/\$PGFDLM\$/'/g;

	# Replace any PGFESCQ1 by ''
	$self->{'content'} =~ s/PGFESCQ1/''/g;

	# Replace any PGFESCQ2 by ""
	$self->{'content'} =~ s/PGFESCQ2/""/g;

	# Restore double quoted identifiers hidden by _protect_quoted_identifiers()
	$self->{'content'} =~ s/PGFQIDENT(\d+)/$self->{'qident_constant'}[$1]/gi
	  if ( $#{ $self->{'qident_constant'} } >= 0 );

	if ( $self->{'vertical_align'} && $self->{'format'} eq 'text' ) {
		$self->{'content'} =
		  $self->_align_create_table_columns( $self->{'content'} );
	}

	# Restore the nested comments hidden by _hide_nested_comments()
	if ( @{ $self->{'nested_comments'} || [] } ) {
		$self->{'content'} =~ s{/\*PGFNESTCMT(\d+)E\*/}{
			my $c = $self->{'nested_comments'}[$1];
			if ( $self->{'format'} eq 'html' ) {
				$c =~ s/&/&amp;/g; $c =~ s/</&lt;/g; $c =~ s/>/&gt;/g;
			}
			$c;
		}ge;
	}

	# Remove the markers set by _json_layout() to keep a line break between
	# two opening parentheses, they stay in the content so that the merge of
	# these parentheses above never applies, even if called several times.
	( my $content = $self->{'content'} ) =~ s/\x{1}//g;

	return $content;
}

=head2 _hide_literal_parentheses

Hide the parentheses of the strings on several lines, which are not replaced by
a placeholder like the other ones, of the quoted identifiers and of the comments
from the replacements done on the whole content. A string after AS is the code
of a function. They are restored with _restore_literal_parentheses().

=cut

sub _hide_literal_parentheses {
	my $self = shift;

	$self->{'content'} =~ s{(\bAS\s+'[^']*')|('[^']*'|"[^"]*"|--[^\n]*|/\*.*?\*/)}{
		my ( $code, $str ) = ( $1, $2 );
		$str =~ tr/()/\x0e\x0f/ if ( defined $str );
		defined $code ? $code : $str;
	}gise;
}

sub _restore_literal_parentheses {
	my $self = shift;

	$self->{'content'} =~ tr/\x0e\x0f/()/;
}

=head2 highlight_code

Makes result html with styles set for highlighting.

=cut

sub highlight_code {
	my ( $self, $token, $last_token, $next_token ) = @_;

	# Do not use uninitialized variable
	$last_token //= '';
	$next_token //= '';

	# Colorize operators
	if ( exists $self->{'dict'}->{'symbols'}{$token} ) {
		return '<span class="sy0">' . $self->{'dict'}->{'symbols'}{$token} . '</span>';
	}

	# lowercase/uppercase keywords taking care of function with same name,
	# ARRAY ( subquery ) keeps the keyword case
	if (
		$self->_is_keyword( $token, $next_token, $last_token )
		&& (  !$self->_is_function( $token, $last_token, $next_token )
			|| $next_token ne '('
			|| uc($token) eq 'ARRAY' )
	  )
	{
		if ( $self->{'uc_keywords'} == 1 ) {
			$token = '<span class="kw1_l">' . $token . '</span>';
		}
		elsif ( $self->{'uc_keywords'} == 2 ) {
			$token = '<span class="kw1_u">' . $token . '</span>';
		}
		elsif ( $self->{'uc_keywords'} == 3 ) {
			$token = '<span class="kw1_c">' . $token . '</span>';
		}
		else {
			$token = '<span class="kw1">' . $token . '</span>';
		}
		return $token;
	}

	# Colorize identifiers (schema, table, column and alias names) when the
	# identifier-case option is enabled. The case change itself has already
	# been applied to the token text in _add_token (component wise, so quoted
	# parts are preserved); here we only wrap it for colorization. The plain
	# kw2 class is used on purpose: a text-transform class (kw2_u/_l/_c) would
	# override the baked case and wrongly re-case quoted identifiers.
	if (
		    $self->{'uc_identifiers'}
		and $token =~ /[^\W\d]/
		and !$self->_is_keyword( $token, $next_token, $last_token )
		and !$self->_is_function( $token, $last_token, $next_token )
		and !$self->_is_type( $token, $last_token, $next_token )
		and !$self->_is_constant($token)
		and !$self->_is_comment($token)
	  )
	{
		$token = '<span class="kw2">' . $token . '</span>';
		return $token;
	}

  # lowercase/uppercase known functions or words followed by an open parenthesis
  # if the token is not a keyword, an open parenthesis or a comment
	if (
		(
			   $self->_is_function( $token, $last_token, $next_token )
			&& $next_token eq '('
		)
		|| (   !$self->_is_keyword( $token, $next_token, $last_token )
			&& $next_token ne '('
			&& $token ne '('
			&& !$self->_is_comment($token) )
	  )
	{
		if ( $self->{'uc_functions'} == 1 ) {
			$token = '<span class="kw2_l">' . $token . '</span>';
		}
		elsif ( $self->{'uc_functions'} == 2 ) {
			$token = '<span class="kw2_u">' . $token . '</span>';
		}
		elsif ( $self->{'uc_functions'} == 3 ) {
			$token = '<span class="kw2_c">' . $token . '</span>';
		}
		elsif ( $token eq ')' ) {
			$token = '<span class="br0">' . $token . '</span>';
		}
		else {
			$token = '<span class="kw2">' . $token . '</span>';
		}
		return $token;
	}

	# Colorize STDIN/STDOUT in COPY statement
	if ( grep( /^\Q$token\E$/i, @{ $self->{'dict'}->{'copy_keywords'} } ) ) {
		if ( $self->{'uc_keywords'} == 1 ) {
			$token = '<span class="kw3_!">' . $token . '</span>';
		}
		elsif ( $self->{'uc_keywords'} == 2 ) {
			$token = '<span class="kw3_u">' . $token . '</span>';
		}
		elsif ( $self->{'uc_keywords'} == 3 ) {
			$token = '<span class="kw3_c">' . $token . '</span>';
		}
		else {
			$token = '<span class="kw3">' . $token . '</span>';
		}
		return $token;
	}

	# Colorize parenthesis
	if ( grep( /^\Q$token\E$/i, @{ $self->{'dict'}->{'brackets'} } ) ) {
		$token = '<span class="br0">' . $token . '</span>';
		return $token;
	}

	# Colorize comment
	if ( $self->_is_comment($token) ) {
		$token = '<span class="br1">' . $token . '</span>';
		return $token;
	}

	# Colorize numbers
	$token =~ s/\b(\d+)\b/<span class="nu0">$1<\/span>/igs;

	# Colorize string
	$token =~ s/('.*?(?<!\\)')/<span class="st0">$1<\/span>/gs;
	$token =~ s/(`[^`]*`)/<span class="st0">$1<\/span>/gs;

	return $token;
}

=head2 _copy_data_re

Return the regular expression matching the data of the COPY FROM STDIN
statements chained with \; in the given text: one block of data ended by
a \. line for each COPY FROM STDIN, like psql reads them.

=cut

sub _copy_data_re {
	my ( $self, $header ) = @_;

	my $n = () = $header =~ /\bFROM\s+(?:STDIN|STDOUT)\b/gi;
	$n ||= 1;
	return qr/(?:.*?^\\\.[ \t]*$){$n}/msi;
}

=head2 tokenize_sql

Splits input SQL into tokens

Code lifted from SQL::Beautify

=cut

=head2 _reset_query_state

Initialize the storage of the values hidden behind placeholders during the
formatting of a query: constants, aliases, quoted identifiers, dynamic code
and comments. Called by new() and each time a new query is set by query().

=cut

sub _reset_query_state {
	my $self = shift;

	# Array to store placeholders values
	$self->{'placeholder_values'} = [];

	# Hash to store dynamic code
	$self->{'dynamic_code'} = {};
	$self->{'idx_code'}     = 0;

	# Hash to store and preserve constants
	$self->{'keyword_constant'} = {};

	# Hash to store and preserve aliases between double quote
	$self->{'alias_constant'} = {};

	# Array to store and preserve double quoted identifiers containing
	# a single quote or a doubled double quote
	$self->{'qident_constant'} = [];

	# Comments hidden by _remove_comments() and _quote_comment_stmt()
	$self->{'comments'} = {};
	delete $self->{'comment_str'};

	# Nested C style comments hidden by _hide_nested_comments()
	$self->{'nested_comments'} = [];
}

=head2 _escape_estring_quotes

With standard conforming strings, the default in PostgreSQL, a backslash is
only an escape character in the E'' strings: 'foo\' is a complete string.
Replace the escaped quotes \' of the E'' strings only by the PGFBSLHQ
placeholder. The comments, quoted identifiers and other strings are skipped.

=cut

sub _escape_estring_quotes {
	my $self = shift;

	my $q   = $self->{'query'};
	my $out = '';
	pos($q) = 0;
	while ( pos($q) < length($q) ) {
		if ( $q =~ m{\G((?<![\w\$])[Ee]')((?:[^'\\]|\\.|'')*)'}gcs ) {
			my ( $start, $str ) = ( $1, $2 );
			$str =~ s/\\'/PGFBSLHQ/g;
			$out .= $start . $str . "'";
			next;
		}
		if (
			$q =~ m{\G(
				  '(?:[^']|'')*'
				| "(?:[^"]|"")*"
				| --[^\n]*
				| /\*.*?\*/
				| [^'"/\-Ee]+
			)}gcsx
		  )
		{
			$out .= $1;
			next;
		}
		$q =~ m{\G(.)}gcs;
		$out .= $1;
	}
	$self->{'query'} = $out;
}

=head2 _escape_comment_quotes

Replace the single quotes in the C style comments of the query by the
SNGLQUOTE placeholder, restored after the extraction of the strings. The
strings, quoted identifiers and single line comments are skipped, the code
of the dollar quoted function bodies is searched.

=cut

sub _escape_comment_quotes {
	my $self = shift;

	my $q   = $self->{'query'};
	my $out = '';
	pos($q) = 0;
	while ( pos($q) < length($q) ) {
		if (
			$q =~ m{\G(
				  [Ee]'(?:[^'\\]|\\.|'')*'
				| '(?:[^']|'')*'
				| "(?:[^"]|"")*"
				| --[^\n]*
				| [^'"/\-Ee]+
			)}gcsx
		  )
		{
			$out .= $1;
			next;
		}
		if ( $q =~ m{\G(/\*.*?\*/)}gcs ) {
			( my $c = $1 ) =~ s/'/SNGLQUOTE/g;
			$out .= $c;
			next;
		}
		$q =~ m{\G(.)}gcs;
		$out .= $1;
	}
	$self->{'query'} = $out;
}

=head2 _hide_nested_comments

PostgreSQL allows nested C style comments, /* a /* b */ c */, while the
parser of the query ends a comment at the first */. Replace the comments
containing a nested comment by a placeholder restored unchanged by
content(). The strings, quoted identifiers, dollar quoted strings and single
line comments are skipped.

=cut

sub _hide_nested_comments {
	my $self = shift;

	return if ( $self->{'query'} !~ m{/\*[^\0]*/\*} );

	my $q   = $self->{'query'};
	my $out = '';
	pos($q) = 0;
	while ( pos($q) < length($q) ) {
		if (
			$q =~ m{\G(
				  [Ee]'(?:[^'\\]|\\.|'')*'
				| '(?:[^']|'')*'
				| "(?:[^"]|"")*"
				| (\$(?:(?:[A-Za-z_]|[^\x00-\x7F])(?:\w|[^\x00-\x7F])*)?\$).*?\2
				| --[^\n]*
				| [^'"\$/\-Ee]+
			)}gcsx
		  )
		{
			$out .= $1;
			next;
		}
		if ( $q =~ m{\G/\*}gc ) {
			my $start = pos($q) - 2;
			my ( $depth, $max ) = ( 1, 1 );
			while ( $depth and $q =~ m{\G.*?(/\*|\*/)}gcs ) {
				$depth += ( $1 eq '/*' ) ? 1 : -1;
				$max = $depth if ( $depth > $max );
			}
			if ($depth) {

				# Not ended comment: keep the end of the query unchanged
				$out .= substr( $q, $start );
				last;
			}
			my $cmt = substr( $q, $start, pos($q) - $start );
			if ( $max > 1 ) {
				push( @{ $self->{'nested_comments'} }, $cmt );
				# A C style comment for the parser: it is written and removed
				# like the other comments
				$out .= '/*PGFNESTCMT' . $#{ $self->{'nested_comments'} } . 'E*/';
			}
			else {
				$out .= $cmt;
			}
			next;
		}
		$q =~ m{\G(.)}gcs;
		$out .= $1;
	}
	$self->{'query'} = $out;
}

=head2 _protect_quoted_identifiers

Replace double quoted identifiers that contain a single quote or a doubled
double quote, like "'" or """", by a placeholder. The query is walked from
left to right so that quotes inside comments, string literals and other
identifiers are never taken as identifier delimiters. The placeholders are
restored at the end of beautify().

=cut

sub _protect_quoted_identifiers {
	my $self = shift;

	return if ( index( $self->{'query'}, '"' ) < 0 );

	my $out = '';
	while (
		$self->{'query'} =~ m{\G(
			--[^\n]*                     # single line comment
			| /\*.*?\*/                  # C style comment
			| (?<!\w)[Ee]'(?:[^'\\]|\\.|'')*'  # escape string, E'...'
			| '(?:[^']|'')*'             # standard conforming string literal
			| "(?:[^"]|"")*"             # double quoted identifier
			| \w+                        # words, consumed whole
			| [^-/'"\w]+                 # anything else
			| .                          # single char
		)}gcsx
	  )
	{
		my $tok = $1;
		if ( $tok =~ /^"/
			and length($tok) > 2
			and substr( $tok, 1, -1 ) =~ /'|""/ )
		{
			push( @{ $self->{'qident_constant'} }, $tok );
			$tok = 'PGFQIDENT' . $#{ $self->{'qident_constant'} };
		}
		$out .= $tok;
	}
	$self->{'query'} = $out;
}

sub tokenize_sql {
	my $self  = shift;
	my $query = shift;

	$query ||= $self->{'query'};

	# just in case it has not been called in the main script
	$query = $self->query() if ( !$query );

	# Double quoted identifier: the backslash is not an escape character in
	# PostgreSQL, a double quote is escaped by doubling it, except with the
	# backslash_escape option.
	my $dquoted =
	  $self->{'backslash_escape'}
	  ? qr/"(?>(?:(?>[^"\\]+)|""|\\.)*)+"/
	  : qr/"(?>(?:(?>[^"]+)|"")*)+"/;

	my $copy_start = 0;
	my $re = qr{
        (
		\\;		# psql escaped semicolon: statements sent as a single query
		|
		(?:\\copy\s[^\n]*\bfrom\s+p?stdin\b[^\n]*\n.*?^\\\.[\ \t]*$)	# psql \copy from stdin and its data
		|
		(?:\\(?:[a-zA-Z_][a-zA-Z0-9_]*(?:[+!][a-zA-Z0-9_]*)*|\?|\!))(?:$|[\n]|(?=\\)|[\ \t](?:(?!\\(?:\\|pset|reset|connect|encoding|password|conninfo|cd|setenv|timing|prompt|set|unset|lo_export|lo_import|lo_list|lo_unlink|\!|copy|qecho|echo|edit|html|include_relative|include|print|out|warn|watch|write|q))[\ \t\S])*)        # psql meta-command
		|
		AAKEYWCONST\d+AA(?:\s+AAKEYWCONST\d+AA)+             # preserved multiple constants with newline
		|
		AAKEYWCONST\d+AA             # preserved constants
		|
		U&(?:AAKEYWCONST\d+AA|(?:PGFESCQ1)+|TEXTVALUE\d+E|'[^']*'|$dquoted)   # Unicode escape string or identifier, U&'...' or U&"..."
		|
		\/\/			# mysql delimiter ( $$ is handled later with PG code delimiters )
		|
		(?:\d[\d_]*(?:\.[\d_]*)?|\.\d[\d_]*)e[-+]\d[\d_]*	# scientific notation with exponents, also 4664.E+5
		|
		(?:(?{ $copy_start = pos() })COPY\s+(?:[^\s;(]+(?:\s*\([^)]*\))?|\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\))\s+FROM\s+(?:STDIN|STDOUT)\b(?:\\;|[^;])*;(??{ $self->_copy_data_re(substr($_, $copy_start, pos() - $copy_start)) }))	# COPY FROM STDIN and its data, up to the \. line, one data block for each COPY chained with \;

		|
		[^\s\(,]{1,256}\%(?:ROWTYPE|TYPE)  # single line comments, word length bounded to keep the match linear
		|
		(?:\s*--)[\ \t\S]*      # single line comments
		|
		(?:\-\|\-) # range operator "is adjacent to"
		|
		(?:\%[\d\-\*\$]*[sIL]) # format() placeholder
		|
		# Operators following the rules of the PostgreSQL lexer: a sequence of
		# operator characters, not containing the start of a comment, that can
		# end with + or - only if it contains one of ~ ! @ # % ^ & | ` ?
		(?:(?!--|/\*)[+\-*/<>=~!\@\#%^&|`?])*[~!\@\#%^&|`?](?:(?!--|/\*)[+\-*/<>=~!\@\#%^&|`?])*
		|
		(?:(?!--|/\*)[+\-*/<>=])*(?:(?!--|/\*)[*/<>=])
		|
		(?:\&\&\&|<<\->>|\|=\|)  # PostGIS n-D and trajectory operators
		|
		(?:<<<\->|<\->>>|<<\%|\%>>|<\%>|<\%|\%>|<<\->|<\->>|<\->)  # pg_trgm, pgvector and some geometry operators
		|
		(?:<\+>|<\~>|\->>|\->|<\#>|\#>>|\#>|\?\&|\@\?)  # Vector and Json Operators
		|
		(?:\#<=|\#>=|\#<>|\#<|\#=) # compares tinterval and reltime
		|
		(?:>>=|<<=) # inet operators
		|
		(?:!!|\@\@\@) # deprecated factorial and full text search  operators
		|
		(?:\|\|\/|\|\/) # square root and cube root
		|
		(?:\@\-\@|\@\@|\#\#|\#\-|<<\||\|>>|\&<\||\&<|\|\&>|\&>|<\^|>\^|\?\#|\#|\?<\||\?\-\||\?\-|\?\|\||\?\||\@>|<\@|\~=)
                                 # Geometric Operators
		|
		(?:~<=~|~>=~|~>~|~<~) # string comparison for pattern matching operator families
		|
		(?:!~~|!~~\*|~~\*|~~) # LIKE operators
		|
		(?:!~\*|!~|~\*) # regular expression operators
		|
		(?:\*=|\*<>|\*<=|\*>=|\*<|\*>) # composite type comparison operators
		|
		(?:\d+e[\+\-]\d+) # signed exponents
		|
		(?:<>|<=>|>=|<=|=>|==|!=|:=|=|!|<<|>>|<|>|\|\||\||&&|&|\-|\+|\*(?!/)|/(?!\*)|\%|~|\^|\?) # operators and tests
		|
		\.\d[\d_]*(?:e[\+\-]?\d[\d_]*)?\w*       # number without a leading zero, like .5, with trailing junk kept in the token like PostgreSQL
		|
		[\[\]\(\),;.]            # punctuation (parenthesis, comma)
		|
		\"\"(?!\"")             # empty double quoted string
		|
		"[^\"\s]+"\.[^\"\s\(\)=<>!~\*&:\|\-\+\%\^\?\@\#\[\]\{\}\.,;']+ # fqdn identifier form "schema".table or "table".column
		|
		[^\"\s=<>!~\*&\(\):\|\-\+\%\^\?\@\#\[\]\{\}\.,;']+\."[^\"\s]+" # fqdn identifier form schema."table" or table."column"
		|
		"[^\"\s]+"\."[^\"\s]+" # fqdn identifier form "schema"."table" or "table"."column"
		|
		:"[^"\s]+"	# psql variable interpolated as an identifier, :"name"
		|
		$dquoted # anything inside double quotes
		|
		`(?>(?:(?>[^`\\]+)|``|\\.)*)+` # anything inside backticks quotes, ungreedy
		|
		[EBNX]*'[^']*' # anything inside single quotes, ungreedy.
		|
		/\*[\ \t\r\n\S]*?\*/      # C style comments
		|
		# words, standard named placeholders, db.table.*, db.*
		# A @ followed by an operator character starts an operator, like @> or @@
		(?:(?>[\w:]+|\@(?![+\-*/<>=~!\@\#%^&|`?]))+(?>[\$\w:]+|\@(?![+\-*/<>=~!\@\#%^&|`?]))*(?:\.(?:\w+|\*)?)*)
		|
		(?:\$(?:[A-Za-z_]|[^\x00-\x7F])(?:\w|[^\x00-\x7F])*\$) # text delimiter, its tag can not start with a digit
                |
                (?: \$_\$ | \$\d+ | \${1,2} | \$(?:[A-Za-z_]|[^\x00-\x7F])(?:\w|[^\x00-\x7F])*\$) # dollar expressions - eg $_$ $3 $$ $BODY$
                |
                (?:\r\n){2,}                      # empty line Windows
                |
                \n{2,}                      # empty line Unix
                |
                \r{2,}                      # empty line Mac
                |
                [\t\ ]+                 # any kind of white spaces
		|
		[^\s\*\/\-\\;:,]+                 # anything else
        )
    }ismx;

	my @raw = $query =~ m{$re}simxg;

	# With keep_newline, mark the comments of the query preceded or followed
	# by an empty line, see _mark_comment_newline()
	$self->_mark_comment_newline( \@raw )
	  if ( $self->{'keep_newline'} and !defined wantarray );

	my @query = grep { /\S/ } @raw;
	if ( $self->{'keep_newline'} ) {
		@query = grep { /(?:\S|^[\r\n]+$)/ } @raw;
	}

	# A word can contain dollar signs, like the identifier price$1$, but the
	# closing delimiter of an opened dollar-quoted string glued to a word,
	# like tab$q$ in EXECUTE $q$SELECT * FROM tab$q$, is split from the word.
	my %dollar_open = ();
	for ( my $i = 0 ; $i <= $#query ; $i++ ) {
		if ( $query[$i] =~ /^\$(?:[^\$\s]*)\$$/ ) {
			if ( exists $dollar_open{ $query[$i] } ) {
				delete $dollar_open{ $query[$i] };
			} else {
				$dollar_open{ $query[$i] } = 1;
			}
		}
		elsif ( %dollar_open and $query[$i] =~ /^([^\$].*?)(\$[^\$\s]*\$)$/s
			and exists $dollar_open{$2} )
		{
			delete $dollar_open{$2};
			splice( @query, $i, 1, $1, $2 );
			$i++;
		}
	}

	# fix := operator that can not be found when attached to the variable name
	for ( my $i = 0 ; $i < $#query ; $i++ ) {
		if ( $query[$i] =~ /:$/ && $query[ $i + 1 ] =~ /^=/ ) {
			$query[$i] =~ s/:$//;
			$query[ $i + 1 ] =~ s/^/:/;
		}
	}

	# Revert position when a comment is before a comma
	# or before several consecutive comments: the comma is moved before the
	# first comment, never between two comments.
	if ( $self->{'comma'} eq 'end' ) {
		for ( my $i = 0 ; $i < ( $#query - 1 ) ; $i++ ) {
			next
			  if ( !$self->_is_comment( $query[$i] )
				or ( $i > 0 and $self->_is_comment( $query[ $i - 1 ] ) ) );

			# $i is the first comment of a run, find the token after it
			my $j = $i + 1;
			$j++ while ( $j <= $#query and $self->_is_comment( $query[$j] ) );
			if ( $j <= $#query and $query[$j] eq ',' ) {
				splice( @query, $j, 1 );
				splice( @query, $i, 0, ',' );
				$i = $j;
			}
		}
	}

	# Fix token split of negative numbers
	if ( $#query > 2 ) {
		for ( my $i = 2 ; $i <= $#query ; $i++ ) {
			if (
				$query[$i] =~ /^[\d\.]+$/ && $query[ $i - 1 ] =~ /^[\+\-]$/
				and (  $query[ $i - 2 ] =~ /$math_operators/
					or $query[ $i - 2 ] =~ /^(?:,|\(|\[)$/
					or $self->_is_keyword( $query[ $i - 2 ] ) )
			  )
			{
				$query[$i] = $query[ $i - 1 ] . $query[$i];
				$query[ $i - 1 ] = '';
			}
			elsif (
					$query[$i] =~ /^[\d\.]+[^\d\.]+$/
				and $query[ $i - 1 ] =~ /^\%$/
				and (  $query[ $i - 2 ] =~ /$math_operators/
					or $query[ $i - 2 ] =~ /^(?:,|\(|\[)$/
					or $self->_is_keyword( $query[ $i - 2 ] )
					or $self->_is_type( $query[ $i - 2 ] ) )
			  )
			{
				$query[$i] = $query[ $i - 1 ] . $query[$i];
				$query[ $i - 1 ] = '';
			}
			elsif ($query[$i - 1] =~ /\$\w+$/ and $query[$i] eq '$')
			{
				$query[$i - 1] =~ s/(\$\w+)$//;
				$query[$i] = $1 . $query[$i];
			}
		}
	}
	@query = grep( !/^$/, @query );

	#print STDERR "DEBUG KWDLIST: ", join(' | ', @query), "\n";

	return @query if (wantarray);

	$self->{'_tokens'} = \@query;
}

=head2 _parse_create_table_column

Parse one single-line CREATE TABLE column definition into the parts needed by
vertical alignment. A trailing comment is stored separately from the SQL.
Returns undef for table constraints, embedded comments, multiline input, and
definitions that do not contain both a column name and a data type.

This method only analyzes input. It does not change the formatted SQL.

=cut

sub _parse_create_table_column {
	my ( $self, $line ) = @_;

	return if ( !defined $line || $line !~ /\S/ || $line =~ /[\r\n]/ );

	my ($indent) = $line =~ /^(\s*)/;
	my $definition = $line;
	$definition =~ s/^\s+|\s+$//g;

	my @tokens = $self->tokenize_sql($definition);

	# A trailing comment belongs to the complete column definition rather than
	# to its data type or constraints. Store it separately so the SQL can be
	# aligned first and comments can be placed in their own output column.
	my $comment = '';
	if ( @tokens && $self->_is_comment( $tokens[-1] ) ) {
		$comment = pop @tokens;
		$comment =~ s/^\s+//;
	}

	# Comments embedded in the middle of a definition remain unsupported. They
	# can affect SQL structure, so preserving the original line is safer than
	# attempting to rearrange it.
	return if ( grep { $self->_is_comment($_) } @tokens );

	my $comma = '';
	if ( @tokens && $tokens[-1] eq ',' ) {
		pop @tokens;
		$comma = ',';
	}

	return if ( @tokens < 2 );

	my $name = shift @tokens;

	# These tokens start table-level definitions rather than column definitions.
	my %table_constraint = map { $_ => 1 } qw(
	  CHECK CONSTRAINT EXCLUDE FOREIGN LIKE PRIMARY UNIQUE
	);
	return if ( $name !~ /^"/ && $table_constraint{ uc($name) } );
	return if ( $name =~ /^(?:[\[\](),;])$/ );

	# A column's data type ends at the first top-level column constraint. Tokens
	# inside type modifiers, such as numeric(10, 2), must remain part of the type.
	my %column_constraint = map { $_ => 1 } qw(
	  CHECK COLLATE COMPRESSION CONSTRAINT DEFAULT GENERATED IDENTITY NOT NULL
	  PRIMARY REFERENCES STORAGE UNIQUE
	);

	my $parenthesis_depth = 0;
	my $bracket_depth     = 0;
	my $constraint_index  = scalar @tokens;

	for my $index ( 0 .. $#tokens ) {
		my $token = $tokens[$index];

		if (
			$parenthesis_depth == 0
			&& $bracket_depth == 0
			&& $column_constraint{ uc($token) }
		  )
		{
			$constraint_index = $index;
			last;
		}

		$parenthesis_depth++ if ( $token eq '(' );
		$parenthesis_depth--
		  if ( $token eq ')' && $parenthesis_depth > 0 );
		$bracket_depth++ if ( $token eq '[' );
		$bracket_depth-- if ( $token eq ']' && $bracket_depth > 0 );
	}

	my @declaration_tokens =
	  $constraint_index > 0 ? @tokens[ 0 .. $constraint_index - 1 ] : ();
	my @remainder_tokens =
	  $constraint_index <= $#tokens ? @tokens[ $constraint_index .. $#tokens ] : ();

	return if ( !@declaration_tokens );

	# Keep an immediately following PRIMARY KEY or UNIQUE with the declaration.
	# This supports the intended visual grouping without reordering SQL tokens.
	if (
		@remainder_tokens >= 2
		&& uc( $remainder_tokens[0] ) eq 'PRIMARY'
		&& uc( $remainder_tokens[1] ) eq 'KEY'
	  )
	{
		push @declaration_tokens, splice( @remainder_tokens, 0, 2 );
	}
	elsif ( @remainder_tokens && uc( $remainder_tokens[0] ) eq 'UNIQUE' ) {
		push @declaration_tokens, shift @remainder_tokens;
	}

	return {
		indent             => $indent,
		name               => $name,
		declaration_tokens => \@declaration_tokens,
		remainder_tokens   => \@remainder_tokens,
		comma              => $comma,
		comment            => $comment,
	};
}

=head2 _render_sql_tokens

Render a list of SQL tokens as one compact, single-line SQL fragment.

This helper is intentionally limited to the fragments produced by
_parse_create_table_column(). It preserves token order and only decides where
spaces belong. It does not perform alignment or change keyword casing.

=cut

sub _render_sql_tokens {
	my ( $self, $tokens ) = @_;

	return '' if ( !$tokens || !@{$tokens} );

	my %space_before_parenthesis = map { $_ => 1 } qw(
	  AS CHECK DEFAULT IN REFERENCES
	);

	my $rendered = '';

	for my $index ( 0 .. $#{$tokens} ) {
		my $token           = $tokens->[$index];
		my $previous_token  = $index > 0 ? $tokens->[ $index - 1 ] : undef;
		my $before_previous = $index > 1 ? $tokens->[ $index - 2 ] : undef;

		if ( !defined $previous_token ) {
			$rendered = $token;
			next;
		}

		# Closing punctuation, casts, and array suffixes attach directly to the
		# preceding token. Tokens immediately inside parentheses and brackets do
		# not receive a leading space either.
		if (
			   $token =~ /^(?:\)|\]|,|;)$/
			|| $token =~ /^::/
			|| $previous_token eq '('
			|| $previous_token eq '['
			|| $token eq '['
		  )
		{
			$rendered .= $token;
			next;
		}

		if ( $token eq '(' ) {
			my $force_space =
			     $space_before_parenthesis{ uc($previous_token) }
			  || (    defined $before_previous
				  && uc($before_previous) eq 'REFERENCES' );

			# Preserve pgFormatter's existing parenthesis policy: known functions
			# and data types stay attached, while unknown names keep a space unless
			# --no-space-function was requested.
			my $attach_parenthesis =
			     $self->{'no_space_function'}
			  || $self->_is_function($previous_token)
			  || $self->_is_type($previous_token);

			$rendered .=
			  ( $force_space || !$attach_parenthesis ? ' ' : '' ) . $token;
			next;
		}

		$rendered .= ' ' . $token;
	}

	return $rendered;
}

=head2 _pad_right

Pad a string with spaces until it reaches the requested width.

The helper returns the original string unchanged when it is already at least as
wide as the requested width. Alignment uses spaces deliberately: tabs would
make the result depend on the tab width configured by the editor displaying the
SQL.

=cut

sub _pad_right {
	my ( $self, $value, $width ) = @_;

	$value = '' if ( !defined $value );
	$width = length($value) if ( !defined $width );

	my $padding = $width - length($value);
	return $value if ( $padding <= 0 );

	return $value . ( ' ' x $padding );
}

=head2 _align_create_table_column_keyword

Align a top-level keyword within the remainder of parsed CREATE TABLE columns.

For every matching row, the tokens before the keyword are treated as a prefix.
Shorter prefixes are padded so the keyword starts in the same output column.
Keywords nested inside parentheses or array brackets are ignored.

The method updates the rendered remainder stored in each matching row. It does
not reorder tokens or affect rows that do not contain the requested keyword.

=cut

sub _align_create_table_column_keyword {
	my ( $self, $rows, $keyword ) = @_;

	return if ( !$rows || !@{$rows} || !defined $keyword || $keyword eq '' );

	my $keyword_upper = uc($keyword);
	my $prefix_width  = 0;
	my @matches;

	for my $row ( @{$rows} ) {
		next if ( exists $row->{'original'} );

		my $tokens = $row->{'remainder_tokens'};
		next if ( !$tokens || !@{$tokens} );

		my $parenthesis_depth = 0;
		my $bracket_depth     = 0;
		my $keyword_index;

		for my $index ( 0 .. $#{$tokens} ) {
			my $token = $tokens->[$index];

			if (
				$parenthesis_depth == 0
				&& $bracket_depth == 0
				&& uc($token) eq $keyword_upper
			  )
			{
				$keyword_index = $index;
				last;
			}

			$parenthesis_depth++ if ( $token eq '(' );
			$parenthesis_depth--
			  if ( $token eq ')' && $parenthesis_depth > 0 );
			$bracket_depth++ if ( $token eq '[' );
			$bracket_depth-- if ( $token eq ']' && $bracket_depth > 0 );
		}

		next if ( !defined $keyword_index );

		my @prefix_tokens =
		  $keyword_index > 0 ? @{$tokens}[ 0 .. $keyword_index - 1 ] : ();
		my @clause_tokens = @{$tokens}[ $keyword_index .. $#{$tokens} ];

		my $prefix = $self->_render_sql_tokens( \@prefix_tokens );
		my $clause = $self->_render_sql_tokens( \@clause_tokens );

		my $current_width = length($prefix);
		$prefix_width = $current_width if ( $current_width > $prefix_width );

		push @matches,
		  {
			row    => $row,
			prefix => $prefix,
			clause => $clause,
		  };
	}

	return if ( @matches < 2 );

	for my $match (@matches) {
		my $prefix = $match->{'prefix'};

		if ( length($prefix) ) {
			$match->{'row'}->{'remainder'} =
			  $self->_pad_right( $prefix, $prefix_width )
			  . ' '
			  . $match->{'clause'};
		}
		else {
			$match->{'row'}->{'remainder'} =
			  ( ' ' x ( $prefix_width + 1 ) ) . $match->{'clause'};
		}
	}

	return;
}

=head2 _parenthesis_delta

Return the net parenthesis depth change for one SQL line.

The existing SQL tokenizer is reused so parentheses inside quoted strings and
comments are not mistaken for structural parentheses.

=cut

sub _parenthesis_delta {
	my ( $self, $line ) = @_;

	return 0 if ( !defined $line || $line eq '' );

	my $delta = 0;
	for my $token ( $self->tokenize_sql($line) ) {
		$delta++ if ( $token eq '(' );
		$delta-- if ( $token eq ')' );
	}

	return $delta;
}

=head2 _create_table_start

Inspect one formatted line for the beginning of a regular CREATE TABLE body.

The return value is a three-element list: whether the line begins a supported
CREATE TABLE statement, whether its opening parenthesis is present, and the net
parenthesis depth on that line. When the opening parenthesis is absent it may
occur on the following line.

CREATE TABLE AS, PARTITION OF, and typed-table forms are deliberately skipped
because their parentheses do not necessarily contain ordinary column
definitions.

=cut

sub _create_table_start {
	my ( $self, $line ) = @_;

	return ( 0, 0, 0 )
	  if ( !defined $line || $line !~ /^\s*CREATE\b/i );

	my @tokens = $self->tokenize_sql($line);
	return ( 0, 0, 0 ) if ( !@tokens || uc( $tokens[0] ) ne 'CREATE' );

	my $table_index;
	for my $index ( 1 .. $#tokens ) {
		my $token = uc( $tokens[$index] );

		if ( $token eq 'TABLE' ) {
			$table_index = $index;
			last;
		}

		return ( 0, 0, 0 )
		  if ( $token !~ /^(?:GLOBAL|LOCAL|TEMP|TEMPORARY|UNLOGGED)$/ );
	}

	return ( 0, 0, 0 ) if ( !defined $table_index );

	my $has_opening_parenthesis = 0;

	for my $index ( $table_index + 1 .. $#tokens ) {
		my $token = uc( $tokens[$index] );

		return ( 0, 0, 0 ) if ( $token =~ /^(?:AS|OF|PARTITION)$/ );

		if ( $tokens[$index] eq '(' ) {
			$has_opening_parenthesis = 1;
			last;
		}
	}

	return (
		1,
		$has_opening_parenthesis,
		$has_opening_parenthesis ? $self->_parenthesis_delta($line) : 0,
	);
}

=head2 _align_create_table_body

Align eligible top-level lines from one already formatted CREATE TABLE body.

Only lines that begin and end at the table body's direct parenthesis depth are
sent to the column-group aligner. This excludes continuation lines belonging
to multiline CHECK expressions or other nested constructs while still allowing
single-line type modifiers and function calls.

=cut

sub _align_create_table_body {
	my ( $self, $body ) = @_;

	return [] if ( !$body || !@{$body} );

	my @result = map { $_->{'line'} } @{$body};
	my @candidate_indices;
	my @candidate_lines;

	for my $index ( 0 .. $#{$body} ) {
		my $entry = $body->[$index];
		next
		  if ( $entry->{'depth_before'} != 1 || $entry->{'depth_after'} != 1 );

		push @candidate_indices, $index;
		push @candidate_lines,  $entry->{'line'};
	}

	return \@result if ( !@candidate_lines );

	my $aligned =
	  $self->_align_create_table_column_group( \@candidate_lines );

	for my $index ( 0 .. $#candidate_indices ) {
		$result[ $candidate_indices[$index] ] = $aligned->[$index];
	}

	return \@result;
}

=head2 _align_create_table_columns

Apply vertical column alignment to regular CREATE TABLE statements in a fully
formatted SQL document.

The method is a final text-only rendering pass. It preserves all lines outside
supported table bodies and delegates actual row formatting to the smaller
parser, renderer, and group-alignment helpers.

=cut

sub _align_create_table_columns {
	my ( $self, $content ) = @_;

	return $content if ( !defined $content || $content eq '' );

	my $newline = $content =~ /\r\n/ ? "\r\n" : "\n";
	my @lines = split( /\Q$newline\E/, $content, -1 );
	my @output;
	my @body;
	my $depth          = 0;
	my $inside_table   = 0;
	my $pending_table  = 0;

	for my $line (@lines) {
		if ($inside_table) {
			my $depth_before = $depth;
			my $depth_after  = $depth + $self->_parenthesis_delta($line);

			if ( $depth_after <= 0 ) {
				my $aligned_body = $self->_align_create_table_body( \@body );
				push @output, @{$aligned_body}, $line;

				@body        = ();
				$depth       = 0;
				$inside_table = 0;
				next;
			}

			push @body,
			  {
				line         => $line,
				depth_before => $depth_before,
				depth_after  => $depth_after,
			  };
			$depth = $depth_after;
			next;
		}

		if ($pending_table) {
			my @tokens = $self->tokenize_sql($line);
			my $first_token = @tokens ? $tokens[0] : '';

			push @output, $line;

			if ( $first_token eq '(' ) {
				$depth         = $self->_parenthesis_delta($line);
				$inside_table  = $depth > 0 ? 1 : 0;
				$pending_table = 0;
			}
			elsif (
				$line =~ /\S/
				&& !( @tokens && $self->_is_comment( $tokens[0] ) )
			  )
			{
				$pending_table = 0;
			}

			next;
		}

		my ( $is_create_table, $has_opening_parenthesis, $opening_depth ) =
		  $self->_create_table_start($line);

		push @output, $line;
		next if ( !$is_create_table );

		if ($has_opening_parenthesis) {
			$depth        = $opening_depth;
			$inside_table = $depth > 0 ? 1 : 0;
		}
		else {
			$pending_table = 1;
		}
	}

	# Incomplete input is still valid formatter input. Preserve any collected
	# lines instead of dropping them when the closing parenthesis is missing.
	if (@body) {
		push @output, map { $_->{'line'} } @body;
	}

	return join( $newline, @output );
}

=head2 _align_create_table_column_comments

Append trailing comments at a shared output column.

The SQL portion of every supported column is measured after name, declaration,
and DEFAULT alignment. Only rows containing comments receive padding, so rows
without comments do not gain trailing whitespace. Unsupported lines are ignored
when calculating the comment column.

=cut

sub _align_create_table_column_comments {
	my ( $self, $rows ) = @_;

	return if ( !$rows || !@{$rows} );

	my $sql_width   = 0;
	my $has_comment = 0;

	for my $row ( @{$rows} ) {
		next if ( exists $row->{'original'} );

		my $current_width = length( $row->{'rendered'} );
		$sql_width = $current_width if ( $current_width > $sql_width );
		$has_comment = 1 if ( length( $row->{'comment'} ) );
	}

	return if ( !$has_comment );

	for my $row ( @{$rows} ) {
		next if ( exists $row->{'original'} || !length( $row->{'comment'} ) );

		$row->{'rendered'} =
		    $self->_pad_right( $row->{'rendered'}, $sql_width )
		  . ' '
		  . $row->{'comment'};
	}

	return;
}

=head2 _align_create_table_column_group

Align a group of single-line CREATE TABLE column definitions.

The method aligns the column names and the beginning of each remainder, while
preserving indentation, token order, trailing commas, and unsupported lines.
It only returns rendered lines; it does not modify the formatter output.

=cut

sub _align_create_table_column_group {
	my ( $self, $lines ) = @_;

	return [] if ( !$lines || !@{$lines} );

	my @rows;
	my $name_width        = 0;
	my $declaration_width = 0;
	my $alignable_count   = 0;

	for my $line ( @{$lines} ) {
		my $column = $self->_parse_create_table_column($line);

		if ( !$column ) {
			push @rows, { original => $line };
			next;
		}

		$column->{'declaration'} =
		  $self->_render_sql_tokens( $column->{'declaration_tokens'} );
		$column->{'remainder'} =
		  $self->_render_sql_tokens( $column->{'remainder_tokens'} );

		my $current_name_width = length( $column->{'name'} );
		$name_width = $current_name_width
		  if ( $current_name_width > $name_width );

		my $current_declaration_width = length( $column->{'declaration'} );
		$declaration_width = $current_declaration_width
		  if ( $current_declaration_width > $declaration_width );

		push @rows, $column;
		$alignable_count++;
	}

	# A single definition has nothing to align with. Return a new array reference
	# so callers can safely use the result without mutating their input array.
	return [ @{$lines} ] if ( $alignable_count < 2 );

	$self->_align_create_table_column_keyword( \@rows, 'DEFAULT' );

	for my $row (@rows) {
		next if ( exists $row->{'original'} );

		my $line =
		    $row->{'indent'}
		  . $self->_pad_right( $row->{'name'}, $name_width )
		  . ' '
		  . $row->{'declaration'};

		if ( length( $row->{'remainder'} ) ) {
			$line .=
			    ( ' ' x
				  ( $declaration_width - length( $row->{'declaration'} ) ) )
			  . ' '
			  . $row->{'remainder'};
		}

		$row->{'rendered'} = $line . $row->{'comma'};
	}

	$self->_align_create_table_column_comments( \@rows );

	my @aligned_lines = map {
		exists $_->{'original'} ? $_->{'original'} : $_->{'rendered'}
	} @rows;

	return \@aligned_lines;
}

sub _pop_level {
	my ( $self, $token, $last_token ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_POP: line: $line => last=", ( $last_token || '' ),
		  ", token=$token\n";
	}

	return 0 if ( $#{ $self->{'_level_stack'} } == -1 );

	return pop( @{ $self->{'_level_stack'} } ) || 0;

}

sub _drop_using_level {
	my ( $self, $token, $last_token ) = @_;

	my $idx = delete $self->{'_using_stack_idx'};
	return if ( not defined $idx or $idx > $#{ $self->{'_level_stack'} } );

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_DROP_USING: line: $line => idx=$idx, last=",
		  ( $last_token || '' ), ", token=$token\n";
	}

	splice( @{ $self->{'_level_stack'} }, $idx, 1 );
}

sub _reset_level {
	my ( $self, $token, $last_token ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_RESET: line: $line => last=",
		  ( $last_token || '' ), ", token=$token\n";
	}

	@{ $self->{'_level_stack'} } = ();
	delete $self->{'_using_stack_idx'};
	$self->{'_level'} = 0;
	$self->{'break'}  = ' ' unless ( $self->{'spaces'} != 0 );
}

sub _set_level {
	my ( $self, $position, $token, $last_token ) = @_;

	my ( $package, $filename, $line ) = caller;

	return 0 if ( not defined $position );

	if ($DEBUG) {
		print STDERR "DEBUG_SET: line: $line => position=$position, last=",
		  ( $last_token || '' ), ", token=$token\n";
	}

	$self->{'_level'} = ( $position >= 0 ) ? $position : 0;
}

sub _push_level {
	my ( $self, $position, $token, $last_token ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_PUSH: line: $line => position=$position, last=",
		  ( $last_token || '' ), ", token=$token\n";
	}

	push( @{ $self->{'_level_stack'} },
		( ( $position >= 0 ) ? $position : 0 ) );
}

sub _set_last {
	my ( $self, $token, $last_token ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_LAST: line: $line => last=", ( $last_token || '' ),
		  ", token=$token\n";
	}

	# Remember column context even when the name is a keyword. CONSTRAINT and
	# LIKE introduce object names that can also happen to be known type names.
	$self->{'_last_is_column'} = (
		$self->{'_is_in_create_table'}
		and $self->{'_is_in_create'} == 2
		and defined $last_token and $last_token =~ /^[,(]$/
		and $token !~ /^(CONSTRAINT|LIKE)$/i
		and $self->_is_type( $self->_next_token )
	);

	return $token;
}

=head2 _init_state

Set all the variables of the formatter state declared in @STATE_VARS to
their default value.

=cut

sub _init_state {
	my $self = shift;

	foreach my $var (@STATE_VARS) {
		$self->_set_state_default($var);
	}
}

=head2 _reset_statement_state

Reset the variables of the formatter state related to the current
statement, at the end of the statement.

=cut

sub _reset_statement_state {
	my $self = shift;

	foreach my $var (@STATE_VARS) {
		$self->_set_state_default($var) if ( $var->[2] eq 'statement' );
	}
}

sub _set_state_default {
	my ( $self, $var ) = @_;

	my ( $name, $value ) = @$var;
	if ( !defined $value ) {
		delete $self->{$name};
	}
	elsif ( ref($value) eq 'ARRAY' ) {
		$self->{$name} = [];
	}
	else {
		$self->{$name} = $value;
	}
}

=head2 beautify

Beautify SQL.

After calling this function, $object->content() will contain nicely indented result.

Code lifted from SQL::Beautify

=cut

sub beautify {
	my $self = shift;

	# Use to store the token position in the array
	my $pos = 0;

	# Set all the variables of the formatter state to their default value
	$self->content('');
	$self->_init_state();

	my $last = '';
	$self->tokenize_sql();

	$self->{'content'} .= "-- Statement # $self->{ 'stmt_number' }\n"
	  if ( $self->{'numbering'} and $#{ $self->{'_tokens'} } > 0 );
	while ( defined( my $token = $self->_token ) ) {

		# A psql escaped semicolon ends the statement like a semicolon but
		# must be written unchanged, see _add_token()
		if ( $token eq "\\;" ) {
			$self->{'_escaped_semicolon'} = 1;
			$token = ';';
		}
		my $rule = $self->_get_rule($token);
		$self->{'_is_closing_function'} = 0;

		# Put json_build_object() key/value pairs on their own line
		$self->_json_layout( $token, $last );

		# Track the subqueries opened by ( SELECT, see _subquery_track()
		$self->_subquery_track($token);

		if (    $self->{'keep_newline'}
			and $self->{'_is_in_block'} >= 0
			and $token =~ /^[\r\n]+$/s
			and defined $last
			and $last eq ';' )
		{
			$self->_add_token( $token, $last );
			next;
		}

		# Replace concat operator found in some SGBD into || for normalization,
		# not when concat is a name, like an alias: AS concat, concat FROM
		if (   lc($token) eq 'concat'
			&& defined $self->_next_token()
			&& $self->_next_token ne '('
			&& ( !defined $last or $last !~ /^(?:AS|\.|,|\(|SELECT)$/i )
			&& $self->_next_token !~ /^(?:,|;|\)|\.|FROM|WHERE|AS|INTO|GROUP|ORDER|LIMIT|UNION|EXCEPT|INTERSECT|HAVING|WINDOW|RETURNING)$/i )
		{
			$token = '||';
		}

		# Case where a keyword is used as a column name.
		if (    $self->{'_is_in_create'} > 1
			and $self->_is_keyword( $token, $self->_next_token(), $last )
			and defined $self->_next_token
			and $self->_is_type( $self->_next_token ) )
		{
			$self->_add_token( $token, $last );
			$last = $self->_set_last( $token, $last );
			next;

		}

		# COPY block
		if ( $token =~ /^COPY\s+[^\s]+\s+\(/i ) {
			$self->_new_line( $token, $last );
			$self->_add_token( $token, $last );
			$self->_new_line( $token, $last );
			$self->{'content'} .= "\n";
			$last = $self->_set_last( $token, $last );
			next;
		}

		if ( uc($token) eq 'BETWEEN' ) {
			$self->{'_is_in_between'} = 1;
			$self->_add_token( $token, $last );
			$last = $self->_set_last( $token, $last );
			next;
		}

# mark when we are processing a materialized view to avoid formating issue with parameters
		if (    uc($token) eq 'MATERIALIZED'
			and defined $self->_next_token
			and uc( $self->_next_token ) eq 'VIEW' )
		{
			$self->{'_is_in_materialized'} = 1;
		}

		####
		# Find if the current keyword is a known function name
		####
		if ( defined $last && $last && defined $self->_next_token
			and $self->_next_token eq '(' )
		{
			next if ( $self->_detect_function_name( $token, \$last ) );
		}

		####
		# Set open parenthesis position to know if we
		# are in subqueries or function parameters
		####
		if ( $token eq ')' ) {
			next if ( $self->_track_close_parenthesis( $token, \$last ) );
		}
		elsif ( $token eq '(' ) {
			next if ( $self->_track_open_parenthesis( $token, \$last ) );
		}

		####
		# Control case where we have to add a newline, go back and
		# reset indentation after the last ) in the WITH statement
		####
		if (
			uc($token) eq 'WITH'
			and defined $self->_next_token
			and (
				!defined $last
				or
				( ( $last ne ')'
					or ( $self->{'_current_sql_stmt'} eq 'INSERT'
						and !$self->{'_parenthesis_level'} ) )
					and $self->_next_token !~ /^(TIME|FUNCTION)/i )
			)
		  )
		{
			next if ( $self->_with_start( $token, \$last ) );
		}
		elsif ( uc($token) eq 'WITH'
			&& defined $self->_next_token
			&& uc( $self->_next_token ) eq 'ORDINALITY' )
		{
			$self->{'no_break'} = 1;
		}
		elsif ($token =~ /^(AS|IS)$/i
			&& defined $self->_next_token
			&& $self->_next_token =~ /^(NOT|\()$/ )
		{
			$self->{'_is_in_materialized'} = 0;
			$self->{'_is_in_with'}++ if ( $self->{'_is_in_with'} == 1 );
		}
		elsif ($self->{'_is_in_create'}
			&& uc($token) eq 'AS'
			&& defined $self->_next_token
			&& uc( $self->_next_token ) eq 'SELECT' )
		{
			$self->{'_is_in_materialized'} = 0;
			$self->{'_is_in_create'}       = 0;
		}
		elsif ( $token eq '[' ) {
			$self->{'_is_in_array'}++;
		}
		elsif ( $token eq ']' ) {
			$self->{'_is_in_array'}-- if ( $self->{'_is_in_array'} );
		}
		elsif ( $token eq ')' ) {
			next if ( $self->_close_parenthesis_reset( $token, \$last ) );
		}
		elsif ( defined $self->_next_token && $self->_next_token eq '(' ) {
			$self->{'_is_in_filter'}   = 1 if ( uc($token) eq 'FILTER' );
			$self->{'_is_in_grouping'} = 1
			  if ( $token =~ /^(GROUPING|ROLLUP)$/i );
		}
		elsif ( uc($token) eq 'PASSING'
			and defined $self->_next_token && uc( $self->_next_token ) eq 'BY' )
		{
			$self->{'_has_order_by'} = 1;
		}

		# Explain need indentation in option list
		if ( uc($token) eq 'EXPLAIN' ) {
			$self->{'_is_in_explain'} = 1;
		}
		elsif ( uc($token) eq 'OVERLAPS' ) {
			$self->{'_is_in_overlaps'} = 1;
		}

		if ($self->{'_current_sql_stmt'} eq 'DO UPDATE' && $token =~ /^(WHERE|SELECT)$/i) {
			$self->{'_current_sql_stmt'} = 'INSERT';
			$self->{'_is_in_set'} = 0;
		}

		####
		# Set the current kind of statement parsed
		####
		if ( !$self->{'_is_in_policy'} and $token =~
/^(FUNCTION|PROCEDURE|SEQUENCE|INSERT|DELETE|UPDATE|SELECT|RAISE|ALTER|GRANT|REVOKE|COMMENT|DROP|RULE|COMMENT|LOCK)$/i
		  )
		{
			my $k_stmt = uc($1);
			$self->{'_is_in_explain'} = 0;
			$self->{'_is_in_where'}   = 0;
			$self->{'_current_full_sql_stmt'} = '';

	# Set current statement with taking care to exclude of SELECT ... FOR UPDATE
	# statement and ON CONFLICT DO UPDATE and FOR UPDATE TO.
			if (
				$k_stmt ne 'UPDATE'
				or (    defined $self->_next_token
					and $self->_next_token ne ';'
					and $self->_next_token ne ')'
					and ( not defined $last or $last !~ /^(DO|SHARE)$/i ) )
			  )
			{
				if ( $k_stmt !~ /^(UPDATE|DELETE)$/i
					|| !$self->{'_is_in_create'} )
				{
					if (    $self->{'_current_sql_stmt'} !~ /^(GRANT|REVOKE)$/i
						and !$self->{'_is_in_trigger'}
						and !$self->{'_is_in_merge'}
						and !$self->{'_is_in_operator'}
						and !$self->{'_is_in_alter'} )
					{
						if (   $k_stmt ne 'COMMENT'
							or ( defined $self->_next_token and $self->_next_token =~ /^(ON|IS)$/i ) )
						{
							$self->{'_current_sql_stmt'} = $k_stmt
							  if ( not defined $last or uc($last) ne 'WITH' );
						}
					}
				}
				if ( $self->{'_current_sql_stmt'} =~ /^(INSERT|DELETE|UPDATE|SELECT|MERGE)$/i ) {
					$self->{'_current_full_sql_stmt'} = "$self->{'_current_sql_stmt'} ";
					for (my $i = 0; $i <= $#{ $self->{'_tokens'} }; $i++) {
						last if ($self->{'_tokens'}[$i] eq ';');
						$self->{'_current_full_sql_stmt'} .= " " . $self->{'_tokens'}[$i];
					}
					$self->{'_current_full_sql_stmt'} .= ";";
				}
			}
		}

		####
		# Mark that we are in CREATE statement that need newline
		# after a comma in the parameter, declare or column lists.
		####
		if (    $token =~ /^(FUNCTION|PROCEDURE)$/i
			and $self->{'_is_in_create'}
			and !$self->{'_is_in_trigger'} )
		{
			$self->{'_is_in_create_function'} = 1;
		}
		elsif ( $token =~ /^(FUNCTION|PROCEDURE)$/i
			and defined $last
			and uc($last) eq 'DROP' )
		{
			$self->{'_is_in_drop_function'} = 1;
		}
		elsif ( $token =~ /^(FUNCTION|PROCEDURE)$/i
			and $self->{'_is_in_trigger'} )
		{
			$self->{'_is_in_index'} = 1;
		}

		# CREATE VIEW ... AS ( query ) only: the view query is not between
		# parentheses when the token following AS is not a parenthesis, like
		# in CREATE VIEW v AS WITH a AS ( ... ).
		$self->{'_is_in_create_view'} = 0
		  if (  $self->{'_is_in_create_view'}
			and defined $last
			and uc($last) eq 'AS'
			and $token ne '(' );

		if ( uc($token) eq 'CREATE'
			and defined $self->_next_token
			&& $self->_next_token !~
/^(EVENT|UNIQUE|INDEX|EXTENSION|TYPE|PUBLICATION|OPERATOR|RULE|CONVERSION|DOMAIN)$/i
		  )
		{
			if ( uc($self->_next_token) eq 'SCHEMA' ) {
				$self->{'_is_in_create_schema'} = 1;
			}
			elsif ( $self->{'_is_in_create_schema'} ) {

				# we are certainly in a create schema statement
				$self->_new_line( $token, $last );
				$self->{'_level'} = 1;
				$self->{'_is_in_create_schema'}++;
			}
			$self->{'_is_in_create'} = 1;
			$self->{'_is_in_create_table'} = 1 if (defined $self->_next_token
								&& $self->_next_token =~ /(TABLE|TEMP)/i);
		}
		elsif ( uc($token) eq 'CREATE'
			and defined $self->_next_token && uc($self->_next_token) eq 'RULE' )
		{
			$self->{'_is_in_rule'} = 1;
		}
		elsif ( uc($token) eq 'CREATE'
			and defined $self->_next_token && uc($self->_next_token) eq 'EVENT' )
		{
			$self->{'_is_in_trigger'} = 1;
		}
		elsif ( uc($token) eq 'CREATE'
			and defined $self->_next_token && uc($self->_next_token) eq 'TYPE' )
		{
			$self->{'_is_in_type'} = 1;
		}
		elsif ( uc($token) eq 'CREATE'
			and defined $self->_next_token
			&& uc($self->_next_token) eq 'DOMAIN' )
		{
			$self->{'_is_in_domain'} = 1;
		}
		elsif ( uc($token) eq 'CREATE'
			and defined $self->_next_token
			&& uc($self->_next_token) eq 'PUBLICATION' )
		{
			$self->{'_is_in_publication'} = 1;
		}
		elsif ( uc($token) eq 'CREATE'
			and defined $self->_next_token
			&& uc($self->_next_token) eq 'CONVERSION' )
		{
			$self->{'_is_in_conversion'} = 1;
		}
		elsif ( $token =~ /^(CREATE|DROP)$/i
			and defined $self->_next_token
			&& uc($self->_next_token) eq 'OPERATOR' )
		{
			$self->{'_is_in_operator'} = 1;
			$self->{'_is_in_drop'}     = 1 if ( uc($token) eq 'DROP' );
		}
		elsif ( uc($token) eq 'ALTER' ) {
			$self->{'_is_in_alter'}++;
		}
		elsif ( uc($token) eq 'DROP' ) {
			$self->{'_is_in_drop'} = 1;
		}
		elsif ( uc($token) eq 'TABLE'
			and $self->{'_is_in_create'} == 1
			and !$self->{'_is_in_create_function'} )
		{
			$self->{'_is_in_create_table'} = 1;
		}
		elsif ( uc($token) eq 'VIEW' and $self->{'_is_in_create'} ) {
			$self->{'_is_in_index'}       = 1;
			$self->{'_is_in_create'}      = 0;
			$self->{'_is_in_create_view'} = 1;
		}
		elsif ( uc($token) eq 'STATISTICS' and $self->{'_is_in_create'} ) {
			$self->{'_is_in_statistics'} = 1;
			$self->{'_is_in_create'}     = 0;
		}
		elsif ( uc($token) eq 'CAST'
			and defined $self->_next_token
			and $self->_next_token eq '(' )
		{
			$self->{'_is_in_cast'} = 1;
		}
		elsif ( uc($token) eq 'AGGREGATE' and $self->{'_is_in_create'} ) {
			$self->{'_is_in_aggregate'} = 1;
			$self->{'_has_order_by'}    = 1;
		}
		elsif ( uc($token) eq 'EVENT'
			and defined $self->_next_token
			&& uc($self->_next_token) eq 'TRIGGER' )
		{
			$self->_over( $token, $last );
			$self->{'_is_in_index'} = 1;
		}
		elsif ( uc($token) eq 'CREATE'
			and defined $self->_next_token
			&& $self->_next_token =~ /^INDEX|UNIQUE/i )
		{
			if ( $self->{'_is_in_create_schema'} ) {
				$self->_new_line( $token, $last );
				$self->{'_level'} = 1;
				$self->{'_is_in_create_schema'}++;
			}
		}
		elsif ( uc($token) eq 'MERGE'
			and defined $self->_next_token
			&& $self->_next_token =~ /^INTO/i )
		{
			$self->{'_is_in_merge'} = 1;
			$self->{'_is_in_merge_cte'} = ( $self->{'_parenthesis_with_level'} > 0 ) ? 1 : 0;
			$self->{'_current_sql_stmt'} = 'MERGE';
		}

		if (    $self->{'_is_in_using'}
			and defined $self->_next_token
			and $self->_next_token =~ /^(OPERATOR|AS)$/i )
		{
			$self->{'_is_in_using'} = 0;
		}

		if ( uc($token) eq 'ALTER' and $self->{'_is_in_alter'} > 1 ) {
			$self->_new_line( $token, $last );
			$self->_over( $token, $last ) if ( $last ne ',' );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}

		# Special case for MySQL delimiter
		if (   uc($token) eq 'DELIMITER'
			&& defined $self->_next_token
			&& ( $self->_next_token eq '//' or $self->_next_token eq '$$' ) )
		{
			$self->{'_mysql_delimiter'} = $self->_next_token;
		}
		elsif (uc($token) eq 'DELIMITER'
			&& defined $self->_next_token
			&& $self->_next_token eq ';' )
		{
			$self->{'_mysql_delimiter'} = '';
		}

		# case of the delimiter alone
		if (   $self->{'_mysql_delimiter'}
			&& $token eq $self->{'_mysql_delimiter'} )
		{
			$self->{'content'} =~ s/\n\n$/\n/s;
			$self->_add_token($token);
			$self->_new_line( $token, $last );
			$last = $self->_set_last( ';', $last );
			next;
		}

		####
		# Mark that we are in a CALL statement to remove any new line
		####
		if ( uc($token) eq 'CALL' ) {
			$self->{'_is_in_call'} = 1;
		}

		# Increment operator tag to add newline in alter operator statement
		if ( ( $self->{'_is_in_alter'} or uc($last) eq 'AS' )
			and uc($token) eq 'OPERATOR' )
		{
			$self->_new_line( $token, $last )
			  if ( uc($last) eq 'AS' and uc($token) eq 'OPERATOR' );
			$self->{'_is_in_operator'}++;
		}

		####
		# Mark that we are in index/constraint creation statement to
		# avoid inserting a newline after comma and AND/OR keywords.
		# This also used in SET statement taking care that we are not
		# in update statement. CREATE statement are not subject to this rule
		####
		if (   !$self->{'_is_in_create'}
			and $token =~ /^(INDEX|PRIMARY|CONSTRAINT)$/i )
		{
			$self->{'_is_in_index'} = 1
			  if ( $last =~ /^(ALTER|CREATE|UNIQUE|USING|ADD)$/i );
		}
		elsif ( !$self->{'_is_in_create'} and uc($token) eq 'SET' ) {
			$self->{'_is_in_index'} = 1
			  if ( $self->{'_current_sql_stmt'} ne 'UPDATE' );
		}
		elsif (
			$self->{'_is_in_create'}
			and (
				uc($token) eq 'UNIQUE'
				or ( $token =~ /^(PRIMARY|FOREIGN)$/i
					and defined $self->_next_token
					and uc( $self->_next_token ) eq 'KEY' )
			)
		  )
		{
			$self->{'_is_in_constraint'} = 1;
		}

		# Same as above but for ALTER FUNCTION/PROCEDURE/SEQUENCE or when
		# we are in a CREATE FUNCTION/PROCEDURE statement
		elsif ( $token =~ /^(FUNCTION|PROCEDURE|SEQUENCE)$/i
			and !$self->{'_is_in_trigger'} )
		{
			$self->{'_is_in_index'} = 1
			  if (  uc($last) eq 'ALTER'
				and !$self->{'_is_in_operator'}
				and !$self->{'_is_in_alter'} );
			if (
				uc($token) eq 'FUNCTION'
				&& (   $self->{'_is_in_create'}
					|| $self->{'_current_sql_stmt'} eq 'COMMENT' )
			  )
			{
				$self->{'_is_in_index'} = 1 if ( !$self->{'_is_in_operator'} );
			}
			elsif ( uc($token) eq 'PROCEDURE' && $self->{'_is_in_create'} ) {
				$self->{'_is_in_index'}     = 1;
				$self->{'_is_in_procedure'} = 1;
			}
		}

		# Desactivate index like formatting when RETURN(S) keyword is found
		elsif ( $token =~ /^(RETURN|RETURNS)$/i ) {
			$self->{'_is_in_index'} = 0;
			if (    uc($token) eq 'RETURNS'
				and defined $self->_next_token
				and uc( $self->_next_token() ) eq 'TABLE' )
			{
				$self->{'_is_in_returns_table'} = 1;
			}
		}
		elsif ( uc($token) eq 'AS' ) {
			$self->{'_is_in_materialized'} = 0;
			if (   !$self->{'_is_in_index'}
				and $self->{'_is_in_from'}
				and $last eq ')'
				and uc($token) eq 'AS'
				and defined $self->_next_token
				and $self->_next_token() eq '(' )
			{
				$self->{'_is_in_index'} = 1;
			}
			else {
				$self->{'_is_in_index'} = 0;
			}
			$self->{'_is_in_block'} = 1 if ( $self->{'_is_in_procedure'} );
			$self->{'_is_in_over'}  = 0;
		}

		if ( $token =~ /^(BEGIN|DECLARE)$/i ) {
			$self->{'_is_in_create'}-- if ( $self->{'_is_in_create'} );
			if ( uc($token) eq 'BEGIN' ) {
				push(
					@{ $self->{'_begin_level'} },
					( $#{ $self->{'_begin_level'} } < 0 )
					? 0
					: $self->{'_level'}
				);
			}
		}

		####
		# Mark statements that use string_agg() or group_concat() function
		# as statement that can have an ORDER BY clause inside the call to
		# prevent applying order by formatting.
		####
		if (
			$token =~ /^(string_agg|group_concat|array_agg|percentile_cont)$/i )
		{
			$self->{'_has_order_by'} = 1;
		}
		elsif ( $token =~ /^(?:GENERATED)$/i
			and defined $self->_next_token
			and $self->_next_token =~ /^(ALWAYS|BY)$/i )
		{
			$self->{'_is_in_generated'} = 1;
		}
		elsif ( $token =~ /^(?:TRUNCATE)$/i ) {
			$self->{'no_break'} = 1;
		}
		elsif ( uc($token) eq 'IDENTITY' ) {
			$self->{'_has_order_by'}    = 0;
			$self->{'no_break'}         = 0;
			$self->{'_is_in_generated'} = 0;
		}
		elsif ( $self->{'_has_order_by'}
			and uc($token) eq 'ORDER'
			and defined $self->_next_token
			and uc($self->_next_token) eq 'BY' )
		{
			$self->_add_token( $token, $last );
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif ( $self->{'_has_order_by'} and uc($token) eq 'BY' ) {
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif ( uc($token) eq 'OVER' ) {
			$self->_add_token($token);
			$self->{'_is_in_over'}   = 1;
			$self->{'_has_order_by'} = 1;
			$last                    = $self->_set_last( $token, $last );
			next;
		}

		# Fix case where we don't knwon if we are outside a SQL function
		if (    defined $last
			and uc($last) eq 'AS'
			and defined $self->_next_token
			and $self->_next_token eq ';'
			and $self->{'_is_in_create_function'} )
		{
			$self->{'_is_in_create_function'} = 0;
		}

		####
		# Set function code delimiter, it can be any string found after
		# the AS keyword in function or procedure creation code
		####
# Toogle _fct_code_delimiter to force next token to be stored as the function code delimiter
		if (
			uc($token) eq 'AS'
			and defined $self->_next_token
			and ( !$self->{'_fct_code_delimiter'}
				|| $self->_next_token =~ /CODEPART/ )
			and $self->{'_current_sql_stmt'} =~ /^(FUNCTION|PROCEDURE)$/i
		  )
		{
			next if ( $self->_function_code_as( $token, \$last ) );
		}
		elsif ( $token =~ /^(INSTEAD|ALSO)$/i
			and defined $last
			and uc($last) eq 'DO' )
		{
			$self->_add_token($token);
			$self->_new_line( $token, $last );
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif ( uc($token) eq 'DO'
			and defined $self->_next_token
			and $self->_next_token =~ /^(INSTEAD|ALSO|UPDATE|NOTHING)$/i )
		{
			$self->_new_line( $token, $last );
			$self->_over( $token, $last );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif (
			uc($token) eq 'DO'
			and defined $self->_next_token
			and !$self->{'_fct_code_delimiter'}
			and (
				$self->_next_token =~ /^\$[^\s]*/
				or (    uc($self->_next_token) eq 'LANGUAGE'
					and defined $self->{'_tokens'}[2]
					and $self->{'_tokens'}[2] =~ /^\$[^\s]*\$$/ )
			)
		  )
		{
			@{ $self->{'_begin_level'} } = ();
			$self->{'_fct_code_delimiter'}    = '1';
			$self->{'_is_in_create_function'} = 1;
			$self->_new_line( $token, $last )
			  if ( $self->{'content'} !~ /\n$/s );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			$self->{_is_in_procedure} = 1;
			next;
		}

		# Store function code delimiter, the language of a DO block can be
		# given before its code: DO LANGUAGE plpgsql $$ ... $$
		if (    $self->{'_fct_code_delimiter'} eq '1'
			and uc($token) ne 'LANGUAGE'
			and ( !defined $last or uc($last) ne 'LANGUAGE' ) )
		{
			if ( !defined $self->_next_token ) {
				$self->_add_token($token);
				last;
			}
			if ( $self->_next_token =~ /CODEPART/ ) {
				$self->{'_fct_code_delimiter'} = '0';
			}
			# A string, an empty string ('' is replaced by a PGFESCQ
			# placeholder) or a psql variable (:'var', :"var", :var): the code
			# is complete, there is no closing delimiter to wait for
			elsif ( $token =~
				/^(?:'.*'|PGFESCQ\d+|:AAKEYWCONST\d+AA|:'?"?\w+'?"?)$/s )
			{
				$self->{'_fct_code_delimiter'} = "'";
			}
			else {
				$self->{'_fct_code_delimiter'} = $token;
			}
			$self->_add_token($token);

			# No newline after an empty code
			if ( $token !~ /^PGFESCQ\d+$/
				and (  !$self->{'_is_in_create_function'}
				or $self->_next_token ne ','
				or !defined $self->{'_tokens'}[1]
				or $self->{'_tokens'}[1] !~ /KEYWCONST/ ) )
			{
				$self->_new_line( $token, $last );
			}
			if ( defined $self->_next_token
				and $self->_next_token_skip_comment !~ /^(DECLARE|BEGIN)$/i )
			{
				$self->_over( $token, $last );
				$self->{'_language_sql'} = 1;
			}

			if ( $self->{'_fct_code_delimiter'} eq "'" ) {
				$self->{'_is_in_block'}     = -1;
				$self->{'_is_in_bare_block'} = 0;
				$self->{'_is_in_exception'} = 0;
				$self->_reset_level( $token, $last )
				  if ( $self->_next_token eq ';' );
				$self->{'_fct_code_delimiter'}    = '';
				$self->{'_current_sql_stmt'}      = '';
				$self->{'_is_in_procedure'}       = 0;
				$self->{'_is_in_function'}        = 0;
				$self->{'_is_in_create_function'} = 0;
				$self->{'_language_sql'}          = 0;
			}
			$last = $self->_set_last( $token, $last );
			next;
		}

# With SQL language the code delimiter can be include with the keyword, try to detect and fix it
		if (    $self->{'_fct_code_delimiter'}
			and $token =~ s/(.)\Q$self->{ '_fct_code_delimiter' }\E$/$1/ )
		{
			unshift( @{ $self->{'_tokens'} }, $self->{'_fct_code_delimiter'} );
		}

   # Desactivate the block mode when code delimiter is found for the second time
		if (   $self->{'_fct_code_delimiter'}
			&& $token eq $self->{'_fct_code_delimiter'} )
		{
			$self->{'_is_in_block'}           = -1;
			$self->{'_is_in_bare_block'} = 0;
			$self->{'_is_in_exception'}       = 0;
			$self->{'_is_in_create_function'} = 0;
			$self->_reset_level( $token, $last );
			$self->{'_fct_code_delimiter'} = '';
			$self->{'_current_sql_stmt'}   = '';
			$self->{'_language_sql'}       = 0;
			$self->_new_line( $token, $last );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}

		####
		# Mark when we are parsing a DECLARE or a BLOCK section. When
		# entering a BLOCK section store the current indentation level
		####
		if ( uc($token) eq 'DECLARE' and $self->{'_is_in_create_function'} ) {
			next if ( $self->_plpgsql_declare( $token, \$last ) );
		}
		elsif ( uc($token) eq 'ATOMIC' ) {
			next if ( $self->_plpgsql_atomic( $token, \$last ) );
		}
		elsif ( uc($token) eq 'BEGIN' ) {
			next if ( $self->_plpgsql_begin( $token, \$last ) );
		}
		elsif ( $token =~ /^(COMMIT|ROLLBACK)$/i
			and ( not defined $last or uc($last) ne 'ON' )
			and !$self->{'_is_in_procedure'} )
		{
			next if ( $self->_plpgsql_end_transaction( $token, \$last ) );
		}
		elsif ( $token =~ /^(COMMIT|ROLLBACK)$/i
			and defined $self->_next_token
			and $self->_next_token eq ';'
			and $self->{'_is_in_procedure'} )
		{
			next if ( $self->_plpgsql_commit_in_procedure( $token, \$last ) );
		}
		# FETCH and MOVE statements: at the start of the input, after the
		# end of a statement or at the start of a block of plpgsql code.
		# FETCH FIRST ... ROWS ONLY of a query never follows one of these.
		elsif ( $token =~ /^(?:FETCH|MOVE)$/i
			and ( !defined $last or $last =~ /^(?:;|BEGIN|THEN|ELSE|LOOP)?$/i ) )
		{
			$self->_new_line( $token, $last );
			$self->_back( $token, $last ) if ( $self->{'_is_in_block'} == -1 );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			$self->{'_is_in_fetch'} = 1;
			next;
		}

		####
		# Special case where we want to add a newline into ) AS (
		####
		if ( uc($token) eq 'AS' and $last eq ')'
			and defined $self->_next_token and $self->_next_token eq '(' )
		{
			$self->_new_line( $token, $last );
		}

		# and before RETURNS with increasing indent level
		elsif ( uc($token) eq 'RETURNS' ) {
			$self->_new_line( $token, $last );
			$self->_over( $token, $last )
			  if ( defined $self->_next_token() and uc( $self->_next_token ) ne 'NULL' );
		}

		# and before WINDOW
		elsif ( uc($token) eq 'WINDOW' ) {
			$self->_new_line( $token, $last );
			$self->_set_level( $self->_pop_level( $token, $last ),
				$token, $last );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			$self->{'_has_order_by'} = 1;
			next;
		}

# Treated DISTINCT as a modifier of the whole select clause, not only the first column only
		if ( uc($token) eq 'ON' && defined $last && uc($last) eq 'DISTINCT' ) {
			$self->{'_is_in_distinct'} = 1;
			$self->_over( $token, $last );
		}
		elsif (uc($token) eq 'DISTINCT'
			&& defined $last
			&& uc($last) eq 'SELECT'
			&& defined $self->_next_token
			&& uc($self->_next_token) ne 'ON' )
		{
			$self->_add_token($token);
			$self->_new_line( $token, $last ) if ( !$self->{'wrap_after'} );
			$self->_over( $token, $last );
			$last = $self->_set_last( $token, $last );
			next;
		}

		if ($rule) {
			$self->_process_rule( $rule, $token );
		}

		elsif ($token =~ /^(LANGUAGE|SECURITY|COST)$/i
			&& !$self->{'_is_in_alter'}
			&& !$self->{'_is_in_drop'}
			&& $last ne ',' )
		{
			@{ $self->{'_begin_level'} } = ();
			$self->_new_line( $token, $last )
			  if ( uc($token) ne 'SECURITY'
				or ( defined $last and uc($last) ne 'LEVEL' ) );
			$self->_add_token($token);
			$self->{'is_in_create'} = 0 if (defined $self->{'is_in_create'} and $self->{'is_in_create'} > 1);
		}
		elsif (uc($token) eq 'PARTITION'
			&& !$self->{'_is_in_over'}
			&& defined $last
			&& $last ne '(' )
		{
			$self->{'_is_in_partition'} = 1;
			if ( $self->{'_is_in_create'} && defined $last and $last eq ')' ) {
				$self->_new_line( $token, $last );
				$self->_set_level( $self->_pop_level( $token, $last ),
					$token, $last )
				  if ( $self->{'_level'} );
				$self->_add_token($token);
			}
			else {
				$self->_add_token($token);
			}
		}
		elsif ( uc($token) eq 'POLICY' ) {
			$self->{'_is_in_policy'} = 1;
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif (uc($token) eq 'TRUNCATE'
			&& defined $self->_next_token
			&& $self->_next_token !~ /^(TABLE|ONLY|,)$/i )
		{
			$self->{'_is_in_truncate'} = 1;
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			my $str_tmp = join( ' ', @{ $self->{'_tokens'} } );
			$str_tmp =~ s/;.*//s;
			if ( $str_tmp =~ / , /s ) {
				$self->_new_line( $token, $last );
				$self->_over( $token, $last );
				$self->{'_is_in_truncate'} = 2;
			}
			next;
		}
		elsif ( $token =~ /^(TABLE|ONLY)$/i && uc($last) eq 'TRUNCATE' ) {
			$self->{'_is_in_truncate'} = 1;
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			my $str_tmp = join( ' ', @{ $self->{'_tokens'} } );
			$str_tmp =~ s/;.*//s;
			if ( $str_tmp =~ / , /s ) {
				$self->_new_line( $token, $last );
				$self->_over( $token, $last );
				$self->{'_is_in_truncate'} = 2;
			}
			next;
		}
		elsif ($token =~ /^(RESTART|CASCADE)$/i
			&& $self->{'_is_in_truncate'} == 2 )
		{
			$self->_new_line( $token, $last );
			$self->_back( $token, $last );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif ( uc($token) eq 'TRIGGER'
			and defined $last
			and $last =~ /^(CREATE|CONSTRAINT|REPLACE)$/i )
		{
			$self->{'_is_in_trigger'} = 1;
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif ( $token =~ /^(BEFORE|AFTER|INSTEAD)$/i
			and $self->{'_is_in_trigger'} )
		{
			$self->_new_line( $token, $last );
			$self->_over( $token, $last );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif (
			uc($token) eq 'EXECUTE'
			and ( $self->{'_is_in_trigger'}
				or ( defined $last and uc($last) eq 'AS' ) )
		  )
		{
			$self->_new_line( $token, $last );
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}
		elsif ( $token eq '(' ) {
			next if ( $self->_open_parenthesis( $token, \$last ) );
		}

		elsif ( $token eq ')' ) {
			next if ( $self->_close_parenthesis( $token, \$last ) );
		}

		elsif ( $token eq ',' ) {
			next if ( $self->_comma( $token, \$last ) );
			}

		elsif ( $token eq ';' or $self->_is_psql_send($token) ) {
			next if ( $self->_statement_end( $token, \$last ) );
		}

		elsif ( uc($token) eq 'FOR' ) {
			if ( $self->{'_is_in_policy'} ) {
				$self->_over( $token, $last );
				$self->_new_line( $token, $last );
				$self->_add_token($token);
				$last = $self->_set_last( $token, $last );
				next;
			}

			my $next = $self->_next_token // '';
			if ( $next =~ /^(UPDATE|KEY|NO|VALUES)$/i ) {
				$self->_back( $token, $last )
				  if (
					!$self->{'_has_limit'}
					and (  $#{ $self->{'_level_stack'} } == -1
						or $self->{'_level'} > $self->{'_level_stack'}[-1] )
				  );
				$self->_new_line( $token, $last );
				$self->{'_has_limit'} = 0;
			}
			elsif ( uc($next) eq 'EACH'
				and $self->{'_is_in_trigger'} )
			{
				$self->_new_line( $token, $last );
			}
			$self->_add_token($token);

			# cover FOR in cursor
			$self->_over( $token, $last )
			  if ( uc($next) eq 'SELECT' );
			$last = $self->_set_last( $token, $last );
		}

		elsif ( $token =~ /^(?:FROM|WHERE|SET|RETURNING|HAVING|VALUES)$/i )
		{
			next if ( $self->_sql_clause( $token, \$last ) );
		}

# Add newline before INSERT and DELETE if last token was AS (prepared statement)
		elsif ( defined $last
			and $token =~ /^(?:INSERT|DELETE|UPDATE)$/i
			and uc($last) eq 'AS' )
		{
			$self->_new_line( $token, $last );
			$self->_add_token($token);
		}

		elsif ( $self->{'_current_sql_stmt'} !~ /^(GRANT|REVOKE)$/
			and $token =~ /^(?:SELECT|PERFORM|UPDATE|DELETE)$/i
			and ( !$self->{'_is_in_policy'} || $self->{'format_type'} ) )
		{
			next if ( $self->_dml_keyword( $token, \$last ) );
		}

		elsif ( $self->{'_current_sql_stmt'} !~ /^(GRANT|REVOKE)$/
			and uc($token) eq 'INSERT'
			and $self->{'_is_in_policy'} && $self->{'format_type'} )
		{
			$self->_add_token($token);
			$self->_new_line( $token, $last );
			$self->_over( $token, $last );
		}
		elsif ( $token =~ /^(?:WITHIN)$/i ) {
			$self->{'_is_in_within'} = 1;
			$self->{'_has_order_by'} = 1;
			$self->_add_token($token);
			$last = $self->_set_last( $token, $last );
			next;
		}

		elsif (
			$token =~ /^(?:GROUP|ORDER|LIMIT|EXCEPTION)$/i
			or
			( uc($token) eq 'ON' and defined $self->_next_token() and uc( $self->_next_token() ) eq 'CONFLICT' )
		  )
		{
			next if ( $self->_group_order_limit( $token, \$last ) );
		}

		elsif ( $token =~ /^(?:BY)$/i
			and $last !~ /^(?:INCREMENT|OWNED|PARTITION|GENERATED)$/i )
		{
			$self->_add_token($token);
			$self->{'_col_count'} = 0
			  if ( defined $last && $last =~ /^(?:GROUP|ORDER)/i );
			if ( !$self->{'_has_order_by'} and !$self->{'_is_in_over'} ) {
				$self->_new_line( $token, $last )
				  if (  !$self->{'wrap_after'}
					and ( !$self->{'_is_in_function'} or $self->_at_subquery_top )
					and !$self->{'_is_in_merge'} );
				$self->_over( $token, $last );
			}
		}

		elsif ( $token =~ /^(?:CASE)$/i and uc($last) ne 'END' ) {
			if ( $self->{'_is_in_policy'} ) {
				$self->_new_line( $token, $last );
				$self->_over( $token, $last );
				$self->_add_token($token);
				$self->{'_is_in_policy'}++;
			}
			else {
				$self->_add_token($token);
			}

			# Store current indent position to print END at the right level
			$self->_push_level( $self->{'_level'}, $token, $last );

			# Mark next WHEN statement as first element of a case
			# to force indentation only after this element
			$self->{'_first_when_in_case'} = 1;
			push( @{ $self->{'_is_in_case'} }, $self->{'_level'} );
		}

		elsif ($token =~ /^(?:WHEN)$/i
			&& $self->_is_keyword( $token, $self->_next_token(), $last ) )
		{
			if ($self->{'_is_in_merge'})
			{
				$self->_set_level( $self->{'_level_stack'}[-1], $token, $last );
				$self->_push_level( $self->{'_level'}, $token, $last ) if ($self->{'_is_in_merge'} == 1);
				$self->{'_is_in_merge'}++;
			}
			if (    !$self->{'_first_when_in_case'}
				and !$self->{'_is_in_trigger'}
				and !$self->{'_is_in_merge'}
				and defined $last
				and uc($last) ne 'CASE' )
			{
				if ( !$self->{'_is_in_exception'} ) {
					$self->_set_level( $self->{'_level_stack'}[-1],
						$token, $last )
					  if ( $#{ $self->{'_level_stack'} } >= 0 );
				}
				elsif ( $#{ $self->{'_begin_level'} } >= 0 ) {

					$self->_set_level( $self->{'_begin_level'}[-1] + 1,
						$token, $last );
				}
			}
			$self->_new_line( $token, $last )
			  if ( not defined $last or $last !~ /^(CASE|,|\()$/i );
			$self->_add_token($token);
			if ( $#{ $self->{'_is_in_case'} } < 0
				and !$self->{'_is_in_merge'}
				and !$self->{'_is_in_trigger'} )
			{
				$self->_over( $token, $last );
			}
			$self->{'_first_when_in_case'} = 0;
		}

		elsif ($token =~ /^(?:IF|LOOP)$/i
			&& $self->{'_current_sql_stmt'} ne 'GRANT' )
		{
			next if ( $self->_plpgsql_if_loop( $token, \$last ) );
		}

		elsif ( uc($token) eq 'THEN' ) {
			next if ( $self->_plpgsql_then( $token, \$last ) );
		}

		elsif ( $token =~ /^(?:ELSE|ELSIF)$/i ) {
			next if ( $self->_plpgsql_else( $token, \$last ) );
		}

		elsif ( $token =~ /^(?:END)$/i ) {
			next if ( $self->_plpgsql_end( $token, \$last ) );
		}

		elsif ( $token =~ /^(?:END::[^\s]+)$/i
			and $#{ $self->{'_is_in_case'} } >= 0 )
		{
			$self->{'_first_when_in_case'} = 0;
			pop( @{ $self->{'_is_in_case'} } );
			$self->_back( $token, $last );
			$self->_set_level( $self->_pop_level( $token, $last ),
				$token, $last );
			$self->_new_line( $token, $last );
			$self->_add_token($token);
		}

		elsif ( $token =~ /^(?:UNION|INTERSECT|EXCEPT)$/i ) {
			$self->{'no_break'} = 0;
			if ( $self->{'_is_in_join'} ) {
				$self->_back( $token, $last );
				$self->{'_is_in_join'} = 0;
			}
			if ($self->{'_is_in_return_query'} and $#{ $self->{'_level_stack'} } >= 0) {
				$self->_set_level( $self->{'_level_stack'}[-1], $token, $last );
			} else {
				$self->_back( $token, $last ) unless defined $last and $last eq '(';
			}
			$self->_new_line( $token, $last );
			$self->_add_token($token);
			$self->_new_line( $token, $last )
			  if (  defined $self->_next_token
				and $self->_next_token ne '('
				and uc($self->_next_token) ne 'ALL' );
			$self->{'_is_in_where'}-- if ( $self->{'_is_in_where'} );
			$self->{'_is_in_from'} = 0;
		}

		elsif ( $token =~ /^(?:LEFT|RIGHT|FULL|INNER|OUTER|CROSS|NATURAL)$/i
			and ( not defined $last or uc($last) ne 'MATCH' ) )
		{
			next if ( $self->_join_keyword( $token, \$last ) );
		}

		elsif ( $token =~ /^(?:JOIN)$/i and !$self->{'_is_in_operator'} ) {
			$self->{'no_break'} = 0;
			if ( not defined $last
				or $last !~ /^(?:LEFT|RIGHT|FULL|INNER|OUTER|CROSS|NATURAL)$/i )
			{
				$self->_new_line( $token, $last );
				$self->_back( $token, $last )
				  if ( $self->{'_has_over_in_join'} );
				  $self->{'_has_over_in_join'} = 0;
			}
			$self->_add_token($token);
			$self->{'_is_in_join'} = 1;
		}

		elsif ( $token =~ /^(?:AND|OR)$/i ) {
			next if ( $self->_and_or( $token, \$last ) );
		}

		elsif ( $token =~ /^\/\*.*\*\/$/s ) {
			if ( !$self->{'no_comments'} ) {
				$token =~ s/\n[\s\t]+\*/\n\*/gs;
				if ( !$self->{'_is_in_over'} and !$self->{'_is_in_function'} ) {
					$self->_new_line( $token, $last ), $self->_add_token('')
					  if ( defined $last and $last eq ';' );
					$self->_new_line( $token, $last );
				}
				$self->_add_token($token);
				$self->{'break'} = "\n" unless ( $self->{'spaces'} != 0 );
				if (
						!$self->{'_is_in_function'}
					and !$self->{'_is_in_over'}
					and (  !$self->_is_comment($token)
						or !defined $self->_next_token
						or $self->_next_token ne ')' )
				  )
				{
					$self->_new_line( $token, $last );
				}
				$self->{'break'} = " " unless ( $self->{'spaces'} != 0 );
			}
		}

		elsif ($self->{'_is_in_merge'} && $token =~ /^(WHEN|USING)$/i)
		{
			$self->_over( $token, $last ) if (uc($token) eq 'USING');
			$self->_new_line( $token, $last );
			$self->_add_token($token);
			next;
		}

		elsif (
			(
					uc($token) eq 'USING'
				and !$self->{'_is_in_merge'}
				and !$self->{'_is_in_order_by'}
				and !$self->{'_is_in_exception'}
				and ( $self->{'_current_sql_stmt'} ne 'DELETE'
					or !defined $self->_next_token
					or uc( $self->_next_token ) !~ /^(\(|LATERAL)$/i )
			)
			or (    uc($token) eq 'WITH'
				and defined $self->_next_token
				and uc( $self->_next_token() ) eq 'CHECK'
				and $self->{'_is_in_policy'} )
		  )
		{
			next if ( $self->_using_clause( $token, \$last ) );
		}

		elsif ( uc($token) eq 'EXCLUDE' ) {
			if (   $last !~ /^(FOLLOWING|ADD)$/i
				or !defined $self->_next_token
				or uc($self->_next_token) ne 'USING' )
			{
				$self->_new_line( $token, $last )
				  if ( $last !~ /^(FOLLOWING|ADD)$/i );
			}
			$self->_add_token($token);
			$self->{'_is_in_using'} = 1;
		}

		elsif ( $token =~ /^\\\S/ ) {

# treat everything starting with a \ and at least one character as psql meta command.
			$self->_add_token($token);
			$self->_new_line( $token, $last )
			  if (  $token ne "\\\\"
				and defined $self->_next_token
				and $self->_next_token ne "\\\\" );
		}

		elsif (
			$token =~ /^(ADD|DROP)$/i
			&& (   $self->{'_current_sql_stmt'} eq 'SEQUENCE'
				|| $self->{'_current_sql_stmt'} eq 'ALTER' )
		  )
		{
			if (    defined $self->_next_token and
				$self->_next_token !~ /^(NOT|NULL|DEFAULT)$/i
				and (  not defined $last
					or !$self->{'_is_in_alter'}
					or $last ne '(' )
			  )
			{
				$self->_new_line( $token, $last );
				if ( $self->{'_is_in_alter'} < 2 ) {
					$self->_over( $token, $last );
				}
			}
			$self->_add_token( $token, $last );
			$self->{'_is_in_alter'}++ if ( $self->{'_is_in_alter'} == 1 );
		}

		elsif (uc($token) eq 'INCREMENT'
			&& $self->{'_current_sql_stmt'} eq 'SEQUENCE' )
		{
			$self->_new_line( $token, $last );
			$self->_add_token($token);
		}

		elsif ( uc($token) eq 'NO'
			and defined $self->_next_token
			and $self->_next_token =~ /^(MINVALUE|MAXVALUE)$/i )
		{
			$self->_new_line( $token, $last );
			$self->_add_token($token);
		}

		elsif ( $last !~ /^(\(|NO)$/i and $token =~ /^(MINVALUE|MAXVALUE)$/i ) {
			$self->_new_line( $token, $last );
			$self->_add_token($token);
		}

		elsif ( uc($token) eq 'CACHE' ) {
			$self->_new_line( $token, $last );
			$self->_add_token($token);
		}
		else {
			next if ( $self->_default_token( $token, \$last ) );
		}

		$last = $self->_set_last( $token, $last );
		$pos++;
	}

	if ( $self->{'no_extra_line'} ) {
		$self->_new_line() if ( $self->{'content'} !~ /;$/s );
		$self->{'content'} =~ s/\s+$/\n/s;
	}
	else {
		$self->_new_line();
	}

	# The replacements below must not change the strings, identifiers and comments
	$self->_hide_literal_parentheses();

	# Attempt to remove usless spaces
	$self->{'content'} =~ s/\s+CHECK\s+\(\s+/ CHECK (/igs;

        # Attempt to eliminate redundant parenthesis in DML queries. A pair
        # like ((x)) is collapsed to (x), with two refinements:
        #  1. the leading keyword may sit at the very start of the buffer
        #     (first statement) as well as after whitespace, hence (?:^|\s+);
        #     otherwise a redundant pair such as count((x)) in the first
        #     statement is never reached and stays doubled.
        #  2. the two parentheses of a scalar sub-SELECT are BOTH required
        #     when the outer one belongs to a function call -- fn((SELECT
        #     ...)) -- or to a VALUES row constructor -- VALUES ((SELECT
        #     ...)) or VALUES (1), ((SELECT ...)); collapsing them would
        #     produce invalid SQL. Such pairs are shielded during the pass
        #     and restored right after. Any other ((...)), including
        #     count((unique1)) or FROM ((SELECT ...)), is still collapsed.
	# Not with the Celko style, the pass relies on the line break after the
	# clause keywords: the parentheses are kept like with redundant_parenthesis
	if ( !$self->{'redundant_parenthesis'} and !$self->{'celko'} )
	{
                while (
                        $self->{'content'} =~ s{
                                ((?:^|\s)(?:WHERE|SELECT|FROM)\s\s[^;]+)           # $1
                                [\(]{2}([^\(\)]+)[\)]{2}([^;]+)                    # $2 inner, $3 rest
                        }{
                                my ( $lead, $inner, $rest ) = ( $1, $2, $3 );
                                my $word = ( $lead =~ /([a-z0-9_"][\w\."]*)\s*$/i ) ? $1 : '';
                                my $values_row = ( $lead =~ /\bVALUES\s*\(.*\)\s*,\s*$/is );
                                # In a GROUP BY clause the parentheses are meaningful:
                                # GROUPING SETS (((a, b))) is not GROUPING SETS ((a, b))
                                my $group_by = ( $lead =~ /\bGROUP\s+BY\b(?:(?!\b(?:HAVING|ORDER|LIMIT|OFFSET|WINDOW|UNION|EXCEPT|INTERSECT)\b).)*$/is );
                                if ( $group_by
                                     or ( ($inner =~ /AAKEYWCONST\d+AA/ || $inner =~ /^\s*SELECT\b/i)
                                             && ($word ne '' || $values_row) ) )
                                {
					"$lead\x02$inner\x03$rest";
                                }
                                else {
                                        "$lead($inner)$rest";
                                }
                        }egisx
                  )
                {
                }
                $self->{'content'} =~ s/\x02/((/gs;
                $self->{'content'} =~ s/\x03/))/gs;
	}

	$self->_restore_literal_parentheses();

	# Add newline after ariga/atlas related comments
	$self->{'content'} =~ s/(\-\-\s*atlas:[^\n]+)/$1\n/gs;

	# Restore the empty lines around the comments
	$self->_restore_comment_newline();

	return;
}

=head2 _detect_function_name

Find if the current keyword is a known function name.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _detect_function_name {
	my ( $self, $token, $last ) = @_;

	my $word = lc($token);
	$word =~ s/^[^\.]+\.//;
	$word =~ s/^:://;
	if ( uc($$last) eq 'FUNCTION' and $token =~ /^\d+$/ ) {
		$self->{'_is_in_function'}++;
	}
	elsif ( $word && exists $self->{'dict'}->{'pg_functions'}{$word} ) {
		$self->{'_current_function'} = $word;
		$self->{'_is_in_function'}++
		  if ( $self->{'_is_in_create'} != 1 or uc($token) eq 'CAST' );

		# Try to detect user defined functions
	}
	elsif (
			$$last ne '*'
		and !$self->_is_keyword( $token, $self->_next_token(), $$last )
		and ( exists $self->{'dict'}->{'symbols'}{$$last}
			or $$last =~ /^\d+$/ )
	  )
	{
		$self->{'_is_in_function'}++;
	}
	elsif ( uc($token) eq 'IN'
		and defined $self->{'_tokens'}[1]
		and $self->{'_tokens'}[1] !~ /^(SELECT|WITH|VALUES)$/i )
	{
		$self->{'_is_in_function'}++;

		# try to detect if this is a user function
	}
	elsif (
			!$self->{'_is_in_function'}
		and !$self->{'_is_in_create'}
		and !$self->_is_comment($token)
		and length($token) > 2    # lazy exclusion of operators/comma
		and $$last !~ /^(?:AS|RECURSIVE|WITH|OPERATOR|INTO|TYPE|VIEW)/i
		and !$self->_is_keyword( $token, $self->_next_token(), $$last )
	  )
	{
		$self->{'_is_in_function'}++;
	}
	return 0;
}

=head2 _track_close_parenthesis

Update the parenthesis levels at a closing parenthesis, to know if we are in a subquery or in the parameters of a function.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _track_close_parenthesis {
	my ( $self, $token, $last ) = @_;

	$self->{'_parenthesis_filter_level'}--
	  if ( $self->{'_parenthesis_filter_level'} );
	$self->{'_parenthesis_with_level'}--
	  if ( $self->{'_parenthesis_with_level'} );
	# A MERGE in a CTE ends with the parenthesis that closes this CTE
	if ( $self->{'_is_in_merge_cte'} and !$self->{'_parenthesis_with_level'} ) {
		$self->{'_is_in_merge'}     = 0;
		$self->{'_is_in_merge_cte'} = 0;
	}
	$self->{'_is_in_filter'} = 0
	  if ( !$self->{'_parenthesis_filter_level'} );

	if ( !$self->{'_is_in_function'} ) {
		$self->{'_parenthesis_level'}--
		  if ( $self->{'_parenthesis_level'} > 0 );

		# Closing parenthesis of the query of CREATE ... AS ( query )
		my $ctas = $self->{'_ctas_paren'};
		if ( $ctas
			and $self->{'_parenthesis_level'} == $ctas->{'paren'} - 1 )
		{
			delete $self->{'_ctas_paren'};
			$self->_json_layout_break( $ctas->{'level'}, $token, $$last );
		}
	}
	else {
		if ( $self->{'_parenthesis_function_level'} > 0 ) {
			$self->{'_is_closing_function'} = 1;
			$self->{'_parenthesis_function_level'}--;
		}
		if ( !$self->{'_parenthesis_function_level'} ) {
			$self->_set_level(
				pop( @{ $self->{'_level_parenthesis_function'} } ) || 0,
				$token, $$last
			);
			$self->_over( $token, $$last )
			  if ( !$self->{'_is_in_create'}
				&& !$self->{'_is_in_operator'}
				&& !$self->{'_is_in_alter'}
				and uc( $self->_next_token( $token, $$last ) || '' ) ne
				'LOOP' );
		}
	}
	$self->{'_is_in_function'} = 0
	  if ( !$self->{'_parenthesis_function_level'} );
	$self->{'_is_in_cast'} = 0
	  if (
		(
			not defined $self->_next_token
			or $self->_next_token !~ /^(WITH|WITHOUT)$/i
		)
		and (  !$self->{'_parenthesis_level'}
			or !$self->{'_parenthesis_function_level'} )
	  );

	# Closing parenthesis of a subquery: at parenthesis level 0 or,
	# for a subquery inside another parenthesis (a subquery in the
	# WHERE clause of a subquery for example), when the level goes
	# back below the level stored at its opening parenthesis.
	my $sub_query_paren = $self->{'_sub_query_paren'}[-1];
	if (
		(
			!$self->{'_parenthesis_level'}
			or (    !$self->{'_is_in_function'}
				and defined $sub_query_paren
				and $sub_query_paren > 1
				and $self->{'_parenthesis_level'} ==
				$sub_query_paren - 1 )
		)
		and $self->{'_is_in_sub_query'}
		and defined $self->_next_token
		and ( !$self->{'_is_in_order_by'}
			or $self->_next_token =~ /^(FROM|GROUP)$/i )
	  )
	{
		$self->{'_is_in_sub_query'}--;
		pop( @{ $self->{'_sub_query_paren'} } );
		$self->_back( $token, $$last );
	}
	if ( $self->{'_is_in_value'} ) {
		$self->{'_parenthesis_level_value'}--
		  if ( $self->{'_parenthesis_level_value'} );
	}
	if (defined $self->_next_token && $self->_next_token =~ /^(;|ON)$/i) {
		$self->{'_is_in_create_table'} = 0;
	}
	return 0;
}

=head2 _track_open_parenthesis

Update the parenthesis levels at an opening parenthesis, to know if we are in a subquery or in the parameters of a function.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _track_open_parenthesis {
	my ( $self, $token, $last ) = @_;

	$self->{'_parenthesis_filter_level'}++
	  if ( $self->{'_is_in_filter'} );
	$self->{'_parenthesis_with_level'}++ if ( $self->{'_is_in_with'} );
	if ( $self->{'_is_in_function'} ) {
		$self->{'_parenthesis_function_level'}++;
		push(
			@{ $self->{'_level_parenthesis_function'} },
			$self->{'_level'}
		) if ( $self->{'_parenthesis_function_level'} == 1 );
	}
	else {
		if ( !$self->{'_parenthesis_level'} && $self->{'_is_in_from'} )
		{
			push(
				@{ $self->{'_level_parenthesis'} },
				$self->{'_level'}
			);
		}
		$self->{'_parenthesis_level'}++;
		if ( $self->{'_is_in_value'} ) {
			$self->{'_parenthesis_level_value'}++;
		}
	}

	if ( defined $self->_next_token
		and $self->_next_token =~ /^(SELECT|WITH)$/i )
	{
		if ( defined $$last and uc($$last) ne 'AS' ) {
			$self->{'_is_in_sub_query'}++;
			# Parenthesis level inside a subquery used as an operand
			# of a comparison or a predicate, used to find the
			# parenthesis that closes it. Subqueries in a FROM list
			# have their own way to restore the indentation.
			# ANY/ALL/SOME only after a comparison operator, not in
			# UNION ALL for example.
			my $predicate = (
				$$last =~ /^(?:=|<>|!=|<|>|<=|>=|IN|EXISTS)$/i
				  or (  $$last =~ /^(?:ANY|ALL|SOME)$/i
					and $self->{'content'} =~
					/(?:=|<>|!=|<|>|<=|>=)\s*(?:ANY|ALL|SOME)\s*\z/i )
			);
			push( @{ $self->{'_sub_query_paren'} },
				($predicate) ? $self->{'_parenthesis_level'} : undef );
		}
	}
	return 0;
}

=head2 _with_start

Format the WITH keyword starting a statement or a subquery.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _with_start {
	my ( $self, $token, $last ) = @_;

	if (    !$self->{'_is_in_partition'}
		and !$self->{'_is_in_publication'}
		and !$self->{'_is_in_policy'}
		and $self->_next_token() !~ /(CHECK|OPTIONS)/
	)
	{
		# Parenthesis level of a new WITH clause, it is not 0 when the
		# WITH clause is in a parenthesis, like a subquery or the query
		# of CREATE TABLE ... AS ( WITH ... ).
		$self->{'_with_paren_base'} = $self->{'_parenthesis_level'}
		  if ( !$self->{'_is_in_with'} );
		$self->{'_is_in_with'} = 1
		  if (  !$self->{'_is_in_using'}
			and !$self->{'_is_in_materialized'}
			and uc( $self->_next_token ) ne 'ORDINALITY'
			and uc($$last) ne 'START' );
		# A CTE opening an INSERT ... WITH ... SELECT must start on its
		# own line: unlike a top level WITH, it is not the first token
		# of the statement.
		$self->_new_line( $token, $$last )
		  if (  $self->{'_is_in_with'} == 1
			and defined $$last
			and $self->{'_current_sql_stmt'} eq 'INSERT' );
		# Record the indentation level at which this WITH clause starts
		$self->{'_with_base_level'} = $self->{'_level'} if ( $self->{'_is_in_with'} == 1 );
		$self->{'no_break'} = 1
		  if ( uc( $self->_next_token ) eq 'ORDINALITY' );
	}
	# Sibling CTEs and the final query inherit the enclosing block's level.
	if ( $self->{'_is_in_with'} == 1 and $self->_at_with_level ) {
		$self->{_cte_base_level} = $self->{'_level'};
		$self->{_cte_base_stack} = [ @{ $self->{'_level_stack'} } ];
	}
	$self->{'_is_in_materialized'} = 0;
	return 0;
}

=head2 _close_parenthesis_reset

Add a newline, go back and reset the indentation at a closing parenthesis, like the last one of a WITH statement.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _close_parenthesis_reset {
	my ( $self, $token, $last ) = @_;

	$self->{'_has_order_by'} = 0;
	if ( $self->{'_is_in_distinct'} ) {
		$self->_add_token($token);
		$self->_new_line( $token, $$last );
		$self->{'_is_in_distinct'} = 0;
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	$self->{'_is_in_generated'} = 0
	  if (  $self->{'_is_in_create'}
		and $self->{'_parenthesis_level'} == 1 );
	$self->{'_is_in_using'} = 0
	  if (  $self->{'_is_in_using'}
		and !$self->{'_parenthesis_level'}
		and !$self->{'_is_in_policy'} );
	if (
			defined $self->_next_token
		and $self->_next_token !~ /^(AS|WITH|,)$/i
		# one or more comments between the parenthesis and a comma
		and (
			!$self->_is_comment( $self->_next_token )
			or $self->_next_token_skip_comment ne ','
		)
		and !$self->{'_parenthesis_with_level'}
		and $self->{'_is_in_with'}

		# Do not reset the WITH context here when this ) closes the
		# body of a CTE. When we are inside a CTE ( _is_in_with > 1 )
		# and this ) closes its outermost parenthesis
		# ( _parenthesis_level == 0 ) while a real sub-query has been
		# seen ( _is_subquery is set, as opposed to a bare VALUES list
		# which never sets it ), the dedicated CTE closing block below
		# is in charge of emitting the newline, dedenting the
		# parenthesis to the WITH level and, for data-modifying CTEs,
		# clearing the FROM context and adding the newline before the
		# INSERT/UPDATE/DELETE/MERGE keyword. Resetting _is_in_with to
		# 0 here would short-circuit that block and glue the closing
		# parenthesis to the previous line ( "...))" or "...name)" ).
		and not ( $self->{'_is_in_with'} > 1
			and $self->_at_with_level
			and ($self->{'_is_subquery'} or $self->{'_with_base_level'} )
			and $self->_next_token =~ /^(SELECT|WITH|INSERT|UPDATE|DELETE|MERGE)$/i )
	  )
	{
		$self->{'_is_in_with'} = 0;
		$self->{'_with_paren_base'} = 0;
		$self->{'_is_in_from'} = 0;
	}

	if (    $self->{'_is_in_create'} > 1
		and defined $self->_next_token
		and uc( $self->_next_token ) eq 'AS'
		and !$self->{'_is_in_with'} )
	{
		$self->{'_is_in_materialized'} = 0;
		$self->_new_line( $token, $$last )
		  if ( $$last ne '(' and !$self->{'_is_in_create'} );
		if ( $self->{'_is_in_returns_table'}
			and !$self->{'_parenthesis_level'} )
		{
			$self->{'_is_in_returns_table'} = 0;
			$self->_new_line( $token, $$last );
			$self->_back( $token, $$last );
			$self->_add_token( $token, $$last );
			$$last = $self->_set_last( $token, $$last );
			return 1;
		}
		else {
			$self->_over( $token, $$last )
			  if ( $self->{'_is_in_procedure'} );
		}
	}
	if (
		(
			( $self->{'_is_in_with'} > 1 && $self->_at_with_level )
			|| ( $self->{'_is_in_operator'}
				&& !$self->{'_parenthesis_level'} )
		)
		&& !$self->{'_parenthesis_with_level'}
		&& !$self->{'_is_in_alter'}
		&& !$self->{'_is_in_policy'} )
	{
		$self->_new_line( $token, $$last )
		  if (
			!$self->{'_is_in_operator'}
			|| ( !$self->{'_is_in_drop'}
				and defined $self->_next_token
				and $self->_next_token eq ';' )
		  );

		if ( !$self->{'_is_in_operator'} ) {
			$self->_set_level( $self->_pop_level( $token, $$last ),
				$token, $$last );
			$self->_back( $token, $$last );
                                        # When the WITH clause did not start at column 0 (a CTE
                                        # inside a PL/pgSQL function body, a DO block or any nested
                                        # context), the closing parenthesis must align with the
                                        # level the WITH keyword started at, not the absolute base.
			$self->{'_level'} = $self->{'_with_base_level'}
			 if ( $self->{'_with_base_level'} );
		}
		if ( !$self->{'_is_in_operator'} and defined $self->{_cte_base_level} ) {
			$self->_set_level( $self->{_cte_base_level}, $token, $$last );
			@{ $self->{'_level_stack'} } = @{ $self->{_cte_base_stack} };
			#$self->{'content'} .= $self->_indent if ( $self->{'_new_line'} );
		}
		$self->_add_token($token);

		# The clauses of the CTE body end with it: an ORDER BY at
		# the end of a CTE must not apply to the next one.
		$self->{'_is_in_order_by'} = 0;
		if ( $self->{'_is_in_with'} ) {
			if ( defined $self->_next_token
				&& $self->_next_token eq ',' )
			{
				$self->{'_is_in_with'} = 1;
			}
			else {
				$self->{'_is_in_with'} = 0;
				$self->{'_with_paren_base'} = 0;
				$self->{'_with_base_level'} = 0;

				# Leaving the WITH clause: the CTE body FROM
				# context is over. Clear it so that a following
				# data-modifying statement (INSERT/UPDATE/DELETE)
				# is not wrongly re-indented from the CTE body
				# level. This mirrors the reset that the premature
				# WITH-context reset above performs for the
				# read-only case; here it is done at the proper
				# place, once the CTE is fully closed.
				$self->{'_is_in_from'} = 0;

				# A data-modifying CTE continues with a top-level
				# INSERT/UPDATE/DELETE/MERGE keyword right after the
				# closing parenthesis. Emit a newline so the
				# statement starts on its own line instead of being
				# glued to the CTE closing parenthesis. The same for
				# the main query, a SELECT DISTINCT is not put on a
				# new line by the SELECT keyword.
				$self->_new_line( $token, $$last )
				  if ( defined $self->_next_token
					and $self->_next_token =~
					/^(SELECT|INSERT|UPDATE|DELETE|MERGE)$/i );
			}
		}
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	return 0;
}

=head2 _function_code_as

Format the AS keyword preceding the code of a function or a procedure.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _function_code_as {
	my ( $self, $token, $last ) = @_;

	if (    $self->{'_is_in_create'}
		and !$self->{'_is_in_with'}
		and !$self->{'_is_in_cast'}
		and $self->_next_token !~ /^(IMPLICIT|ASSIGNMENT)$/i )
	{
		$self->_new_line( $token, $$last );
		$self->_add_token($token);
		$self->{'_is_in_set'} = 0;
		$self->_reset_level( $token, $$last )
		  if ( $self->_next_token !~ /CODEPARTB/ );
	}
	else {
		$self->_add_token($token);
	}
	if (   $self->_next_token !~ /(CODEPART|IMPLICIT|ASSIGNMENT)/
		|| $self->_next_token =~ /^'/ )
	{
		if ( !$self->{'_is_in_cast'} and $self->{'_is_in_create'} ) {

			# extract potential code joined with the code separator
			my $code = $self->{'_tokens'}->[0];
			if ( $code =~ s/^'(.)/$1/ ) {
				$code =~ s/[;\s]*'$//;
				# With an empty string or 0, tokenize_sql reads the whole query again.
				if ( $code ) {
					my @tmp_arr = $self->tokenize_sql($code);
					push( @tmp_arr, ";", "'" );
					shift( @{ $self->{'_tokens'} } );
					unshift( @{ $self->{'_tokens'} }, "'", @tmp_arr );
				}
			}
			$self->{'_fct_code_delimiter'} = '1';
		}
	}
	$self->{'_is_in_create'} = 0;
	$$last = $self->_set_last( $token, $$last );
	return 1;
}

=head2 _dml_keyword

Format the SELECT, PERFORM, UPDATE and DELETE keywords.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _dml_keyword {
	my ( $self, $token, $last ) = @_;

	$self->{'no_break'} = 0;

	if (   $token =~ /^(SELECT|UPDATE|DELETE|INSERT)$/i
		&& $self->{'_is_in_policy'} )
	{
		$self->_over( $token, $$last );
	}

	if (   $token =~ /^(UPDATE|DELETE|INSERT)$/i
		&& $self->{'_is_in_merge'} )
	{
		$self->_over( $token, $$last ) if ($#{$self->{'_level_stack'}} >= 0 and $self->{'_level_stack'}[-1]+1 != $self->{'_level'});
	}

	# case of ON DELETE/UPDATE clause in create table statements
	if ( $token =~ /^(UPDATE|DELETE)$/i && $self->{'_is_in_create'} ) {
		$self->_add_token($token);
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	if ( uc($token) eq 'UPDATE' and $$last =~ /^(FOR|KEY|DO)$/i ) {
		$self->_add_token($token);
		if ( uc($$last) eq 'DO' && defined $self->_next_token
			&& uc( $self->_next_token ) eq 'SET' )
		{
			$self->{'_current_sql_stmt'} = 'DO UPDATE';
		}
	}
	elsif (
		  !$self->{'_is_in_policy'}
		&& $token !~ /^(DELETE|UPDATE)$/i
		&& ( !defined $self->_next_token
			|| uc($self->_next_token) ne 'DISTINCT' )
	  )
	{
		$self->_new_line( $token, $$last )
		  if ( !defined $$last or $$last ne "\\\\" );
		$self->_add_token($token);
		$self->_new_line( $token, $$last )
		  if ( !$self->{'wrap_after'}
			and ( !defined $$last or $$last ne "\\\\" ) );
		$self->_over( $token, $$last );
	}
	else {
		if ( $self->{'_is_in_policy'} > 1 ) {
			$self->_new_line( $token, $$last );
		}
		$self->_add_token($token);
		if ( $self->{'_is_in_policy'} > 1) {
			$self->_new_line( $token, $$last );
			$self->_over( $token, $$last );
		}
		$self->{'_is_in_policy'}++ if ( $self->{'_is_in_policy'} );
	}
	return 0;
}

=head2 _group_order_limit

Format the GROUP, ORDER, LIMIT, EXCEPTION and ON CONFLICT keywords.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _group_order_limit {
	my ( $self, $token, $last ) = @_;

	if (    $self->{'format_type'}
		and uc($token) eq 'GROUP'
		and defined $self->_next_token
		and uc( $self->_next_token() ) eq 'BY' )
	{
		$self->{'no_break'} = 1;
	}
	if ( uc($token) eq 'ORDER' and defined $self->_next_token() and uc( $self->_next_token() ) eq 'BY' )
	{
		$self->{'_is_in_order_by'} = 1;
	}
	else {
		$self->{'_is_in_order_by'} = 0;
	}
	$self->{'_is_in_value'}             = 0;
	$self->{'_parenthesis_level_value'} = 0;
	if (   uc($token) eq 'GROUP' and !defined $$last
		or uc($$last) eq 'EXCLUDE' )
	{
		$self->_add_token($token);
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	if (   ( $self->{'_is_in_within'} && uc($token) eq 'GROUP' )
		|| ( $self->{'_is_in_over'} && uc($token) eq 'ORDER' ) )
	{
		$self->_add_token($token);
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	if ( $self->{'_has_over_in_join'} and uc($token) eq 'GROUP' ) {
		$self->_back( $token, $$last );
		$self->{'_has_over_in_join'} = 0;
	}
	$self->{'_is_in_join'} = 0;
	$self->{'_has_limit'}  = 1 if ( uc($token) eq 'LIMIT' );
	# Clause of a subquery in the arguments of a function: at the
	# level of its SELECT, the FROM clause there does not indent the
	# list of tables.
	my $subq =
	  ( $self->{'_is_in_function'} and $self->_at_subquery_top )
	  ? $self->{'_subquery_stack'}[-1]
	  : undef;
	if ( $subq and defined $subq->{'clause_level'} ) {
		$self->_set_level( $subq->{'clause_level'}, $token, $$last );
	}
	elsif ( $token !~ /^EXCEPTION/i ) {
		$self->_back( $token, $$last );
	}
	else {
		$self->_set_level( $self->_pop_level( $token, $$last ),
			$token, $$last );
	}
	if (   uc($token) ne 'EXCEPTION'
		or not defined $$last
		or uc($$last) ne 'RAISE' )
	{
		# Excluding CREATE/DROP GROUP
		if ( uc($token) ne 'LIMIT' or !$self->{'_is_in_create'} ) {
			$self->_new_line( $token, $$last )
			  if (
				(
					!$self->{'_is_in_function'}
					or $self->_at_subquery_top
				)
				and ( not defined $$last or $$last !~ /^(CREATE|DROP)$/ )
			  );
		}
	}

	# Store current indent position to print END at the right level
	if ( uc($$last) ne 'RAISE' and uc($token) eq 'EXCEPTION' ) {
		$self->{'_is_in_exception'} = 1;
		if ( $#{ $self->{'_begin_level'} } >= 0 ) {
			$self->_set_level( $self->{'_begin_level'}[-1],
				$token, $$last );
		}
	}
	elsif ( uc($$last) eq 'RAISE' and uc($token) eq 'EXCEPTION' ) {
		$self->_push_level( $self->{'_level'}, $token, $$last );
		$self->_over( $token, $$last );
	}
	$self->{'_is_in_where'}-- if ( $self->{'_is_in_where'} );
	$self->_add_token($token);
	if ( uc($token) eq 'EXCEPTION' && $self->{'_level'} == 0 ) {
		$self->_over( $token, $$last );
	}
	return 0;
}

=head2 _join_keyword

Format the LEFT, RIGHT, FULL, INNER, OUTER, CROSS and NATURAL keywords of a join.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _join_keyword {
	my ( $self, $token, $last ) = @_;

	$self->{'no_break'} = 0;
	# When join_on_indent is enabled, only step back once per join clause:
	# a join spelled with several keywords, such as LEFT OUTER JOIN, must
	# not step back once per keyword or it loses one indentation level.
	my $level_before_join = $self->{'_level'};
	my $stepped_back = 0;
	if (    !$self->{'_is_in_join'}
		and ( defined $$last and $$last ne ')' )
		and ( !$self->{'join_on_indent'}
			or $$last !~ /^(?:LEFT|RIGHT|FULL|INNER|OUTER|CROSS|NATURAL)$/i ) )
	{
		if ($#{ $self->{'_level_stack'} } < 0 or $self->{'_level'} > $self->{'_level_stack'}[-1]+1) {
			$self->_back( $token, $$last );
			$stepped_back = 1;
		}
	}
	if ( $self->{'_has_over_in_join'} ) {
		$self->{'_has_over_in_join'} = 0;
		$self->_back( $token, $$last );
	}

	if ( $token =~ /(?:LEFT|RIGHT|FULL|CROSS|NATURAL)$/i ) {
		$self->_new_line( $token, $$last );
		$self->_over( $token, $$last )
		  if (
			$self->{'_level'} == 0
			|| ( $self->{'_is_in_with'} > 1 and $self->{'_level'} == 1 )
			# A plain relation ( a table, not a sub-query ) sits at the FROM
			# level, so the alignment step back above must be compensated
			# to line the join keyword up with it, exactly as at top level.
			# When the relation is itself a parenthesised sub-query
			# ( ... ) AS x its closing parenthesis has already dropped the
			# level below the FROM level, so the step back is what aligns
			# the join with the FROM keyword and must not be compensated.
			|| ( $stepped_back
				and $level_before_join == $self->{'_is_in_from'} )
		  );
	}
	if (   ( $token =~ /(?:INNER|OUTER)$/i )
		&& ( $$last !~ /(?:LEFT|RIGHT|CROSS|NATURAL|FULL)$/i ) )
	{
		$self->_new_line( $token, $$last );
		$self->_over( $token, $$last ) if ( !$self->{'_is_in_join'} );
	}
	$self->_add_token($token);
	return 0;
}

=head2 _and_or

Format the AND and OR operators.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _and_or {
	my ( $self, $token, $last ) = @_;

	$self->{'_is_in_where'} = 0;

	# Try to detect AND in BETWEEN clause to prevent newline insert
	if (
		uc($token) eq 'AND'
		and (
			$self->{'_is_in_between'}
			|| ( defined $$last
				&& $$last =~ /^(PRECEDING|FOLLOWING|ROW)$/i )
		)
	  )
	{
		$self->_add_token($token);
		$$last = $self->_set_last( $token, $$last );
		$self->{'_is_in_between'} = 0;
		return 1;
	}
	$self->{'no_break'} = 0;
	if ( $self->{'_is_in_join'} ) {
		$self->_over( $token, $$last );
		$self->{'_has_over_in_join'} = 1;
	}
	$self->{'_is_in_join'} = 0;
	# Keep query predicates multiline inside procedural conditions.
	if (    ( !$self->{'_is_in_if'}
			or ( $self->{'_is_subquery'} and $self->{'_parenthesis_level'} ) )
		and !$self->{'_is_in_index'}
		and !$self->{'_is_in_merge'}
		and ( not defined $$last or $$last !~ /^(?:CREATE)$/i )
		and ( $self->{'_is_in_create'} <= 2 or $self->{'_is_in_policy'})
		and !$self->{'_is_in_trigger'} )
	{
		$self->_new_line( $token, $$last );
		if ( !$self->{'_and_level'}
			and ( !$self->{'_level'} || $self->{'_is_in_alter'} ) )
		{
			$self->_over( $token, $$last );
		}
		elsif ( $self->{'_and_level'}
			and !$self->{'_level'}
			and uc($token) eq 'OR' )
		{
			$self->_over( $token, $$last );
		}
		elsif ( $#{ $self->{'_level_stack'} } >= 0
			and $self->{'_level'} == $self->{'_level_stack'}[-1] )
		{
			$self->_over( $token, $$last );
		}
	}
	$self->_over( $token, $$last ) if ($self->{'_is_in_merge'});
	$self->_add_token($token);
	$self->{'_and_level'}++ if (!$self->{'_is_in_merge'});
	return 0;
}

=head2 _using_clause

Format the USING keyword, and WITH CHECK in a policy.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _using_clause {
	my ( $self, $token, $last ) = @_;

	if ( !$self->{'_is_in_from'} ) {
		$self->_over( $token, $$last )
		  if (
			$self->{'_is_in_operator'}
			|| (   $self->{'_is_in_policy'}
				&& !$self->{'format_type'}
				&& !$self->{'_is_in_policy'}
				&& !$self->{'_is_in_using'} )
		  );
		if ( $self->{'_is_in_policy'} and uc($token) eq 'USING' )
		{
			$self->{'_policy_as_using'} = 1;
			$self->_over( $token, $$last ) if ($self->{'_level'} == 0);

		}
		if ( uc($token) eq 'USING' ) {
			$self->_push_level( $self->{'_level'}, $token, $$last );
			# Remember the stack entry so that it can be removed at
			# the end of the statement (EXECUTE ... USING, RAISE ...
			# USING), otherwise it leaks and breaks END LOOP/END IF.
			$self->{'_using_stack_idx'} = $#{ $self->{'_level_stack'} };
		}
		$self->_set_level( $self->_pop_level( $token, $$last ),
			$token, $$last )
		  if ( uc($token) eq 'WITH' and uc($self->_next_token) eq 'CHECK'
			and $self->{'_is_in_policy'} and $self->{'_policy_as_using'});

		$self->_set_level( $self->_pop_level( $token, $$last ),
			$token, $$last )
		  if ( uc($token) eq 'WITH'
			and ($self->{'_is_in_policy'} > 1 or uc($self->_next_token) eq 'CHECK')
			&& !$self->{'format_type'}
			&& $self->{'_is_in_using'} );

		$self->_over( $token, $$last )
		  if ( uc($token) eq 'WITH' and uc($self->_next_token) eq 'CHECK'
			and $self->{'_is_in_policy'} and $self->{'_level'} == 0);

		$self->_new_line( $token, $$last )
		  if (  uc($$last) ne 'EXCLUDE'
			and !$self->{'_is_in_index'}
			and !$self->{'_is_in_function'} );
	}
	else {
		# USING from join clause disable line break like in function
		$self->{'_is_in_function'}++;

		# Restore FROM position, but not inside a PL/pgSQL block:
		# FROM doesn't push any level so this would pop the level
		# stored by the enclosing LOOP/IF/BEGIN (DELETE ... USING).
		$self->_set_level( $self->_pop_level( $token, $$last ),
			$token, $$last )
		  if ( !$self->{'_is_in_join'} and $self->{'_is_in_block'} == -1 );
	}
	$self->_add_token($token);

	if (defined $self->_next_token and uc($self->_next_token) eq 'ERRCODE') {
		$self->_set_level( $self->_pop_level( $token, $$last ),
			$token, $$last );
		# the level stored by USING has already been removed
		delete $self->{'_using_stack_idx'};
	}

	$self->{'_is_in_using'} = 1;
	$self->{'_is_in_policy'}++
	  if ( !$self->{'_is_in_from'}
		&& !$self->{'_is_in_join'}
		&& uc($$last) ne 'EXCLUDE'
		&& !$self->{'_is_in_function'}
		&& !$self->{'_is_in_operator'}
		&& !$self->{'_is_in_create'}
		&& !$self->{'_is_in_index'} );
	return 0;
}

=head2 _default_token

Format a token that is not handled by the previous branches.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _default_token {
	my ( $self, $token, $last ) = @_;

	return 1 if ( $self->{'keep_newline'} and $token =~ /^\s+$/ );

	if ($self->{'_is_in_returning'} and uc($token) eq 'INSERT') {
		$self->{'_is_in_returning'} = 0;
	}

	if (    $self->{'_fct_code_delimiter'}
		and $self->{'_fct_code_delimiter'} =~ /^'.*'$/ )
	{
		$self->{'_fct_code_delimiter'} = "";
		$self->{'_language_sql'}       = 0;
	}
	if (    $self->{'_is_in_block'} != -1
		and !$self->{'_fct_code_delimiter'}
		and !$self->{'_is_in_bare_block'} )
	{
		$self->{'_is_in_block'}     = -1;
		$self->{'_is_in_procedure'} = 0;
		$self->{'_is_in_function'}  = 0;
	}

	# special case with comment
	if ( $token =~ /^\s*--/ ) {
		if ( !$self->{'no_comments'} ) {
			$token =~ s/^(\s*)(--.*)/$2/s;
			my $start = $1 || '';
			if ( $start =~ /\n/s ) {
				$self->_new_line( $token, $$last ), $self->_add_token('')
				  if (  defined $$last
					and $$last eq ';'
					and $self->{'content'} !~ /\n$/s );
				$self->_new_line( $token, $$last );
			}
			$token =~ s/\s+$//s;
			$token =~ s/^\s+//s;
			$self->_add_token($token);
			$self->_new_line( $token, $$last )
			  if (
				$start
				|| (   $self->{'content'} !~ /\n$/s
					&& defined $self->_next_token
					&& uc( $self->_next_token ) ne 'AS' )
			  );

# Add extra newline after the last comment if we are not in a block or a statement
			if ( defined $self->_next_token
				and $self->_next_token !~ /^\s*--/ )
			{
				$self->{'content'} .= "\n"
				  if (  $self->{'_is_in_block'} == -1
					and !$self->{'_is_in_declare'}
					and !$self->{'_fct_code_delimiter'}
					and !$self->{'_current_sql_stmt'}
					and defined $$last
					and $self->_is_comment($$last)
					and $self->{'content'} !~ /\n$/s );
			}
			$$last = $self->_set_last( $token, $$last );
		}
		return 1;
	}

	if (    $$last =~ /^(?:SEQUENCE)$/i
		and defined $self->_next_token
		and $self->_next_token !~ /^(OWNED|;)$/i )
	{
		$self->_add_token($token);
		$self->_new_line( $token, $$last );
		$self->_over( $token, $$last );
	}
	else {
		if (
			   defined $$last
			&& $$last eq ')'
			&& ( !defined $self->_next_token
				|| $self->_next_token ne ';' )
		  )
		{
			if (  !$self->{'_parenthesis_level'}
				&& !$self->{'_has_over_in_join'}
				&& $self->{'_is_in_from'} )
			{
				$self->_set_level(
					pop( @{ $self->{'_level_parenthesis'} } ) || 1,
					$token, $$last );
			}
		}
		if (    defined $$last
			and uc($$last) eq 'UPDATE'
			and $self->{'_current_sql_stmt'} eq 'UPDATE' )
		{
			$self->_new_line( $token, $$last );
			$self->_over( $token, $$last );
		}

		if (    defined $$last
			and uc($$last) eq 'AS'
			and uc($token) eq 'WITH' )
		{
			$self->_new_line( $token, $$last );
		}

		if ( uc($token) eq 'INSERT' and defined $$last and $$last eq ';' )
		{
			if ( $#{ $self->{'_level_stack'} } >= 0 ) {
				$self->_set_level( $self->{'_level_stack'}[-1],
					$token, $$last );
			}
			else {
				if (  !$self->{_is_in_procedure}
					|| $self->{'_level'} > 1 )
				{
					$self->_back( $token, $$last );
				}
			}
		}

		if (
			(
				$self->{'_is_in_policy'} > 1
				|| (   $self->{'_is_in_policy'}
					&& $self->{'_is_in_sub_query'} )
			)
			&& $token =~ /^(ALL|SELECT|UPDATE|DELETE|INSERT)$/i
		  )
		{
			$self->_new_line( $token, $$last );
			$self->_over( $token, $$last );
			$self->_add_token($token);
			$self->_new_line( $token, $$last );
			$self->_over( $token, $$last );
			$$last = $self->_set_last( $token, $$last );
			return 1;
		}
		$self->{'_is_in_policy'}++
		  if ( uc($token) eq 'SELECT' and $self->{'_is_in_policy'} );
		if (    $self->{'comma_break'}
			and $self->{'_current_sql_stmt'} eq 'INSERT'
			&& $$last eq '(' )
		{
			$self->_new_line( $token, $$last );
		}

		# Remove extra newline at end of code of SQL functions
		if (    $token eq "'"
			and $$last eq ';'
			and defined $self->_next_token
			and $self->_next_token =~
			/^(;|LANGUAGE|STRICT|SET|IMMUTABLE|STABLE|VOLATILE)$/i )
		{
			$self->{'content'} =~ s/\s+$/\n/s;
		}

		if ($#{ $self->{'_is_in_case'} } >= 0 && defined $$last && $$last eq ';') {
			$self->_new_line( $token, $$last );
		}

		if (   $token =~ /^(UPDATE|DELETE|INSERT)$/i
			&& $self->{'_is_in_merge'} )
		{
			$self->_over( $token, $$last ) if ($self->{'_level_stack'}[-1]+1 != $self->{'_level'});
		}

		if ($self->{'_current_sql_stmt'} =~ /(SELECT|UPDATE)/ and uc($token) eq 'INTO')
		{
			$self->_back( $token, $$last );
			$self->_new_line( $token, $$last );
			# Finally add the token without further condition
			$self->_add_token( $token, $$last );
			$self->_new_line( $token, $$last );
			$self->_over( $token, $$last );
			return 1;
		}

		if ($self->{'_is_in_returning'} and uc($token) eq 'INTO')
		{
			$self->{'_is_in_returning'} = 0;
			$self->_back( $token, $$last );
			$self->_new_line( $token, $$last );
			# Finally add the token without further condition
			$self->_add_token( $token, $$last );
			$self->_new_line( $token, $$last );
			$self->_over( $token, $$last );
			return 1;
		}

		# Finally add the token without further condition
		$self->_add_token( $token, $$last );

		if ( uc($token) eq 'RETURN' and defined $self->_next_token
			and uc($self->_next_token) eq 'QUERY' )
		{
			$self->_push_level( $self->{'_level'}, $token, $$last );
			$self->{ '_is_in_return_query' } = 1;
		}

		if ( $$last eq "'" and $token =~ /^(BEGIN|DECLARE)$/i ) {
			$$last = $self->_set_last( $token, $$last );
			$self->_new_line( $token, $$last );
			$self->_over( $token, $$last );
		}

		# Reset CREATE statement flag when using CTE
		if (   $self->{'_is_in_create'}
			&& $self->{'_is_in_with'}
			&& uc($token) eq 'WITH'
			&& uc($$last) eq 'AS' )
		{
			$self->{'_is_in_create'} = 0;
		}
		if (
			   defined $$last
			&& uc($$last) eq 'LANGUAGE'
			&& $self->_is_keyword( $$last, $token )
			&& ( !defined $self->_next_token
				|| $self->_next_token ne ';' )
		  )
		{
			$self->_new_line( $token, $$last );
		}
	}
	return 0;
}


=head2 _open_parenthesis

Format an opening parenthesis.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _open_parenthesis {
	my ( $self, $token, $last ) = @_;

	if (
		$self->{'_is_in_aggregate'} && defined $self->_next_token
		and (  $self->_is_keyword( $self->_next_token )
			or $self->_is_sql_keyword( $self->_next_token ) )
		and uc( $self->_next_token ) ne 'VARIADIC'
	  )
	{
		$self->{'_is_in_aggregate'} = 0;
		$self->{'_has_order_by'}    = 0;
	}
	# CREATE ... AS ( query ): the parenthesis encloses a query, not
	# a list of column definitions, like CREATE ... AS WITH and
	# CREATE ... AS SELECT the CREATE statement context ends here.
	# CREATE [MATERIALIZED] VIEW ... AS ( query ) is formatted the
	# same way.
	if (    ( $self->{'_is_in_create'} or $self->{'_is_in_create_view'} )
		and uc($$last) eq 'AS'
		and defined $self->_next_token
		and $self->_next_token =~ /^(SELECT|WITH|VALUES|TABLE)$/i )
	{
		$self->{'_is_in_create'}      = 0;
		$self->{'_is_in_create_view'} = 0;

		# Its closing parenthesis goes on its own line at the level
		# of the CREATE statement.
		$self->{'_ctas_paren'} = {
			paren => $self->{'_parenthesis_level'},
			level => $self->_current_line_level()
		};
	}
	$self->{'_is_in_create'}++     if ( $self->{'_is_in_create'} );
	$self->{'_is_in_constraint'}++ if ( $self->{'_is_in_constraint'} );
	# case of insert with multiple values, don't stay single line
	if (uc($$last) eq 'VALUES' && $self->{'_current_sql_stmt'} eq 'INSERT' && $self->{'_current_full_sql_stmt'} =~ /\) , \(/) {
		$self->_new_line( $token, $$last );
		$self->_over( $token, $$last );
	}
	$self->_add_token( $token, $$last );
	if ( defined $self->_next_token
		and uc( $self->_next_token ) eq 'SELECT' )
	{
		$self->{'_is_in_cast'} = 0;

		# The body of a CTE: the counter _is_subquery is not
		# decremented at the end of a CTE, remember its value
		# before this body so that the subqueries of each CTE
		# are counted the same way as the ones of the first CTE.
		$self->{'_cte_subquery_base'} = $self->{'_is_subquery'}
		  if (  $self->{'_is_in_with'}
			and defined $$last
			and $$last =~ /^(?:AS|MATERIALIZED)$/i );
		$self->{'_is_subquery'}++;
		$self->_subquery_open();
	}
	# A data-modifying CTE body -- WITH x AS ( INSERT/UPDATE/DELETE/MERGE ... )
	# -- is the only place in valid SQL where a '(' is directly followed
	# by one of these keywords. Treat it like the parenthesised sub-query
	# handled just above so the body is indented and the CTE closing
	# parenthesis (and the trailing top-level statement) are dedented
	# correctly. Without this the body keyword is mistaken for a fresh
	# top-level statement and reset to the base level.
	elsif ( defined $self->_next_token
		and $self->{'_is_in_with'} > 1
		and $self->_next_token =~ /^(INSERT|UPDATE|DELETE|MERGE)$/i )
	{
		$self->{'_is_in_cast'} = 0;
		$self->{'_cte_subquery_base'} = $self->{'_is_subquery'};
		$self->{'_is_subquery'}++;
	}
	if (    defined $self->_next_token
		and $self->_next_token eq ')'
		and !$self->{'_is_in_create'} )
	{
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	if (   !$self->{'_is_in_index'}
		&& !$self->{'_is_in_publication'}
		&& !$self->{'_is_in_distinct'}
		&& !$self->{'_is_in_filter'}
		&& !$self->{'_is_in_grouping'}
		&& !$self->{'_is_in_partition'}
		&& !$self->{'_is_in_over'}
		&& !$self->{'_is_in_trigger'}
		&& !$self->{'_is_in_policy'}
		&& !$self->{'_is_in_aggregate'}
		&& !$self->{'no_break'}
		&& !$self->{'_is_in_generated'} )
	{
		if (   uc($$last) eq 'AS'
			|| $self->{'_is_in_create'} == 2
			|| (defined $self->_next_token() and uc( $self->_next_token ) eq 'CASE' ))
		{
			$self->_new_line( $token, $$last )
			  if ( defined $self->_next_token() and
				(
					  !$self->{'_is_in_function'}
					or uc($self->_next_token) eq 'CASE'
				)
				and $self->_next_token ne ')'
				and $self->_next_token !~ /^(PARTITION|ORDER)$/i
			  );
		}
		if ( $self->{'_is_in_with'} == 1 or $self->{'_is_in_explain'} )
		{
			$self->_over( $token, $$last );
			$self->_new_line( $token, $$last )
			  if ( !$self->{'wrap_after'} );
			$$last = $self->_set_last( $token, $$last )
			  if (!$self->{'_is_in_explain'}
				|| $self->{'wrap_after'} );
			return 1;
		}
		if (    !$self->{'_is_in_if'}
			and !$self->{'_is_in_alter'}
			and ( !$self->{'_is_in_function'} or $$last ne '(' )
			and uc($$last) ne 'CHECK' )
		{
			$self->_over( $token, $$last )
			  if ( $self->{'_is_in_operator'} <= 2
				&& $self->{'_is_in_create'} <= 2 );
			if (    !$self->{'_is_in_function'}
				and !$self->_is_type( $self->_next_token ) )
			{
				if ( $self->{'_is_in_operator'} == 1 ) {
					$self->_new_line( $token, $$last );
					$self->{'_is_in_operator'}++;
				}
				elsif ( $self->{'_is_in_type'} ) {
					$self->_new_line( $token, $$last );
				}
			}
			$$last = $self->_set_last( $token, $$last );
		}
		if ( $self->{'_is_in_type'} == 1 ) {
			$$last = $self->_set_last( $token, $$last );
			return 1;
		}
	}

	if (
		   $self->{'format_type'}
		&& $self->{'_current_sql_stmt'} =~ /(FUNCTION|PROCEDURE)/i
		&& $self->{'_is_in_create'} == 2
		&& ( not defined $self->_next_token
			or $self->_next_token ne ')' )
	  )
	{
		$self->_over( $token, $$last )
		  if ( $self->{'_is_in_block'} < 0 );
		$self->_new_line( $token, $$last );
		return 1;
	}
	return 0;
}

=head2 _close_parenthesis

Format a closing parenthesis.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _close_parenthesis {
	my ( $self, $token, $last ) = @_;

	if ( defined $self->_next_token ) {
		my $next = quotemeta( $self->_next_token ) || 'SELECT';
		if (
				!$self->{'_parenthesis_level'}
			and defined $self->_next_token
			and $self->_is_keyword( $self->_next_token )
			or ( !grep( /^$next$/, %{ $self->{'dict'}->{'symbols'} } ) )
		  )
		{
			$self->{'_is_in_where'} = 0;
		}
	}
	if (    $self->{'_is_in_constraint'}
		and defined $self->_next_token
		and ( $self->_next_token eq ',' or $self->_next_token eq ')' ) )
	{
		$self->{'_is_in_constraint'} = 0;
	}
	elsif ( $self->{'_is_in_constraint'} ) {
		$self->{'_is_in_constraint'}--;
	}

	# Case of CTE and explain
	if ( $self->{'_is_in_with'} == 1 || $self->{'_is_in_explain'} ) {
		$self->_back( $token, $$last );
		$self->_new_line( $token, $$last )
		  if ( !$self->{'wrap_after'} && !$self->{'_is_in_overlaps'} );
		$self->_add_token($token);
		$$last = $self->_set_last( $token, $$last )
		  if ( $token ne ')' or (defined $self->_next_token and uc( $self->_next_token ) ne 'AS') );
		$self->{'_is_in_explain'} = 0;
		return 1;
	}
	if (
		(
			   $self->{'format_type'}
			&& $self->{'_current_sql_stmt'} =~ /(FUNCTION|PROCEDURE)/i
			&& $self->{'_is_in_create'} == 2
		)
		|| ( defined $self->_next_token
			and uc( $self->_next_token ) eq 'INHERITS' )
	  )
	{
		$self->_back( $token, $$last )
		  if ( $self->{'_is_in_block'} < 0 );
		$self->_new_line( $token, $$last )
		  if ( defined $$last && $$last ne '(' );
	}
	if (
		   $self->{'_is_in_index'}
		|| $self->{'_is_in_alter'}
		|| $self->{'_is_in_partition'}
		|| $self->{'_is_in_policy'}
		|| ( defined $self->_next_token
			and uc($self->_next_token) eq 'OVER' )
	  )
	{
		$self->_add_token('');
		$self->_add_token($token);
		$self->{'_is_in_over'} = 0
		  if ( !$self->{'_parenthesis_level'} );
		$$last = $self->_set_last( $token, $$last );
		$self->{'_is_in_create'}-- if ( $self->{'_is_in_create'} );
		return 1;
	}
	if ( defined $self->_next_token && $self->_next_token !~ /FILTER/i )
	{
		my $add_nl = 0;
		$add_nl = 1
		  if (
				$self->{'_is_in_create'} > 1
			and defined $$last
			and $$last ne '('
			and !$self->{'_is_in_cast'}
			and (
				not defined $self->_next_token
				or $self->_next_token =~
				/^(TABLESPACE|PARTITION|AS|;)$/i
				or ( uc($self->_next_token) eq 'ON'
					and !$self->{'_parenthesis_level'} )
			)
		  );
		$add_nl = 1
		  if (
				$self->{'_is_in_type'} == 1
			and uc($self->_next_token) ne 'AS'
			and ( not defined $self->_next_token
				or $self->_next_token eq ';' )
		  );
		$add_nl = 1
		  if ( $self->{'_current_sql_stmt'} ne 'INSERT'
			and !$self->{'_is_in_function'}
			and ( defined $self->_next_token
				and $self->_next_token =~ /^(SELECT|WITH)$/i )
			and defined $self->{'_tokens'}[1]
			and $self->{'_tokens'}[1] !~ /^(ORDINALITY|FUNCTION|CHECK)$/i
			and (  $self->{'_is_in_create'}
				or $$last ne ')' and $$last ne ']' )
			and (  uc( $self->_next_token ) ne 'WITH'
				or uc( $self->{'_tokens'}->[1] ) !~ /TIME|INOUT/i )
		  );

		$self->_new_line( $token, $$last ) if ($add_nl);

		if (    !$self->{'_is_in_grouping'}
			and !$self->{'_is_in_trigger'}
			and !$self->{'no_break'}
			and !$self->{'_is_in_generated'}
			and $self->{'_is_in_create'} <= 2
			and uc($self->_next_token) ne 'LOOP' )
		{
			$self->_back( $token, $$last );
		}
		$self->{'_is_in_create'}-- if ( $self->{'_is_in_create'} );
	}
	if ( !$self->{'_parenthesis_level'} ) {
		$self->{'_is_in_filter'}    = 0;
		$self->{'_is_in_within'}    = 0;
		$self->{'_is_in_grouping'}  = 0;
		$self->{'_is_in_over'}      = 0;
		$self->{'_has_order_by'}    = 0;
		$self->{'_is_in_policy'}    = 0;
		$self->{'_is_in_aggregate'} = 0;
		$self->{'_policy_as_using'} = 0;
	}
	$self->_add_token($token);

	# Do not go further if this is the last token
	if ( not defined $self->_next_token ) {
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}

	# When closing CTE statement go back again
	if (
		(
			$self->_next_token =~ /^(?:SELECT|INSERT|UPDATE|DELETE)$/i
			and !$self->{'_is_in_policy'}
		)
		or (    $self->{'_is_in_with'}
			and $self->{'_subquery_closing'}
			and $self->{'_is_subquery'}
			and ( $self->{'_is_subquery'} - $self->{'_cte_subquery_base'} ) % 2 == 0 )
	  )
	{
		$self->_back( $token, $$last )
		  if (
				$self->{'_current_sql_stmt'} ne 'INSERT'
			and !$self->{'_is_closing_function'}
			and (
				   !$self->{'_parenthesis_level'}
				or !defined $self->_next_token
				or uc( $self->_next_token ) eq 'AS'
				or (    $#{ $self->{'_tokens'} } >= 1
					and $self->{'_tokens'}->[1] eq ',' )
			)
		  );
	}
	$self->{'_is_subquery'}--
	  if (
			$self->{'_is_subquery'}
		and $self->{'_subquery_closing'}
		and defined $self->_next_token
		and $#{ $self->{'_tokens'} } >= 1
		and ( uc( $self->_next_token ) eq 'AS'
			or $self->{'_tokens'}->[1] eq ',' )
	  );
	if ( $self->{'_is_in_create'} <= 1 ) {
		my $next_tok = quotemeta( $self->_next_token );
		$self->_new_line( $token, $$last )
		  if (
			defined $self->_next_token
			and $self->_next_token !~
/^(?:AS|IS|THEN|INTO|BETWEEN|ON|IN|FILTER|WITHIN|DESC|ASC|WITHOUT|CASCADE)$/i
			and ( $self->_next_token !~ /^(AND|OR)$/i
				or !$self->{'_is_in_if'} )
			and $self->_next_token ne ')'
			and $self->_next_token !~ /^:/
			and $self->_next_token ne ';'
			and $self->_next_token ne ','
			and $self->_next_token ne '||'
			and uc( $self->_next_token ) ne 'CONCAT'
			and (  $self->_is_keyword( $self->_next_token )
				or $self->_is_function( $self->_next_token ) )
			and $self->{'_current_sql_stmt'} !~ /^(GRANT|REVOKE)$/
			and !exists $self->{'dict'}->{'symbols'}{$next_tok}
			and !$self->{'_is_in_over'}
			and !$self->{'_is_in_cast'}
			and !$self->{'_is_in_domain'}
			and !$self->{'_is_in_merge'}
		  );
	}
	return 0;
}

=head2 _comma

Format a comma.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _comma {
	my ( $self, $token, $last ) = @_;

	my $add_newline = 0;

	# Format INSERT with multiple values
	if (    $self->{'_current_sql_stmt'} eq 'INSERT'
		and $$last eq ')'
	        and defined $self->_next_token()
		and $self->_next_token eq '(' )
	{
		$self->_new_line( $token, $$last )
		  if ( $self->{'comma'} eq 'start' );
		$self->_add_token($token);
		$self->_new_line( $token, $$last )
		  if ( $self->{'comma'} eq 'end' );
		return 1;
	}
	$self->{'_is_in_constraint'} = 0
	  if ( $self->{'_is_in_constraint'} == 1 );
	$self->{'_col_count'}++ if ( !$self->{'_is_in_function'} );
	if (    ( $self->{'_is_in_over'} or $self->{'_has_order_by'} )
		and !$self->{'_parenthesis_level'}
		and !$self->{'_parenthesis_function_level'} )
	{
		$self->{'_is_in_over'}   = 0;
		$self->{'_has_order_by'} = 0;
		$self->_back( $token, $$last );
	}
	$add_newline = 1
	  if (
		   !$self->{'no_break'}
		&& !$self->{'_is_in_generated'}
		&& !$self->{'_is_in_function'}
		&& !$self->{'_is_in_distinct'}
		&& !$self->{'_is_in_array'}
		&& (   $self->{'comma_break'}
			|| $self->{'_current_sql_stmt'} ne 'INSERT' )
		&& ( $self->{'_current_sql_stmt'} ne 'RAISE' )
		&& (   $self->{'_current_sql_stmt'} !~ /^(FUNCTION|PROCEDURE)$/
			|| $self->{'_fct_code_delimiter'} ne '' )
		&& !$self->{'_is_in_where'}
		&& !$self->{'_is_in_drop'}
		&& !$self->{'_is_in_index'}
		&& !$self->{'_is_in_aggregate'}
		&& !$self->{'_is_in_alter'}
		&& !$self->{'_is_in_publication'}
		&& !$self->{'_is_in_call'}
		&& !$self->{'_is_in_policy'}
		&& !$self->{'_is_in_grouping'}
		&& !$self->{'_is_in_partition'}
		&& ( $self->{'_is_in_constraint'} <= 1 )
		&& ( $self->{'_is_in_create'} <= 2 )
		&& $self->{'_is_in_operator'} != 1
		&& !$self->{'_has_order_by'}
		&& $self->{'_current_sql_stmt'} !~ /^(GRANT|REVOKE)$/
		&& (defined $self->_next_token and (
			$self->_next_token !~ /^('$|\s*\-\-)/is
			or
			( $self->_next_token !~ /^'$/is and $self->{'no_comments'} )
		    )
		)
		&& !$self->{'_parenthesis_function_level'}
		&& (  !$self->{'_col_count'}
			or $self->{'_col_count'} > ( $self->{'wrap_after'} - 1 ) )
		|| ( $self->{'_is_in_with'} and !$self->{'wrap_after'} )
	  );
	$self->{'_col_count'} = 0
	  if ( $self->{'_col_count'} > ( $self->{'wrap_after'} - 1 ) );
	$add_newline = 0
	  if ( $self->{'_is_in_using'} and $self->{'_parenthesis_level'} );
	$add_newline = 0 if ( $self->{'no_break'} );

	if ( $self->{'_is_in_with'} >= 1 && $self->_at_with_level ) {
		$add_newline = 1 if ( !$self->{'wrap_after'} );
	}
	if (   $self->{'format_type'}
		&& $self->{'_current_sql_stmt'} =~ /(FUNCTION|PROCEDURE)/i
		&& $self->{'_is_in_create'} == 2 )
	{
		$add_newline = 1;
	}
	if ( $self->{'_is_in_alter'} && $self->{'_is_in_operator'} >= 2 ) {
		$add_newline = 1
		  if ( defined $self->_next_token
			and $self->_next_token =~ /^(OPERATOR|FUNCTION)$/i );
	}
	$add_newline = 1 if ( $self->{'_is_in_returns_table'} );
	$self->_new_line( $token, $$last )
	  if ( $add_newline and $self->{'comma'} eq 'start' );
	$self->_add_token($token);
	$add_newline = 0
	  if (  $self->{'_is_in_value'}
		and $self->{'_parenthesis_level_value'} );
	$add_newline = 0
	  if ( $self->{'_is_in_function'} or $self->{'_is_in_statistics'} );
	$add_newline = 0
	  if (  defined $self->_next_token
		and !$self->{'no_comments'}
		and $self->_is_comment( $self->_next_token ) );
	$add_newline = 0
	  if (  defined $self->_next_token
		and $self->_next_token =~ /KEYWCONST/ and $#{$self->{'_tokens'}} >= 1
		and $self->{'_tokens'}[1] =~ /^(LANGUAGE|STRICT)$/i );
	$add_newline = 1 if ( $self->{'_is_in_truncate'});
	  if (
			$add_newline
		and $self->{'comma'} eq 'end'
		and !$self->{'_is_in_merge'}
		and (  $self->{'comma_break'}
			|| ($self->{'_current_sql_stmt'} ne 'INSERT'
		     		&& ($self->{'_current_sql_stmt'} ne 'DO UPDATE'
					|| !$self->{'_parenthesis_level'})) )
	  )
	  {
		$self->_new_line( $token, $$last );
	  }
	return 0;
}

=head2 _statement_end

Format the end of a statement: a semicolon or a psql meta-command that executes the query buffer.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _statement_end {
	my ( $self, $token, $last ) = @_;


# statement separator or executing psql meta command (prefix 'g' includes all its variants)

	# End of statement, remove the level stored by a USING clause
	$self->_drop_using_level( $token, $$last );

	$self->_new_line( $token, $$last )
	  if ( $self->{'isolate_semicolon'}
		and $token eq ';'
		and $self->{'_is_in_block'} == -1
		and index( $self->{'content'}, "\n",
			$self->{'_stmt_start_offset'} ) >= 0 );

	$self->_add_token($token);

	if (  $token eq ';'
		and $#{ $self->{'_is_in_case'} } >= 0
		and uc($$last) ne 'CASE' ) {
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}

	if ( $self->{'_is_in_type'} and $$last eq ')' ) {
		$self->_reset_level( $token, $$last )
		  if ( $self->{'_is_in_block'} == -1
			&& !$self->{'_parenthesis_level'} );
		$self->{'_is_in_type'}--;
	}
	if ( $self->{'_is_in_rule'} ) {
		$self->_back( $token, $$last );
	}
	elsif ( $self->{'_is_in_return_query'} ) {
		$self->_pop_level( $token, $$last );
	}

	# Initialize the statement related variables
	$self->_reset_statement_state();

	# Inside the code of a procedure, a semicolon does not end
	# the CREATE PROCEDURE or DO statement
	$self->{'_is_in_procedure'} = 0
	  if ( !$self->{'_fct_code_delimiter'} );

	if ( $self->{'_insert_values'} ) {
		if (    $self->{'_is_in_block'} == -1
			and !$self->{'_is_in_declare'}
			and !$self->{'_fct_code_delimiter'} )
		{
			$self->_reset_level( $token, $$last );
		}
		elsif ( $self->{'_is_in_block'} == -1
			and $self->{'_current_sql_stmt'} eq 'INSERT'
			and !$self->{'_is_in_create'}
			and !$self->{'_is_in_create_function'} )
		{
			$self->_back( $token, $$last );
			$self->_pop_level( $token, $$last );
		}
		else {
			$self->_set_level( $self->_pop_level( $token, $$last ),
				$token, $$last );
		}
		$self->{'_insert_values'} = 0;
	}
	$self->{'_current_sql_stmt'} = '';
	$self->{'break'} = "\n" unless ( $self->{'spaces'} != 0 );

	$self->_new_line( $token, $$last );

	# Add an additional newline after ; when we are not in a function
	if (    $self->{'_is_in_block'} == -1
		and !$self->{'_is_in_work'}
		and !$self->{'_language_sql'}
		and !$self->{'_is_in_declare'} )
	{
		$self->{'_new_line'} = 0;
		$self->_new_line( $token, $$last );
		$self->{'stmt_number'}++;
		$self->{'content'} .=
		  "-- Statement # $self->{ 'stmt_number' }\n"
		  if ( $self->{'numbering'} and $#{ $self->{'_tokens'} } > 0 );
	}

 # End of statement; remove all indentation when we are not in a BEGIN/END block
	if (   !$self->{'_is_in_declare'}
		and $self->{'_is_in_block'} == -1
		and !$self->{'_fct_code_delimiter'}
		and !$self->{'_is_in_exception'} )
	{
		$self->_reset_level( $token, $$last );
	}
	elsif (
		!$self->{'_language_sql'}
		and ( not defined $self->_next_token
			or $self->_next_token !~ /^INSERT$/ )
		and !$self->{'_is_in_exception'}
	  )
	{
		if ( $#{ $self->{'_level_stack'} } == -1 ) {
			$self->_set_level(
				( $self->{'_is_in_declare'} )
				? 1
				: ( $self->{'_is_in_block'} + 1 ),
				$token, $$last
			);
		}
		else {
			$self->_set_level( $self->{'_level_stack'}[-1],
				$token, $$last );
		}
	}
	$self->{'_stmt_started'} = 0;
	$$last = $self->_set_last( $token, $$last );
	return 0;
}


=head2 _sql_clause

Format the FROM, WHERE, SET, RETURNING, HAVING and VALUES keywords.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _sql_clause {
	my ( $self, $token, $last ) = @_;

	if (    uc($token) eq 'FROM'
		and $self->{'_has_order_by'}
		and !$self->{'_parenthesis_level'} )
	{
		$self->_back( $token, $$last ) if ( $self->{'_has_order_by'} );
	}

	$self->{'no_break'}   = 0;
	$self->{'_col_count'} = 0;
	$self->{'_is_in_set'} = 1
	if ( uc($token) eq 'SET'
		&& $self->{'_current_sql_stmt'} !~ /^(UPDATE|INSERT)$/i );
		
	$self->{'_is_in_returning'} = 1 if ( uc($token) eq 'RETURNING' );

	# special cases for create partition statement
	if (    uc($token) eq 'VALUES' && defined $$last
		and $$last =~ /^(FOR|IN)$/i )
	{
		$self->_add_token($token);
		$self->{'no_break'} = 1;
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	# INSERT ... DEFAULT VALUES: no list of values follows, keep it
	# on the line of the INSERT. What follows, like a RETURNING
	# clause, starts a new line and the level is increased like
	# after the VALUES of a list of values, RETURNING goes back.
	elsif ( uc($token) eq 'VALUES' && defined $$last
		and uc($$last) eq 'DEFAULT' )
	{
		$self->_add_token($token);
		$self->_new_line( $token, $$last )
		  if (  defined $self->_next_token
			and $self->_next_token !~ /^[;\)]$/
			and !$self->{'wrap_after'}
			and !$self->{'compact_clause_body'} );
		$self->_over( $token, $$last );
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	elsif ( uc($token) eq 'FROM' && defined $$last
		and uc($$last) eq 'VALUES' )
	{
		$self->_add_token($token);
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}

	# Case of DISTINCT FROM clause
	if ( uc($token) eq 'FROM' ) {
		if (   uc($$last) eq 'DISTINCT'
			|| $self->{'_is_in_fetch'}
			|| $self->{'_is_in_alter'}
			|| $self->{'_is_in_conversion'}
			|| $self->{'_is_in_set'} )
		{
			$self->_add_token($token);
			$$last = $self->_set_last( $token, $$last );
			$self->{'_is_in_set'} = 0;
			return 1;
		}
		$self->{'_is_in_from'}++
		  if ( !$self->{'_is_in_function'}
			&& !$self->{'_is_in_partition'} );

		# FROM clause of a subquery in the arguments of a function,
		# not FROM in extract(year FROM d): on a new line at the
		# level of the SELECT of the subquery, the indentation of
		# the line is set once FROM is written.
		if ( $self->{'_is_in_function'} and $self->_at_subquery_top ) {
			my $cl = $self->{'_subquery_stack'}[-1]{'clause_level'};
			if ( defined $cl ) {
				$self->_json_layout_break( $cl, $token, $$last );
			}
			else {
				$self->_new_line( $token, $$last );
			}
		}
	}

	if ( uc($token) eq 'WHERE' && !$self->{'_is_in_filter'} ) {
		$self->_back( $token, $$last )
		  if ( $self->{'_has_over_in_join'} );
		$self->{'_is_in_where'}++;
		$self->{'_is_in_from'}-- if ( $self->{'_is_in_from'} );
		$self->{'_is_in_join'}       = 0;
		$self->{'_has_over_in_join'} = 0;
	}
	elsif ( !$self->{'_is_in_function'} ) {
		$self->{'_is_in_where'}-- if ( $self->{'_is_in_where'} );
	}

	if ( uc($token) eq 'SET' and $self->{'_is_in_create'} ) {

		# Add newline before SET statement in function header
		$self->_new_line( $token, $$last )
		  if ( not defined $$last or $$last !~ /^(DELETE|UPDATE)$/i );
	}
	elsif ( uc($token) eq 'WHERE'
		and $self->{'_current_sql_stmt'} eq 'DELETE' )
	{
		$self->_new_line( $token, $$last );
		$self->_add_token($token);
		$self->_over( $token, $$last );
		$$last                  = $self->_set_last( $token, $$last );
		$self->{'_is_in_join'} = 0;
		$$last                  = $self->_set_last( $token, $$last );
		return 1;
	}
	elsif ( uc($token) eq 'SET'
		and defined $$last
		and uc($$last) eq 'UPDATE'
		and !$self->_is_keyword( $self->_next_token() ) )
	{
		$self->{'_is_in_index'} = 0;
		$self->{'_is_in_from'}  = 0;
		$self->_add_token($token);
		$self->_new_line( $token, $$last ) if (!$self->{'_is_in_merge'});
		$self->_over( $token, $$last );
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}
	elsif (
		uc($token) ne 'FROM'
		or (    !$self->{'_is_in_function'}
			and !$self->{'_is_in_statistics'}
			and $self->{'_current_sql_stmt'} !~ /(DELETE|REVOKE)/ )
	  )
	{
		if ( !$self->{'_is_in_filter'}
			and ( uc($token) ne 'SET' or !$self->{'_is_in_index'} ) )
		{
			$self->_back( $token, $$last )
			  if (
				(
					uc($token) ne 'VALUES'
					or $self->{'_current_sql_stmt'} ne 'INSERT'
					and $$last ne "'"
				)
				and (  uc($token) ne 'WHERE'
					or $self->{'_is_in_with'} < 2
					or $self->{'_level'} > 1 )
			  );
			if (    uc($token) eq 'WHERE'
				and $self->{'_is_in_function'}
				and $self->{'_is_subquery'} <= 2 )
			{
				$self->_over( $token, $$last );
			}

			# WHERE or HAVING clause of a subquery in the arguments
			# of a function: at the level of its SELECT
			if (    $token =~ /^(?:WHERE|HAVING)$/i
				and $self->{'_is_in_function'}
				and $self->_at_subquery_top )
			{
				my $cl = $self->{'_subquery_stack'}[-1]{'clause_level'};
				$self->_set_level( $cl, $token, $$last ) if ( defined $cl );
			}
			$self->_new_line( $token, $$last )
			  if ( !$self->{'_is_in_rule'}
				and !$self->{'_is_in_merge'}
				and
				( uc($$last) ne 'DEFAULT'
					or !defined $self->_next_token
					or $self->_next_token() ne ';' )
			  );
		}
	}
	else {
		if (
				uc($token) eq 'FROM'
			and $self->{'_is_in_sub_query'}
			and !grep( /^\Q${$last}\E$/i, @extract_keywords )
			and
			( $self->{'_insert_values'} or $self->{'_is_in_function'} )
			and (
				!$self->{'_is_in_function'}
				or !grep( /^$self->{ '_current_function' }$/,
					@have_from_clause )
			)
		  )
		{
			$self->_new_line( $token, $$last );
			$self->_back( $token, $$last );
		}
		if ( uc($token) eq 'FROM' ) {
			$self->{'_current_function'} = '';
		}
		$self->_add_token($token);
		$$last = $self->_set_last( $token, $$last );
		return 1;
	}

	if (
			uc($token) eq 'VALUES'
		and !$self->{'_is_in_rule'}
		and !$self->{'comma_break'}
		and !$self->{'_is_in_merge'}
		and ( $self->{'_current_sql_stmt'} eq 'INSERT' or $$last eq '(' )
	  )
	{
		$self->_over( $token, $$last )
		if (uc($token) ne 'VALUES' || $self->{'_current_sql_stmt'} ne 'INSERT' || $self->{'_current_full_sql_stmt'} !~ /\) , \(/);

		if ( $self->{'_current_sql_stmt'} eq 'INSERT' or $$last eq '(' )
		{
			$self->{'_insert_values'} = 1;
			$self->_push_level( $self->{'_level'}, $token, $$last );
		}
	}

	if ( !$self->{'_is_in_merge'} and uc($token) eq 'VALUES' and $$last eq '(' ) {
		$self->{'_is_in_value'} = 1;
	}

	if ( uc($token) eq 'WHERE' ) {
		$self->_add_token( $token, $$last );
		$self->{'_is_in_value'}             = 0;
		$self->{'_parenthesis_level_value'} = 0;
	}
	else {
		$self->_add_token($token);
	}

	if ( uc($token) eq 'VALUES' and $$last eq '(' ) {
		$self->_over( $token, $$last );
	}
	elsif (uc($token) eq 'SET'
		&& $self->{'_current_sql_stmt'} eq 'UPDATE' )
	{
		$self->_new_line( $token, $$last )
		  if ( !$self->{'wrap_after'}
			and !$self->{'compact_clause_body'} );
		$self->_over( $token, $$last );
	}
	elsif (
			!$self->{'_is_in_over'}
		and !$self->{'_is_in_filter'}
		and (  uc($token) ne 'SET'
			or $self->{'_current_sql_stmt'} eq 'UPDATE' )
	  )
	{
		if (
				defined $self->_next_token
			and $self->_next_token !~ /\(|;/
			and ( $self->_next_token !~ /^(UPDATE|KEY|NO)$/i
				|| uc($token) eq 'WHERE' )
		  )
		{
			$self->_new_line( $token, $$last )
			  if ( !$self->{'wrap_after'}
				and !$self->{'compact_clause_body'} );
			$self->_over( $token, $$last );
		}
	}
	return 0;
}


=head2 _plpgsql_declare

Format the DECLARE keyword of the code of a function.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_declare {
	my ( $self, $token, $last ) = @_;

	$self->{'_is_in_block'}     = -1;
	$self->{'_is_in_bare_block'} = 0;
	$self->{'_is_in_exception'} = 0;
	$self->{'_is_in_declare'}   = 1;
	$self->_reset_level( $token, $$last );
	$self->_new_line( $token, $$last );
	$self->_add_token($token);
	$self->_new_line( $token, $$last );
	$self->_over( $token, $$last );
	$$last = $self->_set_last( $token, $$last );
	$self->{'_is_in_create_function'} = 0;
	return 1;
}

=head2 _plpgsql_atomic

Format the ATOMIC keyword of a BEGIN ATOMIC function body.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_atomic {
	my ( $self, $token, $last ) = @_;

	$self->_add_token($token);
	$$last = $self->_set_last( $token, $$last );
	$self->_new_line( $token, $$last );
	$self->_over( $token, $$last );
	$self->{'_is_in_block'}++;
	$self->{'_is_in_bare_block'} = 1
	  if ( !$self->{'_fct_code_delimiter'} );

	# Store current indent position to print END at the right level
	$self->_push_level( $self->{'_level'}, $token, $$last );
	return 1;
}

=head2 _plpgsql_begin

Format the BEGIN keyword, start of a block of code or of a transaction.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_begin {
	my ( $self, $token, $last ) = @_;

	$self->{'_is_in_declare'} = 0;
	if ( $self->{'_is_in_block'} == -1 ) {
		$self->_reset_level( $token, $$last );
	}
	$self->_new_line( $token, $$last );
	$self->_add_token($token);
	if ( defined $self->_next_token
		&& $self->_next_token !~
		/^(WORK|TRANSACTION|TRAN|ISOLATION|READ|NOT|DEFERRABLE|ATOMIC|;|\\.*)$/is )
	{
		$self->_new_line( $token, $$last );
		$self->_over( $token, $$last );
		$self->{'_is_in_block'}++;

		# A BEGIN ... END block of code outside a function body,
		# like a BEGIN ATOMIC body or a block written alone.
		$self->{'_is_in_bare_block'} = 1
		  if ( !$self->{'_fct_code_delimiter'} );

		# Store current indent position to print END at the right level
		$self->_push_level( $self->{'_level'}, $token, $$last );
	}
	$self->{'_is_in_work'}++
	  if ( !$self->{'no_grouping'}
		and defined $self->_next_token
		&& $self->_next_token =~
		/^(WORK|TRANSACTION|TRAN|ISOLATION|READ|NOT|DEFERRABLE|;|\\.*)$/is );
	$$last = $self->_set_last( $token, $$last );
	return 1;
}

=head2 _plpgsql_end_transaction

Format COMMIT or ROLLBACK ending a transaction outside a procedure.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_end_transaction {
	my ( $self, $token, $last ) = @_;

	$self->{'_is_in_work'}            = 0;
	$self->{'_is_in_declare'}         = 0;
	$self->{'_is_in_create_function'} = 0;
	$self->_new_line( $token, $$last );
	$self->_set_level( $self->_pop_level( $token, $$last ),
		$token, $$last );
	$self->_add_token($token);
	$$last = $self->_set_last( $token, $$last );
	@{ $self->{'_begin_level'} } = ();
	return 1;
}

=head2 _plpgsql_commit_in_procedure

Format COMMIT or ROLLBACK in the code of a procedure.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_commit_in_procedure {
	my ( $self, $token, $last ) = @_;

	$self->_new_line( $token, $$last );
	$self->_add_token($token);
	$$last = $self->_set_last( $token, $$last );
	@{ $self->{'_begin_level'} } = ();
	return 1;
}

=head2 _plpgsql_if_loop

Format the IF and LOOP keywords.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_if_loop {
	my ( $self, $token, $last ) = @_;

	# WHILE/FOR condition ending with a parenthesis: the closing
	# parenthesis doesn't restore the level before a LOOP so go
	# back to the level of the WHILE/FOR statement.
	my $level_restored = 0;
	if (    uc($token) eq 'LOOP'
		and $$last eq ')'
		and $self->{'_is_in_block'} > -1
		and $#{ $self->{'_is_in_case'} } < 0
		and $#{ $self->{'_level_stack'} } >= 0
		and $self->{'_level'} > $self->{'_level_stack'}[-1] )
	{
		$self->_set_level( $self->{'_level_stack'}[-1], $token, $$last );
		$level_restored = 1;
	}
	if ( $self->{'_is_in_join'} ) {
		$self->{'_is_in_join'} = 0;
		$self->_back( $token, $$last ) if ( !$level_restored );
		$self->_add_token($token);
	}
	else {
		$self->_add_token($token);
	}
	$self->{'no_break'} = 0;
	if ( defined $self->_next_token
		and ( $self->_next_token !~ /^(EXISTS|;)$/i
			or ( uc($self->_next_token) eq 'EXISTS'
				and defined $self->{'_tokens'}->[1]
				and $self->{'_tokens'}->[1] eq '(' ) ) )
	{
		if (   uc( $self->_next_token ) ne 'NOT'
			|| !defined $self->{'_tokens'}->[1]
			|| uc( $self->{'_tokens'}->[1] ) ne 'EXISTS'
			|| ( defined $self->{'_tokens'}->[2]
				and $self->{'_tokens'}->[2] eq '(' ) )
		{
			# FOR ... IN EXECUTE ... USING ... LOOP
			$self->_drop_using_level( $token, $$last )
			  if ( uc($token) eq 'LOOP' );
			$self->_new_line( $token, $$last )
			  if ( uc($token) eq 'LOOP' );
			$self->_over( $token, $$last );
			$self->_push_level( $self->{'_level'}, $token, $$last );
			if ( uc($token) eq 'IF' ) {
				$self->{'_is_in_if'} = 1;
			}
		}
	}
	return 0;
}

=head2 _plpgsql_then

Format the THEN keyword.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_then {
	my ( $self, $token, $last ) = @_;

	$self->_add_token($token);
	$self->_new_line( $token, $$last )
	  if ( !$self->{'compact_clause_body'}
		or $#{ $self->{'_is_in_case'} } < 0 );
	$self->_set_level( $self->{'_level_stack'}[-1], $token, $$last )
	  if (  $self->{'_is_in_if'}
		and $#{ $self->{'_level_stack'} } >= 0 );
	if ( $#{ $self->{'_is_in_case'} } >= 0
		&& defined $self->_next_token()
		and $self->_next_token() !~ /^(\(|RAISE)$/i )
	{
		$self->_set_level( $self->{'_level_stack'}[-1], $token, $$last )
		  if ( $#{ $self->{'_level_stack'} } >= 0 );
		$self->_over( $token, $$last );
	}
	if ( $#{ $self->{'_is_in_case'} } >= 0
		&& defined $self->_next_token()
		and $self->_next_token() eq '('
		and defined $self->{'_tokens'}[1]
		and $self->{'_tokens'}[1] !~ /^(SELECT|CASE)$/i )
	{
		$self->_set_level( $self->{'_level_stack'}[-1], $token, $$last )
		  if ( $#{ $self->{'_level_stack'} } >= 0 );
		$self->_over( $token, $$last );
	}
	$self->{'_is_in_if'} = 0;
	return 0;
}

=head2 _plpgsql_else

Format the ELSE and ELSIF keywords.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_else {
	my ( $self, $token, $last ) = @_;

	if ( $#{ $self->{'_is_in_case'} } < 0 ) {
		$self->_back( $token, $$last );
	}
	else {
		$self->_set_level( $self->{'_is_in_case'}[-1], $token, $$last );
	}
	$self->_new_line( $token, $$last );
	$self->_add_token($token);
	$self->_new_line( $token, $$last ) if ( uc($token) ne 'ELSIF' );
	$self->_over( $token, $$last );
	return 0;
}

=head2 _plpgsql_end

Format the END keyword of a block, a loop, an IF or a CASE.

The last token of the main loop is passed by reference, returns 1 when
the main loop must go to the next token.

=cut

sub _plpgsql_end {
	my ( $self, $token, $last ) = @_;

	$self->{'_first_when_in_case'} = 0;
	if ( $#{ $self->{'_is_in_case'} } >= 0 ) {
		pop( @{ $self->{'_is_in_case'} } );
		$self->_back( $token, $$last );
		$self->_set_level( $self->_pop_level( $token, $$last ),
			$token, $$last );
		if (  !$self->{'_is_in_create_function'}
			or !defined $self->_next_token
			or $self->_next_token eq ';' )
		{
			$self->_new_line( $token, $$last );
			$self->_add_token($token);
			$$last = $self->_set_last( $token, $$last );
			return 1;
		}
	}

# When we are not in a function code block (0 is the main begin/end block of a function)
	elsif ( $self->{'_is_in_block'} == -1 && $$last ne ',' ) {

	  # END is closing a create function statement so reset position to begining
		if ( defined $self->_next_token() and $self->_next_token !~
			/^(IF|LOOP|CASE|INTO|FROM|END|ELSE|AND|OR|WHEN|AS|,)$/i )
		{
			$self->_reset_level( $token, $$last );
		}
		else {
			# otherwise back to last level stored at CASE keyword
			$self->_set_level( $self->_pop_level( $token, $$last ),
				$token, $$last );
		}
	}

	# We reach the last end of the code
	elsif ( $self->{'_is_in_block'} > -1
		and defined $self->_next_token
		and $self->_next_token =~ /^(;|\$.*\$)$/
		and !$self->{'_is_in_exception'} )
	{
		if ( $self->{'_is_in_block'} == 0 ) {
			$self->_reset_level( $token, $$last );
			if ( $self->{'_is_in_bare_block'}
				and !$self->{'_fct_code_delimiter'} )
			{
				$self->{'_is_in_block'}           = -1;
				$self->{'_is_in_bare_block'}      = 0;
				$self->{'_is_in_create_function'} = 0;
				$self->{'_language_sql'}          = 0;
			}
		}
		else {
			$self->_set_level( $self->_pop_level( $token, $$last ) - 1,
				$token, $$last );
			$self->{'_is_in_block'}--;
		}
	}

	# We are in code block
	elsif ( $$last ne ',' ) {

	   # decrease the block level if this is a END closing a BEGIN block
		if ( defined $self->_next_token and $self->_next_token !~
			/^(IF|LOOP|CASE|INTO|FROM|END|ELSE|AND|OR|WHEN|AS|,)$/i )
		{
			$self->{'_is_in_block'}--;
		}

		# Go back to level stored with IF/LOOP/BEGIN/EXCEPTION block
		if ( $self->{'_is_in_block'} > -1 ) {
			$self->_set_level( $self->_pop_level( $token, $$last ),
				$token, $$last );
		}
		else {
			$self->_reset_level( $token, $$last );
		}
	}
	if ( defined $self->_next_token() and $self->_next_token eq ';' ) {
		$self->_set_level( pop( @{ $self->{'_begin_level'} } ),
			$token, $$last );
	}
	elsif (!$self->{'_is_in_exception'} and defined $self->_next_token()
		and $self->_next_token !~ /^(AS|CASE|FROM|,)$/i )
	{
		$self->_back( $token, $$last )
		  if ( $self->_next_token =~
			/^(IF|LOOP|CASE|INTO|FROM|END|ELSE|AND|OR|WHEN|AS|,)$/i );
	}
	$self->_new_line( $token, $$last );
	$self->_add_token($token);
	return 0;
}


sub _lower {
	my ( $self, $token ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_ADD: line: $line => token=$token\n";
	}

	return lc($token);
}

=head2 _add_token

Add a token to the beautified string.

Code lifted from SQL::Beautify

=cut

sub _add_token {
	my ( $self, $token, $last_token ) = @_;

	$self->{'_celko_token'} = $token if ( $self->{'celko'} );

	if ( !$self->{'_stmt_started'} and $token !~ m{^\s*(?:--|/\*)} ) {
		# Only needed by isolate_semicolon, and the length of a long UTF-8 string is not cached once it changes
		$self->{'_stmt_start_offset'} = length( $self->{'content'} ) if ( $self->{'isolate_semicolon'} );
		$self->{'_stmt_started'} = 1;
	}

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_ADD: line: $line => last=", ( $last_token || '' ),
		  ", token=$token\n";
	}

	# The previous token is a single line comment or a psql meta-command, both
	# end at the end of the line: the token must not be written on the same
	# line, it would be commented out or taken as an argument of the command.
	# This happens when the statements are written on a single line (spaces 0)
	# where the line breaks are replaced by a space. The \\ separator is the
	# only token that can follow a meta-command on the same line.
	if ( my $eol = $self->{'_eol_required'} ) {
		$self->{'_eol_required'} = 0;
		if ( $self->{'content'} !~ /\n[ \t]*\z/
			and ( $eol eq 'comment' or $token ne "\\\\" ) )
		{
			$self->{'content'} =~ s/[ \t]*\z/\n/;
			$self->{'_new_line'} = 1;
		}

		# No space at the end of the line of a comment or of the data of COPY
		$self->{'content'} =~ s/[ \t]+(\n[ \t]*)\z/$1/ if ( $eol eq 'comment' );
	}

	if ( $self->{'wrap'} ) {
		my $wrap;
		if ( $self->_is_keyword( $token, $self->_next_token(), $last_token ) ) {
			$wrap = $self->{'wrap'}->{'keywords'};
		}
		elsif ( $self->_is_constant($token) ) {
			$wrap = $self->{'wrap'}->{'constants'};
		}

		if ($wrap) {
			$token = $wrap->[0] . $token . $wrap->[1];
		}
	}

	if (    $self->{keep_newline}
		and $self->{'_is_in_block'} >= 0
		and $token =~ /^[\r\n]+$/s
		and defined $last_token
		and $last_token eq ';' )
	{
		$token =~ s/^[\r\n]+$/\n/s;
		$self->{'content'} =~ s/\s+$/\n/s;
		$self->{'content'} .= $token if ( $self->{'content'} !~ /[\n]{2,}$/s );
		return;
	}

	my $last_is_dot = defined($last_token) && $last_token eq '.';

	#$DEBUG_SP = 1;
	my $sp = $self->_indent;
	if ( !$self->_is_punctuation($token) and !$last_is_dot ) {
		if (   ( !defined($last_token) || $last_token ne '(' )
			&& $token ne ')'
			&& $token !~ /^::/ )
		{
			if (
				   $token ne ')'
				&& defined($last_token)
				&& $last_token !~ '::$'
				&& $last_token ne '['
				&& ( $token ne '(' || !$self->_is_type($last_token) )
				&& (   $token ne '('
					|| !$self->_is_function($last_token)
					|| $self->{'_is_in_type'} )
			  )
			{
				print STDERR "DEBUG_SPC: 1) last=", ( $last_token || '' ),
				  ", token=$token\n"
				  if ($DEBUG_SP);
				if (    ( $token !~ /PGFESCQ[12]/ or $last_token !~ /'$/ )
					and ( $last_token !~ /PGFESCQ[12]/ or $token !~ /^'/ ) )
				{
					if ( $token !~ /^['"].*['"]$/ or $last_token ne ':' ) {
						if ( $token =~ /AAKEYWCONST\d+AA\s+AAKEYWCONST\d+AA/ ) {
							# Rebuild the separators, the tokenizer kept them verbatim
							my $nl_sp = $self->{'space'} x
							  ( $self->{'spaces'} * ( $self->{'_level'} // 0 ) );
							$token =~ s/[ \t]+(AAKEYWCONST\d+AA)/ $1/gs;
							$token =~ s/ ?\n ?(AAKEYWCONST\d+AA)/\n$nl_sp$1/gs;
							$token =~ s/^(AAKEYWCONST\d+AA)/$sp$1/s;
						}
						else {
							$self->{'content'} .= $sp
							  if (
								  !$self->{'no_space_function'}
								or $token ne '('
								or (    !$self->{'_is_in_drop_function'}
									and !$self->{'_is_in_create_function'}
									and !$self->{'_is_in_trigger'} )
							  );
							if (
									$self->{'no_space_function'}
								and $token eq '('
								and (
									!$self->_is_keyword( $last_token, $token,
										undef )
									or $self->_is_type($last_token)
								)
							  )
							{
								$self->{'content'} =~ s/$sp$//s;
							}
						}
					}
				}
			}
			elsif ( !defined($last_token) && $token ) {
				print STDERR "DEBUG_SPC: 2) last=", ( $last_token || '' ),
				  ", token=$token\n"
				  if ($DEBUG_SP);
				$self->{'content'} .= $sp;
			}
			elsif ( $token eq '('
				and $self->{'_is_in_create'} == 2
				and $self->{'content'} !~ /$sp$/ )
			{
				print STDERR "DEBUG_SPC: 2b) last=", ( $last_token || '' ),
				  ", token=$token\n"
				  if ($DEBUG_SP);
				$self->{'content'} .= $sp;
			}
			elsif ( defined $last_token && $self->_is_comment($last_token) ) {
				print STDERR "DEBUG_SPC: 2c) last=", ( $last_token || '' ),
				  ", token=$token\n"
				  if ($DEBUG_SP);
				$self->{'content'} .= $sp;
			}
		}
		elsif (defined $last_token
			&& $last_token eq '('
			&& $token ne ')'
			&& $token !~ /^::/
			&& !$self->{'wrap_after'}
			&& ( $self->{'_is_in_with'} == 1
				# First keyword of a data-modifying CTE body
				# ( WITH x AS ( INSERT/UPDATE/DELETE/MERGE ... ) ): it sits on
				# its own line right after the opening parenthesis and must be
				# indented like the SELECT of a read-only CTE body. Unlike the
				# WITH column list ( _is_in_with == 1 ), the body opens with
				# _is_in_with == 2, so restrict this to the DML keyword to avoid
				# adding a spurious leading space to ordinary tokens.
				|| (   $self->{'_is_in_with'} > 1
					&& $token =~ /^(INSERT|UPDATE|DELETE|MERGE)$/i ) ) )
		{
			print STDERR "DEBUG_SPC: 3) last=", ( $last_token || '' ),
			  ", token=$token\n"
			  if ($DEBUG_SP);
			$self->{'content'} .= $sp;
		}
		elsif ( $self->{'_is_in_create'} == 2 && defined($last_token) ) {
			if (    $last_token ne '::'
				and !$self->{'_is_in_partition'}
				and !$self->{'_is_in_policy'}
				and !$self->{'_is_in_trigger'}
				and !$self->{'_is_in_aggregate'}
				and ( $last_token ne '(' || !$self->{'_is_in_index'} ) )
			{
				print STDERR "DEBUG_SPC: 4) last=", ( $last_token || '' ),
				  ", token=$token\n"
				  if ($DEBUG_SP);
				$self->{'content'} .= $sp
				  if ( $last_token ne '(' or !$self->{'_is_in_function'});
				if ($token =~ /^::/) {
					$self->{'content'} =~ s/$sp$//s;
				}
			}
		}
		elsif ( defined $last_token
			and ( !$self->{'_is_in_operator'} or !$self->{'_is_in_alter'} ) )
		{
			if (
				$last_token eq '('
				and (
					$self->{'_is_in_type'}
					or (
						$self->{'_is_in_operator'}
						and !$self->_is_type(
							$token, $last_token, $self->_next_token
						)
					)
				)
			  )
			{
				print STDERR "DEBUG_SPC: 5a) last=", ( $last_token || '' ),
				  ", token=$token\n"
				  if ($DEBUG_SP);
				$self->{'content'} .= $sp
				  if ( !$self->{'_is_in_type'} || $token !~ /^\d+$/ );
			}
			elsif ( $self->{'comma_break'}
				and $self->{'_current_sql_stmt'} eq 'INSERT' )
			{
				print STDERR "DEBUG_SPC: 5b) last=", ( $last_token || '' ),
				  ", token=$token\n"
				  if ($DEBUG_SP);
				$self->{'content'} .= $sp;
			}
		}
		elsif ( $token eq ')'
			and $self->{'_is_in_block'} >= 0 && $self->{'_is_in_create'}
			and !$self->{'_is_in_create_table'})
		{
			print STDERR "DEBUG_SPC: 6a) last=", ( $last_token || '' ),
			  ", token=$token\n"
			  if ($DEBUG_SP);
			$self->{'content'} .= $sp;
		}
                elsif ( $token eq ')'
                        and $self->{'_new_line'}
                        and ( $self->{'_with_base_level'} or $self->{'celko'} ) )
                {
                        # Closing parenthesis of a CTE whose WITH clause is nested
                        # (inside a PL/pgSQL function body, a DO block, etc.). It starts a
                        # fresh line ( _new_line is set ) and must be indented to the
                        # recorded WITH level; without this it would land in column 0.
                        print STDERR "DEBUG_SPC: 6b) last=", ( $last_token || '' ),
                          ", token=$token\n"
                          if ($DEBUG_SP);
                        $self->{'content'} .= $sp;
                }
		else {
			print STDERR "DEBUG_SPC: 7) last=", ( $last_token || '' ),
			  ", token=$token\n"
			  if ($DEBUG_SP);
		}

		if ( $self->_is_comment($token) ) {
			my @lines = split( /\n/, $token );
			for ( my $i = 1 ; $i <= $#lines ; $i++ ) {
				if ( $lines[$i] =~ /^\s*\*/ ) {
					$lines[$i] =~ s/^\s*\*/$sp */;
				}
				elsif ( $lines[$i] =~ /^\s+[^\*]/ ) {
					$lines[$i] =~ s/^\s+/$sp /;
				}
			}
			$token = join( "\n", @lines );
		}
		else {
			$token =~ s/\n/\n$sp/gs
			  if (  $self->{'_is_in_function'}
				and $self->{'_fct_code_delimiter'} eq "'" );
		}
	}

	my $next_token = $self->_next_token || '';
	my @cast       = ();
	my @next_cast  = ();

	# Be sure that we not going to modify a constant
	if ( $self->{'_is_in_create'} < 2 and $token !~ /^[E]*'.*'$/is ) {
		@cast       = split( /::/, $token, -1 );
		$token      = shift(@cast) if ( $#cast >= 0 );
		@next_cast  = split( /::/, $next_token );
		$next_token = shift(@next_cast) if ( $#next_cast >= 0 );
	}

	# lowercase/uppercase keywords taking care of function with same name
	if (
		$self->_is_keyword( $token, $next_token, $last_token )
		and (
			  !$self->_is_type($next_token)
			or $self->{'_is_in_create'} < 2
			or $self->{'_is_in_cast'}
			or
			( $self->{'_is_in_create'} == 2 and $token =~ /^(WITH|WITHOUT)$/i )
			or $self->{'_is_in_create_function'}
			or uc($token) eq 'AS'
		)
		# ARRAY ( subquery ) is formatted like a function call but its case
		# is the keyword case
		and (  $next_token ne '('
			or ( defined $last_token and $last_token =~ /^(CREATE|ALTER)$/i )
			or !$self->_is_function($token)
			or uc($token) eq 'ARRAY' )
	  )
	{
		# Be sure that we are not formating with time zone
		if (   uc($token) ne 'WITH'
			or not defined $next_token
			or $next_token !~ /^(time|timestamp)$/i )
		{
			$token = lc($token)            if ( $self->{'uc_keywords'} == 1 );
			$token = uc($token)            if ( $self->{'uc_keywords'} == 2 );
			$token = ucfirst( lc($token) ) if ( $self->{'uc_keywords'} == 3 );
		}
	}
	else {
  # lowercase/uppercase known functions or words followed by an open parenthesis
  # if the token is not a keyword, an open parenthesis or a comment
		my $fct = $self->_is_function( $token, $last_token, $next_token ) || '';
		if ( $fct and
			((
				$next_token eq '('
				and defined $last_token
				and uc($last_token) ne 'CREATE'
			)
			or (    !$self->_is_keyword( $token, $next_token, $last_token )
				and $next_token ne '('
				and $token ne '('
				and !$self->_is_comment($token) ))
		  )
		{
			$token =~ s/$fct/\L$fct\E/i if ( $self->{'uc_functions'} == 1 );
			$token =~ s/$fct/\U$fct\E/i if ( $self->{'uc_functions'} == 2 );
			$fct = ucfirst( lc($fct) );
			$token =~ s/$fct/$fct/i if ( $self->{'uc_functions'} == 3 );
		}

		# case of (NEW|OLD).colname keyword that need to formatted too
		if (
			(
				   $self->{'_is_in_create_function'}
				or $self->{'_fct_code_delimiter'}
				or $self->{'_is_in_rule'}
			)
			and $token =~ /^(NEW|OLD)\./i
		  )
		{
			$token =~ s/^(OLD|NEW)\./\L$1\E\./i
			  if ( $self->{'uc_keywords'} == 1 );
			$token =~ s/^(OLD|NEW)\./\U$1\E\./i
			  if ( $self->{'uc_keywords'} == 2 );
			$token =~ s/^OLD\./\UOld\E\./i if ( $self->{'uc_keywords'} == 3 );
			$token =~ s/^NEW\./\UNew\E\./i if ( $self->{'uc_keywords'} == 3 );
		}
	}

	my $tk_is_type = $self->_is_type( $token, $last_token, $next_token );

	if ( $token =~ /^(AT|SET)$/i ) {
		$self->{'_not_a_type'} = 1;
	}
	elsif ( !$tk_is_type or $self->{'_last_is_column'} ) {
		$self->{'_not_a_type'} = 0;
	}

	# Type are always lowercase
	if (
		!$self->{'_not_a_type'}
		and (  $self->{'_is_in_create'}
			or $self->{'_is_in_declare'}
			or $self->{'_is_in_cast'}
			or $self->{'_is_in_type'}
			or $self->{'_is_in_alter'} )
	  )
	{
		if (
			$tk_is_type and defined $last_token
			or (    $token =~ /^(WITH|WITHOUT)$/i
				and $next_token =~ /^(time|timestamp)$/i )
		  )
		{
			if (   $last_token =~ /^(AS|RETURNS|INOUT|IN|OUT)$/i
				or $self->{'_last_is_column'}
				or !$self->_is_keyword($last_token)
				or $self->_is_type($last_token)
				or $self->_is_type($next_token) )
			{
				$token = lc($token)            if ( $self->{'uc_types'} == 1 );
				$token = uc($token)            if ( $self->{'uc_types'} == 2 );
				$token = ucfirst( lc($token) ) if ( $self->{'uc_types'} == 3 );
			}
		}
	}

	# lowercase/uppercase/capitalize identifiers (schema, table, column and
	# alias names), including dotted qualified names like schema.table.column.
	# The token is split on dots and each component is handled on its own so
	# that:
	#   - bare (unquoted) components are changed,
	#   - double quoted components keep their case, which is significant in
	#     PostgreSQL (a component holding a quote never matches the bare
	#     identifier pattern below and is reassembled verbatim, so even a dot
	#     inside quotes like "my.col" is preserved),
	#   - NEW/OLD record references in trigger/function/rule code are left to
	#     the keyword handler above,
	#   - internal placeholders used by the beautifier are left untouched,
	#   - strings, COPY data and psql meta-commands are left untouched.
	# Keywords, functions, data types, constants and comments have already
	# been handled above and are excluded here.
	if (
		    $self->{'uc_identifiers'}
		and $token =~ /[^\W\d]/
		and !$self->_is_keyword( $token, $next_token, $last_token )
		and !$self->_is_function( $token, $last_token, $next_token )
		and !$tk_is_type
		and !$self->_is_constant($token)
		and !$self->_is_comment($token)
		and $token !~ /['\n]|^\\/
	  )
	{
		my $in_body =
		     $self->{'_is_in_create_function'}
		  || $self->{'_fct_code_delimiter'}
		  || $self->{'_is_in_rule'};
 
		# split on the dots out of the double quotes
		my @parts = split( /\.(?=(?:[^"]*"[^"]*")*[^"]*\z)/, $token, -1 );
		for ( my $i = 0 ; $i <= $#parts ; $i++ ) {
			my $p = $parts[$i];
 
			# only bare identifier components are changed; quoted parts and
			# internal placeholders, even with a prefix like in E'...', are
			# reassembled verbatim
			next
			  unless ( $p =~ /\A[^\W\d][\w\$]*\z/
				and $p !~
 /AAKEYWCONST\d+AA|TEXTVALUE\d+E|CODEPARTB?\d+CODEPART|PGF(?:ALIAS\d+|QIDENT\d+|DLM|ESCQ[12]|BSLHQ)/ );
 
			# a leading NEW/OLD record reference in trigger/function/rule code
			# stays under keyword-case control
			next if ( $i == 0 and $in_body and $p =~ /\A(?:NEW|OLD)\z/i );
 
			$p = lc($p)            if ( $self->{'uc_identifiers'} == 1 );
			$p = uc($p)            if ( $self->{'uc_identifiers'} == 2 );
			$p = ucfirst( lc($p) ) if ( $self->{'uc_identifiers'} == 3 );
			$parts[$i] = $p;
		}
		$token = join( '.', @parts );
	}

	# Add formatting for HTML output
	if ( $self->{'colorize'} && $self->{'format'} eq 'html' ) {
		$token = $self->highlight_code( $token, $last_token, $next_token );
	}

	my $token_is_type = @cast ? $self->_is_type($token) : 0;
	foreach my $c (@cast) {
		my @words = split( /(\s+)/, $c );
		$c = '';
		foreach my $w (@words) {
			if ( !$token_is_type ) {
				$c .= $w;
			}
			else {
				$c .= lc($w)            if ( $self->{'uc_types'} == 1 );
				$c .= uc($w)            if ( $self->{'uc_types'} == 2 );
				$c .= ucfirst( lc($w) ) if ( $self->{'uc_types'} == 3 );
			}
		}
		$token .= '::' . $c;
	}

	# Format cast in function code
	if ( $token =~ /::/ ) {
		my $reg = join( '|', @{ $self->{'types'} } );
		$reg =
'(?:TIMESTAMP(\s*\(\s*\d+\s*\))? WITH TIME ZONE|TIMESTAMP(\s*\(\s*\d+\s*\))? WITHOUT TIME ZONE|CHARACTER VARYING|'
		  . $reg . ')';
		$token =~ s/::($reg)/'::' . lc($1)/igse if ( $self->{'uc_types'} == 1 );
		$token =~ s/::($reg)/'::' . uc($1)/igse if ( $self->{'uc_types'} == 2 );
		$token =~ s/::($reg)/'::' . ucfirst(lc($1))/igse
		  if ( $self->{'uc_types'} == 3 );
	}

	# special case for MySQL
	if ( $token =~ /^(;|\$\$|\/\/)$/ and $self->{'content'} =~ /DELIMITER\s*$/ )
	{
		$self->{'content'} .= ' ' if ( $self->{'content'} !~ /DELIMITER\s$/ );
	}
	# Inspect rendered whitespace, while parentheses are still distinct SQL tokens.
	# Quoted strings, comments and dynamic SQL do not enter this stack.
	if ( $self->{matching_paren_newline} && $self->{format} eq 'text' ) {
		if ( $token eq '(' ) {
			my ($indent) = $self->{content} =~ /(?:^|\n)([ \t]*)[^\n]*\z/;
			push @{ $self->{_matching_parens} }, [length($self->{content}) + 1, $indent];
		}
		elsif ( $token eq ')' && @{ $self->{_matching_parens} } ) {
			my ($start, $indent) = @{ pop @{ $self->{_matching_parens} } };
			if ( substr($self->{content}, $start) =~ /^[ \t]*\r?\n/ ) {
				$self->{content} =~ s/\s+\z//;
				$self->{content} .= "\n" . $indent;
			}
		}
	}
	# Semicolon escaped in the input, see beautify()
	if ( $token eq ';' and $self->{'_escaped_semicolon'} ) {
		$self->{'_escaped_semicolon'} = 0;
		$token = "\\;";
	}
	$self->{'content'} .= $token;

	# This can't be the beginning of a new line anymore.
	$self->{'_new_line'} = 0;

	# The token may have been modified, like with the html highlighting
	$self->_celko_track( $self->{'_celko_token'}, $last_token ) if ( $self->{'celko'} );

	# A single line comment and a psql meta-command end at the end of the line
	if ( $token =~ /\n\s*\z/ ) {
		$self->{'_eol_required'} = 0;
	}
	elsif ( $token =~ /^(?:<[^>]+>)?[ \t]*--/ ) {
		$self->{'_eol_required'} = 'comment';
	}
	elsif ( $token =~ /\n\\\.[ \t]*\z/ ) {

		# The data of a COPY FROM STDIN end with a line with \.
		$self->{'_eol_required'} = 'comment';
	}
	elsif ( $token =~ /^\\[^\\\s]/ ) {
		$self->{'_eol_required'} = 'meta';
	}
	else {
		$self->{'_eol_required'} = 0;
	}
}

=head2 _over

Increase the indentation level.

Code lifted from SQL::Beautify

=cut

sub _over {
	my ( $self, $token, $last ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_OVER: line: $line => last=$last, token=$token\n";
	}
	++$self->{'_level'};
}

=head2 _back

Decrease the indentation level.

Code lifted from SQL::Beautify

=cut

sub _back {
	my ( $self, $token, $last ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_BACK: line: $line => last=$last, token=$token\n";
	}
	--$self->{'_level'} if ( $self->{'_level'} > 0 );
}

=head2 _is_psql_send

Return 1 when the token is a psql meta-command that sends the query buffer
to the server and ends the statement: \g and its variants, \crosstabview,
\watch, \parse and \sendpipeline, also when it follows other meta-commands
on the same line like in \bind 1 \g.

=cut

sub _is_psql_send {
	my ( $self, $token ) = @_;

	return 0 if ( !defined $token or $token !~ /^\\/ );
	return ( $token =~ /(?:^|\s)\\(?:g\w*|crosstabview|watch|parse|sendpipeline)(?:\s|$)/ ) ? 1 : 0;
}

=head2 _celko_track

Celko style: maintain the stack of rivers, one for each statement and
subquery. The river is the column where the first word of the clause
keywords of the statement ends: SELECT, FROM, WHERE, AND, GROUP BY... are
right aligned on it and their body starts one character after it.

=cut

my $CELKO_START = qr/^(?:SELECT|INSERT|UPDATE|DELETE|WITH|VALUES)$/i;
my $CELKO_ROOT  = qr/^(?:SELECT|INTO|FROM|WHERE|AND|OR|GROUP|ORDER|HAVING|LIMIT|OFFSET|FETCH|UNION|INTERSECT|EXCEPT|INSERT|VALUES|UPDATE|SET|DELETE|RETURNING|WINDOW|WITH|USING)$/i;

# Width of the river: length of SELECT, INSERT, UPDATE, DELETE and VALUES
my $CELKO_WIDTH = 6;

sub _celko_track {
	my ( $self, $token, $last_token ) = @_;

	if ( $token eq '(' ) {
		$self->{'_celko_depth'}++;
		return;
	}
	if ( $token eq ')' ) {
		$self->{'_celko_depth'}-- if ( $self->{'_celko_depth'} );
		pop( @{ $self->{'_celko_ctx'} } )
		  while ( @{ $self->{'_celko_ctx'} }
			and $self->{'_celko_ctx'}[-1]{'depth'} > $self->{'_celko_depth'} );
		return;
	}
	if ( $token eq ';' ) {
		pop( @{ $self->{'_celko_ctx'} } )
		  while ( @{ $self->{'_celko_ctx'} }
			and $self->{'_celko_ctx'}[-1]{'depth'} >= $self->{'_celko_depth'} );
		return;
	}
	# Clause of the current statement, AND and OR are only aligned on the
	# river in a WHERE or HAVING clause
	my $ctx = $self->{'_celko_ctx'}[-1];
	if (    $ctx
		and $ctx->{'depth'} == $self->{'_celko_depth'}
		and $token =~ $CELKO_ROOT
		and $token !~ /^(?:AND|OR)$/i )
	{
		$ctx->{'clause'} = uc($token);

		# End of a clause keyword longer than the river, like RETURNING:
		# the lines of its body are written after it.
		my $line = $self->_celko_line();
		$ctx->{'clause_end'} = ( $line =~ /^\s*\S+$/ ) ? length($line) : 0;
	}
	return if ( $token !~ $CELKO_START );

	# A subquery starts just after its opening parenthesis
	$self->{'content'} =~ s/\(((?:<[^>]+>)*)[ \t]+((?:<[^>]+>)*\Q$token\E(?:<[^>]+>)*)\z/($1$2/i;

	# A statement already started at this parenthesis level: the keyword is
	# one of its clauses (INSERT ... SELECT, UNION SELECT, WITH ... SELECT)
	return if ( $ctx and $ctx->{'depth'} == $self->{'_celko_depth'} );

	# VALUES only starts a statement in a subquery or as a statement
	return if ( uc($token) eq 'VALUES' and $ctx and !( defined $last_token and $last_token eq '(' ) );

	my $line = $self->_celko_line();
	# The keyword starting a line has been right aligned on the river by
	# _celko_column(), a keyword after a parenthesis is not.
	my $river = length($line);
	$river += $CELKO_WIDTH - length($token)
	  if ( length($token) < $CELKO_WIDTH and $line !~ /^\s*\Q$token\E$/i );
	push(
		@{ $self->{'_celko_ctx'} },
		{
			'depth'  => $self->{'_celko_depth'},
			'river'  => $river,
			'level'  => $self->{'_level'} // 0,
			'clause' => uc($token),
		}
	);
}

=head2 _celko_column

Celko style: column of the token starting a line, from the river of the
current statement or subquery: a clause keyword is right aligned on the
river, the other tokens are written after it with the relative indentation
of the normal formatting.

=cut

sub _celko_column {
	my $self  = shift;
	my $ctx   = $self->{'_celko_ctx'}[-1];
	my $token = $self->{'_celko_token'} // '';

	# First keyword of a statement: right aligned on the river of the
	# statement, a WITH is shorter than a SELECT.
	if ( $token =~ $CELKO_START
		and ( !$ctx or $ctx->{'depth'} < $self->{'_celko_depth'} ) )
	{
		my $base =
		  $ctx
		  ? $ctx->{'river'} + 1
		  : $self->{'spaces'} * ( $self->{'_level'} // 0 );
		$base += $CELKO_WIDTH - length($token) if ( length($token) < $CELKO_WIDTH );
		return $base;
	}
	return undef if ( !$ctx );

	# Parenthesis closing a subquery starting a line: aligned with the body
	# of the clauses of the enclosing statement
	if ( $token eq ')' and $ctx->{'depth'} == $self->{'_celko_depth'} ) {
		my $parent = $self->{'_celko_ctx'}[-2];
		return $parent
		  ? $parent->{'river'} + 1
		  : $self->{'spaces'} * ( $self->{'_level'} // 0 );
	}

	# With the comma at start of line, the comma is written just before the
	# river so that the items stay aligned
	if ( $token eq ',' and $self->{'_celko_depth'} == $ctx->{'depth'} ) {
		return $ctx->{'river'} - 1;
	}

	if (    $token =~ $CELKO_ROOT
		and $self->{'_celko_depth'} == $ctx->{'depth'}
		and ( $token !~ /^(?:AND|OR)$/i or $ctx->{'clause'} =~ /^(?:WHERE|HAVING)$/ )
		and $#{ $self->{'_is_in_case'} } < 0 )
	{
		my $col = $ctx->{'river'} - length($token);
		return ( $col > 0 ) ? $col : 0;
	}

	my $extra = ( $self->{'_level'} // 0 ) - $ctx->{'level'} - 1;
	$extra = 0 if ( $extra < 0 );

	# The alignment on the river uses spaces, a tabulation counts for 4
	my $unit = ( $self->{'space'} eq "\t" ) ? 4 : $self->{'spaces'};
	my $body = $ctx->{'river'} + 1;
	$body = $ctx->{'clause_end'} + 1
	  if ( $ctx->{'clause_end'} and $ctx->{'clause_end'} > $ctx->{'river'} );
	return $body + $extra * $unit;
}

=head2 _celko_line

Celko style: return the text of the current line as it is displayed, without
the html tags and entities of the html output.

=cut

sub _celko_line {
	my $self = shift;

	my ($line) = $self->{'content'} =~ /([^\n]*)\z/;
	if ( $self->{'format'} eq 'html' ) {
		$line =~ s/<[^>]+>//g;
		$line =~ s/&(?:lt|gt|amp|quot|#\d+);/x/g;
	}
	return $line;
}

=head2 _celko_same_line

Celko style: return 1 when the line must not be broken before the given
token: after a clause keyword alone on its line, its body follows it, and
between a parenthesis and the subquery it opens.

=cut

sub _celko_same_line {
	my ( $self, $token ) = @_;

	return 0 if ( !@{ $self->{'_celko_ctx'} } and !( defined $token and $token =~ $CELKO_START ) );
	my $line = $self->_celko_line();
	return 1
	  if ( $line =~
/(?:^|\()\s*(?:SELECT(?:\s+DISTINCT)?|INTO|FROM|WHERE|GROUP\s+BY|ORDER\s+BY|HAVING|SET|VALUES|UPDATE|RETURNING|WINDOW)$/i
	  );
	return 1
	  if ( $line =~ /\(\s*$/ and defined $token and $token =~ /^(?:SELECT|WITH|VALUES)$/i );
	return 0;
}

=head2 _indent

Return a string of spaces according to the current indentation level and the
spaces setting for indenting.

Code lifted from SQL::Beautify

=cut

sub _indent {
	my ($self) = @_;

	if ( $self->{'_new_line'} ) {
		if ( $self->{'celko'} ) {
			my $col = $self->_celko_column();
			return ' ' x $col if ( defined $col );
		}
		return $self->{'space'} x
		  ( $self->{'spaces'} * ( $self->{'_level'} // 0 ) );
	}

	# When this is not for identation force using space
	else {
		return ' ';
	}
}

=head2 _new_line

Add a line break, but make sure there are no empty lines.

Code lifted from SQL::Beautify

=cut

sub _new_line {
	my ( $self, $token, $last ) = @_;

	if ( $DEBUG and defined $token ) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_NL: line: $line => last=", ( $last || '' ),
		  ", token=$token\n";
	}

	# Celko style: the body of a clause starts on the line of its keyword
	# and a subquery just after its opening parenthesis.
	return if ( $self->{'celko'} and $self->_celko_same_line($token) );

	$self->{'content'} .= $self->{'break'} unless ( $self->{'_new_line'} );
	$self->{'_new_line'} = 1;
}

=head2 _next_token

Have a look at the token that's coming up next.

Code lifted from SQL::Beautify

=cut

sub _next_token {
	my ($self) = @_;

	return undef if ( !@{ $self->{'_tokens'} } );

	# A psql escaped semicolon is processed as a semicolon, see beautify()
	return ( $self->{'_tokens'}->[0] eq "\\;" ) ? ';' : $self->{'_tokens'}->[0];
}

=head2 _at_with_level

Return true when the current parenthesis level is the one where the current
WITH clause starts: 0 for a WITH clause at the top of a statement, more for a
WITH clause in a parenthesis like a subquery or CREATE TABLE ... AS ( WITH ...).

=cut

sub _at_with_level {
	my ($self) = @_;

	return ( $self->{'_parenthesis_level'} == ( $self->{'_with_paren_base'} // 0 ) );
}

=head2 _next_token_skip_comment

Have a look at the token that's coming up next omitting comments.

Code lifted from SQL::Beautify

=cut

sub _next_token_skip_comment {
	my ($self) = @_;

	for ( my $i = 0 ; $i <= $#{ $self->{'_tokens'} } ; $i++ ) {
		next if ( $self->{'_tokens'}->[$i] =~ /^\s*(--|\/\*)/ );
		return $self->{'_tokens'}->[$i];
	}

	return 0;
}

=head2 _token

Get the next token, removing it from the list of remaining tokens.

Code lifted from SQL::Beautify

=cut

sub _token {
	my ($self) = @_;

	return shift @{ $self->{'_tokens'} };
}

=head2 _is_keyword

Check if a token is a known SQL keyword.

Code lifted from SQL::Beautify

=cut

sub _is_keyword {
	my ( $self, $token, $next_token, $last_token ) = @_;

	if ($DEBUG) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_KEYWORD: line: $line => last=",
		  ( $last_token || '' ), ", token=$token\n";
	}

	return 0 if ( !$token );

	# Remove cast if any
	$token =~ s/::[^:]+$//;

	# Most of the tokens are not keywords, do not go through all the checks
	# of false positives below for them. QUERY is the only false negative.
	my $uc_token = uc($token);
	return 0
	  if ( !exists $self->_word_set('keywords')->{'exact'}{$uc_token}
		and $uc_token ne 'QUERY' );

	$next_token //= '';

	# Fix some false positive
	if ( defined $next_token ) {
		return 0 if ( uc($token) eq 'LEVEL' and uc($next_token) ne 'SECURITY' );
		return 0 if ( uc($token) eq 'EVENT' and uc($next_token) ne 'TRIGGER' );
		return 0
		  if (  $self->{'_current_sql_stmt'} =~ /(INSERT|UPDATE)/
			and $next_token =~ /^[,\)=]$/
			and ( not defined $last_token or $last_token =~ /^[,\(]$/ )
			and $token !~
			/^(TRUE|FALSE|DEFAULT|NULL|CURRENT_.*|LEXIZE|END)$/i );
	}
	return 0
	  if (  $token =~ /^(LOGIN|RULE)$/i
		and !$self->{'_is_in_create'}
		and !$self->{'_is_in_alter'}
		and !$self->{'_is_in_drop'}
		and !$self->{'_is_in_rule'} );
	return 0
	  if ( uc($token) eq 'COMMENT'
		and ( not defined $next_token or $next_token ) !~ /^ON|IS$/i );

	if ( defined $last_token ) {
		# A known return type follows type-case rather than keyword-case.
		return 0
		  if ( uc($last_token) eq 'RETURNS'
			and $self->_is_type( $token, $last_token, $next_token ) );
		return 0
		  if ( uc($token) eq 'KEY'
			and $last_token !~ /^(PRIMARY|FOREIGN|PARTITION|NO)$/i );
		return 0
		  if (  $token =~ /^(BTREE|HASH|GIST|SPGIST|GIN|BRIN)$/i
			and $last_token !~ /^(USING|BY)$/i );
		return 0 if ( uc($token) eq 'NOTICE' and uc($last_token) ne 'RAISE' );
		return 0
		  if ( ( $self->{'_is_in_type'} or $self->{'_is_in_create'} )
			and $last_token =~ /^(OF|FROM)$/i );
		return 0
		  if ( uc($last_token) eq 'AS'
			and $token !~
/^(IDENTITY|SELECT|ENUM|TRANSACTION|UPDATE|DELETE|INSERT|MATERIALIZED|ON|VALUES|RESTRICTIVE|PERMISSIVE|UGLY|EXECUTE|STORAGE|OPERATOR|RANGE|NOT|WITH)$/i
		  );
		return 0
		  if (  $token =~ /^(TYPE|SCHEMA)$/i
			and $last_token =~ /^(COLUMN|\(|,|\||\))/i );
		return 0
		  if (  uc($token) eq 'TYPE'
			and $last_token !~ /^(CREATE|DROP|ALTER|FOR)$/i
			and !$self->{'_is_in_alter'}
			and !exists $self->_word_set('types')->{'uc'}{ uc($next_token) } );
	}

	# False negative
	return 1 if (uc($token) eq 'QUERY' and defined $last_token and uc($last_token) eq 'RETURN');

	if (    $DEBUG
		and defined $token
		and grep { $_ eq uc($token) } @{ $self->{'keywords'} } )
	{
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_KEYWORD: line: $line => last=",
		  ( $last_token || '' ), ", token=$token, next=",
		  ( $next_token || '' ), "\n";
	}

	return exists $self->_word_set('keywords')->{'exact'}{$uc_token} ? 1 : 0;
}

=head2 _is_type

Check if a token is a known SQL type

=cut

sub _is_type {
	my ( $self, $token, $last_token, $next_token ) = @_;

	return if ( !defined $token );
	return if ( defined $next_token and $next_token =~ /^(SEARCH)$/i );

	# TRIGGER is also a DDL keyword; recognize its use as a return type.
	return 1
	  if ( uc($token) eq 'TRIGGER'
		and defined $last_token and uc($last_token) eq 'RETURNS' );

	# Nothing more to check when this is not a type, without its parameters
	my $uc_type = uc($token);
	$uc_type =~ s/\s*\(.*//;
	return 0 if ( !exists $self->_word_set('types')->{'exact'}{$uc_type} );

	if ( $DEBUG and defined $token ) {
		my ( $package, $filename, $line ) = caller;
		print STDERR "DEBUG_TYPE: line: $line => token=[$token], last=",
		  ( $last_token || '' ), ", next=", ( $next_token || '' ), ", type=",
		  ( grep { uc($_) eq uc($token) } @{ $self->{'types'} } ), "\n";
	}

	return 0
	  if ( $token =~ /^(int4|int8|num|tstz|ts|date)range$/i
		and ( not defined $next_token or $next_token eq '(' ) );

	my @composite_types = ( 'VARYING', 'PRECISION', 'WITH', 'WITHOUT', 'ZONE' );

	# Typically case of a data type used as an object name
	if ( defined $next_token ) {
		if (    exists $self->_word_set('types')->{'exact'}{ uc($token) }
			and exists $self->_word_set('types')->{'exact'}{ uc($next_token) }
			and !grep { $_ eq uc($next_token) } @composite_types )
		{
			return 0;
		}
	}

	return 1;
}

=head2 _word_set

Return the words of the list stored under the given key ('keywords' or
'types') as hashes, so that a token can be looked up without scanning the
whole list: 'exact' has the words as they are and 'uc' has them in
uppercase. The hashes are rebuilt when the list is replaced or grows.

=cut

sub _word_set {
	my ( $self, $name ) = @_;

	my $words = $self->{$name};
	my $set   = $self->{'_word_set'}{$name};
	if ( !$set or $set->{'words'} != $words or $set->{'count'} != scalar @{$words} ) {
		$set = $self->{'_word_set'}{$name} = {
			'words' => $words,
			'count' => scalar @{$words},
			'exact' => { map { $_ => 1 } @{$words} },
			'uc'    => { map { uc($_) => 1 } @{$words} },
		};
	}

	return $set;
}

sub _is_sql_keyword {
	my ( $self, $token ) = @_;

	return ~~ grep { $_ eq uc($token) } @{ $self->{'sql_keywords'} };
}

=head2 _mark_comment_newline

With the keep_newline option, mark the comments preceded or followed by at
least one empty line in the input, the formatting removes most of them.
The marks are stored in the comment token itself, so they follow it whatever
the way the comment is written: a \x05 for an empty line before and a \x06 for
an empty line after, at the end of a single line comment and just after the
start of a C style comment, where they change nothing to its formatting. They are replaced by an empty line by
_restore_comment_newline() at the end of beautify().

=cut

sub _mark_comment_newline {
	my ( $self, $raw ) = @_;

	my $empty = qr/^(?:(?:\r\n){2,}|\n{2,}|\r{2,})$/;
	for ( my $i = 0 ; $i <= $#{$raw} ; $i++ ) {
		next if ( !$self->_is_comment( $raw->[$i] ) );

		# Previous and next tokens, spaces and tabulations excluded
		my ( $p, $n ) = ( $i - 1, $i + 1 );
		$p-- while ( $p >= 0 and $raw->[$p] =~ /^[\t ]+$/ );
		$n++ while ( $n <= $#{$raw} and $raw->[$n] =~ /^[\t ]+$/ );

		# The single line comments include the whitespace before them
		my $before = ( $raw->[$i] =~ /^[\t ]*\r?\n[\t ]*\r?\n\s*--/
			  or ( $p >= 0 and $raw->[$p] =~ $empty ) );
		my $after = ( $n <= $#{$raw} and $raw->[$n] =~ $empty );
		next if ( !$before and !$after );

		my $marks = ( $before ? "\x05" : '' ) . ( $after ? "\x06" : '' );
		if ( $raw->[$i] =~ m#^\s*/\*#s ) {
			$raw->[$i] =~ s#^(\s*/\*)#$1$marks#s;
		}
		else {
			$raw->[$i] =~ s/[\t ]+$//;
			$raw->[$i] .= $marks;
		}
	}
}

=head2 _restore_comment_newline

Replace the marks set by _mark_comment_newline() by an empty line before or
after the comment, when there is not already one. An empty line is only added
before a comment that starts its line and after a comment that ends its line,
never at the start or at the end of the output.

=cut

sub _restore_comment_newline {
	my $self = shift;

	return if ( $self->{'content'} !~ /[\x05\x06]/ );

	my $c   = $self->{'content'};
	my $out = '';
	while ( $c =~ /([\x05\x06])/ ) {
		my $mark = $1;
		$out .= substr( $c, 0, $-[0] );
		$c = substr( $c, $-[0] + 1 );

		if ( $mark eq "\x05" ) {

			# The mark is on the line where the comment starts: at the end of
			# a single line comment, just after the start of a C style comment.
			my $ls = rindex( $out, "\n" ) + 1;
			my $before = substr( $out, 0, $ls );
			$before =~ s/[\x05\x06]//g;
			if (    $ls > 0
				and substr( $out, $ls ) =~ m#\A[\t ]*(?:<span[^>]*>)?(?:--|/\*)#
				and $before =~ /\S/
				and $before !~ /\n[\t ]*\n\z/ )
			{
				substr( $out, $ls, 0, "\n" );
			}
		}

		# The comment ends its line: add an empty line after it when something
		# follows and there is not already one.
		else {

			# Move to the end of a C style comment, they can be nested
			if ( $out =~ m#/\*\x05?\z# ) {
				my $depth = 1;
				while ( $depth and $c =~ m#\G.*?(/\*|\*/)#gcs ) {
					$depth += ( $1 eq '/*' ) ? 1 : -1;
				}
				next if ($depth);
				my $end = pos($c);
				$out .= substr( $c, 0, $end );
				$c = substr( $c, $end );
			}
			next if ( $c !~ m#\A((?:</span>)?[\t ]*\n)# );
			my $eol  = $1;
			my $rest = substr( $c, length($eol) );
			$rest =~ s/[\x05\x06]//g;
			if ( $rest =~ /\S/ and $rest !~ /\A[\t ]*\n/ ) {
				$out .= $eol . "\n";
				$c = substr( $c, length($eol) );
			}
		}
	}
	$self->{'content'} = $out . $c;
}

=head2 _is_comment

Check if a token is a SQL or C style comment

=cut

sub _is_comment {
	my ( $self, $token ) = @_;

	return 1 if ( $token =~ m#^\s*((?:--)[\ \t\S]*|/\*[\ \t\r\n\S]*?\*/)$#s );

	return 0;
}

=head2 _is_function

Check if a token is a known SQL function.

Code lifted from SQL::Beautify and rewritten to check one long regexp instead of a lot of small ones.

=cut

sub _is_function {
	my ( $self, $token, $last_token, $next_token ) = @_;

	return undef if ( !$token );

	# Check the context of the function first, this is
	# far less expensive than looking for its name.
	if ( defined $last_token and defined $next_token ) {
		return undef if ( $next_token ne '(' );
		return undef if ( $self->{'_is_in_create'} == 1 );
	}

	if ( $token =~ $self->{'functions_re'} ) {
		return $1;
	}
	else
	{
		return undef;
	}
}

=head2 add_keywords

Add new keywords to highlight.

Code lifted from SQL::Beautify

=cut

sub add_keywords {
	my $self = shift;

	for my $keyword (@_) {
		push @{ $self->{'keywords'} }, ref($keyword) ? @{$keyword} : $keyword;
	}
}

=head2 _re_from_list

Create compiled regexp from prefix, suffix and and a list of values to match.

=cut

sub _re_from_list {
	my $prefix = shift;
	my $suffix = shift;
	my ( @joined_list, $ret_re );

	for my $list_item (@_) {
		push @joined_list, ref($list_item) ? @{$list_item} : $list_item;
	}

	$ret_re = "$prefix(" . join( '|', @joined_list ) . ")$suffix";

	return qr/$ret_re/i;
}

=head2 _refresh_functions_re

Refresh compiled regexp for functions.

=cut

sub _refresh_functions_re {
	my $self = shift;
	$self->{'functions_re'} =
	  _re_from_list( '\b[\."]*', '["]*$', @{ $self->{'functions'} } );
}

=head2 add_functions

Add new functions to highlight.

Code lifted from SQL::Beautify

=cut

sub add_functions {
	my $self = shift;

	for my $function (@_) {
		push @{ $self->{'functions'} },
		  ref($function) ? @{$function} : $function;
	}

	$self->_refresh_functions_re();
}

=head2 add_rule

Add new rules.

Code lifted from SQL::Beautify

=cut

sub add_rule {
	my ( $self, $format, $token ) = @_;

	my $rules = $self->{'rules'}  ||= {};
	my $group = $rules->{$format} ||= [];

	push @{$group}, ref($token) ? @{$token} : $token;
}

=head2 _subquery_track

Called at the top of the main loop of beautify() for each token. It counts
all parentheses, _parenthesis_level is not incremented in a function call,
and finishes the subquery closed by the previous token: the _is_subquery
counter is decremented when the closing parenthesis of a ( SELECT ... )
subquery has been processed without decrementing it, otherwise this counter
was never decremented when the subquery was not followed by AS or a comma
and the WHERE clause of the next subqueries was not indented.

=cut

sub _subquery_track {
	my ( $self, $token ) = @_;

	# Indentation of the first line of a subquery in the arguments of a
	# function, see _subquery_open(): checked once this line is written.
	if ( my $fix = $self->{'_subq_fix'} ) {
		if ( length( $self->{'content'} ) >= $fix->{'len'}
			and substr( $self->{'content'}, $fix->{'len'} ) =~ /\n([ \t]*)\S/ )
		{
			delete $self->{'_subq_fix'};
			my $start = $fix->{'len'} + $-[1];
			my $unit  = length( $self->{'space'} x $self->{'spaces'} ) || 1;
			my $level = int( length($1) / $unit );
			if ( $level < $fix->{'min'} ) {
				my $d = $fix->{'min'} - $level;
				my $indent = $self->{'space'} x ( $self->{'spaces'} * $fix->{'min'} );
				substr( $self->{'content'}, $start, length($1), $indent );
				$self->_set_level( $self->{'_level'} + $d, $token );
				$fix->{'entry'}{'shift'} = $d;
				$level = $fix->{'min'};
			}

			# Level of the clauses of the subquery, the one of SELECT
			$fix->{'entry'}{'clause_level'} = $level;
		}
	}

	# The formatting of the CTE definitions relies on the old counting of
	# _is_subquery, it is not changed for subqueries opened in a WITH clause.
	if ( my $closed = delete $self->{'_subquery_closing'} ) {
		$self->{'_is_subquery'}--
		  if (  !$closed->{'in_with'}
			and $self->{'_is_subquery'} > 0
			and $self->{'_is_subquery'} == $closed->{'count'} );

		# Remove the shift applied at the opening of the subquery
		$self->_set_level( $self->{'_level'} - $closed->{'shift'}, $token )
		  if ( $closed->{'shift'} and $self->{'_level'} >= $closed->{'shift'} );

		# What follows a subquery in a list, like the next column of the
		# SELECT list, is at the level where the subquery was opened and
		# in the same clause: the clauses of the subquery, like a LIMIT or
		# a WHERE clause, must not change them.
		if ( $closed->{'restore'} and $token eq ',' ) {
			$self->_set_level( $closed->{'level'}, $token );
			$self->{'_is_in_where'} = $closed->{'in_where'};
		}
	}

	if ( $token eq '(' ) {
		$self->{'_paren_depth'}++;
		$self->{'_paren_state'}[ $self->{'_paren_depth'} ] = {
			level    => $self->{'_level'},
			in_where => $self->{'_is_in_where'}
		};
	}
	elsif ( $token eq ')' ) {
		my $stack = $self->{'_subquery_stack'};
		if ( @{$stack} and $stack->[-1]{'depth'} == $self->{'_paren_depth'} ) {
			my $e = pop( @{$stack} );
			delete $self->{'_subq_fix'}
			  if ( $self->{'_subq_fix'} and $self->{'_subq_fix'}{'entry'} == $e );
			$self->{'_subquery_closing'} =
			  { count => $self->{'_is_subquery'}, %{$e} };
		}
		$self->{'_paren_depth'}-- if ( $self->{'_paren_depth'} > 0 );
	}
}

=head2 _at_subquery_top

Return true when the innermost open parenthesis is the one of a
( SELECT ... ) subquery, used to detect the clauses of a subquery in the
arguments of a function, like FROM, GROUP BY or ORDER BY, from the same
keywords in the arguments of a function, like in extract(year FROM d) or
string_agg(x ORDER BY y).

=cut

sub _at_subquery_top {
	my $self = shift;

	my $stack = $self->{'_subquery_stack'};
	return ( @{$stack} and $stack->[-1]{'depth'} == $self->{'_paren_depth'} ) ? 1 : 0;
}

=head2 _subquery_open

Remember the depth of the opening parenthesis of a ( SELECT ... ) subquery.

The content of a subquery in the arguments of a function is indented at
least one level more than the line where it is opened. When it is not, like
in "FROM invoices)) + coalesce((" after the end of another subquery, the
first line of the subquery is moved on the right once it is written and the
rest of the subquery is shifted the same way. The shift is removed when the
subquery is closed.

=cut

sub _subquery_open {
	my $self = shift;

	my $state = $self->{'_paren_state'}[ $self->{'_paren_depth'} ] || {};
	my $entry = {
		depth    => $self->{'_paren_depth'},
		in_with  => ( $self->{'_is_in_with'} ? 1 : 0 ),
		shift    => 0,

		# Only for a subquery in a list of the statement or of an enclosing
		# subquery, like the SELECT list, not in a function call or VALUES
		restore => (
			      defined $state->{'level'}
			  and !$self->{'_is_in_with'}
			  and $#{ $self->{'_subquery_stack'} } + 2 == $self->{'_paren_depth'}
		) ? 1 : 0,
		level    => $state->{'level'},
		in_where => $state->{'in_where'}
	};

	push( @{ $self->{'_subquery_stack'} }, $entry );

	# The first line of a subquery in the arguments of a function is checked
	# once written: to store the level of its clauses and, for a subquery
	# just after the parenthesis of the function, to indent it at least one
	# level more than the line where it is opened.
	if (
		$self->{'spaces'}
		and (  $self->{'_is_in_function'}
			or $self->{'content'} =~ /\(\s*\(\z/ )
	  )
	{
		$self->{'_subq_fix'} = {
			len   => length( $self->{'content'} ),
			min   => ( $self->{'content'} =~ /\(\s*\(\z/ )
			? $self->_current_line_level() + 1
			: 0,
			entry => $entry
		};
	}
}

=head2 _json_layout

Lay out json_build_object() and jsonb_build_object() calls with one key/value
pair per line and the closing parenthesis on its own line, at the level of the
line where the call starts. A function call having such a call in its
arguments, like json_agg(json_build_object(...)), is laid out the same way
with one argument per line.

With the split_in_param option, the list of values of an IN clause is laid
out the same way with one value per line, like:

    WHERE
        username IN (
            'a',
            'b'
        )

It is called at the top of the main loop of beautify() for each token, before
the token is processed. A line break is applied before the next token, so the
normal processing of the token is not changed.

=cut

sub _json_layout {
	my ( $self, $token, $last ) = @_;

	# Nothing to do when statements are written on a single line
	return if ( !$self->{'spaces'} );

	# Set the indentation of the line started for the previous token
	$self->_json_layout_indent();

	# Lines started by the main loop inside a call laid out here, like the
	# ORDER BY clause of json_agg(), must be indented inside the call.
	my $prev = delete $self->{'_jl_prev'};
	if (    $prev
		and !$prev->{'multiline'}
		and length( $self->{'content'} ) >= $prev->{'len'} )
	{
		# The previous token has no line break, a multiline string or
		# comment is never changed: all line breaks found here have been
		# added between tokens by the main loop.
		my $min = $self->{'space'} x ( $self->{'spaces'} * $prev->{'min'} );

		# the line may have been started by the token before
		my $start = $prev->{'len'};
		$start-- if ( $start > 0
			and substr( $self->{'content'}, $start - 1, 1 ) eq "\n" );
		substr( $self->{'content'}, $start ) =~
		  s/\n([ \t]*)(?=\S)/(length($1) < length($min)) ? "\n$min" : "\n$1"/ge;
	}

	# Line break requested after the previous token
	if ( defined $self->{'_jl_pending_level'} ) {
		my $level = delete $self->{'_jl_pending_level'};

		# A line break between two opening parentheses, like in
		# IN ( (1, 2), ... ), must not be removed by content(): mark it.
		$self->{'content'} .= "\x{1}"
		  if ( $token eq '(' and $self->{'content'} =~ /\(\z/ );

		$self->_set_level( $level, $token, $last );
		$self->_json_layout_break( $level, $token, $last );
	}

	# Commas between brackets, like in ARRAY[1, 2], are not arguments
	if ( $token eq '[' ) {
		$self->{'_jl_depth'}++;
	}
	elsif ( $token eq ']' ) {
		$self->{'_jl_depth'}-- if ( $self->{'_jl_depth'} > 0 );
	}
	elsif ( $token eq '(' ) {
		$self->{'_jl_depth'}++;
		my $kind = $self->_json_layout_kind($last);
		if ($kind) {
			# Indentation level of the line where the call starts
			my $open = $self->_current_line_level();
			push(
				@{ $self->{'_jl_stack'} },
				{
					depth  => $self->{'_jl_depth'},
					kind   => $kind,
					open   => $open,
					commas => 0
				}
			);
			$self->{'_jl_pending_level'} = $open + 1;
		}
	}
	elsif ( $token eq ')' ) {
		my $e = $self->{'_jl_stack'}[-1];
		if ( $e and $e->{'depth'} == $self->{'_jl_depth'} ) {
			pop( @{ $self->{'_jl_stack'} } );
			$self->_json_layout_break( $e->{'open'}, $token, $last );
		}
		$self->{'_jl_depth'}-- if ( $self->{'_jl_depth'} > 0 );
	}
	elsif ( $token eq ',' ) {
		my $e = $self->{'_jl_stack'}[-1];
		if ( $e and $e->{'depth'} == $self->{'_jl_depth'} ) {
			$e->{'commas'}++;

			# break after each value of a pair or after each argument
			if ( $e->{'kind'} ne 'object' or $e->{'commas'} % 2 == 0 ) {
				if ( $self->{'comma'} eq 'start' ) {
					$self->_set_level( $e->{'open'} + 1, $token, $last );
					$self->_json_layout_break( $e->{'open'} + 1, $token,
						$last );
				}
				else {
					$self->{'_jl_pending_level'} = $e->{'open'} + 1;
				}
			}
		}
	}
	elsif ( $token eq ';' ) {
		# Never carry an unbalanced state to the next statement
		$self->{'_jl_depth'} = 0;
		$self->{'_jl_stack'} = [];
		delete $self->{'_jl_pending_level'};
	}

	# Remember where the processing of this token starts when it is at the
	# top level of a call laid out here.
	my $e = $self->{'_jl_stack'}[-1];
	if ( $e and $e->{'depth'} == $self->{'_jl_depth'} ) {
		$self->{'_jl_prev'} = {
			len       => length( $self->{'content'} ),
			min       => $e->{'open'} + 1,
			multiline => ( $token =~ /[\r\n]/ ) ? 1 : 0
		};
	}
}

=head2 _current_line_level

Return the indentation level of the last line of the content.

=cut

sub _current_line_level {
	my $self = shift;

	my ($ws) = $self->{'content'} =~ /([ \t]*)[^\n]*\z/;
	my $unit = length( $self->{'space'} x $self->{'spaces'} ) || 1;
	return int( length($ws) / $unit );
}

=head2 _json_layout_break

Start a new line for the token being processed and remember where it starts
and the indentation level it must have. The main loop sets the indentation
of a line when its first token is added, but some tokens like a closing
parenthesis or the token following an opening parenthesis are never indented,
so the indentation is set by _json_layout_indent() once the token is added.

=cut

sub _json_layout_break {
	my ( $self, $level, $token, $last ) = @_;

	$self->_new_line( $token, $last );
	$self->{'_jl_fix'} = { pos => length( $self->{'content'} ), level => $level };
}

=head2 _json_layout_indent

Set the indentation of the line started by _json_layout_break(). The line is
left unchanged if the content before it has been modified in the meantime.

=cut

sub _json_layout_indent {
	my $self = shift;

	my $fix = delete $self->{'_jl_fix'};
	return if ( !$fix );

	my $pos = $fix->{'pos'};
	return
	  if ( $pos < 1
		or $pos > length( $self->{'content'} )
		or substr( $self->{'content'}, $pos - 1, 1 ) ne "\n" );

	my $indent = $self->{'space'} x ( $self->{'spaces'} * $fix->{'level'} );
	substr( $self->{'content'}, $pos ) =~ s/^[ \t]*/$indent/;
}

=head2 _json_layout_kind

Return 'object' when the parenthesis that is being processed opens the
arguments of a json_build_object() or jsonb_build_object() call, 'wrap' when
it opens the arguments of another function call having such a call in its
arguments, 'in' when it opens the list of values of an IN clause and the
split_in_param option is enabled, and an empty string otherwise. Calls
without argument are never laid out. A json_build_object() call is only
searched through function call parentheses, never inside a subquery or an
expression parenthesis. An IN clause followed by a subquery is not laid out.

=cut

sub _json_layout_kind {
	my ( $self, $last ) = @_;

	my $tokens = $self->{'_tokens'};
	return '' if ( !defined $last or $last !~ /^[\w\.\$]+$/ );
	return '' if ( !@{$tokens} or $tokens->[0] eq ')' );
	return 'object' if ( $last =~ /(?:^|\.)jsonb?_build_object$/i );

	# List of values of an IN clause, not a subquery and not the partition
	# bound of FOR VALUES IN ( ... ).
	if ( uc($last) eq 'IN' ) {
		return (    $self->{'split_in_param'}
				and $tokens->[0] !~ /^(SELECT|WITH|VALUES|TABLE)$/i
				and $self->{'content'} !~ /\bVALUES\s+IN\s*\z/i )
		  ? 'in'
		  : '';
	}

	# Other function calls, only those detected by the main loop
	return '' if ( !$self->{'_is_in_function'} or uc($last) eq 'IN' );

	# Look for a json_build_object() call in the arguments
	my @fct_paren = (1);
	my $prev      = '(';
	for ( my $i = 0 ; $i <= $#{$tokens} ; $i++ ) {
		my $t = $tokens->[$i];
		last if ( $t eq ';' );
		if ( $t eq '(' ) {
			push( @fct_paren,
				( $fct_paren[-1] and $self->_is_function_call_name($prev) )
				? 1
				: 0 );
		}
		elsif ( $t eq ')' ) {
			pop(@fct_paren);
			last if ( !@fct_paren );
		}
		elsif ( $fct_paren[-1]
			and $t =~ /(?:^|\.)jsonb?_build_object$/i
			and defined $tokens->[ $i + 1 ]
			and $tokens->[ $i + 1 ] eq '(' )
		{
			return 'wrap';
		}
		$prev = $t;
	}

	return '';
}

=head2 _is_function_call_name

Return true when the token can be the name of a function followed by the
parenthesis of its arguments: a known function or a word that is not a
keyword.

=cut

sub _is_function_call_name {
	my ( $self, $token ) = @_;

	return 0 if ( !defined $token or $token !~ /^[\w\.\$]+$/ );
	my $word = lc($token);
	$word =~ s/^.*\.//;
	return 1 if ( exists $self->{'dict'}->{'pg_functions'}{$word} );
	return ( $self->_is_keyword($token) ) ? 0 : 1;
}

=head2 _get_rule

Find custom rule for a token.

Code lifted from SQL::Beautify

=cut

sub _get_rule {
	my ( $self, $token ) = @_;

	values %{ $self->{'rules'} };    # Reset iterator.

	while ( my ( $rule, $list ) = each %{ $self->{'rules'} } ) {
		return $rule if ( grep { uc($token) eq uc($_) } @$list );
	}

	return;
}

=head2 _process_rule

Applies defined rule.

Code lifted from SQL::Beautify

=cut

sub _process_rule {
	my ( $self, $rule, $token ) = @_;

	my $format = {
		break => sub { $self->_new_line() },
		over  => sub { $self->_over() },
		back  => sub { $self->_back() },
		token => sub { $self->_add_token($token) },
		push  => sub { push @{ $self->{'_level_stack'} }, $self->{'_level'} },
		pop   => sub { $self->{'_level'} = $self->_pop_level( $token, '' ) },
		reset =>
		  sub { $self->{'_level'} = 0; @{ $self->{'_level_stack'} } = (); },
	};

	for ( split /-/, lc $rule ) {
		&{ $format->{$_} } if ( $format->{$_} );
	}
}

=head2 _is_constant

Check if a token is a constant.

Code lifted from SQL::Beautify

=cut

sub _is_constant {
	my ( $self, $token ) = @_;

	return ( $token =~ /^\d+$/ or $token =~ /^(['"`]).*\1$/ );
}

=head2 _is_punctuation

Check if a token is punctuation.

Code lifted from SQL::Beautify

=cut

sub _is_punctuation {
	my ( $self, $token ) = @_;
	if ( $self->{'comma'} eq 'start' and $token eq ',' ) {
		return 0;
	}
	return ( $token =~ /^[,;.\[\]]$/ );
}

=head2 _generate_anonymized_string

Simply generate a random string, thanks to Perlmonks.

Returns original in certain cases which don't require anonymization, like
timestamps, or intervals.

=cut

sub _generate_anonymized_string {
	my $self = shift;
	my ( $before, $original, $after ) = @_;

	# Prevent dates from being anonymized
	return $original if $original =~ m{\A\d\d\d\d[/:-]\d\d[/:-]\d\d\z};
	return $original if $original =~ m{\A\d\d[/:-]\d\d[/:-]\d\d\d\d\z};

	# Prevent dates format like DD/MM/YYYY HH24:MI:SS from being anonymized
	return $original if $original =~ m{
        \A
        (?:FM|FX|TM)?
        (?:
            HH | HH12 | HH24
            | MI
            | SS
            | MS
            | US
            | SSSS
            | AM | A\.M\. | am | a\.m\.
            | PM | P\.M\. | pm | p\.m\.
            | Y,YYY | YYYY | YYY | YY | Y
            | IYYY | IYY | IY | I
            | BC | B\.C\. | bc | b\.c\.
            | AD | A\.D\. | ad | a\.d\.
            | MONTH | Month | month | MON | Mon | mon | MM
            | DAY | Day | day | DY | Dy | dy | DDD | DD | D
            | W | WW | IW
            | CC
            | J
            | Q
            | RM | rm
            | TZ | tz
            | [\s/:-]
        )+
        (?:TH|th|SP)?
        \z
    };

	# Prevent interval from being anonymized

	return $original if ( $before && ( $before =~ /interval/i ) );
	return $original if ( $after  && ( $after  =~ /^\)*::interval/i ) );

	# Shortcut
	my $cache = $self->{'_anonymization_cache'};

	# Range of characters to use in anonymized strings
	my @chars = ( 'A' .. 'Z', 0 .. 9, 'a' .. 'z', '-', '_', '.' );

	unless ( $cache->{$original} ) {

		# Actual anonymized version generation
		$cache->{$original} = join( '', map { $chars[ rand @chars ] } 1 .. 10 );
	}

	return $cache->{$original};
}

=head2 anonymize

Anonymize litteral in SQL queries by replacing parameters with fake values

=cut

sub anonymize {
	my $self  = shift;
	my $query = $self->{'query'};

	# just in case it has not been called in the main script
	$query = $self->query() if ( !$query );

	return if ( !$query );

	# Variable to hold anonymized versions, so we can provide the same value
	# for the same input, within single query.
	$self->{'_anonymization_cache'} = {};

	# Remove comments
	$query =~ s/\/\*(.*?)\*\///gs;

	# Clean query
	$query =~ s/\\'//gs;
	$query =~ s/('')+/\$EMPTYSTRING\$/gs;

	# Anonymize each values
	$query =~ s{
        ([^\s\']+[\s\(]*)       # before
        '([^']*)'               # original
        ([\)]*::\w+)?           # after
    }{$1 . "'" . $self->_generate_anonymized_string($1, $2, $3) . "'" . ($3||'')}xeg;

	$query =~ s/\$EMPTYSTRING\$/''/gs;

	foreach my $k ( keys %{ $self->{'keyword_constant'} } ) {
		$self->{'keyword_constant'}{$k} = "'"
		  . $self->_generate_anonymized_string( '',
			$self->{'keyword_constant'}{$k}, '' )
		  . "'";
	}

	# Process the anonymized query again, keeping the values already hidden
	# behind placeholders: query() with a new value would forget them.
	$self->{'query'} = $query;
	$self->query();
}

=head2 set_defaults

Sets defaults for newly created objects.

Currently defined defaults:

=over

=item spaces => 4

=item space => ' '

=item break => "\n"

=item uc_keywords => 2

=item uc_functions => 0

=item uc_types => 1

=item uc_identifiers => 0

=item no_comments => 0

=item no_grouping => 0

=item placeholder => ''

=item multiline => 0

=item separator => ''

=item comma => 'end'

=item format => 'text'

=item colorize => 1

=item format_type => 0

=item wrap_limit => 0

=item wrap_after => 0

=item wrap_comment => 0

=item no_extra_line => 0

=item keep_newline => 0

=item no_space_function => 0

=item compact_clause_body => 0

=item isolate_semicolon => 0

=item redundant_parenthesis => 0

=item matching_paren_newline => 0

=item split_in_param => 0

=item backslash_escape => 0

=item vertical_align => 0

=back

=cut

sub set_defaults {
	my $self = shift;
	$self->set_dicts();

	# Set some defaults.
	$self->{'query'}        = '';
	$self->{'spaces'}       = 4;
	$self->{'space'}        = ' ';
	$self->{'break'}        = "\n";
	$self->{'wrap'}         = {};
	$self->{'rules'}        = {};
	$self->{'uc_keywords'}  = 2;
	$self->{'uc_functions'} = 0;
	$self->{'uc_types'}     = 1;
	$self->{'uc_identifiers'} = 0;
	$self->{'no_comments'}  = 0;
	$self->{'no_grouping'}  = 0;
	$self->{'placeholder'}  = '';
	$self->{'multiline'}    = 0;
	$self->{'keywords'}     = $self->{'dict'}->{'pg_keywords'};
	$self->{'types'}        = $self->{'dict'}->{'pg_types'};
	$self->{'functions'}    = ();
	push(
		@{ $self->{'functions'} },
		keys %{ $self->{'dict'}->{'pg_functions'} }
	);
	$self->_refresh_functions_re();
	$self->{'separator'}             = '';
	$self->{'comma'}                 = 'end';
	$self->{'format'}                = 'text';
	$self->{'colorize'}              = 1;
	$self->{'format_type'}           = 0;
	$self->{'wrap_limit'}            = 0;
	$self->{'wrap_after'}            = 0;
	$self->{'wrap_comment'}          = 0;
	$self->{'no_extra_line'}         = 0;
	$self->{'keep_newline'}          = 0;
	$self->{'no_space_function'}     = 0;
	$self->{'compact_clause_body'}   = 0;
	$self->{'join_on_indent'}        = 1;
	$self->{'isolate_semicolon'}     = 0;
	$self->{'_stmt_start_offset'}    = 0;
	$self->{'_stmt_started'}         = 0;
	$self->{'redundant_parenthesis'} = 0;
	$self->{'matching_paren_newline'} = 0;
	$self->{'split_in_param'}         = 0;
	$self->{'backslash_escape'}       = 0;
	$self->{'celko'}                  = 0;
	$self->{'vertical_align'}        = 0;

	return;
}

=head2 format

Set output format - possible values: 'text' and 'html'

Default is text output. Returns 0 in case or wrong format and use default.

=cut

sub format {
	my $self   = shift;
	my $format = shift;

	if ( grep( /^$format$/i, 'text', 'html' ) ) {
		$self->{'format'} = lc($format);
		return 1;
	}
	return 0;
}

=head2 set_dicts

Sets various dictionaries (lists of keywords, functions, symbols, and the like)

This was moved to separate function, so it can be put at the very end of module
so it will be easier to read the rest of the code.

=cut

sub set_dicts {
	my $self = shift;

# First load it all as "my" variables, to make it simpler to modify/map/grep/add
# Afterwards, when everything is ready, put it in $self->{'dict'}->{...}

	my @pg_keywords = map { uc } qw(
	  ADD AFTER AGGREGATE ALL ALSO ALTER ALWAYS ANALYSE ANALYZE AND ANY ARRAY AS ASC ASYMMETRIC ATOMIC AUTHORIZATION ATTACH AUTO_INCREMENT
	  BACKWARD BEFORE BEGIN BERNOULLI BETWEEN BINARY BOTH BY CACHE CASCADE CASE CAST CHECK CHECKPOINT CLOSE CLUSTER
	  COLLATE COLLATION COLUMN COMMENT COMMIT COMMITTED CONCURRENTLY CONFLICT CONSTRAINT CONSTRAINT CONTINUE COPY
	  COST COSTS CREATE CROSS CUBE CURRENT CURRENT_DATE CURRENT_ROLE CURRENT_TIME CURRENT_TIMESTAMP CURRENT_USER CURSOR
	  CYCLE DATABASE DEALLOCATE DECLARE DEFAULT DEFERRABLE DEFERRED DEFINER DELETE DELIMITER DESC DETACH DISABLE DISTINCT
	  DO DOMAIN DROP EACH ELSE ELSIF ENABLE ENCODING END EVENT EXCEPTION EXCEPT EXCLUDE EXCLUDING EXECUTE EXISTS EXPLAIN EXTENSION FALSE FETCH FILTER
	  FIRST FOLLOWING FOR FOREIGN FORWARD FREEZE FROM FULL FUNCTION GENERATED GRANT GROUP GROUPING HAVING HASHES HASH
	  IDENTITY IF ILIKE IMMUTABLE IN INCLUDING INCREMENT INDEX INHERITS INITIALLY INNER INOUT INSERT INSTEAD
	  INTERSECT INTO INVOKER IS ISNULL ISOLATION JOIN KEY LANGUAGE LAST LATERAL LC_COLLATE LC_CTYPE LEADING
	  LEAKPROOF LEFT LEFTARG LEVEL LEXIZE LIKE LIMIT LIST LISTEN LOAD LOCALTIME LOCALTIMESTAMP LOCK LOCKED LOGGED LOGIN
	  LOOP MAPPING MATCH MAXVALUE MERGES MINVALUE MODULUS MOVE NATURAL NEXT NOTHING NOTICE ORDINALITY
	  NO NOCREATEDB NOCREATEROLE NOSUPERUSER NOT NOTIFY NOTNULL NOWAIT NULL OFFSET OFF OF OIDS ON ONLY OPEN OPERATOR OR ORDER
	  OUTER OVER OVERLAPS OWNER PARTITION PASSWORD PERFORM PLACING POLICY PRECEDING PREPARE PRIMARY PROCEDURE RANGE
	  REASSIGN RECURSIVE REFERENCES REINDEX REMAINDER RENAME REPEATABLE REPLACE REPLICA RESET RESTART RESTRICT RETURN RETURNING
	  RETURNS REVOKE RIGHT RIGHTARG ROLE ROLLBACK ROLLUP ROWS ROW RULE SAVEPOINT SCHEMA SCROLL SECURITY SELECT SEQUENCE
	  SEQUENCE SERIALIZABLE SERVER SESSION_USER SET SETOF SETS SHOW SIMILAR SKIP SNAPSHOT SOME STABLE START STRICT
	  SYMMETRIC SYSTEM TABLE TABLESAMPLE TABLESPACE TEMPLATE TEMPORARY THEN TO TRAILING TRANSACTION TRIGGER TRUE
	  TRUNCATE TYPE UNBOUNDED UNCOMMITTED UNION UNIQUE UNLISTEN UNLOCK UNLOGGED UPDATE USER USING VACUUM VALUES
	  VARIADIC VERBOSE VIEW VOLATILE WHEN WHERE WINDOW WITH WITHIN WORK XOR ZEROFILL
	  CALL GROUPS INCLUDE OTHERS PROCEDURES ROUTINE ROUTINES TIES READ_ONLY SHAREABLE READ_WRITE
	  BASETYPE SFUNC STYPE SFUNC1 STYPE1 SSPACE FINALFUNC FINALFUNC_EXTRA FINALFUNC_MODIFY COMBINEFUNC SERIALFUNC DESERIALFUNC
	  INITCOND MSFUNC MINVFUNC MSTYPE MSSPACE MFINALFUNC MFINALFUNC_EXTRA MFINALFUNC_MODIFY MINITCOND SORTOP
	  STORED REFRESH MATERIALIZED RAISE WITHOUT WHILE
	);

	my @pg_types = qw(
	  BIGINT BIGSERIAL BIT BOOLEAN BOOL BOX BYTEA CHARACTER CHAR CIDR CIRCLE DATE DOUBLE INET INTEGER INTERVAL
	  JSONB JSON LINE LSEG MACADDR8 MACADDR MONEY NUMERIC OID PG_LSN POINT POLYGON PRECISION REAL SMALLINT SMALLSERIAL
	  SERIAL TEXT TIMESTAMPTZ TIMESTAMP TSQUERY TSVECTOR TXID_SNAPSHOT UUID XML VARYING VARCHAR ZONE FLOAT4
	  FLOAT8 FLOAT NAME TID INT4RANGE INT8RANGE NUMRANGE TSRANGE TSTZRANGE DATERANGE INT2 INT4 INT8 INT TIME
	  REGCLASS REGCONFIG REGDICTIONARY REGNAMESPACE REGOPER REGOPERATOR REGPROC REGPROCEDURE REGROLE REGTYPE
	);

	my @sql_keywords = map { uc } qw(
	  ABORT ABSOLUTE ACCESS ACTION ADMIN ALSO ALWAYS ASSERTION ASSIGNMENT AT ATTRIBUTE BIGINT BOOLEAN
	  CALLED CASCADED CATALOG CHAIN CHANGE CHARACTER CHARACTERISTICS COLUMNS COMMENTS CONFIGURATION
	  CONNECTION CONSTRAINTS CONTENT CONVERSION CSV CURRENT DATA DATABASES DAY DEC DECIMAL DEFAULTS DELAYED
	  DELIMITERS DESCRIBE DICTIONARY DISABLE DISCARD DOCUMENT DOUBLE ENABLE ENCLOSED ENCRYPTED ENUM ESCAPE ESCAPED
	  EXCLUSIVE EXTERNAL FIELD FIELDS FLOAT FLUSH FOLLOWING FORCE FUNCTIONS GLOBAL GRANTED GREATEST HANDLER
	  HEADER HOLD HOUR IDENTIFIED IGNORE IMMEDIATE IMPLICIT INDEXES INFILE INHERIT INLINE INPUT INSENSITIVE
	  INT INTEGER KEYS KILL LABEL LARGE LEAST LEVEL LINES LOCAL LOW_PRIORITY MATCH MINUTE MODE MODIFY MONTH NAMES
	  NATIONAL NCHAR NONE NOTHING NULLIF NULLS OBJECT OFF OPERATOR OPTIMIZE OPTION OPTIONALLY OPTIONS OUT OUTFILE
	  OWNED PARSER PARTIAL PASSING PLANS PRECISION PREPARED PRESERVE PRIOR PRIVILEGES PROCEDURAL QUOTE READ
	  REAL RECHECK REF REGEXP RELATIVE RELEASE RLIKE ROW SEARCH SECOND SEQUENCES SESSION SHARE SIMPLE
	  SMALLINT SONAME STANDALONE STATEMENT STATISTICS STATUS STORAGE STRAIGHT_JOIN SYSID TABLES TEMP TERMINATED
	  TREAT TRUSTED TYPES UNENCRYPTED UNKNOWN UNSIGNED UNTIL USE VALID VALIDATE VALIDATOR VALUE VARIABLES VARYING
	  WHITESPACE WORK WRAPPER WRITE XMLATTRIBUTES YEAR YES ZONE
	);

	my @redshift_keywords = map { uc } qw(
	  AES128 AES256 ALLOWOVERWRITE BACKUP BLANKSASNULL BYTEDICT BZIP2 CREDENTIALS CURRENT_USER_ID DEFLATE DEFRAG
	  DELTA DELTA32K DISABLE DISTKEY EMPTYASNULL ENABLE ENCODE ENCRYPT ENCRYPTION ESCAPE EXPLICIT GLOBALDICT256
	  GLOBALDICT64K GZIP INTERLEAVED LUN LUNS LZO LZOP MINUS MOSTLY13 MOSTLY32 MOSTLY8 NEW OFFLINE OFFSET OLD OID
	  PARALLEL PERCENT PERMISSIONS RAW READRATIO RECOVER REJECTLOG RESORT RESPECT RESTORE SORTKEY SYSDATE TAG TDES
	  TEXT255 TEXT32K TIMESTAMP TOP TRUNCATECOLUMNS UNLOAD WALLET ADDQUOTES
	);

	for my $k (@pg_keywords) {
		next if grep { $k eq $_ } @sql_keywords;
		push @sql_keywords, $k;
	}

	my @pg_functions = map { lc } qw(
	  ascii age bit_length btrim cardinality cast char_length character_length coalesce
	  brin_summarize_range brin_summarize_new_values
	  convert chr current_date current_time current_timestamp count decode date_part date_trunc
	  encode extract get_byte get_bit initcap isfinite interval justify_hours justify_days
	  lower length lpad ltrim localtime localtimestamp md5 now octet_length overlay position pg_client_encoding
	  quote_ident quote_literal repeat replace rpad rtrim substring split_part strpos substr set_byte set_bit
	  trim to_ascii to_hex translate to_char to_date to_timestamp to_number timeofday upper
	  abbrev abs abstime abstimeeq abstimege abstimegt abstimein abstimele
	  abstimelt abstimene abstimeout abstimerecv abstimesend aclcontains acldefault
	  aclexplode aclinsert aclitemeq aclitemin aclitemout aclremove acos
	  any_in any_out anyarray_in anyarray_out anyarray_recv anyarray_send anyelement_in
	  anyelement_out anyenum_in anyenum_out anynonarray_in anynonarray_out anyrange_in anyrange_out
	  anytextcat area areajoinsel areasel armor array array_agg array_agg_finalfn
	  array_agg_transfn array_append array_cat array_dims array_eq array_fill array_ge array_positions
	  array_gt array_in array_larger array_le array_length array_lower array_lt array_position
	  array_ndims array_ne array_out array_prepend array_recv array_remove array_replace array_send array_smaller
	  array_to_json array_to_string array_typanalyze array_upper arraycontained arraycontains arraycontjoinsel
	  arraycontsel arrayoverlap ascii_to_mic ascii_to_utf8 asin atan atan2
	  avg big5_to_euc_tw big5_to_mic big5_to_utf8 bit bit_and bit_in
	  bit_or bit_out bit_recv bit_send bitand bitcat bitcmp
	  biteq bitge bitgt bitle bitlt bitne bitnot
	  bitor bitshiftleft bitshiftright bittypmodin bittypmodout bitxor bool
	  bool_and bool_or booland_statefunc boolean booleq boolge boolgt boolin
	  boolle boollt boolne boolor_statefunc boolout boolrecv boolsend
	  box box_above box_above_eq box_add box_below box_below_eq box_center
	  box_contain box_contain_pt box_contained box_distance box_div box_eq box_ge
	  box_gt box_in box_intersect box_le box_left box_lt box_mul
	  box_out box_overabove box_overbelow box_overlap box_overleft box_overright box_recv
	  box_right box_same box_send box_sub bpchar bpchar_larger bpchar_pattern_ge
	  bpchar_pattern_gt bpchar_pattern_le bpchar_pattern_lt bpchar_smaller bpcharcmp bpchareq bpcharge
	  bpchargt bpchariclike bpcharicnlike bpcharicregexeq bpcharicregexne bpcharin bpcharle
	  bpcharlike bpcharlt bpcharne bpcharnlike bpcharout bpcharrecv bpcharregexeq
	  bpcharregexne bpcharsend bpchartypmodin bpchartypmodout broadcast btabstimecmp btarraycmp
	  btbeginscan btboolcmp btbpchar_pattern_cmp btbuild btbuildempty btbulkdelete btcanreturn
	  btcharcmp btcostestimate btendscan btfloat48cmp btfloat4cmp btfloat4sortsupport btfloat84cmp
	  btfloat8cmp btfloat8sortsupport btgetbitmap btgettuple btinsert btint24cmp btint28cmp
	  btint2cmp btint2sortsupport btint42cmp btint48cmp btint4cmp btint4sortsupport btint82cmp
	  btint84cmp btint8cmp btint8sortsupport btmarkpos btnamecmp btnamesortsupport btoidcmp
	  btoidsortsupport btoidvectorcmp btoptions btrecordcmp btreltimecmp btrescan btrestrpos
	  bttext_pattern_cmp bttextcmp bttidcmp bttintervalcmp btvacuumcleanup bytea_string_agg_finalfn
	  bytea_string_agg_transfn byteacat byteacmp byteaeq byteage byteagt byteain byteale
	  bytealike bytealt byteane byteanlike byteaout bytearecv byteasend
	  cash_cmp cash_div_cash cash_div_flt4 cash_div_flt8 cash_div_int2 cash_div_int4 cash_eq
	  cash_ge cash_gt cash_in cash_le cash_lt cash_mi cash_mul_flt4
	  cash_mul_flt8 cash_mul_int2 cash_mul_int4 cash_ne cash_out cash_pl cash_recv
	  cash_send cash_words cashlarger cashsmaller cbrt ceil ceiling
	  center char chareq charge chargt charin charle
	  charlt charne charout charrecv charsend cideq cidin
	  cidout cidr cidr_in cidr_out cidr_recv cidr_send cidrecv
	  cidsend circle circle_above circle_add_pt circle_below circle_center circle_contain
	  circle_contain_pt circle_contained circle_distance circle_div_pt circle_eq circle_ge circle_gt
	  circle_in circle_le circle_left circle_lt circle_mul_pt circle_ne circle_out
	  circle_overabove circle_overbelow circle_overlap circle_overleft circle_overright circle_recv circle_right
	  circle_same circle_send circle_sub_pt clock_timestamp close_lb close_ls close_lseg
	  close_pb close_pl close_ps close_sb close_sl col_description concat
	  concat_ws contjoinsel contsel convert_from convert_to corr cos
	  cot covar_pop covar_samp crypt cstring_in cstring_out cstring_recv
	  cstring_send cume_dist current_database current_query current_schema current_schemas current_setting
	  current_user currtid currtid2 currval date date_cmp date_cmp_timestamp date_cmp_timestamptz date_eq
	  date_eq_timestamp date_eq_timestamptz date_ge date_ge_timestamp date_ge_timestamptz date_gt date_gt_timestamp
	  date_gt_timestamptz date_in date_larger date_le date_le_timestamp date_le_timestamptz date_lt
	  date_lt_timestamp date_lt_timestamptz date_mi date_mi_interval date_mii date_ne date_ne_timestamp
	  date_ne_timestamptz date_out date_pl_interval date_pli date_recv date_send date_smaller
	  date_sortsupport daterange daterange_canonical daterange_subdiff datetime_pl datetimetz_pl
	  dblink_connect_u dblink_connect dblink_disconnect dblink_exec dblink_open dblink_fetch dblink_close
	  dblink_get_connections dblink_error_message dblink_send_query dblink_is_busy dblink_get_notify
	  dblink_get_result dblink_cancel_query dblink_get_pkey dblink_build_sql_insert dblink_build_sql_delete
	  dblink_build_sql_update dblink dcbrt dearmor decrypt decrypt_iv degrees dense_rank dexp diagonal
	  decimal diameter digest dispell_init dispell_lexize dist_cpoly dist_lb dist_pb
	  dist_pc dist_pl dist_ppath dist_ps dist_sb dist_sl div
	  dlog1 dlog10 domain_in domain_recv dpow dround dsimple_init
	  dsimple_lexize dsnowball_init dsnowball_lexize dsqrt dsynonym_init dsynonym_lexize dtrunc
	  elem_contained_by_range encrypt encrypt_iv enum_cmp enum_eq enum_first enum_ge
	  enum_gt enum_in enum_larger enum_last enum_le enum_lt enum_ne
	  enum_out enum_range enum_recv enum_send enum_smaller eqjoinsel eqsel
	  euc_cn_to_mic euc_cn_to_utf8 euc_jis_2004_to_shift_jis_2004 euc_jis_2004_to_utf8
	  euc_jp_to_mic euc_jp_to_sjis euc_jp_to_utf8
	  euc_kr_to_mic euc_kr_to_utf8 euc_tw_to_big5 euc_tw_to_mic euc_tw_to_utf8 every exp
	  factorial family fdw_handler_in fdw_handler_out first_value float4 float48div
	  float48eq float48ge float48gt float48le float48lt float48mi float48mul
	  float48ne float48pl float4_accum float4abs float4div float4eq float4ge
	  float4gt float4in float4larger float4le float4lt float4mi float4mul
	  float4ne float4out float4pl float4recv float4send float4smaller float4um
	  float4up float8 float84div float84eq float84ge float84gt float84le
	  float84lt float84mi float84mul float84ne float84pl float8_accum float8_avg
	  float8_combine float8_regr_combine float8_corr float8_covar_pop float8_covar_samp
	  float8_regr_accum float8_regr_avgx float8_regr_avgy float8_regr_intercept
	  float8_regr_r2 float8_regr_slope float8_regr_sxx float8_regr_sxy float8_regr_syy
	  float8_stddev_pop float8_stddev_samp
	  float8_var_pop float8_var_samp float8abs float8div float8eq float8ge float8gt
	  float8in float8larger float8le float8lt float8mi float8mul float8ne
	  float8out float8pl float8recv float8send float8smaller float8um float8up
	  floor flt4_mul_cash flt8_mul_cash fmgr_c_validator fmgr_internal_validator fmgr_sql_validator format
	  format_type gb18030_to_utf8 gbk_to_utf8 gen_random_bytes gen_salt generate_series generate_subscripts
	  geometry get_current_ts_config getdatabaseencoding getpgusername gin_cmp_prefix gin_cmp_tslexeme
	  gin_extract_tsquery gin_extract_tsvector gin_tsquery_consistent ginarrayconsistent ginarrayextract
	  ginbeginscan ginbuild ginbuildempty ginbulkdelete gincostestimate ginendscan gingetbitmap gininsert
	  ginmarkpos ginoptions ginqueryarrayextract ginrescan ginrestrpos ginvacuumcleanup gist_box_compress
	  gist_box_consistent gist_box_decompress gist_box_penalty gist_box_picksplit gist_box_same gist_box_union
	  gist_circle_compress gist_circle_consistent gist_point_compress gist_point_consistent gist_point_distance
	  gist_poly_compress gist_poly_consistent gistbeginscan gistbuild gistbuildempty gistbulkdelete
	  gistcostestimate gistendscan gistgetbitmap gistgettuple gistinsert gistmarkpos gistoptions gistrescan
	  gistrestrpos gistvacuumcleanup group_concat gtsquery_compress gtsquery_consistent gtsquery_decompress gtsquery_penalty
	  gtsquery_picksplit gtsquery_same gtsquery_union gtsvector_compress gtsvector_consistent gtsvector_decompress
	  gtsvector_penalty gtsvector_picksplit gtsvector_same gtsvector_union gtsvectorin gtsvectorout
	  has_any_column_privilege has_column_privilege has_database_privilege has_foreign_data_wrapper_privilege
	  has_function_privilege has_language_privilege has_schema_privilege has_sequence_privilege has_server_privilege
	  has_table_privilege has_tablespace_privilege has_type_privilege hash_aclitem hash_array hash_numeric hash_range
	  hashbeginscan hashbpchar hashbuild hashbuildempty hashbulkdelete hashchar hashcostestimate hash_aclitem_extended
	  hashendscan hashenum hashfloat4 hashfloat8 hashgetbitmap hashgettuple hashinet hashinsert hashint2
	  hashint2extended hashint2vector hashint4 hashint4extended hashint8 hashint8extended hashmacaddr
	  hashfloat4extended hashfloat8extended hashcharextended hashoidextended hashnameextended hashmarkpos
	  hashoidvectorextended hashmacaddrextended hashinetextended hashname hashoid hashoidvector hashoptions
	  hash_numeric_extended hashmacaddr8extended hash_array_extended hashrescan hashrestrpos hashtext
	  hashbpcharextended time_hash_extended timetz_hash_extended interval_hash_extended timestamp_hash_extended
	  uuid_hash_extended pg_lsn_hash_extended hashenumextended jsonb_hash_extended hash_range_extended
	  hashtextextended hashvacuumcleanup hashvarlena height hmac host hostmask iclikejoinsel
	  iclikesel icnlikejoinsel icnlikesel icregexeqjoinsel icregexeqsel icregexnejoinsel icregexnesel
	  inet_client_addr inet_client_port inet_in inet_out inet_recv inet_send inet_server_addr
	  inet_server_port inetand inetmi inetmi_int8 inetnot inetor inetpl
	  int int2 int24div int24eq int24ge int24gt int24le int24lt integer
	  int24mi int24mul int24ne int24pl int28div int28eq int28ge
	  int28gt int28le int28lt int28mi int28mul int28ne int28pl
	  int2_accum int2_avg_accum int2_mul_cash int2_sum int2abs int2and int2div
	  int2eq int2ge int2gt int2in int2larger int2le int2lt
	  int2mi int2mod int2mul int2ne int2not int2or int2out
	  int2pl int2recv int2send int2shl int2shr int2smaller int2um
	  int2up int2vectoreq int2vectorin int2vectorout int2vectorrecv int2vectorsend int2xor
	  int4 int42div int42eq int42ge int42gt int42le int42lt
	  int42mi int42mul int42ne int42pl int48div int48eq int48ge
	  int48gt int48le int48lt int48mi int48mul int48ne int48pl
	  int4_accum int4_avg_accum int4_mul_cash int4_sum int4abs int4and int4div
	  int4eq int4ge int4gt int4in int4inc int4larger int4le
	  int4lt int4mi int4mod int4mul int4ne int4not int4or
	  int4out int4pl int4range int4range_canonical int4range_subdiff int4recv int4send
	  int4shl int4shr int4smaller int4um int4up int4xor int8
	  int82div int82eq int82ge int82gt int82le int82lt int82mi
	  int82mul int82ne int82pl int84div int84eq int84ge int84gt
	  int84le int84lt int84mi int84mul int84ne int84pl int8_accum
	  int8_avg int8_avg_accum int8_sum int8abs int8and int8div int8eq
	  int8ge int8gt int8in int8inc int8inc_any int8inc_float8_float8 int8larger
	  int8le int8lt int8mi int8mod int8mul int8ne int8not
	  int8or int8out int8pl int8pl_inet int8range int8range_canonical int8range_subdiff
	  int8recv int8send int8shl int8shr int8smaller int8um int8up
	  int8xor integer_pl_date inter_lb inter_sb inter_sl internal_in internal_out
	  interval_accum interval_avg interval_cmp interval_div interval_eq interval_ge interval_gt
	  interval_hash interval_in interval_larger interval_le interval_lt interval_mi interval_mul
	  interval_ne interval_out interval_pl interval_pl_date interval_pl_time interval_pl_timestamp interval_pl_timestamptz
	  interval_pl_timetz interval_recv interval_send interval_smaller interval_transform interval_um intervaltypmodin
	  intervaltypmodout intinterval isclosed isempty ishorizontal iso8859_1_to_utf8 iso8859_to_utf8
	  iso_to_koi8r iso_to_mic iso_to_win1251 iso_to_win866 isopen isparallel isperp
	  isvertical johab_to_utf8 json_agg jsonb_agg json_array_elements jsonb_array_elements
	  json_array_elements_text jsonb_array_elements_text json_to_tsvector jsonb_insert
	  json_array_length jsonb_array_length json_build_array json_build_object json_each jsonb_each json_each_text
	  jsonb_each_text json_extract_path jsonb_extract_path json_extract_path_text jsonb_extract_path_text json_in
	  json_object json_object_agg jsonb_object_agg json_object_keys jsonb_object_keys json_out json_populate_record
	  jsonb_populate_record json_populate_recordset jsonb_pretty jsonb_populate_recordset json_recv json_send
	  jsonb_set json_typeof jsonb_typeof json_to_record jsonb_to_record json_to_recordset jsonb_to_recordset
	  justify_interval koi8r_to_iso koi8r_to_mic koi8r_to_utf8 koi8r_to_win1251 koi8r_to_win866 koi8u_to_utf8
	  jsonb_path_query jsonb_build_object jsonb_object jsonb_build_array jsonb_path_match jsonb_path_exists
	  lag language_handler_in language_handler_out last_value lastval latin1_to_mic latin2_to_mic latin2_to_win1250
	  latin3_to_mic latin4_to_mic lead like_escape likejoinsel jsonb_path_query_first jsonb_path_query_array
	  likesel line line_distance line_eq line_horizontal line_in line_interpt
	  line_intersect line_out line_parallel line_perp line_recv line_send line_vertical
	  ln lo_close lo_creat lo_create lo_export lo_import lo_lseek lo_compat lo_from_bytea lo_get lo_import_with_oid
	  lo_open lo_tell lo_truncate lo_unlink log lo_read lower_inc lo_seek64 lo_put lo_tell64 lo_truncate64 lo_write
	  lower_inf lowrite lseg lseg_center lseg_distance lseg_eq lseg_ge
	  lseg_gt lseg_horizontal lseg_in lseg_interpt lseg_intersect lseg_le lseg_length
	  lseg_lt lseg_ne lseg_out lseg_parallel lseg_perp lseg_recv lseg_send
	  lseg_vertical macaddr_and macaddr_cmp macaddr_eq macaddr_ge macaddr_gt macaddr_in
	  macaddr_le macaddr_lt macaddr_ne macaddr_not macaddr_or macaddr_out macaddr_recv
	  macaddr_send makeaclitem make_interval make_tsrange masklen max mic_to_ascii mic_to_big5 mic_to_euc_cn
	  mic_to_euc_jp mic_to_euc_kr mic_to_euc_tw mic_to_iso mic_to_koi8r mic_to_latin1 mic_to_latin2
	  mic_to_latin3 mic_to_latin4 mic_to_sjis mic_to_win1250 mic_to_win1251 mic_to_win866 min
	  mktinterval mode mod money mul_d_interval name nameeq namege make_timestamptz make_timestamp
	  namegt nameiclike nameicnlike nameicregexeq nameicregexne namein namele make_time make_date
	  namelike namelt namene namenlike nameout namerecv nameregexeq make_interval
	  nameregexne namesend neqjoinsel neqsel netmask network network_cmp
	  network_eq network_ge network_gt network_le network_lt network_ne network_sub
	  network_subeq network_sup network_supeq nextval nlikejoinsel nlikesel notlike
	  npoints nth_value ntile numeric numeric_abs numeric_accum numeric_add
	  numeric_avg numeric_avg_accum numeric_cmp numeric_div numeric_div_trunc numeric_eq numeric_exp
	  numeric_fac numeric_ge numeric_gt numeric_in numeric_inc numeric_larger numeric_le
	  numeric_ln numeric_log numeric_lt numeric_mod numeric_mul numeric_ne numeric_out
	  numeric_power numeric_recv numeric_send numeric_smaller numeric_sqrt numeric_stddev_pop numeric_stddev_samp
	  numeric_sub numeric_transform numeric_uminus numeric_uplus numeric_var_pop numeric_var_samp numerictypmodin
	  numerictypmodout numnode numrange numrange_subdiff obj_description oid oideq
	  oidge oidgt oidin oidlarger oidle oidlt oidne
	  oidout oidrecv oidsend oidsmaller oidvectoreq oidvectorge oidvectorgt
	  oidvectorin oidvectorle oidvectorlt oidvectorne oidvectorout oidvectorrecv oidvectorsend
	  oidvectortypes on_pb on_pl on_ppath on_ps on_sb on_sl
	  opaque_in opaque_out overlaps path path_add path_add_pt path_center
	  path_contain_pt path_distance path_div_pt path_in path_inter path_length path_mul_pt
	  path_n_eq path_n_ge path_n_gt path_n_le path_n_lt path_npoints path_out parse_ident
	  path_recv path_send path_sub_pt pclose percent_rank percentile_cont percentile_disc
	  pg_advisory_lock pg_advisory_lock_shared pg_advisory_unlock pg_advisory_unlock_all pg_advisory_unlock_shared
	  pg_advisory_xact_lock pg_advisory_xact_lock_shared pg_available_extension_versions pg_available_extensions
	  pg_backend_pid pg_cancel_backend pg_char_to_encoding pg_collation_for pg_collation_is_visible pg_column_size
	  pg_conf_load_time pg_conversion_is_visible pg_create_restore_point pg_current_xlog_insert_location
	  pg_current_xlog_location pg_cursor pg_database_size pg_describe_object pg_encoding_max_length
	  pg_encoding_to_char pg_export_snapshot pg_extension_config_dump pg_extension_update_paths pg_function_is_visible
	  pg_get_constraintdef pg_get_expr pg_get_function_arguments pg_filenode_relation pg_indexam_has_property
	  pg_get_function_identity_arguments pg_get_function_result pg_get_functiondef pg_get_indexdef pg_get_keywords
	  pg_get_ruledef pg_get_serial_sequence pg_get_triggerdef pg_get_userbyid pg_get_viewdef pg_has_role
	  pg_indexes_size pg_is_in_recovery pg_is_other_temp_schema pg_is_xlog_replay_paused pg_last_xact_replay_timestamp
	  pg_last_xlog_receive_location pg_last_xlog_replay_location pg_listening_channels pg_lock_status pg_ls_dir
	  pg_my_temp_schema pg_node_tree_in pg_node_tree_out pg_node_tree_recv pg_node_tree_send pg_notify
	  pg_opclass_is_visible pg_operator_is_visible pg_opfamily_is_visible pg_options_to_table pg_index_has_property
	  pg_postmaster_start_time pg_prepared_statement pg_prepared_xact pg_read_binary_file pg_read_file
	  pg_relation_filenode pg_relation_filepath pg_relation_size pg_reload_conf pg_rotate_logfile
	  pg_sequence_parameters pg_show_all_settings pg_size_pretty pg_sleep pg_start_backup pg_index_column_has_property
	  pg_stat_clear_snapshot pg_stat_file pg_stat_get_activity pg_stat_get_analyze_count pg_stat_get_autoanalyze_count
	  pg_stat_get_autovacuum_count pg_get_object_address pg_identify_object_as_address pg_stat_get_backend_activity
	  pg_stat_get_backend_activity_start pg_stat_get_backend_client_addr pg_stat_get_backend_client_port
	  pg_stat_get_backend_dbid pg_stat_get_backend_idset pg_stat_get_backend_pid pg_stat_get_backend_start
	  pg_stat_get_backend_userid pg_stat_get_backend_waiting pg_stat_get_backend_xact_start
	  pg_stat_get_bgwriter_buf_written_checkpoints pg_stat_get_bgwriter_buf_written_clean
	  pg_stat_get_bgwriter_maxwritten_clean pg_stat_get_bgwriter_requested_checkpoints
	  pg_stat_get_bgwriter_stat_reset_time pg_stat_get_bgwriter_timed_checkpoints pg_stat_get_blocks_fetched
	  pg_stat_get_blocks_hit pg_stat_get_buf_alloc pg_stat_get_buf_fsync_backend pg_stat_get_buf_written_backend
	  pg_stat_get_checkpoint_sync_time pg_stat_get_checkpoint_write_time pg_stat_get_db_blk_read_time
	  pg_stat_get_db_blk_write_time pg_stat_get_db_blocks_fetched pg_stat_get_db_blocks_hit
	  pg_stat_get_db_conflict_all pg_stat_get_db_conflict_bufferpin pg_stat_get_db_conflict_lock
	  pg_stat_get_db_conflict_snapshot pg_stat_get_db_conflict_startup_deadlock pg_stat_get_db_conflict_tablespace
	  pg_stat_get_db_deadlocks pg_stat_get_db_numbackends pg_stat_get_db_stat_reset_time pg_stat_get_db_temp_bytes
	  pg_stat_get_db_temp_files pg_stat_get_db_tuples_deleted pg_stat_get_db_tuples_fetched
	  pg_stat_get_db_tuples_inserted pg_stat_get_db_tuples_returned pg_stat_get_db_tuples_updated
	  pg_stat_get_db_xact_commit pg_stat_get_db_xact_rollback pg_stat_get_dead_tuples pg_stat_get_function_calls
	  pg_stat_get_function_self_time pg_stat_get_function_total_time pg_stat_get_last_analyze_time
	  pg_stat_get_last_autoanalyze_time pg_stat_get_last_autovacuum_time pg_stat_get_last_vacuum_time
	  pg_stat_get_live_tuples pg_stat_get_numscans pg_stat_get_tuples_deleted pg_stat_get_tuples_fetched
	  pg_stat_get_tuples_hot_updated pg_stat_get_tuples_inserted pg_stat_get_tuples_returned
	  pg_stat_get_tuples_updated pg_stat_get_vacuum_count pg_stat_get_wal_senders pg_stat_get_xact_blocks_fetched
	  pg_stat_get_xact_blocks_hit pg_stat_get_xact_function_calls pg_stat_get_xact_function_self_time
	  pg_stat_get_xact_function_total_time pg_stat_get_xact_numscans pg_stat_get_xact_tuples_deleted
	  pg_stat_get_xact_tuples_fetched pg_stat_get_xact_tuples_hot_updated pg_stat_get_xact_tuples_inserted
	  pg_stat_get_xact_tuples_returned pg_stat_get_xact_tuples_updated pg_stat_reset pg_stat_reset_shared
	  pg_stat_reset_single_function_counters pg_stat_reset_single_table_counters pg_stop_backup pg_switch_xlog
	  pg_table_is_visible pg_table_size pg_tablespace_databases pg_tablespace_location pg_tablespace_size
	  pg_terminate_backend pg_timezone_abbrevs pg_timezone_names pg_total_relation_size pg_trigger_depth
	  pg_try_advisory_lock pg_try_advisory_lock_shared pg_try_advisory_xact_lock pg_try_advisory_xact_lock_shared
	  pg_ts_config_is_visible pg_ts_dict_is_visible pg_ts_parser_is_visible pg_ts_template_is_visible
	  pg_type_is_visible pg_typeof pg_xact_commit_timestamp pg_last_committed_xact pg_xlog_location_diff
	  pg_xlog_replay_pause pg_xlog_replay_resume pg_xlogfile_name pg_xlogfile_name_offset pgp_key_id pgp_pub_decrypt
	  pgp_pub_decrypt_bytea pgp_pub_encrypt pgp_pub_encrypt_bytea pgp_sym_decrypt pgp_sym_decrypt_bytea
	  pgp_sym_encrypt pgp_sym_encrypt_bytea pi plainto_tsquery plpgsql_call_handler plpgsql_inline_handler
	  plpgsql_validator point point_above point_add point_below point_distance point_div point_eq
	  point_horiz point_in point_left point_mul point_ne point_out point_recv
	  point_right point_send point_sub point_vert poly_above poly_below poly_center
	  poly_contain poly_contain_pt poly_contained poly_distance poly_in poly_left poly_npoints
	  poly_out poly_overabove poly_overbelow poly_overlap poly_overleft poly_overright poly_recv
	  poly_right poly_same poly_send polygon popen positionjoinsel positionsel
	  postgresql_fdw_validator pow power prsd_end prsd_headline prsd_lextype prsd_nexttoken
	  prsd_start pt_contained_circle pt_contained_poly querytree
	  quote_nullable radians radius random range_adjacent range_after range_before
	  range_cmp range_contained_by range_contains range_contains_elem range_eq range_ge range_gist_compress
	  range_gist_consistent range_gist_decompress range_gist_penalty range_gist_picksplit range_gist_same
	  range_gist_union range_gt range_merge
	  range_in range_intersect range_le range_lt range_minus range_ne range_out
	  range_overlaps range_overleft range_overright range_recv range_send range_typanalyze range_union
	  rank record_eq record_ge record_gt record_in record_le record_lt regexp_match
	  record_ne record_out record_recv record_send regclass regclassin regclassout
	  regclassrecv regclasssend regconfigin regconfigout regconfigrecv regconfigsend regdictionaryin
	  regnamespace regoper regoperator regproc regprocedure regrole regtype regdictionaryout
	  regdictionaryrecv regdictionarysend regexeqjoinsel regexeqsel regexnejoinsel regexnesel regexp_matches
	  regexp_replace regexp_split_to_array regexp_split_to_table regoperatorin regoperatorout regoperatorrecv
	  regoperatorsend regoperin regoperout regoperrecv regopersend regprocedurein regprocedureout
	  regprocedurerecv regproceduresend regprocin regprocout regprocrecv regprocsend regr_avgx
	  regr_avgy regr_count regr_intercept regr_r2 regr_slope regr_sxx regr_sxy
	  regr_syy regtypein regtypeout regtyperecv regtypesend reltime reltimeeq
	  reltimege reltimegt reltimein reltimele reltimelt reltimene reltimeout
	  reltimerecv reltimesend reverse round row_number row_to_json
	  scalargtjoinsel scalargtsel scalarltjoinsel scalarltsel
	  session_user set_config set_masklen setseed setval setweight shell_in
	  shell_out shift_jis_2004_to_euc_jis_2004 shift_jis_2004_to_utf8 shobj_description sign similar_escape sin
	  sjis_to_euc_jp sjis_to_mic sjis_to_utf8 slope smgreq smgrin smgrne
	  smgrout spg_kd_choose spg_kd_config spg_kd_inner_consistent spg_kd_picksplit spg_quad_choose spg_quad_config
	  spg_quad_inner_consistent spg_quad_leaf_consistent spg_quad_picksplit spg_text_choose spg_text_config spg_text_inner_consistent spg_text_leaf_consistent
	  spg_text_picksplit spgbeginscan spgbuild spgbuildempty spgbulkdelete spgcanreturn spgcostestimate
	  spgendscan spggetbitmap spggettuple spginsert spgmarkpos spgoptions spgrescan
	  spgrestrpos spgvacuumcleanup sqrt statement_timestamp stddev stddev_pop stddev_samp
	  string_agg string_agg_finalfn string_agg_transfn string_to_array strip sum
	  tan text text_ge text_gt text_larger
	  text_le text_lt text_pattern_ge text_pattern_gt text_pattern_le text_pattern_lt text_smaller
	  textanycat textcat texteq texticlike texticnlike texticregexeq texticregexne
	  textin textlen textlike textne textnlike textout textrecv
	  textregexeq textregexne textsend thesaurus_init thesaurus_lexize tideq tidge
	  tidgt tidin tidlarger tidle tidlt tidne tidout
	  tidrecv tidsend tidsmaller time time_cmp time_eq time_ge
	  time_gt time_hash time_in time_larger time_le time_lt time_mi_interval
	  time_mi_time time_ne time_out time_pl_interval time_recv time_send time_smaller
	  time_transform timedate_pl timemi timenow timepl timestamp timestamp_cmp
	  timestamp_cmp_date timestamp_cmp_timestamptz timestamp_eq timestamp_eq_date timestamp_eq_timestamptz timestamp_ge timestamp_ge_date
	  timestamp_ge_timestamptz timestamp_gt timestamp_gt_date timestamp_gt_timestamptz timestamp_hash timestamp_in timestamp_larger
	  timestamp_le timestamp_le_date timestamp_le_timestamptz timestamp_lt timestamp_lt_date timestamp_lt_timestamptz timestamp_mi
	  timestamp_mi_interval timestamp_ne timestamp_ne_date timestamp_ne_timestamptz timestamp_out timestamp_pl_interval timestamp_recv
	  timestamp_send timestamp_smaller timestamp_sortsupport timestamp_transform timestamptypmodin timestamptypmodout timestamptz
	  timestamptz_cmp timestamptz_cmp_date timestamptz_cmp_timestamp timestamptz_eq timestamptz_eq_date timestamptz_eq_timestamp timestamptz_ge
	  timestamptz_ge_date timestamptz_ge_timestamp timestamptz_gt timestamptz_gt_date timestamptz_gt_timestamp timestamptz_in timestamptz_larger
	  timestamptz_le timestamptz_le_date timestamptz_le_timestamp timestamptz_lt timestamptz_lt_date timestamptz_lt_timestamp timestamptz_mi
	  timestamptz_mi_interval timestamptz_ne timestamptz_ne_date timestamptz_ne_timestamp timestamptz_out timestamptz_pl_interval timestamptz_recv
	  timestamptz_send timestamptz_smaller timestamptztypmodin timestamptztypmodout timetypmodin timetypmodout timetz
	  timetz_cmp timetz_eq timetz_ge timetz_gt timetz_hash timetz_in timetz_larger
	  timetz_le timetz_lt timetz_mi_interval timetz_ne timetz_out timetz_pl_interval timetz_recv
	  timetz_send timetz_smaller timetzdate_pl timetztypmodin timetztypmodout timezone tinterval
	  tintervalct tintervalend tintervaleq tintervalge tintervalgt tintervalin tintervalle
	  tintervalleneq tintervallenge tintervallengt tintervallenle tintervallenlt tintervallenne tintervallt
	  tintervalne tintervalout tintervalov tintervalrecv tintervalrel tintervalsame tintervalsend
	  tintervalstart to_json to_tsquery to_tsvector to_regclass to_regnamespace to_regoper to_regoperator
	  to_regproc to_regprocedure to_regrole to_regtype transaction_timestamp trigger_out trunc ts_debug
	  ts_headline ts_lexize ts_match_qv ts_match_tq ts_match_tt ts_match_vq ts_parse ts_delete ts_filter
	  ts_rank ts_rank_cd ts_rewrite ts_stat ts_token_type ts_typanalyze tsmatchjoinsel tsquery_phrase
	  tsmatchsel tsq_mcontained tsq_mcontains tsquery_and tsquery_cmp tsquery_eq tsquery_ge
	  tsquery_gt tsquery_le tsquery_lt tsquery_ne tsquery_not tsquery_or tsqueryin websearch_to_tsquery
	  tsqueryout tsqueryrecv tsquerysend tsrange tsrange_subdiff tstzrange tstzrange_subdiff phraseto_tsquery
	  tsvector_cmp tsvector_concat tsvector_eq tsvector_ge tsvector_gt tsvector_le tsvector_lt
	  tsvector_ne tsvectorin tsvectorout tsvectorrecv tsvectorsend txid_current txid_current_snapshot
	  txid_snapshot_in txid_snapshot_out txid_snapshot_recv txid_snapshot_send txid_snapshot_xip
	  txid_snapshot_xmax txid_snapshot_xmin
	  txid_visible_in_snapshot uhc_to_utf8 unknownin unknownout unknownrecv unknownsend unnest
	  upper_inc upper_inf utf8_to_ascii utf8_to_big5 utf8_to_euc_cn utf8_to_euc_jis_2004 utf8_to_euc_jp
	  utf8_to_euc_kr utf8_to_euc_tw utf8_to_gb18030 utf8_to_gbk utf8_to_iso8859 utf8_to_iso8859_1 utf8_to_johab
	  utf8_to_koi8r utf8_to_koi8u utf8_to_shift_jis_2004 utf8_to_sjis utf8_to_uhc utf8_to_win uuid_cmp
	  uuid_eq uuid_ge uuid_gt uuid_hash uuid_in uuid_le uuid_lt
	  uuid_ne uuid_out uuid_recv uuid_send var_pop var_samp varbit
	  varbit_in varbit_out varbit_recv varbit_send varbit_transform varbitcmp varbiteq
	  varbitge varbitgt varbitle varbitlt varbitne varbittypmodin varbittypmodout
	  varchar varying varchar_transform varcharin varcharout varcharrecv varcharsend varchartypmodin
	  varchartypmodout variance version void_in void_out void_recv void_send
	  width width_bucket win1250_to_latin2 win1250_to_mic win1251_to_iso win1251_to_koi8r win1251_to_mic
	  win1251_to_win866 win866_to_iso win866_to_koi8r win866_to_mic win866_to_win1251 win_to_utf8 xideq
	  xideqint4 xidin xidout xidrecv xidsend xml xml_in xmlcomment xpath xpath_exists table_to_xmlschema
	  query_to_xmlschema cursor_to_xmlschema table_to_xml_and_xmlschema query_to_xml_and_xmlschema
	  schema_to_xml schema_to_xmlschema schema_to_xml_and_xmlschema database_to_xml database_to_xmlschema xmlroot
	  database_to_xml_and_xmlschema table_to_xml query_to_xmlcursor_to_xml xmlcomment xmlconcat xmlelement xmlforest
	  xml_is_well_formed_content xml_is_well_formed_document xml_is_well_formed xml_out xml_recv xml_send xmlagg
	  xmlpi query_to_xml cursor_to_xml xmlserialize xmltable
	);

	my @copy_keywords = ( 'STDIN', 'STDOUT' );

	my %symbols = (
		'='  => '=',
		'<'  => '&lt;',
		'>'  => '&gt;',
		'|'  => '|',
		','  => ',',
		'.'  => '.',
		'+'  => '+',
		'-'  => '-',
		'*'  => '*',
		'/'  => '/',
		'!=' => '!=',
		'%'  => '%',
		'<=' => '&lt;=',
		'>=' => '&gt;=',
		'<>' => '&lt;&gt;'
	);

	my @brackets = ( '(', ')' );

# All setting and modification of dicts is done, can set them now to $self->{'dict'}->{...}
	$self->{'dict'}->{'pg_keywords'}       = \@pg_keywords;
	$self->{'dict'}->{'pg_types'}          = \@pg_types;
	$self->{'dict'}->{'sql_keywords'}      = \@sql_keywords;
	$self->{'dict'}->{'redshift_keywords'} = \@redshift_keywords;
	$self->{'dict'}->{'pg_functions'}      = ();
	map { $self->{'dict'}->{'pg_functions'}{$_} = ''; } @pg_functions;
	$self->{'dict'}->{'copy_keywords'} = \@copy_keywords;
	$self->{'dict'}->{'symbols'}       = \%symbols;
	$self->{'dict'}->{'brackets'}      = \@brackets;

	return;
}

=head2 _remove_dynamic_code

Internal function used to hide dynamic code in plpgsql to the parser.
The original values are restored with function _restore_dynamic_code().

=cut

sub _remove_dynamic_code {
	my ( $self, $str, $code_sep ) = @_;

	my @dynsep = ();
	push( @dynsep, $code_sep ) if ( $code_sep && $code_sep ne "'" );

	# Try to auto detect the string separator if none are provided.
	# Note that default single quote separtor is natively supported.
	if ( $#dynsep == -1 ) {

		# if a dollar sign is found after EXECUTE then the following string
		# until an other dollar is found will be understand as a text delimiter
		@dynsep = $$str =~ /EXECUTE\s+(\$[^\$\s]*\$)/igs;
	}

	foreach my $sep (@dynsep) {
		while ( $$str =~ s/(\Q$sep\E.*?\Q$sep\E)/TEXTVALUE$self->{idx_code}E/s )
		{
			$self->{dynamic_code}{ $self->{idx_code} } = $1;
			$self->{idx_code}++;
		}
	}

	# Replace any COMMENT constant between single quote
	while ( $$str =~ s/(IS\s+)('(?:.*?)')(\s*;)/$1TEXTVALUE$self->{idx_code}E$3/s ) {
		$self->{dynamic_code}{ $self->{idx_code} } = $2;
		$self->{idx_code}++;
	}

	# keep untouched parts between double single quotes
	while ( $$str =~
		s/(PGFESCQ1(?:[^\r\n\|;]*?)PGFESCQ1)/TEXTVALUE$self->{idx_code}E/s )
	{
		$self->{dynamic_code}{ $self->{idx_code} } = $1;
		$self->{idx_code}++;
	}
}

=head2 _restore_dynamic_code

Internal function used to restore plpgsql dynamic code in plpgsql
that was removed by the _remove_dynamic_code() method.

=cut

sub _restore_dynamic_code {
	my ( $self, $str ) = @_;

	# A hidden code can itself contain the placeholder of a text hidden before
	1 while ( $$str =~ s/TEXTVALUE(\d+)E/delete $self->{dynamic_code}{$1}/gse );
}

=head2 _quote_operator

Internal function used to quote operator with multiple character
to be tokenized as a single word.
The original values are restored with function _restore_operator().

=cut

sub _quote_operator {
	my ( $self, $str ) = @_;

	my @lines = split( /[\n]/, $$str );
	for ( my $i = 0 ; $i <= $#lines ; $i++ ) {
		# Do not change the text of a comment
		next if ( $lines[$i] =~ /^\s*--/ );
		if ( $lines[$i] =~
s/^((?:(?!--).)*?(?:CREATE|DROP|ALTER)\s+OPERATOR\s+(?:IF\s+EXISTS)?)\s*((?:[a-z0-9_\$]+\.)?[\+\-\*\/<>=\~\!\@\#\%\^\&\|\`\?]+)\s*/$1 "$2" /i
		  )
		{
			push( @{ $self->{operator} }, $2 )
			  if ( !grep( /^\Q$2\E$/, @{ $self->{operator} } ) );
		}
	}
	$$str = join( "\n", @lines );

	my $idx = 0;
	while ( $$str =~ s/(NEGATOR|COMMUTATOR)\s*=\s*([^,\)\s]+)/\U$1\E$idx/is ) {
		$self->{ uc($1) }{$idx} = "$1 = $2";
		$idx++;
	}
}

=head2 _restore_operator

Internal function used to restore operator that was removed
by the _quote_operator() method.

=cut

sub _restore_operator {
	my ( $self, $str ) = @_;

	# Only the operators quoted by _quote_operator(), after the OPERATOR
	# keyword: a quoted operator elsewhere, like in a comment, is kept
	foreach my $op ( @{ $self->{operator} } ) {
		$$str =~ s/(\bOPERATOR\s+(?:IF\s+EXISTS\s+)?)"\Q$op\E"/$1$op/gis;
	}
	if ( exists $self->{COMMUTATOR} ) {
		$$str =~ s/COMMUTATOR(\d+)/$self->{COMMUTATOR}{$1}/igs;
	}
	if ( exists $self->{NEGATOR} ) {
		$$str =~ s/NEGATOR(\d+)/$self->{NEGATOR}{$1}/igs;
	}
}

=head2 _quote_comment_stmt

Internal function used to replace constant in a COMMENT statement
to be tokenized as a single word.
The original values are restored with function _restore_comment_stmt().

=cut

sub _quote_comment_stmt {
	my ( $self, $str ) = @_;

	my $idx = 0;
	while ( $$str =~
		s/(COMMENT\s+ON\s+(?:.*?)\s+IS)\s+(\$[^;]+?\$)\s*;/$1 PGF_CMTSTR$idx;/is
	  )
	{
		$self->{comment_str}{$idx} = $2;
		$idx++;
	}
}

=head2 _restore_comment_stmt

Internal function used to restore comment string that was removed
by the _quote_comment_stmt() method.

=cut

sub _restore_comment_stmt {
	my ( $self, $str ) = @_;

	if ( exists $self->{comment_str} ) {
		$$str =~ s/PGF_CMTSTR(\d+)/$self->{comment_str}{$1}/igs;
	}
}

=head2 _remove_comments

Internal function used to remove comments in SQL code
to simplify the work of the wrap_lines. Comments must be
restored with the _restore_comments() method.

=cut

sub _remove_comments {
	my $self = shift;

	my $idx = 0;

	# C style comments
	while ( $self->{'content'} =~ s/(\/\*(.*?)\*\/)/PGF_COMMENT${idx}A/s ) {
		$self->{'comments'}{"PGF_COMMENT${idx}A"} = $1;
		$idx++;
	}
	my @lines = split( /\n/, $self->{'content'} );
	for ( my $j = 0 ; $j <= $#lines ; $j++ ) {
		$lines[$j] //= '';

		# Extract multiline comments as a single placeholder
		my $old_j = $j;
		my $cmt   = '';
		while ( $j <= $#lines && $lines[$j] =~ /^(\s*\-\-.*)$/ ) {
			$cmt .= "$1\n";
			$j++;
		}
		if ( $j > $old_j ) {
			chomp($cmt);
			$lines[$old_j] =~ s/^(\s*\-\-.*)$/PGF_COMMENT${idx}A/;
			$self->{'comments'}{"PGF_COMMENT${idx}A"} = $cmt;
			$idx++;

			# Remove the other lines of the comment, delete() would leave
			# undefined entries that are written as empty lines by join().
			splice( @lines, $old_j + 1, $j - $old_j - 1 );
			$j = $old_j;
		}
		if ( $lines[$j] =~ s/(\s*\-\-.*)$/PGF_COMMENT${idx}A/ ) {
			$self->{'comments'}{"PGF_COMMENT${idx}A"} = $1;
			$idx++;
		}

		# Mysql supports differents kinds of comment's starter
		if ( $lines[$j] =~ s/(\s*COMMENT\s+'.*)$/PGF_COMMENT${idx}A/ ) {
			$self->{'comments'}{"PGF_COMMENT${idx}A"} = $1;

			# Normalize start of comment
			$self->{'comments'}{"PGF_COMMENT${idx}A"} =~
			  s/^(\s*)COMMENT/$1\-\- /;
			$idx++;
		}

		# A line starting with # is not wrapped but kept as is: it can be a
		# Mysql comment as well as the PostgreSQL # operator (a # b, # path)
		# that must not be changed into a comment.
		elsif ( $lines[$j] =~ s/^(\s*\# .*)$/PGF_COMMENT${idx}A/ ) {
			$self->{'comments'}{"PGF_COMMENT${idx}A"} = $1;
			$idx++;
		}
	}
	$self->{'content'} = join( "\n", @lines );

	# Remove extra newline after comment, they are kept with keep_newline
	if ( !$self->{'keep_newline'} ) {
		while ( $self->{'content'} =~ s/(PGF_COMMENT\d+A[\n])[\n]+/$1/s ) { };
	}

	# Replace subsequent comment by a single one
	while ( $self->{'content'} =~
		s/(PGF_COMMENT\d+A\s*PGF_COMMENT\d+A)/PGF_COMMENT${idx}A/s )
	{
		$self->{'comments'}{"PGF_COMMENT${idx}A"} = $1;
		$idx++;
	}
}

=head2 _restore_comments

Internal function used to restore comments in SQL code
that was removed by the _remove_comments() method.

=cut

sub _restore_comments {
	my ( $self, $wrap_comment ) = @_;

	if ( $self->{'wrap_limit'} && $wrap_comment ) {
		foreach my $k ( keys %{ $self->{'comments'} } ) {
			if ( $self->{'comments'}{$k} =~ /^(\s*)--[\r\n]/s ) {
				next;
			}
			elsif ( $self->{'comments'}{$k} =~ /^(\s*)--/ ) {
				my $indent = $1 || '';
				if (
					length( $self->{'comments'}{$k} ) > $self->{'wrap_limit'} +
					( $self->{'wrap_limit'} * 10 / 100 ) )
				{
					my @data = split( /\n/, $self->{'comments'}{$k} );
					map { s/^\s*--//; } @data;
					$self->{'comments'}{$k} = join( "\n", @data );
					# Text::Wrap aborts when the width is not greater
					# than the indentation of the continuation lines
					local $Text::Wrap::columns =
					  ( $self->{'wrap_limit'} > 3 ) ? $self->{'wrap_limit'} : 3;
					my $t = wrap( '', ' ', $self->{'comments'}{$k} );
					@data = split( /\n/, $t );
					map { s/^/$indent--/; } @data;
					$self->{'comments'}{$k} = join( "\n", @data );
				}
				else {
					$self->{'comments'}{$k} =~ s/^\s*--//s;
					$self->{'comments'}{$k} =
					  $indent . "--$self->{'comments'}{$k}";
				}

				# remove extra spaces after comment characters
				$self->{'comments'}{$k} =~ s/--[ ]+/-- /gs;
			}
		}
	}

	while (
		$self->{'content'} =~ s/(PGF_COMMENT\d+A)/$self->{'comments'}{$1}/s )
	{
		delete $self->{'comments'}{$1};
	}
}

=head2 wrap_lines

Internal function used to wrap line at a certain length.

=cut

sub wrap_lines {
	my ( $self, $wrap_comment ) = @_;

	return if ( !$self->{'wrap_limit'} || !$self->{'content'} );

	# Hide the characters that start a comment inside the strings and the quoted
	# identifiers, their text would be wrapped like a comment.
	$self->{'content'} =~
s/(--[^\n]*|\/\*.*?\*\/)|(\b[eE]'(?:[^'\\]|\\.|'')*'|'(?:[^']|'')*'|"(?:[^"]|"")*")/defined $1 ? $1 : _hide_comment_start($2)/gse;

	$self->_remove_comments();

	# Text::Wrap breaks the lines at whitespace: hide the whitespace inside
	# the strings and the quoted identifiers that are not stored as
	# placeholders, a line break there would change their value.
	$self->{'content'} =~ s/('(?:[^']|'')*'|"(?:[^"]|"")*")/_hide_blank($1)/ge;

	my @lines = split( /\n/, $self->{'content'} );
	$self->{'content'} = '';

	foreach my $l (@lines) {

		# Remove and store the indentation of the line
		my $indent = '';
		if ( $l =~ s/^(\s+)// ) {
			$indent = $1;
		}
		# A psql meta-command ends at the end of the line, it can not be wrapped
		if (
			length($l) >
			$self->{'wrap_limit'} + ( $self->{'wrap_limit'} * 10 / 100 )
			and $l !~ /^\\/ )
		{
			# The width must be greater than the indentation of the
			# continuation lines, otherwise Text::Wrap raises a warning that
			# aborts pg_format.
			my $lead = " " x $self->{'spaces'} . $indent;
			my $min  = length( Text::Tabs::expand($lead) ) + 2;
			local $Text::Wrap::columns =
			  ( $self->{'wrap_limit'} > $min ) ? $self->{'wrap_limit'} : $min;

			# Never break a word longer than the line: the constants, the
			# aliases and the quoted identifiers are stored as placeholders
			# at this point (AAKEYWCONST1AA, PGFALIAS1...) that must stay
			# whole to be restored, and breaking an identifier or a number
			# would change the statement.
			local $Text::Wrap::huge = 'overflow';
			my $t = wrap( $indent, " " x $self->{'spaces'} . $indent, $l );
			$self->{'content'} .= "$t\n";
		}
		else {
			$self->{'content'} .= $indent . "$l\n";
		}
	}
	$self->{'content'} =~ tr/\x01\x02/ \t/;

	$self->_restore_comments( $wrap_comment || $self->{'wrap_comment'} )
	  if ( $self->{'content'} );
	$self->{'content'} =~ tr/\x03\x04\x05/\-\/#/;

	return;
}

sub _hide_blank {
	my $str = shift;
	$str =~ tr/ \t/\x01\x02/;
	return $str;
}

# Used by wrap_lines() to hide the start of a comment in a string
sub _hide_comment_start {
	my $str = shift;

	$str =~ tr/\-\/#/\x03\x04\x05/;

	return $str;
}

sub _dump_var {
	my $self = shift;
	foreach my $v ( sort keys %{$self} ) {
		next if ( $v !~ /^_/ );
		if ( $self->{$v} =~ /ARRAY/ ) {
			print STDERR "$v => (", join( ',', @{ $self->{$v} } ), ")\n";
		}
		else {
			print STDERR "$v => $self->{$v}\n";
		}
	}
}

=head1 AUTHOR

pgFormatter is an original work from Gilles Darold

=head1 BUGS

Please report any bugs or feature requests to: https://github.com/darold/pgFormatter/issues

=head1 COPYRIGHT

Copyright 2012-2026 Gilles Darold. All rights reserved.

=head1 LICENSE

pgFormatter is free software distributed under the PostgreSQL Licence.

A modified version of the SQL::Beautify Perl Module is embedded in pgFormatter
with copyright (C) 2009 by Jonas Kramer and is published under the terms of
the Artistic License 2.0.

=cut

1;
