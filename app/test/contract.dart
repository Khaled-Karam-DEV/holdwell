import 'dart:convert';
import 'dart:io';

/// A file from contract/, which the web code and the real migration wrote.
Map<String, dynamic> contract(String name) => jsonDecode(File('../contract/$name.json').readAsStringSync()) as Map<String, dynamic>;

DateTime ms(Object? v) => DateTime.fromMillisecondsSinceEpoch(v as int, isUtc: true);
DateTime day(Object? v) => DateTime.parse('${v}T00:00:00Z');
