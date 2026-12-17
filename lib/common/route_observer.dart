import 'package:flutter/widgets.dart';

/// Global route observer so a page can react when a route pushed on top of it is
/// popped (`RouteAware.didPopNext`). Used by Collections to reload after the
/// create / camera flow closes, so newly added avatars show up immediately.
final RouteObserver<PageRoute<dynamic>> routeObserver =
    RouteObserver<PageRoute<dynamic>>();
