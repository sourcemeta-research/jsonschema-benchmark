use 5.006;
use strict;
use warnings;

eval "use re::engine::RE2";   # try to replace regex engine
use List::Util qw( min );
use JSON::MaybeXS qw( decode_json );
use Getopt::Long qw(:config no_ignore_case);
use Time::HiRes 'time';

use schema qw( check_model_init check_model_mapper check_model_free );

sub decode_json_nonref($)
{
    my ($j) = @_;
    return decode_json($j, 1);
}

# options
my $debug = 0;

GetOptions("debug|D" => \$debug);

my $errors = 0;

check_model_init();
my $checker = check_model_mapper("");

my $values = [];
my $parse_delay = 0;  # µs

for my $file (@ARGV)
{
    my $contents;

    # read raw file contents
    if ($file ne "-") {
        open my $fh, "<", $file or die "cannot open file $file: $!";
        $contents = do { local $/ = undef; <$fh> };
        close $fh;
    }
    else {
        $contents = do { local $/ = undef; <STDIN> };
    }

    my @lines = split /\n/, $contents;
    my $parse_start = time;
    push @$values, (map { decode_json_nonref $_ } @lines);
    $parse_delay += 1_000_000 * (time - $parse_start);
}

# overhead estimation
my $count = 1;
my $overhead_start = time;
for my $j (@$values) {
    $count++ if defined $j;
}
my $overhead_delay = 1_000_000 * (time - $overhead_start);  # µs

# cold run, once, check results
warn("cold run\n") if $debug;
my $cold_start = time;
for my $j (@$values) {
    $errors++ unless &$checker($j, '', undef);
}
my $cold_stop = time;
my $cold_delay = 1_000_000 * ($cold_stop - $cold_start);  # µs
if ($errors) {
    check_model_free();
    exit 1;
}

# warmup, at most 10 seconds
my $max = 1 + int(10_000_000.0 / $cold_delay);
my $n = min(1000, $max);
warn("warmup loop: $n\n") if $debug;
while ($n--)
{
    for my $j (@$values) {
        unless (&$checker($j, '', undef)) {
            check_model_free();
            exit 1;
        }
    }
}

# hot run
warn("hot run\n") if $debug;
my $start = time;
for my $j (@$values) {
    unless (&$checker($j, '', undef)) {
        check_model_free();
        exit 1;
    }
}
my $stop = time;
my $hot_delay = 1_000_000 * ($stop - $start);  # µs

# show rounded results
my $pass = @$values - $errors;
printf STDERR
    "pl validation: pass=$pass fail=$errors %.03f µs [%.03f µs]\n", $hot_delay, $overhead_delay;

my ($ns_cold, $ns_warm, $ns_parse) =
    (int($cold_delay * 1E3 + 0.5), int($hot_delay * 1E3 + 0.5), int($parse_delay * 1E3 + 0.5));
print "$ns_cold,$ns_warm,$ns_parse\n";

check_model_free();

exit 0;
