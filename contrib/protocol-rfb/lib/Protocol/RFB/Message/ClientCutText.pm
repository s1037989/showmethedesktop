package Protocol::RFB::Message::ClientCutText;

use strict;
use warnings;

use base 'Protocol::RFB::Message';

use overload '""' => \&to_string;

sub name { 'client_cut_text' }

sub prefix { 6 }

sub text { @_ > 1 ? $_[0]->{text} = $_[1] : $_[0]->{text} }

sub to_string {
    my $self = shift;

    my $text = defined $self->text ? $self->text : '';
    my $length = length $text;

    return pack('CC3N', $self->prefix, 0, 0, 0, $length) . $text;
}

1;
