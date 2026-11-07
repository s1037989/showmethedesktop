use Mojo::Base -strict;

use Test::Mojo;
use Test::More;

my $t = Test::Mojo->new('ShowMeTheDesktop');

$t->get_ok('/')->status_is(200)->content_like(qr{Showmethedesktop})
    ->content_like(qr{/websocket});

$t->get_ok('/vnc.js')->status_is(200)->content_type_like(qr{javascript});
$t->get_ok('/styles.css')->status_is(200)->content_type_like(qr{css});

done_testing();
