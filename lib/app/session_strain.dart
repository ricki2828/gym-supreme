import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

// STUB (fail-first commit): signatures only, no behaviour. Replaced next commit.
const int kSessionStrainVersion = 1;
const int kStrainSkewSec = 300;
const int kStrainMaxSessionSec = 24 * 3600;
const int kStrainKeepDays = 120;
const int kStrainWaitingMs = 24 * 3600 * 1000;

@immutable
class SessionStrain {
  const SessionStrain({
    required this.id,
    required this.startTs,
    required this.endTs,
    required this.strain,
    required this.covered,
    required this.isFinal,
    required this.scoredAt,
    this.avgHr,
  });
  final String id;
  final int startTs;
  final int endTs;
  final double strain;
  final double covered;
  final int? avgHr;
  final bool isFinal;
  final int scoredAt;
  bool get approximate => false;
  String get label => '';
}

SessionStrain? decodeSessionStrain(
  Map<String, Object?> extras, {
  required int nowSec,
  String? app,
}) => null;

abstract class StrainStorage {
  Future<String?> read();
  Future<void> write(String json);
}

class MemoryStrainStorage implements StrainStorage {
  MemoryStrainStorage([this.text]);
  String? text;
  @override
  Future<String?> read() async => text;
  @override
  Future<void> write(String json) async => text = json;
}

class FileStrainStorage implements StrainStorage {
  FileStrainStorage(this.file);
  final File file;
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String json) async {}
}

class SessionStrainStore extends ChangeNotifier {
  SessionStrainStore._();
  bool hsInstalled = false;
  static Future<SessionStrainStore> open(
    StrainStorage storage, {
    int Function()? nowSec,
  }) async => SessionStrainStore._();
  SessionStrain? of(String id) => null;
  int get length => 0;
  Future<bool> apply(SessionStrain s) async => false;
  SessionStrain? remove(String id) => null;
}

class StrainEntry {
  const StrainEntry(this.seq, this.json);
  final int seq;
  final String json;
}

abstract class StrainTransport {
  Future<List<StrainEntry>> peek();
  Future<void> ack(int throughSeq);
  Future<bool> hsInstalled();
  set onPoke(void Function()? fn);
}

class ChannelStrainTransport implements StrainTransport {
  @override
  set onPoke(void Function()? fn) {}
  @override
  Future<List<StrainEntry>> peek() async => const [];
  @override
  Future<void> ack(int throughSeq) async {}
  @override
  Future<bool> hsInstalled() async => false;
}

class SessionStrainSync {
  SessionStrainSync({
    required this.store,
    required this.transport,
    int Function()? nowSec,
  });
  final SessionStrainStore store;
  final StrainTransport transport;
  Future<void> start() async {}
  Future<int> drain() async => 0;
}

bool strainWaiting({
  required SessionStrain? strain,
  required bool hsInstalled,
  required int endedAtMs,
  required int nowMs,
}) => true;
