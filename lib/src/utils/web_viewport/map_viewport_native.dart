import 'map_viewport.dart';

/// Native map views are sized by the platform; there is nothing to wait for.
MapViewportState mapViewportState() => MapViewportState.ready;

/// Native map views get their touches through Flutter.
void Function() listenForMapTouch(void Function() onTouch) => () {};
