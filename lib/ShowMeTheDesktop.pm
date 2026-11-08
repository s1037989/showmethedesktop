package ShowMeTheDesktop;

use Mojo::Base 'Mojolicious', -signatures;

use File::Basename qw(dirname);
use Mojo::IOLoop;
use Mojo::URL;
use Mojo::UserAgent;
use lib dirname(__FILE__) . '/../contrib/protocol-rfb/lib';
use ShowMeTheDesktop::Controller::Vnc;

sub startup ($self) {
    my $config = $self->config;

    # VNC connection settings.  The defaults match the original script.
    $config->{vnc} ||= {};
    my $vnc = $config->{vnc};
    $vnc->{address}  //= 'localhost';
    $vnc->{port}     //= 5900;
    $vnc->{password} //= '';

    my $r = $self->routes;
    $r->get('/')->to('vnc#index')->name('index');
    $r->websocket('/websocket')->to('vnc#websocket')->name('vnc');

    my $relay = $config->{relay};
    return unless $relay;

    $relay->{max_websocket_size}
        //= $ENV{MOJO_MAX_WEBSOCKET_SIZE} || 64 * 1024 * 1024;

    die 'Relay settings must be a hash' unless ref $relay eq 'HASH';
    die 'Both relay url and id are required'
        unless defined $relay->{url} && length $relay->{url}
        && defined $relay->{id} && length $relay->{id};
    die 'Relay id may contain only letters, digits, underscore, and hyphen'
        unless $relay->{id} =~ /\A[A-Za-z0-9_-]{1,128}\z/;

    my $url = Mojo::URL->new($relay->{url});
    die 'Relay URL must be a ws:// or wss:// URL without query or fragment'
        unless ($url->scheme // '') =~ /\Awss?\z/i && $url->host
        && !length($url->query->to_string) && !$url->fragment && !$url->userinfo;

    my $base_url = "$url";
    $base_url =~ s{/+\z}{};
    $relay->{desktop_url} = "$base_url/desktop/$relay->{id}";
    $relay->{browser_url} = "$base_url/browser/$relay->{id}";

    # This connection is outbound so the VNC host can sit behind NAT.
    my $ua = Mojo::UserAgent->new;
    my ($connect, $reconnect_timer);
    my $schedule_reconnect = sub {
        return if defined $reconnect_timer;
        $reconnect_timer = Mojo::IOLoop->timer(5 => sub {
            undef $reconnect_timer;
            $connect->();
        });
    };
    $connect = sub {
        $ua->websocket($relay->{desktop_url} => sub ($ua, $tx) {
            unless ($tx->is_websocket) {
                $self->log->error("Relay connection failed: " . $tx->res->message);
                $schedule_reconnect->();
                return;
            }

            $self->log->info("Connected to relay at $relay->{desktop_url}");
            $tx->max_websocket_size($relay->{max_websocket_size});
            $tx->on(finish => sub {
                $self->log->warn('Relay connection closed; reconnecting');
                $schedule_reconnect->();
            });
            ShowMeTheDesktop::Controller::Vnc::handle_vnc($self, $tx, 'text');
        });
    };
    Mojo::IOLoop->next_tick($connect);
}

1;
