package ShowMeTheDesktop::Controller::Vnc;

use Mojo::Base 'Mojolicious::Controller', -signatures;

use Mojo::IOLoop;
use Mojo::JSON qw(decode_json);
use Protocol::RFB::Client;

sub index ($c) {
    my $relay = $c->app->config->{relay};
    $c->stash(websocket_url => $relay->{browser_url}) if $relay;
    $c->render(template => 'index');
}

sub websocket ($c) {
    handle_vnc($c->app, $c, 'message');
}

sub handle_vnc ($app, $ws, $message_event) {
    my $config = $app->config->{vnc};

    my ($vnc, $stream, $finished, $handshake_done);
    my @pending;

    my $cleanup = sub {
        return if $finished++;
        undef $vnc;
        $stream->close if $stream;
    };

    my $fail = sub ($message) {
        return if $finished;
        $app->log->error("VNC: $message");
        eval { $ws->send({json => {type => 'error', message => "$message"}}) };
        eval { $ws->finish };
        $cleanup->();
    };

    # Forward pointer/keyboard/framebuffer messages from the browser to VNC.
    my $dispatch = sub ($message) {
        my $type = $message->{type} // '';

        if ($type eq 'fuq') {
            $vnc->framebuffer_update_request(
                $message->{x}           // 0,
                $message->{y}           // 0,
                $message->{width}       // 0,
                $message->{height}      // 0,
                $message->{incremental} // 0
            );
        }
        elsif ($type eq 'pe') {
            my $event = $message->{event} // '';
            my $mask
                = $event eq 'mousedown' || $event eq 'mousemove+mousedown' ? 1
                : $event eq 'mouseup' || $event eq 'mousemove'          ? 0
                : undef;

            return unless defined $mask;

            $vnc->pointer_event($message->{x} // 0, $message->{y} // 0, $mask);
        }
        elsif ($type eq 'ke') {
            $vnc->key_event($message->{is_down} // 0, $message->{key} // 0);
        }
    };

    $ws->on($message_event => sub ($ws, $msg) {
        my $message = eval { decode_json($msg) };
        return if $@ || ref $message ne 'HASH';

        # The VNC connection may still be in progress.
        $vnc ? $dispatch->($message) : push @pending, $message;
    });

    $ws->on(finish => sub { $cleanup->() });

    Mojo::IOLoop->client(
        {address => $config->{address}, port => $config->{port}},
        sub ($loop, $err, $sock) {
            return $fail->("connection failed: $err") if $err;
            return $sock->close if $finished;

            $app->log->debug(
                "Connected to VNC server at $config->{address}:$config->{port}");

            $stream = $sock;
            # VNC connections can be idle; Mojo::IOLoop::Stream defaults to
            # closing streams after 15 seconds without activity.
            $stream->timeout(0);
            $vnc    = Protocol::RFB::Client->new(password => $config->{password});

            $vnc->on_write(sub ($vnc, $chunk) { $stream->write($chunk) });

            $vnc->on_error(sub ($vnc, $err) {
                $fail->("protocol error: $err");
            });

            $vnc->on_handshake(sub ($vnc) {
                $handshake_done = 1;
                $app->log->debug(
                    'VNC handshake completed: ' . $vnc->server_name . ' ('
                        . $vnc->width . 'x' . $vnc->height . ')'
                );
                $ws->send(
                    {json => {
                        type   => 's',
                        name   => $vnc->server_name,
                        width  => $config->{width} || $vnc->width,
                        height => $config->{height} || $vnc->height
                    }}
                );
            });

            $vnc->on_framebuffer_update(sub ($vnc, $message) {
                for my $rectangle (@{$message->rectangles}) {
                    $ws->send({json => {type => 'fu', rectangle => $rectangle}});
                }
            });

            $stream->on(read => sub ($stream, $bytes) {
                return unless $vnc;

                my $ok = eval { $vnc->parse($bytes); 1 };
                $fail->("protocol error: $@") unless $ok;
            });
            $stream->on(close => sub {
                return if $finished;

                if ($handshake_done) {
                    $app->log->info('VNC connection closed');
                    eval { $ws->finish };
                    $cleanup->();
                }
                else {
                    $fail->('VNC connection closed before the handshake completed');
                }
            });

            $dispatch->($_) for splice @pending;
        }
    );
}

1;
