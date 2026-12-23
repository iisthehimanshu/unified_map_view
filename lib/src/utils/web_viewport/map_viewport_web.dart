import 'dart:js_interop';

import 'map_viewport.dart';

@JS('document')
external _ParentNode get _document;

extension type _ParentNode(JSObject _) implements JSObject {
  external _Element? querySelector(String selectors);
}

extension type _Element(JSObject _) implements _ParentNode {
  external int get clientWidth;
  external int get clientHeight;
}

MapViewportState mapViewportState() {
  // MapLibre GL JS puts these classes on its container and canvas.
  final container = _document.querySelector('.maplibregl-map');
  // No map element to measure: never hold a camera update on a guess.
  if (container == null) return MapViewportState.ready;
  if (container.clientWidth == 0 || container.clientHeight == 0) {
    return MapViewportState.hidden;
  }
  final canvas = container.querySelector('.maplibregl-canvas');
  if (canvas == null) return MapViewportState.ready;
  return canvas.clientWidth == container.clientWidth &&
          canvas.clientHeight == container.clientHeight
      ? MapViewportState.ready
      : MapViewportState.stale;
}

@JS('window')
external _EventTarget get _window;

extension type _EventTarget(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction listener, bool capture);
  external void removeEventListener(String type, JSFunction listener, bool capture);
}

extension type _Event(JSObject _) implements JSObject {
  external _Node? get target;
}

extension type _Node(JSObject _) implements JSObject {
  external String? get nodeName;
}

void Function() listenForMapTouch(void Function() onTouch) {
  final listener = ((_Event event) {
    // Flutter's own elements are flutter-view, flt-glass-pane and the like.
    final name = event.target?.nodeName?.toLowerCase() ?? '';
    if (!name.startsWith('fl')) onTouch();
  }).toJS;
  const types = ['pointerdown', 'wheel'];
  for (final type in types) {
    _window.addEventListener(type, listener, true);
  }
  return () {
    for (final type in types) {
      _window.removeEventListener(type, listener, true);
    }
  };
}
