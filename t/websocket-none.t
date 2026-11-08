use Mojo::Base -strict, -signatures;

use Test::More;
use Mojo::IOLoop;
use Mojo::JSON qw(decode_json);
use Mojo::Server::Daemon;
use Mojo::UserAgent;
use ShowMeTheDesktop;

# A fake VNC server that only offers the "None" security type.  RFB 3.7
# servers proceed directly to initialization in this case.
my $vnc_id = Mojo::IOLoop->server(
    {address => '127.0.0.1', port => 0} => sub ($loop, $stream, $id) {
        my ($buffer, $state) = ('', 'version');

        $stream->timeout(0);
        $stream->write("RFB 003.008\n");
        $stream->on(read => sub ($stream, $bytes) {
            $buffer .= $bytes;

            while (1) {
                if ($state eq 'version') {
                    last unless length $buffer >= 12;
                    substr($buffer, 0, 12, '');
                    $stream->write(pack 'C2', 1, 1);
                    $state = 'security_choice';
                }
                elsif ($state eq 'security_choice') {
                    last unless length $buffer >= 1;
                    substr($buffer, 0, 1, '');
                    $state = 'client_init';
                }
                elsif ($state eq 'client_init') {
                    last unless length $buffer >= 1;
                    substr($buffer, 0, 1, '');

                    my $name   = 'None VNC';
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

                    my $rectangle = pack('nnnnN', 0, 0, 2, 2, 0)
                        . pack('L*', 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF);
                    $stream->write(pack('CCn', 0, 0, 1) . $rectangle);
                }
            }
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

my (@messages, $opened, $timed_out, $idle_survived);
my $ua = Mojo::UserAgent->new;

$ua->websocket("ws://127.0.0.1:$port/websocket" => sub ($ua, $tx) {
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
            Mojo::IOLoop->timer(15.5 => sub {
                $idle_survived = $tx->is_websocket;
                $tx->finish;
            });
        }
    });
    $tx->on(finish => sub { Mojo::IOLoop->stop });
});

Mojo::IOLoop->timer(20 => sub { $timed_out = 1; Mojo::IOLoop->stop });
Mojo::IOLoop->start;

ok $opened, 'websocket connection opened';
ok !$timed_out, 'finished before the timeout';
ok $idle_survived, 'connection remains open after 15 seconds without VNC data';
is scalar @messages, 2, 'received server info and framebuffer update';
is $messages[0]{type}, 's', 'first message is server info';
is $messages[0]{name}, 'None VNC', 'server name';
is $messages[1]{type}, 'fu', 'second message is a framebuffer update';

$daemon->stop;
Mojo::IOLoop->remove($vnc_id);

done_testing();
