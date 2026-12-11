import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// The app's theme.
ThemeData gymAppTheme() => gymTheme();

/// The live workout keeps its own theme until it is redesigned.
class LiveTheme extends StatelessWidget {
  const LiveTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(data: gymTheme(), child: child);
}
