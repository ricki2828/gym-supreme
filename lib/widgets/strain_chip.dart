import 'package:flutter/material.dart';

import '../app/session_strain.dart';

// STUB (fail-first commit): draws nothing. Replaced next commit.
class StrainChip extends StatelessWidget {
  const StrainChip({super.key, required this.strain});
  final SessionStrain strain;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class StrainWaitingNote extends StatelessWidget {
  const StrainWaitingNote({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
