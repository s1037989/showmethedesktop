use Mojo::Base -strict, -signatures;

use Test::More;
use Mojo::IOLoop;
use Mojo::JSON qw(decode_json);
use Mojo::Server::Daemon;
use Mojo::UserAgent;
use ShowMeTheDesktop;

# A fake VNC server that offers a security type we do not support.
my $vnc_id = Mojo::IOLoop->server(
    {address => '127.0.0.1', port => 0} => sub ($loop, $stream, $id) {
        my ($buffer, $sent) = ('', 0);

        $stream->write("RFB 003.008\n");
        $stream->on(read => sub ($stream, $bytes) {
            $buffer .= $bytes;

            return if $sent || length $buffer < 12;
            substr($buffer, 0, 12, '');
            $stream->write(pack 'C2', 1, 18);
            $sent = 1;
        });
    }
);

my $vnc_port = Mojo::IOLoop->acceptor($vnc_id)->port;

my $app = ShowMeTheDesktop->new(
    {config => {vnc => {address => '127.0.0.1', port => $vnc_port, password => ''}}}
);

my $port   = Mojo::IOLoop::Server->generate_port;
my $daemon = Mojo::Server::Daemon->new(
    app => $app, listen => ["http://127.0.0.1:$port"]
);
$daemon->start;

my (@messages, $opened, $timed_out, $ws_closed);
my $ua = Mojo::UserAgent->new;

$ua->websocket("ws://127.0.0.1:$port/websocket" => sub ($ua, $tx) {
    $opened = $tx->is_websocket;

    $tx->on(text => sub ($tx, $msg) {
        push @messages, decode_json($msg);
    });

    $tx->on(finish => sub { $ws_closed = 1; Mojo::IOLoop->stop });
});

Mojo::IOLoop->timer(10 => sub { $timed_out = 1; Mojo::IOLoop->stop });
Mojo::IOLoop->start;

ok $opened, 'websocket connection opened';
ok !$timed_out, 'finished before the timeout';
ok $ws_closed, 'websocket closed after the VNC handshake failed';
is scalar @messages, 1, 'received one error message';
is $messages[0]{type}, 'error', 'message is an error';
like $messages[0]{message}, qr/No supported security type/,
    'error explains the unsupported security type';

$daemon->stop;
Mojo::IOLoop->remove($vnc_id);

done_testing();
