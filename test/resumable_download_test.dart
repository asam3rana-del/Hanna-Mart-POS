// Naya (asal sockets) — pakka green hone tak `smoke` group mein (build ka alag, na rokne wala qadam).
@Tags(['smoke'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/services/resumable_download.dart';

/// Update download ka resume asal local HTTP server par: Range, redirect, beech mein toota net, cancel, sha.
void main() {
  final data = Uint8List.fromList(List<int>.generate(200000, (i) => (i * 7 + 3) % 251));
  final sha = crypto.sha256.convert(data).toString();

  late HttpServer server;
  late Directory dir;
  late HttpClient client;
  var honourRange = true;
  var dropAfter = -1; // itne bytes ke baad connection tod do (net gaya)
  final ranges = <String?>[];

  setUp(() async {
    honourRange = true;
    dropAfter = -1;
    ranges.clear();
    dir = await Directory.systemTemp.createTemp('ah_dl_');
    client = HttpClient();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      if (req.uri.path == '/redirect') {
        res.statusCode = HttpStatus.found;
        res.headers.set(HttpHeaders.locationHeader, '/file');
        await res.close();
        return;
      }
      final range = req.headers.value(HttpHeaders.rangeHeader);
      ranges.add(range);
      var start = 0;
      if (range != null && honourRange) {
        start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        if (start >= data.length) {
          res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          await res.close();
          return;
        }
        res.statusCode = HttpStatus.partialContent;
      }
      final body = data.sublist(start);
      res.contentLength = body.length;
      if (dropAfter > 0 && dropAfter < body.length) {
        // Content-Length poora, bytes adhoore => connection toot-ta hai (jaise net chala gaya).
        res.add(body.sublist(0, dropAfter));
        try {
          await res.flush();
          await res.close();
        } catch (_) {}
        return;
      }
      res.add(body);
      await res.close();
    });
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  Uri url([String path = '/file']) => Uri.parse('http://127.0.0.1:${server.port}$path');
  File target() => File('${dir.path}/hanna-mart-update-9.apk');

  test('planResume', () {
    expect(planResume(status: 206, have: 10, contentLength: 90)!.mode, ResumeMode.append);
    expect(planResume(status: 206, have: 10, contentLength: 90)!.total, 100);
    expect(planResume(status: 200, have: 10, contentLength: 100)!.mode, ResumeMode.restart);
    expect(planResume(status: 416, have: 100, contentLength: 0)!.mode, ResumeMode.alreadyComplete);
    expect(planResume(status: 404, have: 0, contentLength: 0), isNull);
    expect(planResume(status: 206, have: 0, contentLength: 5), isNull); // Range bheja hi nahi tha
  });

  test('seedha download + sha; .part nahi bachti', () async {
    final f = await downloadResumable(client: client, url: url(), target: target(), sha256: sha);
    expect(await f!.readAsBytes(), data);
    expect(await File('${target().path}.part').exists(), isFalse);
  });

  test('net beech mein toota => .part bachi; agli dafa Range se AAGE (shuru se nahi)', () async {
    dropAfter = 50000;
    await expectLater(downloadResumable(client: client, url: url(), target: target(), sha256: sha), throwsA(anything));
    final part = File('${target().path}.part');
    expect(await part.exists(), isTrue);
    final have = await part.length();
    expect(have, greaterThan(0));

    dropAfter = -1;
    final f = await downloadResumable(client: client, url: url(), target: target(), sha256: sha);
    expect(ranges.last, 'bytes=$have-');
    expect(await f!.readAsBytes(), data);
  });

  test('redirect ke baad bhi Range jata hai', () async {
    await File('${target().path}.part').writeAsBytes(data.sublist(0, 1000));
    final f = await downloadResumable(client: client, url: url('/redirect'), target: target(), sha256: sha);
    expect(ranges.last, 'bytes=1000-');
    expect(await f!.readAsBytes(), data);
  });

  test('server Range na maane (200) => shuru se, file kharab nahi', () async {
    honourRange = false;
    await File('${target().path}.part').writeAsBytes(data.sublist(0, 1000));
    final f = await downloadResumable(client: client, url: url(), target: target(), sha256: sha);
    expect(await f!.readAsBytes(), data);
  });

  test('.part pehle hi poori (416) => bina download ke tayyar', () async {
    await File('${target().path}.part').writeAsBytes(data);
    final f = await downloadResumable(client: client, url: url(), target: target(), sha256: sha);
    expect(await f!.readAsBytes(), data);
  });

  test('poori file pehle se (sha sahi) => koi request nahi', () async {
    await target().writeAsBytes(data);
    final f = await downloadResumable(client: client, url: url(), target: target(), sha256: sha);
    expect(f!.path, target().path);
    expect(ranges, isEmpty);
  });

  test('sha ghalat => install nahi, .part mit jati', () async {
    await expectLater(downloadResumable(client: client, url: url(), target: target(), sha256: 'abc'),
        throwsA(isA<FormatException>()));
    expect(await File('${target().path}.part').exists(), isFalse);
    expect(await target().exists(), isFalse);
  });

  test('cancel => null aur .part mit jati', () async {
    final f = await downloadResumable(client: client, url: url(), target: target(), sha256: sha, isCancelled: () => true);
    expect(f, isNull);
    expect(await File('${target().path}.part').exists(), isFalse);
  });
}
