import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

/// Update ka download jo RUK KAR AAGE CHALTA hai (app band / net gaya => agli dafa wahin se, shuru se nahi).
/// UI se azad — AppUpdate (progress dialog / notification) isi ko chalata hai; test/resumable_download_test.dart
/// asal local HTTP server par chalata hai.
///
///  * file `<target>.part` mein; `.part` pehle se ho to `Range: bytes=<size>-`.
///  * 206 => aage jodo; 200 => server ne Range nahi maana, shuru se; 416 => `.part` pehle hi poori thi.
///  * Redirect khud follow (GitHub release => doosra server), har qadam par Range dobara.
///  * Khatam: SHA-256 mile (diya ho to) => `.part` ka naam target. Na mile => `.part` mitao + ghalti.
///  * Net beech mein toote => `.part` rehti hai (agli dafa aage se). Sirf cancel par mitti hai.
enum ResumeMode { append, restart, alreadyComplete }

class ResumePlan {
  const ResumePlan(this.mode, this.total);
  final ResumeMode mode;

  /// Poori file ka size (bytes); -1 = maloom nahi.
  final int total;
}

/// Server ke jawab se faisla. null = ghalti (download nahi ho sakta). PURE.
ResumePlan? planResume({required int status, required int have, required int contentLength}) {
  if (status == 206 && have > 0) return ResumePlan(ResumeMode.append, contentLength > 0 ? have + contentLength : -1);
  if (status == 416 && have > 0) return ResumePlan(ResumeMode.alreadyComplete, have);
  if (status == 200) return ResumePlan(ResumeMode.restart, contentLength);
  return null;
}

/// GET, redirect khud follow taa ke `Range` header har qadam par jaye.
Future<HttpClientResponse> getFollowingRedirects(HttpClient client, Uri uri, {int from = 0}) async {
  var u = uri;
  for (var hop = 0; hop < 6; hop++) {
    final req = await client.getUrl(u);
    req.followRedirects = false;
    if (from > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
    final res = await req.close();
    if (res.isRedirect || (res.statusCode >= 301 && res.statusCode <= 308 && res.statusCode != 304)) {
      final loc = res.headers.value(HttpHeaders.locationHeader);
      await res.drain<void>();
      if (loc == null || loc.isEmpty) throw const HttpException('Redirect without location');
      u = u.resolve(loc);
      continue;
    }
    return res;
  }
  throw const HttpException('Too many redirects');
}

/// File poori aur sahi? [sha256] diya ho to wahi milao; na diya ho to khali na ho.
Future<bool> fileMatchesSha(File f, String sha256) async {
  try {
    if (!await f.exists() || await f.length() <= 0) return false;
    if (sha256.isEmpty) return true;
    final digest = await crypto.sha256.bind(f.openRead()).first;
    return digest.toString() == sha256.toLowerCase();
  } catch (_) {
    return false;
  }
}

/// [target] tak download. Kamyab => file; [isCancelled] true hua => null (`.part` mit gayi); ghalti => throw.
Future<File?> downloadResumable({
  required HttpClient client,
  required Uri url,
  required File target,
  String sha256 = '',
  bool Function()? isCancelled,
  Future<void> Function(int got, int total)? onProgress,
}) async {
  // Pehle se poori download hui file (app band ho gayi thi, install nahi hua tha).
  if (await target.exists()) {
    if (await fileMatchesSha(target, sha256)) return target;
    try {
      await target.delete();
    } catch (_) {}
  }
  final part = File('${target.path}.part');
  var have = await part.exists() ? await part.length() : 0;
  final res = await getFollowingRedirects(client, url, from: have);
  final plan = planResume(status: res.statusCode, have: have, contentLength: res.contentLength);
  if (plan == null) {
    await res.drain<void>();
    throw HttpException('HTTP ${res.statusCode}');
  }
  if (plan.mode == ResumeMode.alreadyComplete) {
    await res.drain<void>();
  } else {
    if (plan.mode == ResumeMode.restart) have = 0;
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var got = have;
    var cancelled = false;
    try {
      await for (final chunk in res) {
        if (isCancelled?.call() ?? false) {
          cancelled = true;
          break;
        }
        sink.add(chunk);
        got += chunk.length;
        if (onProgress != null) await onProgress(got, plan.total);
      }
    } finally {
      await sink.close();
    }
    if (cancelled) {
      try {
        await part.delete();
      } catch (_) {}
      return null;
    }
    if (plan.total > 0 && got != plan.total) {
      // Adhoori file rehne do — agli dafa wahin se aage.
      throw const HttpException('Download incomplete (internet dropped) — it will continue from here next time');
    }
  }
  if (!await fileMatchesSha(part, sha256)) {
    try {
      await part.delete();
    } catch (_) {}
    throw const FormatException('Downloaded file does not match (sha256) — not installed.');
  }
  if (await target.exists()) await target.delete();
  return part.rename(target.path);
}
