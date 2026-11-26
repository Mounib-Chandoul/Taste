/// Native (Android/desktop) local artwork: read an embedded cover from disk.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';

ImageProvider? localArtworkProvider(String? path) {
  if (path == null || path.isEmpty || path.contains('://')) return null;
  return FileImage(File(path));
}
