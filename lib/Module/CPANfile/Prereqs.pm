package Module::CPANfile::Prereqs;
use strict;
use Carp ();
use CPAN::Meta::Feature;
use Module::CPANfile::Prereq;

sub from_cpan_meta {
    my($class, $prereqs) = @_;

    my $self = $class->new;

    for my $phase (keys %$prereqs) {
        for my $type (keys %{ $prereqs->{$phase} }) {
            while (my($module, $requirement) = each %{ $prereqs->{$phase}{$type} }) {
                $self->add(
                    phase => $phase,
                    type  => $type,
                    module => $module,
                    requirement => Module::CPANfile::Requirement->new(name => $module, version => $requirement),
                );
            }
        }
    }

    $self;
}

sub new {
    my $class = shift;
    bless {
        prereqs => {},
        features => {},
    }, $class;
}

sub add_feature {
    my($self, $identifier, $description) = @_;
    $self->{features}{$identifier} = { description => $description };
}

# Every requirement, in the order the cpanfile declares them
sub list {
    my $self = shift;
    @{$self->{list} || []};
}

sub add {
    my($self, %args) = @_;

    my $feature = $args{feature} || '';
    my $prereq = Module::CPANfile::Prereq->new(%args);
    push @{$self->{prereqs}{$feature}}, $prereq;
    push @{$self->{list}}, $prereq;
}

sub as_cpan_meta {
    my($self, $osname) = @_;
    $osname = $^O unless defined $osname;
    $self->{cpanmeta}{$osname} ||= $self->build_cpan_meta(undef, $osname);
}

sub build_cpan_meta {
    my($self, $feature, $osname) = @_;
    CPAN::Meta::Prereqs->new($self->specs($feature, $osname));
}

sub specs {
    my($self, $feature, $osname) = @_;

    $feature = ''
      unless defined $feature;
    $osname = $^O
      unless defined $osname;

    my $prereqs = $self->{prereqs}{$feature} || [];
    my $specs = {};

    for my $prereq (@$prereqs) {
         next unless $prereq->applies_on($osname);
         $specs->{$prereq->phase}{$prereq->type}{$prereq->module} =
           $prereq->requirement->version;
    }

    return $specs;
}

# The specs of a feature ('' for none), one for each osname set: [ $osname, $specs ], with an
# undef $osname for the requirements outside osname blocks, first
sub specs_by_osname {
    my($self, $feature) = @_;

    $feature = ''
      unless defined $feature;

    my(%specs, %osname);
    for my $prereq (@{$self->{prereqs}{$feature} || []}) {
        my $osname = $prereq->osname;
        my $key = $osname ? $osname->as_string : '';
        $osname{$key} = $osname;
        $specs{$key}{$prereq->phase}{$prereq->type}{$prereq->module} =
          $prereq->requirement->version;
    }

    map [ $osname{$_}, $specs{$_} ], sort keys %specs;
}

# The platform names osname blocks name, without their !
sub osnames {
    my $self = shift;

    my %names;
    for my $prereqs (values %{$self->{prereqs}}) {
        for my $prereq (@$prereqs) {
            $names{$_} = 1 for $prereq->osname ? $prereq->osname->names : ();
        }
    }

    sort keys %names;
}

sub merged_requirements {
    my $self = shift;

    my $reqs = CPAN::Meta::Requirements->new;
    for my $prereq (@{$self->{prereqs}}) {
        $reqs->add_string_requirement($prereq->module, $prereq->requirement->version);
    }

    $reqs;
}

sub find {
    my($self, $module) = @_;

    for my $feature ('', keys %{$self->{features}}) {
        for my $prereq (@{$self->{prereqs}{$feature}}) {
            return $prereq if $prereq->module eq $module;
        }
    }

    return;
}

sub identifiers {
    my $self = shift;
    keys %{$self->{features}};
}

sub feature {
    my($self, $identifier, $osname) = @_;

    my $data = $self->{features}{$identifier}
      or Carp::croak("Unknown feature '$identifier'");

    my $prereqs = $self->build_cpan_meta($identifier, $osname);

    CPAN::Meta::Feature->new($identifier, {
        description => $data->{description},
        prereqs => $prereqs->as_string_hash,
    });
}

1;
