import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/data/supabase_repo.dart';
import 'package:holdwell/data/types.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('validateSupabaseUrl enforces https in release and allows local http in debug', () {
    expect(() => validateSupabaseUrl('http://10.0.2.2:54321', isRelease: true), throwsArgumentError);
    expect(() => validateSupabaseUrl('ftp://example.com', isRelease: false), throwsArgumentError);
    expect(() => validateSupabaseUrl('not a url', isRelease: false), throwsArgumentError);
    expect(() => validateSupabaseUrl('http://10.0.2.2:54321', isRelease: false), returnsNormally);
    expect(() => validateSupabaseUrl('https://abc.supabase.co', isRelease: true), returnsNormally);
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
}
