# auto_page must not render anything from outside the views directory.
# It used to: the request path was joined onto views without collapsing a
# leading '..', so /../private/secret.tt - or enough '..' to reach the
# filesystem root - was read and rendered, under any template engine.
use strict;
use warnings;
use Test::More import => ['!pass'];
use Dancer::Test;
use Dancer::ModuleLoader;
use File::Path qw(mkpath);
use File::Spec;
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
mkpath( [ map { File::Spec->catdir( $dir, @$_ ) }
    ['views'], [ 'views', 'sub' ], ['private'] ] );

sub spew {
    my ( $content, @path ) = @_;
    open my $fh, '>', File::Spec->catfile( $dir, @path ) or die $!;
    print $fh $content;
    close $fh;
}

spew( 'PUBLIC-PAGE',           'views',   'page.tt' );
spew( 'DEEP-PAGE',             'views',   'sub', 'deep.tt' );
spew( 'PRIVATE-OUTSIDE-VIEWS', 'private', 'secret.tt' );
spew( 'PRIVATE-NOTES',         'private', 'notes.txt' );

my $abs_private = File::Spec->catdir( $dir, 'private' );
# Exactly enough '..' to climb from views to the filesystem root.
my $depth   = () = File::Spec->catdir( $dir, 'views' ) =~ m{/[^/]+}g;
my $to_root = join '/', ('..') x $depth;

{
    package AutoPageTraversal;
    use Dancer;

    set auto_page => 1;
    set layout    => undef;
    set views     => File::Spec->catdir( $dir, 'views' );
}

my @refused = (
    '/../private/secret',
    '/../private/secret.tt',
    '/../private/notes.txt',
    '/sub/../../private/secret',
    '/..\\private\\secret',
    "/$to_root$abs_private/notes.txt",
    "/$abs_private/secret",
);

my @engines = ('simple');
push @engines, 'template_toolkit'
    if Dancer::ModuleLoader->load('Template');

for my $engine (@engines) {
    Dancer::set( template => $engine );

    response_content_like [ GET => '/page' ], qr/PUBLIC-PAGE/,
        "$engine: a page inside views is still served";
    response_content_like [ GET => '/sub/deep' ], qr/DEEP-PAGE/,
        "$engine: as is one in a subdirectory of views";

    for my $path (@refused) {
        my $response = dancer_response( GET => $path );
        is $response->status, 404, "$engine: $path is refused";
        unlike $response->content, qr/PRIVATE/,
            "$engine: ... and nothing outside views is rendered";
    }
}

done_testing;
