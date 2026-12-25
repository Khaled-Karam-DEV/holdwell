import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/supabase_repo.dart';
import 'package:holdwell/data/types.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('validateSupabaseUrl enforces https in release and allows local http in debug', () {
    expect(() => validateSupabaseUrl('http://10.0.2.2:54321', isRelease: true), throwsArgumentError);
    expect(() => validateSupabaseUrl('ftp://example.com', isRelease: false), throwsArgumentError);
    expect(() => validateSupabaseUrl('not a url', isRelease: false), throwsArgumentError);
    expect(() => validateSupabaseUrl('http://10.0.2.2:54321', isRelease: false), returnsNormally);
    expect(() => validateSupabaseUrl('https://abc.supabase.co', isRelease: true), returnsNormally);
  });

  test('only a build with neither an address nor a key is the demo', () {
    expect(isDemoBuild(url: '', key: ''), isTrue);
    for (final (url, key) in [('https://abc.supabase.co', ''), ('', 'k'), ('https://abc.supabase.co', 'k')]) {
      expect(isDemoBuild(url: url, key: key), isFalse, reason: '"$url" "$key"');
    }
  });

  test('mapSupabaseError distinguishes refusals, offline, and unknown database errors', () {
    final taken = mapSupabaseError(const PostgrestException(message: 'taken', code: 'P0001'));
    expect(taken, isA<Refused>().having((e) => e.problem, 'problem', Problem.taken));

    final noRight = mapSupabaseError(const PostgrestException(message: 'permission denied', code: '42501'));
    expect(noRight, isA<Refused>().having((e) => e.problem, 'problem', Problem.notAllowed));

    // Unknown DB error MUST stay non-Refused so UI never lies with "no connection".
    final odd = mapSupabaseError(const PostgrestException(message: 'column "x" does not exist', code: '42703'));
    expect(odd, isNot(isA<Refused>()));
    expect(odd, isA<PostgrestException>());

    // Network/timeout/5xx -> offline.
    expect(
      mapSupabaseError(AuthRetryableFetchException(message: 'SocketException: Failed host lookup')),
      isA<Refused>().having((e) => e.problem, 'problem', Problem.offline),
    );
    expect(
      mapSupabaseError(const SocketException('unreachable')),
      isA<Refused>().having((e) => e.problem, 'problem', Problem.offline),
    );
    expect(
      mapSupabaseError(TimeoutException('slow')),
      isA<Refused>().having((e) => e.problem, 'problem', Problem.offline),
    );
    expect(
      mapSupabaseError(const AuthException('upstream', statusCode: '503')),
      isA<Refused>().having((e) => e.problem, 'problem', Problem.offline),
    );
    expect(
      mapSupabaseError(const AuthException('invalid', statusCode: '401')),
      isA<Refused>().having((e) => e.problem, 'problem', Problem.notAllowed),
    );
  });

  test('only a question that never got a connection surely changed nothing', () {
    for (final (error, sent) in <(Object, bool)>[
      (const SocketException("Failed host lookup: 'example.com'", osError: OSError('No address', 7)), false),
      (const SocketException('Connection failed', osError: OSError('Network is unreachable', 101)), false),
      (const SocketException('Connection refused', osError: OSError('Connection refused', 111)), false),
      (const HandshakeException('no certificate'), false),
      (AuthRetryableFetchException(message: 'no way to sign in again'), false),
      (const SocketException('Read failed', osError: OSError('Connection reset by peer', 104)), true),
      (const SocketException('Write failed', osError: OSError('Broken pipe', 32)), true),
      (const SocketException('Software caused connection abort', osError: OSError('', 103)), true),
      (const HttpException('Connection closed before full header was received'), true),
      (TimeoutException('slow'), true),
      (http.ClientException('Connection closed while receiving data'), true),
      (const AuthException('upstream', statusCode: '503'), true),
      (const PostgrestException(message: '<html>', code: '502'), true),
    ]) {
      expect(mapSupabaseError(error), isA<Refused>().having((e) => (e.problem, e.sent), 'sent', (Problem.offline, sent)), reason: '$error');
    }
  });
}
