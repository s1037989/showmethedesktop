use Mojo::Base -strict, -signatures;

use FindBin;
use lib "$FindBin::Bin/../relay/lib";

use Mojo::IOLoop;
use Mojo::JSON qw(decode_json);
use Mojo::Server::Daemon;
use Mojo::UserAgent;
use ShowMeTheDesktop::Relay;
use Test::More;
use Test::Mojo;

my $app = ShowMeTheDesktop::Relay->new;
my $page = Test::Mojo->new($app);
$page->get_ok('/?id=test-channel')->status_is(200)
    ->content_like(qr{var url = '/browser/test-channel'})
    ->content_like(qr{window\.location\.protocol === 'https:' \? 'wss:' : 'ws:'})
    ->content_like(qr{window\.location\.host \+ url});
$page->get_ok('/vnc.js')->status_is(200)->content_type_like(qr{javascript});
$page->get_ok('/styles.css')->status_is(200)->content_type_like(qr{css});
$page->get_ok('/')->status_is(400);

my $port = Mojo::IOLoop::Server->generate_port;
my $daemon = Mojo::Server::Daemon->new(
    app => $app, listen => ["http://127.0.0.1:$port"]
);
$daemon->start;

my ($desktop, $browser, $timed_out, $finished);
my $ua = Mojo::UserAgent->new;
$ua->websocket("ws://127.0.0.1:$port/desktop/test-channel" => sub ($ua, $tx) {
    $desktop = $tx;
    $tx->on(text => sub ($tx, $message) {
        if ($message eq 'browser message') {
            pass 'browser message reaches desktop';
            $tx->send({text => 'desktop message'});
        }
    });
    $tx->send({json => {type => 's', name => 'Test VNC', width => 1920, height => 1080}});
    Mojo::IOLoop->timer(0.1 => \&_connect_browser);
});

sub _connect_browser {
    $ua->websocket("ws://127.0.0.1:$port/browser/test-channel" => sub ($ua, $tx) {
        $browser = $tx;
        $tx->max_websocket_size(1024 * 1024);
        $tx->on(text => sub ($tx, $message) {
            my $info = eval { decode_json($message) };
            if (ref $info eq 'HASH' && ($info->{type} // '') eq 's') {
                is_deeply
                    [@{$info}{qw(type name width height)}],
                    ['s', 'Test VNC', 1920, 1080],
                    'late browser receives cached VNC server info';
                $tx->send({text => 'browser message'});
            }
            elsif ($message eq 'desktop message') {
                pass 'desktop message reaches browser';
                $desktop->send({text => 'x' x 300_000});
            }
            elsif (length($message) == 300_000) {
                is length($message), 300_000, 'large framebuffer-sized message is forwarded';
                $finished = 1;
                $desktop->finish;
                $tx->finish;
                Mojo::IOLoop->stop;
            }
        });
    });
}

Mojo::IOLoop->timer(10 => sub { $timed_out = 1; Mojo::IOLoop->stop });
Mojo::IOLoop->start;

ok !$timed_out, 'relay forwarding finished before the timeout';
ok $finished, 'relay forwarded in both directions';
$daemon->stop;

done_testing();
