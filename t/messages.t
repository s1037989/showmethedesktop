use Mojo::Base -strict, -signatures;

use FindBin;
use lib "$FindBin::Bin/../contrib/protocol-rfb/lib";

use Test::More;
use Protocol::RFB::Client;
use Protocol::RFB::Message::Bell;
use Protocol::RFB::Message::ClientCutText;
use Protocol::RFB::Message::ServerCutText;
use Protocol::RFB::Message::SetColorMapEntries;

my $name   = 'Test VNC';
my $format = pack 'CCCCnnnCCCC3', 32, 24, 0, 1, 255, 255, 255, 16, 8, 0, 0, 0,
    0;
my $init = pack('nn', 2, 2) . $format . pack('N', length $name) . $name;

subtest 'server cut text message' => sub {
    my $message = Protocol::RFB::Message::ServerCutText->new;
    my $wire = pack('CC3N', 3, 0, 0, 0, 5) . 'hello';

    is $message->parse($wire), 13, 'consumes the complete message';
    ok $message->is_done, 'message is complete';
    is $message->text, 'hello', 'text is decoded';
};

subtest 'server cut text split across chunks' => sub {
    my $message = Protocol::RFB::Message::ServerCutText->new;
    my $wire = pack('CC3N', 3, 0, 0, 0, 5) . 'hello';

    $message->parse(substr($wire, 0, 3));
    ok !$message->is_done, 'not complete after first chunk';

    is $message->parse(substr($wire, 3)), 10,
        'consumes the rest of the message';
    ok $message->is_done, 'message is complete';
    is $message->text, 'hello', 'text is decoded';
};

subtest 'bell consumes a single byte' => sub {
    my $message = Protocol::RFB::Message::Bell->new;

    is $message->parse(pack('C', 2) . 'extra'), 1, 'consumes one byte';
    ok $message->is_done, 'message is complete';
};

subtest 'set colour map entries' => sub {
    my $message = Protocol::RFB::Message::SetColorMapEntries->new;
    my $wire = pack('CCnn', 1, 0, 0, 2)
        . pack('nnn', 65535, 0, 0)
        . pack('nnn', 0, 65535, 0);

    is $message->parse($wire), 18, 'consumes the complete message';
    ok $message->is_done, 'message is complete';
    is_deeply $message->colors,
        [
        {red => 65535, green => 0, blue => 0},
        {red => 0, green => 65535, blue => 0}
        ],
        'colours are decoded';
};

subtest 'client cut text serialisation' => sub {
    my $message = Protocol::RFB::Message::ClientCutText->new(text => 'hi');

    is $message->to_string, pack('CC3N', 6, 0, 0, 0, 2) . 'hi',
        'message is encoded';
};

subtest 'client handles server cut text' => sub {
    my $client = Protocol::RFB::Client->new(password => '');
    my ($error, $text);

    $client->on_write(sub { });
    $client->on_error(sub { $error = $_[1] });
    $client->on_handshake(sub { });
    $client->on_server_cut_text(sub { $text = $_[1]->text });

    $client->parse("RFB 003.008\n");
    $client->parse(pack 'C2', 1, 1);
    $client->parse($init);

    $client->parse(pack('CC3N', 3, 0, 0, 0, 5) . 'hello');

    is $text, 'hello', 'callback receives the cut text';
    ok !$error, 'no error was reported';
};

subtest 'client handles several messages in one chunk' => sub {
    my $client = Protocol::RFB::Client->new(password => '');
    my (@texts, $bells, $error);

    $client->on_write(sub { });
    $client->on_error(sub { $error = $_[1] });
    $client->on_handshake(sub { });
    $client->on_bell(sub { $bells++ });
    $client->on_server_cut_text(sub { push @texts, $_[1]->text });

    $client->parse("RFB 003.008\n");
    $client->parse(pack 'C2', 1, 1);
    $client->parse($init);

    my $wire = pack('CC3N', 3, 0, 0, 0, 3) . 'one'
        . pack('C', 2)
        . pack('CC3N', 3, 0, 0, 0, 3) . 'two';

    $client->parse($wire);

    is_deeply \@texts, ['one', 'two'], 'both cut text messages are decoded';
    is $bells, 1, 'bell is decoded';
    ok !$error, 'no error was reported';
};

done_testing();
