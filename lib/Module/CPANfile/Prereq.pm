package Module::CPANfile::Prereq;
use strict;

sub new {
    my($class, %options) = @_;
    bless \%options, $class;
}

sub feature { $_[0]->{feature} }
sub phase   { $_[0]->{phase} }
sub type    { $_[0]->{type} }
sub module  { $_[0]->{module} }
sub requirement { $_[0]->{requirement} }

# The Module::CPANfile::OSName of the osname blocks it's in, or undef outside them
sub osname { $_[0]->{osname} }

sub applies_on {
    my($self, $osname) = @_;
    !$self->{osname} || $self->{osname}->includes($osname);
}

1;
