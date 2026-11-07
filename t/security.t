use Mojo::Base -strict, -signatures;

use FindBin;
use lib "$FindBin::Bin/../contrib/protocol-rfb/lib";

use Test::More;
use Protocol::RFB::Handshake;
use Protocol::RFB::Client;

my $name   = 'Test VNC';
my $format = pack 'CCCCnnnCCCC3', 32, 24, 0, 1, 255, 255, 255, 16, 8, 0, 0, 0,
    0;
my $init = pack('nn', 2, 2) . $format . pack('N', length $name) . $name;

subtest 'VNC authentication' => sub {
    my $handshake = Protocol::RFB::Handshake->new;
    $handshake->init(password => 'secret');

    $handshake->parse("RFB 003.008\n");
    is $handshake->req->to_string, "RFB 003.007\n", 'client version';

    $handshake->parse(pack 'C2', 1, 2);
    is $handshake->req->to_string, pack('C', 2), 'selects VNC auth';
    is $handshake->res->name, 'authentication', 'waits for challenge';

    $handshake->parse('A' x 16);
    is $handshake->res->name, 'security_result', 'waits for result';

    $handshake->parse(pack 'N', 0);
    is $handshake->res->name, 'init', 'waits for server init';
    is $handshake->req->to_string, pack('C', 1), 'sends client init';

    $handshake->parse($init);
    ok $handshake->is_done, 'handshake done';
    is $handshake->server_name, 'Test VNC', 'server name';
    is $handshake->width,  2, 'width';
    is $handshake->height, 2, 'height';
};

subtest 'no authentication' => sub {
    my $handshake = Protocol::RFB::Handshake->new;
    $handshake->init(password => '');

    $handshake->parse("RFB 003.008\n");
    $handshake->parse(pack 'C2', 1, 1);

    is $handshake->req->to_string, pack('C', 1), 'selects None';
    is $handshake->pending->[0]->to_string, pack('C', 1),
        'queues client init';
    is $handshake->res->name, 'init', 'waits for server init directly';

    $handshake->parse($init);
    ok $handshake->is_done, 'handshake done';
    is $handshake->server_name, 'Test VNC', 'server name';
};

subtest 'unsupported security type' => sub {
    my $handshake = Protocol::RFB::Handshake->new;
    $handshake->init(password => '');

    $handshake->parse("RFB 003.008\n");
    $handshake->parse(pack 'C2', 1, 18);

    like $handshake->error, qr/No supported security type/,
        'reports unsupported security type';
};

subtest 'client reports unsupported security type' => sub {
    my $client = Protocol::RFB::Client->new(password => '');
    my $error;

    $client->on_write(sub { });
    $client->on_error(sub { $error = $_[1] });

    $client->parse("RFB 003.008\n");
    $client->parse(pack 'C2', 1, 18);

    like $error, qr/No supported security type/,
        'client reports the handshake error';
};

subtest 'client reports authentication failure' => sub {
    my $client = Protocol::RFB::Client->new(password => 'wrong');
    my $error;

    $client->on_write(sub { });
    $client->on_error(sub { $error = $_[1] });

    $client->parse("RFB 003.008\n");
    $client->parse(pack 'C2', 1, 2);
    $client->parse('A' x 16);
    $client->parse(pack 'N', 1);

    like $error, qr/Authentication failed/, 'client reports auth failure';
};

done_testing();
