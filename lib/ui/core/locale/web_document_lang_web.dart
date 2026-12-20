import 'dart:js_interop';

@JS('document.documentElement')
external _HtmlElement? get _documentElement;

extension type _HtmlElement(JSObject _) implements JSObject {
  external String get lang;
  external set lang(String value);
}

/// Updates `document.documentElement.lang` on web when [languageTag] changes.
void setWebDocumentLang(String languageTag) {
  final trimmed = languageTag.trim();
  if (trimmed.isEmpty) return;
  final root = _documentElement;
  if (root != null && root.lang != trimmed) {
    root.lang = trimmed;
  }
}
