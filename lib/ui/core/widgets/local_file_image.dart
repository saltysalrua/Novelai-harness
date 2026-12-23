import 'dart:io';

import 'package:flutter/painting.dart';

/// Shared UI image helper for creating a [FileImage] from a local file path
/// without requiring feature widgets to import `dart:io`.
ImageProvider localFileImageProvider(String path) => FileImage(File(path));
