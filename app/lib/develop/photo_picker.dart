import 'package:flutter/services.dart';

/// Lets the user choose a photo from the phone. Returns a readable file path, or null if cancelled.
abstract class PhotoPicker {
  Future<String?> pick();
}

/// System document picker (MainActivity.kt, channel charmcam/pick).
class AndroidPhotoPicker implements PhotoPicker {
  static const _ch = MethodChannel('charmcam/pick');
  @override
  Future<String?> pick() => _ch.invokeMethod<String>('image');
}
