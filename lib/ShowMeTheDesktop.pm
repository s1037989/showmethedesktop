package ShowMeTheDesktop;

use Mojo::Base 'Mojolicious', -signatures;

use File::Basename qw(dirname);
use lib dirname(__FILE__) . '/../contrib/protocol-rfb/lib';

sub startup ($self) {
    my $config = $self->config;

    # VNC connection settings.  The defaults match the original script.
    $config->{vnc} ||= {};
    my $vnc = $config->{vnc};
    $vnc->{address}  //= 'localhost';
    $vnc->{port}     //= 5900;
    $vnc->{password} //= '';

    my $r = $self->routes;
    $r->get('/')->to('vnc#index')->name('index');
    $r->websocket('/websocket')->to('vnc#websocket')->name('vnc');
}

1;
