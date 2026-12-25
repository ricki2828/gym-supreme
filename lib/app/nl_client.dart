import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;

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
  if (!Features.coachNl && !Features.coachSync) return null;
  final store = FileNlTokenStore('$supportDir/coach_link');
  // Two NlHttp instances on purpose: [NlHttp.abort] closes every request of
  // ITS instance, so Cancel on the sentence screen can never kill a link
  // request in flight (and the other way round).
  return (
    client: HttpNlClient(NlHttp(baseUrl: kNlUrl), store),
    link: NlLink(NlHttp(baseUrl: kNlUrl), store),
  );
}

/// Null when the flag is off. Same key as [nlForBuild], its own [NlHttp].
CoachSync? coachSyncForBuild(
  String supportDir, {
  required eng.HistoryStore store,
  required eng.Catalog catalog,
  required NlLinkApi? link,
}) {
  if (!Features.coachSync) return null;
  return CoachSync(
    http: NlHttp(baseUrl: kNlUrl),
    tokens: FileNlTokenStore('$supportDir/coach_link'),
    store: store,
    catalog: catalog,
    file: File('$supportDir/coach_sync.json'),
    // The sentence box still needs the key.
    unlink: Features.coachNl ? null : link?.unlink,
  );
}
