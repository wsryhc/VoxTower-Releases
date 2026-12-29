// Run from apps/client with the chosen IPv4, bundled core and web path.
// Does not open audio devices. No real invitation is printed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:voxtower/lan_native.dart';
import 'package:web_socket_channel/io.dart';

Future<void> main(List<String> args) async {
  final server = await LanHost.start(args[0], core: args[1], web: args[2]);
  final channels = <IOWebSocketChannel>[];
  try {
    final wrong = pinnedChannel(server.site, '0' * 43);
    wrong.stream.listen((_) {}, onError: (Object _) {});
    bool rejected = false;
    try {
      await wrong.ready;
    } catch (_) {
      rejected = true;
    }
    if (!rejected) throw StateError('unexpected certificate accepted');
    final host = IOWebSocketChannel.connect('ws://127.0.0.1:8788/v1/events');
    final phone = pinnedChannel(server.site, server.pin);
    final web = IOWebSocketChannel.connect(
      'ws://127.0.0.1:8788/v1/events',
      headers: {'Origin': 'http://127.0.0.1:8788'},
    );
    channels.addAll([host, phone, web]);
    final streams = {
      for (final channel in channels) channel: StreamIterator(channel.stream),
    };
    Future<Map> read(IOWebSocketChannel c, String expected) async {
      final iter = streams[c]!;
      if (!await iter.moveNext().timeout(const Duration(seconds: 4))) {
        throw StateError('disconnected');
      }
      final data = jsonDecode(iter.current as String) as Map;
      if (data['type'] != expected) throw StateError('expected $expected');
      return data;
    }

    for (final channel in channels) {
      await channel.ready;
    }
    host.sink.add(jsonEncode({'type': 'create', 'name': 'Host'}));
    final invite = (await read(host, 'created'))['invite'];
    for (final guest in [phone, web]) {
      guest.sink.add(
        jsonEncode({
          'type': 'join',
          'name': guest == phone ? 'Android' : 'Web',
          'invite': invite,
        }),
      );
      final request = await read(host, 'request');
      await read(guest, 'waiting');
      host.sink.add(jsonEncode({'type': 'accept', 'to': request['id']}));
      await read(guest, 'joined');
      await read(host, 'offerTo');
    }
    stdout.writeln(
      'PASS: mismatched pin rejected, pinned app and local web share host',
    );
  } finally {
    for (final c in channels) {
      unawaited(c.sink.close());
    }
    await server.close();
  }
  final next = await LanHost.start(args[0], core: args[1], web: args[2]);
  try {
    if (next.pin == server.pin) throw StateError('identity reused');
    stdout.writeln('PASS: port released and new room has fresh certificate');
  } finally {
    await next.close();
  }
}
