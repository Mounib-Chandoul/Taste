/// Web/stub fallback: on-device MediaStore artwork is not available off-device.
library;

import 'package:flutter/widgets.dart';

ImageProvider? localArtworkProvider(String? path) => null;
