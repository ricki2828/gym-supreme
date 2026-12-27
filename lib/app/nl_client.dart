import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;

import 'best_sync.dart';
import 'coach_sync.dart';
import 'feature_flags.dart';
import 'nl_http.dart';
import 'nl_link.dart';

/// The companion server: a hostname only, no secret (the same host Run
/// Supreme's companion uses). Override with `--dart-define=GS_NL_URL=` for
/// a test server. The device token is NEVER in the build: it comes from
/// linking this phone at runtime (Settings, "Link coach") and is kept in
/// [FileNlTokenStore].
const String kNlUrl = String.fromEnvironment(
  'GS_NL_URL',
  defaultValue: 'https://companion.taiaroa.xyz',
);

/// What the app wires: the link flow and the client share one token store and
/// one [NlHttp]. Null pair when the flag is off.
({eng.NlClient client, NlLinkApi link})? nlForBuild(String supportDir) {
  if (!Features.coachNl && !Features.coachSync && !Features.bestSync) {
    return null;
  }
  final store = FileNlTokenStore('$supportDir/coach_link');
  // Two NlHttp instances on purpose: [NlHttp.abort] closes every request of
  // ITS instance, so Cancel on the sentence screen can never kill a link
  // request in flight (and the other way round).
  return (
    client: HttpNlClient(NlHttp(baseUrl: kNlUrl), store),
    link: NlLink(NlHttp(baseUrl: kNlUrl), store),
  );
}

/// Gives the shared server key back only when nothing else still uses it:
/// the sentence box (when in the build), [coachSync] or [bestSync].
Future<bool> Function()? sharedUnlink({
  required NlLinkApi? link,
  required bool coachNl,
  CoachSync? Function()? coachSync,
  BestSync? Function()? bestSync,
}) {
  if (link == null || coachNl) return null;
  return () async {
    final c = coachSync?.call();
    if (c != null && (c.on || c.removing)) return false;
    final b = bestSync?.call();
    if (b != null && (b.on || b.removing)) return false;
    return link.unlink();
  };
}

/// Null when the flag is off. Same key as [nlForBuild], its own [NlHttp].
CoachSync? coachSyncForBuild(
  String supportDir, {
  required eng.HistoryStore store,
  required eng.Catalog catalog,
  required Future<bool> Function()? unlink,
}) {
  if (!Features.coachSync) return null;
  return CoachSync(
    http: NlHttp(baseUrl: kNlUrl),
    tokens: FileNlTokenStore('$supportDir/coach_link'),
    store: store,
    catalog: catalog,
    file: File('$supportDir/coach_sync.json'),
    unlink: unlink,
  );
}

/// Null when the flag is off. Same key as [nlForBuild], its own [NlHttp] and
/// its own state file.
BestSync? bestSyncForBuild(
  String supportDir, {
  required eng.HistoryStore store,
  required Future<bool> Function()? unlink,
}) {
  if (!Features.bestSync) return null;
  return BestSync(
    http: NlHttp(baseUrl: kNlUrl),
    tokens: FileNlTokenStore('$supportDir/coach_link'),
    store: store,
    file: File('$supportDir/best_sync.json'),
    unlink: unlink,
  );
}
