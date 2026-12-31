use strict;
use Module::CPANfile;
use Test::More;
use lib ".";
use t::Utils;

sub runtime { my $file = shift; [ sort keys %{ $file->prereq_specs->{runtime}{requires} || {} } ] }
sub phase   { my($file, $phase) = @_; [ sort keys %{ $file->prereq_specs->{$phase}{requires} || {} } ] }

{
    my $r = write_cpanfile(<<FILE);
requires 'Everywhere';
osname 'MSWin32' => sub { requires 'Win32::Console' };
osname [ 'darwin', 'freebsd' ] => sub { requires 'IO::KQueue' };
osname '!linux' => sub { requires 'Not::Linux' };
osname [ '!MSWin32', '!cygwin' ] => sub { requires 'Unixish' };
FILE
    my $file = Module::CPANfile->load;

    is_deeply runtime($file->for_osname('MSWin32')), [ qw(Everywhere Not::Linux Win32::Console) ];
    is_deeply runtime($file->for_osname('darwin')),  [ qw(Everywhere IO::KQueue Not::Linux Unixish) ];
    is_deeply runtime($file->for_osname('linux')),   [ qw(Everywhere Unixish) ];
    is_deeply runtime($file->for_osname('cygwin')),  [ qw(Everywhere Not::Linux) ];

    is_deeply runtime($file), runtime($file->for_osname($^O)), "the platform it runs on by default";
    is_deeply [ $file->osnames ], [ qw(MSWin32 cygwin darwin freebsd linux) ];
}

# on and osname nest either way, and osname goes inside a feature
{
    my $r = write_cpanfile(<<FILE);
on test => sub {
    osname 'darwin' => sub { requires 'A' };
};
osname 'darwin' => sub {
    on test => sub { requires 'B' };
};
FILE
    my $file = Module::CPANfile->load;
    is_deeply phase($file->for_osname('darwin'), 'test'), [ qw(A B) ];
    is_deeply phase($file->for_osname('linux'), 'test'), [];
}

# a feature is a feature everywhere; an osname block in it gives its requirements platforms
{
    my $r = write_cpanfile(<<FILE);
feature 'console', 'Console' => sub {
    osname 'MSWin32' => sub { requires 'Win32::Console' };
};
feature 'kqueue' => sub {
    osname 'darwin' => sub { requires 'IO::KQueue' };
};
FILE
    my $file = Module::CPANfile->load;
    for my $os (qw(MSWin32 linux)) {
        my @ids = sort map $_->identifier, $file->for_osname($os)->features;
        is_deeply \@ids, [ qw(console kqueue) ], "features on $os";
    }
    my $console = sub { $_[0]->feature('console')->prereqs->as_string_hash->{runtime}{requires} || {} };
    ok exists $console->($file->for_osname('MSWin32'))->{'Win32::Console'};
    ok !exists $console->($file->for_osname('linux'))->{'Win32::Console'};
    ok exists $file->for_osname('darwin')->prereqs_with('kqueue')->as_string_hash->{runtime}{requires}{'IO::KQueue'};
    ok !exists $file->for_osname('linux')->prereqs_with('kqueue')->as_string_hash->{runtime}{requires}{'IO::KQueue'};
}

# every requirement, with its platforms as written
{
    my $r = write_cpanfile(<<FILE);
requires 'Plack';
osname [ 'darwin', 'freebsd' ] => sub { requires 'IO::KQueue' };
on test => sub {
    osname [ '!MSWin32', '!cygwin' ] => sub { requires 'Test::Unix' };
};
osname 'darwin' => sub { requires 'Mac::Only' };
feature 'console', 'Console' => sub {
    osname 'MSWin32' => sub { requires 'Win32::Console::ANSI' };
    requires 'Term::ANSIColor';
};
FILE
    my $file = Module::CPANfile->load;
    my @list = map {
        my $o = $_->osname;
        [ $_->module, $_->phase, $_->feature, $o ? (($o->is_negated ? '!' : '') . join(',', $o->names)) : undef ]
    } $file->prereq_list;
    is_deeply \@list, [
        [ 'Plack', 'runtime', undef, undef ],
        [ 'IO::KQueue', 'runtime', undef, 'darwin,freebsd' ],
        [ 'Test::Unix', 'test', undef, '!MSWin32,cygwin' ],
        [ 'Mac::Only', 'runtime', undef, 'darwin' ],
        [ 'Win32::Console::ANSI', 'runtime', 'console', 'MSWin32' ],
        [ 'Term::ANSIColor', 'runtime', 'console', undef ],
    ], "in the order declared";
    ok( ($file->prereq_list)[2]->osname->includes('openbsd') );
    ok !($file->prereq_list)[2]->osname->includes('cygwin');
}

# to_string keeps every platform's requirements, in osname blocks
{
    my $r = write_cpanfile(<<FILE);
requires 'Everywhere';
osname [ 'freebsd', 'darwin' ] => sub {
    requires 'IO::KQueue';
    on test => sub { requires 'Test::KQueue' };
};
osname 'darwin' => sub { requires 'Mac::Only' };
feature 'win' => sub {
    osname 'MSWin32' => sub { requires 'Win32::API' };
};
FILE
    my $file = Module::CPANfile->load;
    is $file->to_string, <<CODE;
requires 'Everywhere';

osname 'darwin' => sub {
    requires 'Mac::Only';
};

osname [ 'darwin', 'freebsd' ] => sub {
    requires 'IO::KQueue';

    on test => sub {
        requires 'Test::KQueue';
    };
};

feature 'win', 'win' => sub {
    osname 'MSWin32' => sub {
        requires 'Win32::API';
    };
};
CODE

    # and reads back the same
    my $r2 = write_cpanfile($file->to_string);
    my $again = Module::CPANfile->load;
    for my $os (qw(darwin freebsd linux MSWin32)) {
        is_deeply $again->for_osname($os)->prereq_specs, $file->for_osname($os)->prereq_specs, "round trip on $os";
    }
}

# the forms the spec calls invalid
for my $code (
    "osname 'darwin', 'linux' => sub { requires 'A' };",
    "osname [ 'darwin', '!linux' ] => sub { requires 'A' };",
    "osname [] => sub { requires 'A' };",
    "osname '!' => sub { requires 'A' };",
    "osname 'darwin';",
    "osname { darwin => 1 } => sub { requires 'A' };",
    "osname 'MSWin32' => sub {\n  feature 'console' => sub { requires 'A' };\n};",
    "osname 'darwin' => sub {\n  osname '!linux' => sub { requires 'A' };\n};",
    "mirror 'https://darkpan.example.com/' => sub {\n  feature 'f' => sub { requires 'A' };\n};",
) {
    my $r = write_cpanfile("$code\n");
    eval { Module::CPANfile->load };
    like $@, qr/(?:osname|mirror).* at \S*cpanfile line \d+\./, do { (my $n = $code) =~ s{\n\s*}{ }g; $n };
}

# mirror: a block gives its requirements the mirror option; a line without one is top level only
{
    my $r = write_cpanfile(<<FILE);
mirror 'https://cpan.example.com/';
mirror 'https://darkpan.example.com/' => sub {
    requires 'My::Internal';
    requires 'My::Other', mirror => 'https://other.example.com/';
    on test => sub {
        osname 'MSWin32' => sub { requires 'My::Test::Win32' };
    };
};
requires 'Plack';
FILE
    my $file = Module::CPANfile->load;
    is_deeply $file->mirrors, [ 'https://cpan.example.com/' ];
    is $file->options_for_module('My::Internal')->{mirror}, 'https://darkpan.example.com/';
    is $file->options_for_module('My::Other')->{mirror}, 'https://other.example.com/';
    ok !%{ $file->options_for_module('Plack') };
    is $file->options_for_module('My::Test::Win32')->{mirror}, 'https://darkpan.example.com/';
}

for my $code (
    "osname 'MSWin32' => sub {\n  mirror 'https://darkpan.example.com/';\n};",
    "mirror 'https://a.example.com/' => sub {\n  mirror 'https://b.example.com/';\n};",
    "on test => sub {\n  mirror 'https://darkpan.example.com/' => sub { requires 'A' };\n};",
    "mirror 'https://a.example.com/' => sub {\n  mirror 'https://b.example.com/' => sub { requires 'A' };\n};",
) {
    my $r = write_cpanfile("$code\n");
    eval { Module::CPANfile->load };
    like $@, qr/mirror can be used only at the top level of a cpanfile at \S*cpanfile line 2\./, do { (my $n = $code) =~ s{\n\s*}{ }g; $n };
}

# a mirror line inside on or feature: applies to every requirement, as before, with a warning
for my $code (
    "on test => sub {\n  mirror 'https://darkpan.example.com/';\n  requires 'A';\n};",
    "feature 'f' => sub {\n  mirror 'https://darkpan.example.com/';\n  requires 'A';\n};",
) {
    my $r = write_cpanfile("requires 'B';\n$code\n");
    my @warn;
    local $SIG{__WARN__} = sub { push @warn, @_ };
    my $file = Module::CPANfile->load;
    is_deeply $file->mirrors, [ 'https://darkpan.example.com/' ];
    ok !%{ $file->options_for_module('A') || {} };
    is @warn, 1;
    like $warn[0], qr/^mirror inside on or feature is deprecated: write it at the top level of the cpanfile at \S*cpanfile line 3\./;
}

# mirror with a list of URLs: the first is recorded, as before, with a warning
{
    my $r = write_cpanfile("mirror 'https://a.example.com/', 'https://b.example.com/';\nmirror 'https://c.example.com/';\n");
    my @warn;
    local $SIG{__WARN__} = sub { push @warn, @_ };
    my $file = Module::CPANfile->load;
    is_deeply $file->mirrors, [ 'https://a.example.com/', 'https://c.example.com/' ];
    is @warn, 1;
    like $warn[0], qr/^mirror takes one URL: 'https:\/\/b\.example\.com\/' ignored; write one mirror line for each at \S*cpanfile line 1\./;
}

done_testing;
