package ShowMeTheDesktop::Relay::Controller::Relay;

use Mojo::Base 'Mojolicious::Controller', -signatures;

use Mojo::JSON qw(decode_json);
use Scalar::Util qw(refaddr);

sub index ($c) {
    my $id = $c->param('id') // '';
    return $c->render(status => 400, text => 'A valid relay id is required')
        unless $id =~ /\A[A-Za-z0-9_-]{1,128}\z/;

    $c->stash(websocket_url => $c->url_for('browser', id => $id)->to_string);
    $c->render(template => 'index');
}

sub desktop ($c) {
    my $channel = _channel($c);
    return $c->finish unless $channel;
    $c->tx->max_websocket_size($c->app->config->{max_websocket_size});

    if ($channel->{desktop}) {
        $c->finish;
        return;
    }
    $channel->{desktop} = $c;

    $c->on(message => sub ($c, $message) {
        my $data = eval { decode_json($message) };
        $channel->{server_info} = $message
            if ref $data eq 'HASH' && ($data->{type} // '') eq 's';

        for my $browser (@{$channel->{browsers}}) {
            $browser->send({text => $message}) if $browser->tx->is_websocket;
        }
    });

    $c->on(finish => sub {
        if ($channel->{desktop} && refaddr($channel->{desktop}) == refaddr($c)) {
            delete $channel->{desktop};
            delete $channel->{server_info};
            $_->finish for @{$channel->{browsers}};
            $channel->{browsers} = [];
            _remove_empty_channel($c->app, $c->param('id'), $channel);
        }
    });
}

sub browser ($c) {
    my $channel = _channel($c);
    return $c->finish unless $channel;

    push @{$channel->{browsers}}, $c;
    $c->send({text => $channel->{server_info}}) if $channel->{server_info};
    $c->on(message => sub ($c, $message) {
        my $desktop = $channel->{desktop};
        $desktop->send({text => $message}) if $desktop && $desktop->tx->is_websocket;
    });

    $c->on(finish => sub {
        my $browser_ref = refaddr($c);
        @{$channel->{browsers}} = grep { refaddr($_) != $browser_ref }
            @{$channel->{browsers}};
        _remove_empty_channel($c->app, $c->param('id'), $channel);
    });
}

sub _channel ($c) {
    my $id = $c->param('id') // '';
    unless ($id =~ /\A[A-Za-z0-9_-]{1,128}\z/) {
        $c->finish;
        return;
    }

    return $c->app->{relay_channels}{$id} //= {browsers => []};
}

sub _remove_empty_channel ($app, $id, $channel) {
    return if $channel->{desktop} || @{$channel->{browsers}};
    delete $app->{relay_channels}{$id};
}

1;
