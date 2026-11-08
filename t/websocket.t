use Mojo::Base -strict, -signatures;

use FindBin;
use lib "$FindBin::Bin/../relay/lib";

use Test::More;
use Mojo::IOLoop;
use Mojo::JSON qw(decode_json);
use Mojo::Server::Daemon;
use Mojo::UserAgent;
use ShowMeTheDesktop;
use ShowMeTheDesktop::Relay;

# A tiny fake VNC server, just enough to exercise the RFB handshake and a
# single raw framebuffer update.
my $vnc_stream;
my $vnc_id = Mojo::IOLoop->server(
    {address => '127.0.0.1', port => 0} => sub ($loop, $stream, $id) {
        my ($buffer, $state) = ('', 'version');
        $vnc_stream = $stream;

        $stream->write("RFB 003.008\n");
        $stream->on(read => sub ($stream, $bytes) {
            $buffer .= $bytes;

            while (1) {
                if ($state eq 'version') {
                    last unless length $buffer >= 12;
                    substr($buffer, 0, 12, '');
                    $stream->write(pack 'C2', 1, 2);
                    $state = 'security_choice';
                }
                elsif ($state eq 'security_choice') {
                    last unless length $buffer >= 1;
                    substr($buffer, 0, 1, '');
                    $stream->write('A' x 16);
                    $state = 'challenge';
                }
                elsif ($state eq 'challenge') {
                    last unless length $buffer >= 16;
                    substr($buffer, 0, 16, '');
                    $stream->write(pack 'N', 0);
                    $state = 'init';
                }
                elsif ($state eq 'init') {
                    last unless length $buffer >= 1;
                    substr($buffer, 0, 1, '');

                    my $name   = 'Test VNC';
                    my $format = pack 'CCCCnnnCCCC3', 32, 24, 0, 1, 255, 255,
                        255, 16, 8, 0, 0, 0, 0;
                    $stream->write(
                        pack('nn', 2, 2)
                            . $format
                            . pack('N', length $name)
                            . $name
                    );
                    $state = 'pixel_format';
                }
                elsif ($state eq 'pixel_format') {
                    last unless length $buffer >= 20;
                    substr($buffer, 0, 20, '');
                    $state = 'encodings';
                }
                elsif ($state eq 'encodings') {
                    last unless length $buffer >= 4;
                    my $count = unpack 'n', substr($buffer, 2, 2);
                    last unless length $buffer >= 4 + 4 * $count;
                    substr($buffer, 0, 4 + 4 * $count, '');
                    $state = 'ready';
                }
                else {
                    last unless length $buffer >= 1;

                    my $type = unpack 'C', substr($buffer, 0, 1);
                    last unless $type == 3 && length $buffer >= 10;
                    substr($buffer, 0, 10, '');

                    # A clipboard update must not break the message stream.
                    $stream->write(pack('CC3N', 3, 0, 0, 0, 5) . 'hello');

                    my $rectangle = pack('nnnnN', 0, 0, 2, 2, 0)
                        . pack('L*', 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF);
                    $stream->write(pack('CCn', 0, 0, 1) . $rectangle);
                }
            }
        });
    }
);

my $vnc_port = Mojo::IOLoop->acceptor($vnc_id)->port;

my $relay_port = Mojo::IOLoop::Server->generate_port;
my $relay_daemon = Mojo::Server::Daemon->new(
    app => ShowMeTheDesktop::Relay->new,
    listen => ["http://127.0.0.1:$relay_port"]
);
$relay_daemon->start;

my $app = ShowMeTheDesktop->new(
    {
        config => {
            vnc => {address => '127.0.0.1', port => $vnc_port, password => 'secret'},
            relay => {url => "ws://127.0.0.1:$relay_port", id => 'test-channel'}
        }
    }
);

my $port   = Mojo::IOLoop::Server->generate_port;
my $daemon = Mojo::Server::Daemon->new(
    app => $app, listen => ["http://127.0.0.1:$port"]
);
$daemon->start;

my (@messages, $opened, $timed_out, $ws_closed);
my $ua = Mojo::UserAgent->new;

$ua->websocket("ws://127.0.0.1:$relay_port/browser/test-channel" => sub ($ua, $tx) {
    $opened = $tx->is_websocket;

    $tx->on(text => sub ($tx, $msg) {
        my $message = decode_json($msg);
        push @messages, $message;

        if ($message->{type} eq 's') {
            $tx->send(
                {json => {type => 'fuq', x => 0, y => 0, width => 2, height => 2}}
            );
        }
        elsif ($message->{type} eq 'fu') {
            # Disconnect the VNC server and make sure the WebSocket closes.
            $vnc_stream->close;
        }
    });

    $tx->on(finish => sub { $ws_closed = 1; Mojo::IOLoop->stop });
});

Mojo::IOLoop->timer(10 => sub { $timed_out = 1; Mojo::IOLoop->stop });
Mojo::IOLoop->start;

ok $opened, 'websocket connection opened';
ok !$timed_out, 'finished before the timeout';
ok $ws_closed, 'websocket closed after the VNC connection was lost';
is scalar @messages, 2, 'received server info and framebuffer update';

is $messages[0]{type},   's',        'first message is server info';
is $messages[0]{name},   'Test VNC', 'server name';
is $messages[0]{width},  2,          'server width';
is $messages[0]{height}, 2,          'server height';

is $messages[1]{type}, 'fu', 'second message is a framebuffer update';
is $messages[1]{rectangle}{x},      0,     'rectangle x';
is $messages[1]{rectangle}{y},      0,     'rectangle y';
is $messages[1]{rectangle}{width},  2,     'rectangle width';
is $messages[1]{rectangle}{height}, 2,     'rectangle height';
is $messages[1]{rectangle}{encoding}, 'Raw', 'rectangle encoding';
is ref $messages[1]{rectangle}{data}, 'ARRAY', 'rectangle data is an array';
is scalar @{$messages[1]{rectangle}{data}}, 16, 'rectangle has 2x2 RGBA pixels';

$daemon->stop;
$relay_daemon->stop;
Mojo::IOLoop->remove($vnc_id);

done_testing();
