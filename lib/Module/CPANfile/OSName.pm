package Module::CPANfile::OSName;
use strict;
use Carp ();

# errors name the cpanfile's line, not the DSL's
our @CARP_NOT = qw(Module::CPANfile::Environment);

# The platforms an osname block's requirements apply on: a set of $^O names, or, when
# $self->{not} is true, every platform except those.

sub new {
    my($class, $arg) = @_;

    my @names = ref $arg eq 'ARRAY' ? @$arg : ($arg);
    unless (ref $arg eq '' || ref $arg eq 'ARRAY') {
        Carp::croak("osname takes a name or an array reference of names");
    }
    if (!@names or grep { !defined $_ or ref $_ or $_ eq '' or $_ eq '!' } @names) {
        Carp::croak("osname needs a platform name");
    }

    my $not = grep { /^!/ } @names;
    if ($not && $not != @names) {
        Carp::croak("osname: names with and without ! can't be mixed");
    }

    my %names = map { (my $n = $_) =~ s/^!//; ($n => 1) } @names;
    bless { not => $not ? 1 : 0, names => \%names }, $class;
}

sub names {
    my $self = shift;
    sort keys %{$self->{names}};
}

sub is_negated { $_[0]->{not} }

sub includes {
    my($self, $osname) = @_;
    my $in = exists $self->{names}{$osname};
    $self->{not} ? !$in : $in;
}

# As a cpanfile writes it: 'MSWin32', [ 'darwin', 'freebsd' ] or [ '!MSWin32', '!cygwin' ]
sub as_string {
    my $self = shift;
    my @names = map { $self->{not} ? "!$_" : $_ } $self->names;
    return "'$names[0]'" if @names == 1;
    "[ " . join(", ", map "'$_'", @names) . " ]";
}

1;
