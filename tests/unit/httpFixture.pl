#!/usr/bin/env perl
##
# Copyright (C) 2019-2027 LinkedData.Center srl (https://LinkedData.Center/)
# See the LICENSE file in the project root directory for licensing terms.
###

use strict;
use warnings;
use IO::Socket::INET;

my ($port_file, $seq_file, $bodies_dir) = @ARGV;
die "usage: httpFixture.pl PORT_FILE SEQ_FILE BODIES_DIR\n"
    unless defined $bodies_dir;

my @responses;
open my $seq, '<', $seq_file or die "cannot read $seq_file: $!";
while (my $line = <$seq>) {
    chomp $line;
    next if $line =~ /^\s*$/;
    my ($status, $body_file) = split /\s+/, $line, 2;
    my $body = '';
    if (defined $body_file && length $body_file) {
        open my $bf, '<', $body_file or die "cannot read $body_file: $!";
        binmode $bf;
        local $/;
        $body = <$bf> // '';
        close $bf;
    }
    push @responses, [$status, $body];
}
close $seq;
die "no responses configured\n" unless @responses;

my $server = IO::Socket::INET->new(
    LocalAddr => '127.0.0.1',
    LocalPort => 0,
    Proto     => 'tcp',
    Listen    => 16,
    ReuseAddr => 1,
) or die "cannot listen: $!";

my $port = $server->sockport;
open my $pf, '>', $port_file or die "cannot write $port_file: $!";
print $pf "$port\n";
close $pf;

$SIG{TERM} = sub { exit 0 };
$SIG{INT}  = sub { exit 0 };

my $count = 0;
while (my $client = $server->accept) {
    binmode $client;
    $client->autoflush(1);

    my %headers;
    my $request_line;
    while (my $line = <$client>) {
        $line =~ s/\r?\n$//;
        if (!defined $request_line) {
            $request_line = $line;
        }
        last if $line eq '';
        if ($line =~ /^([^:]+):\s*(.*)$/) {
            $headers{lc $1} = $2;
        }
    }

    if (($headers{'expect'} // '') =~ /100-continue/i) {
        print $client "HTTP/1.1 100 Continue\r\n\r\n";
    }

    my $body = '';
    my $transfer_encoding = lc($headers{'transfer-encoding'} // '');
    if ($transfer_encoding =~ /chunked/) {
        while (1) {
            my $line = <$client>;
            last unless defined $line;
            $line =~ s/\r?\n$//;
            $line =~ s/;.*//;
            $line =~ s/\s//g;
            my $size = hex($line);
            if ($size == 0) {
                my $trailer;
                while (defined($trailer = <$client>)) {
                    $trailer =~ s/\r?\n$//;
                    last if $trailer eq '';
                }
                last;
            }
            my $remaining = $size;
            while ($remaining > 0) {
                my $buf = '';
                my $n = read($client, $buf, $remaining);
                last unless $n;
                $body .= $buf;
                $remaining -= $n;
            }
            my $crlf = <$client>;
        }
    } elsif (exists $headers{'content-length'}) {
        my $remaining = $headers{'content-length'};
        $remaining =~ s/\s//g;
        $remaining += 0;
        while ($remaining > 0) {
            my $buf = '';
            my $n = read($client, $buf, $remaining);
            last unless $n;
            $body .= $buf;
            $remaining -= $n;
        }
    }

    $count++;
    if (open my $body_file, '>', "$bodies_dir/$count.body") {
        binmode $body_file;
        print $body_file $body;
        close $body_file;
    }

    my $response = $responses[$count - 1] // $responses[-1];
    my ($status, $response_body) = @$response;
    my $reason = $status == 200 ? 'OK'
               : $status == 503 ? 'Service Unavailable'
               : 'Error';
    my $payload = "HTTP/1.1 $status $reason\r\n"
                . "Content-Type: text/plain\r\n"
                . "Content-Length: " . length($response_body) . "\r\n"
                . "Connection: close\r\n\r\n"
                . $response_body;
    print $client $payload;
    close $client;
}
