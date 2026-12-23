import 'package:material_ui/material_ui.dart';

/// Global route observer used by inline trailer overlays to stop playback as
/// soon as another route covers the screen and to re-arm when it is revealed
/// again (unless the trailer already played for that media).
final RouteObserver<ModalRoute<dynamic>> trailerRouteObserver =
    RouteObserver<ModalRoute<dynamic>>();
