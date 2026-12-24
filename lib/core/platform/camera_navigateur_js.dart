import 'dart:js_interop';

@JS('shoptrackArreterCamera')
external JSFunction? get _arreter;

void arreterCameraNavigateur() => _arreter?.callAsFunction();
