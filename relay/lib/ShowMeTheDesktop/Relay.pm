package ShowMeTheDesktop::Relay;

use Mojo::Base 'Mojolicious', -signatures;

use Cwd qw(abs_path);
use File::Basename qw(dirname);
use File::Spec;

sub startup ($self) {
    $self->config->{max_websocket_size}
        //= $ENV{MOJO_MAX_WEBSOCKET_SIZE} || 64 * 1024 * 1024;

    my $root = abs_path(
        File::Spec->catdir(dirname(__FILE__), qw(.. .. ..))
    );
    $self->home($root);
    $self->renderer->paths->[0] = File::Spec->catdir($root, 'templates');
    $self->static->paths->[0]   = File::Spec->catdir($root, 'public');

    my $r = $self->routes;
    $r->get('/')->to('relay#index');
    $r->websocket('/desktop/:id')->to('relay#desktop');
    $r->websocket('/browser/:id')->to('relay#browser')->name('browser');
}

1;
