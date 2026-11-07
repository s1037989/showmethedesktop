package Protocol::RFB::Message::ServerCutText;

use strict;
use warnings;

use base 'Protocol::RFB::Message';

use overload '""' => \&to_string;

sub name { 'server_cut_text' }

sub prefix { 3 }

sub text { @_ > 1 ? $_[0]->{text} = $_[1] : $_[0]->{text} }

sub parse {
    my $self = shift;
    my ($chunk) = @_;

    return unless defined $chunk && length $chunk > 0;

    my $old_length = length $self->{buffer};
    $self->{buffer} .= $chunk;

    return 1 if length($self->{buffer}) < 8;

    my $prefix = unpack('C', substr($self->{buffer}, 0, 1));
    return 1 unless $prefix == $self->prefix;

    my $length = unpack('N', substr($self->{buffer}, 4, 4));
    my $total  = 8 + $length;

    return 1 if length($self->{buffer}) < $total;

    $self->text(substr($self->{buffer}, 8, $length));
    $self->state('done');

    # Number of bytes consumed from this chunk (the message may have
    # started in an earlier chunk).
    my $consumed = $total - $old_length;
    return $consumed > 0 ? $consumed : length $chunk;
}

sub to_string {
    my $self = shift;

    my $text = defined $self->text ? $self->text : '';
    my $length = length $text;

    return pack('CC3N', $self->prefix, 0, 0, 0, $length) . $text;
}

1;
