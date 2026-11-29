#!/usr/bin/perl
# Hosts Brim's media bridge. Apple's perl may read system-wide Now Playing data, so
# Brim runs:  /usr/bin/perl media-bridge.pl /path/to/libBrimMediaBridge.dylib
# and talks to the library over stdin/stdout (see BrimMediaBridge.m).
use strict;
use warnings;
use DynaLoader;

my $library = shift @ARGV or die "usage: media-bridge.pl <libBrimMediaBridge.dylib>\n";

my $handle = DynaLoader::dl_load_file($library, 0)
    or die "brim media bridge: cannot load $library: " . DynaLoader::dl_error() . "\n";
my $entry = DynaLoader::dl_find_symbol($handle, 'brim_stream')
    or die "brim media bridge: entry point not found\n";

DynaLoader::dl_install_xsub('main::brim_stream', $entry);
brim_stream();
