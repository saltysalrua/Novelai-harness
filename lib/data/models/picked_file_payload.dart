import 'dart:typed_data';

/// File filter category exposed across UI and ViewModel layers without coupling
/// presentation code to `package:file_picker`.
enum PickedFileKind { custom, image, any }

/// Plain payload returned by [LocalFilePickerService] for picked files.
class PickedFilePayload {
  final String name;
  final String? path;
  final Uint8List? bytes;

  const PickedFilePayload({required this.name, this.path, this.bytes});

  bool get hasBytes => bytes != null && bytes!.isNotEmpty;
}
