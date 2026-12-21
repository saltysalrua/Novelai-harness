import 'dart:ui';

import 'package:novelai_harness/ui/core/locale/web_document_lang_stub.dart'
    if (dart.library.js_interop) 'web_document_lang_web.dart'
    as platform;

/// Resolves a non-empty BCP 47 language tag from [resolvedLocale] or
/// [fallbackLocale]. Returns `null` only if neither locale provides a
/// language code.
String? resolveWebDocumentLangTag(
  Locale? resolvedLocale, {
  Locale? fallbackLocale,
}) {
  final effective = resolvedLocale ?? fallbackLocale;
  if (effective == null) return null;
  final tag = effective.toLanguageTag().trim();
  if (tag.isEmpty || tag == 'und') return null;
  return tag;
}

/// Syncs `document.documentElement.lang` on web targets with the active
/// Flutter [Locale]. No-op on non-web platforms.
void syncWebDocumentLang(Locale? resolvedLocale, {Locale? fallbackLocale}) {
  final tag = resolveWebDocumentLangTag(
    resolvedLocale,
    fallbackLocale: fallbackLocale,
  );
  if (tag == null) return;
  platform.setWebDocumentLang(tag);
}
