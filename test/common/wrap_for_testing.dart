import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';
import 'package:avatarx/common/theme.dart';
import 'package:avatarx/l10n/app_localizations.dart';

Widget wrapForTesting({GoRouter? router, required Widget child}) {
  final app = MaterialApp(
    theme: appTheme,
    localizationsDelegates: const [AppLocalizations.delegate],
    home: child,
  );

  return router == null ? app : InheritedGoRouter(goRouter: router, child: app);
}
