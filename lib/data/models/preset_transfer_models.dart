enum PresetImportError {
  invalidJson,
  invalidField,
  unknownTool,
  unknownParameter,
}

class PresetImportException implements Exception {
  final PresetImportError code;
  final String detail;
  const PresetImportException(this.code, [this.detail = '']);
}
