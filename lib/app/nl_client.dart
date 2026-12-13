import 'package:gym_engine/gym_engine.dart' as eng;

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
  if (!Features.coachNl) return null;
  final http = NlHttp(baseUrl: kNlUrl);
  final store = FileNlTokenStore('$supportDir/coach_link');
  return (client: HttpNlClient(http, store), link: NlLink(http, store));
}
