package Protocol::RFB::Message::SetColorMapEntries;

use strict;
use warnings;

use base 'Protocol::RFB::Message';

sub new {
    my $self = shift->SUPER::new(@_);

    $self->{colors} = [];

    return $self;
}

sub name { 'set_color_map_entries' }

sub prefix { 1 }

sub colors { @_ > 1 ? $_[0]->{colors} = $_[1] : $_[0]->{colors} }

sub parse {
    my $self = shift;
    my ($chunk) = @_;

    return unless defined $chunk && length $chunk > 0;

    my $old_length = length $self->{buffer};
    $self->{buffer} .= $chunk;

    return 1 if length($self->{buffer}) < 6;

    my $prefix = unpack('C', substr($self->{buffer}, 0, 1));
    return 1 unless $prefix == $self->prefix;

    my $number_of_colors = unpack('n', substr($self->{buffer}, 4, 2));
    my $total            = 6 + $number_of_colors * 6;

    return 1 if length($self->{buffer}) < $total;

    for (my $i = 0; $i < $number_of_colors; $i++) {
        my @color = unpack('nnn', substr($self->{buffer}, 6 + $i * 6, 6));

        push @{$self->colors}, {red => $color[0], green => $color[1], blue => $color[2]};
    }

    $self->state('done');

    # Number of bytes consumed from this chunk (the message may have
    # started in an earlier chunk).
    my $consumed = $total - $old_length;
    return $consumed > 0 ? $consumed : length $chunk;
}

1;
