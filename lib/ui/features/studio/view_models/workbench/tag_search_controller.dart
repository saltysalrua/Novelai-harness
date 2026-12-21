import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/danbooru_search_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';

/// 标签词典查询与在线语义补全控制器：
/// 封装 `TagDictionaryService` 与 `DanbooruSearchService`，
/// 使提示词编辑器、标签自动补全浮层与标签浏览器不直接依赖底层服务。
class TagSearchController {
  const TagSearchController();

  static const TagSearchController shared = TagSearchController();

  int get dictionaryRevision => TagDictionaryService.instance.revision;

  DanbooruTagCategory? categoryOf(String name) =>
      TagDictionaryService.instance.categoryOf(name);

  Future<List<TagSuggestion>> searchOfflineTags(
    String query, {
    int limit = 8,
  }) => TagDictionaryService.instance.search(query, limit: limit);

  bool isCjkQuery(String query) =>
      DanbooruSearchService.instance.isCjkQuery(query);

  bool get isOnlineSemanticEnabled =>
      DanbooruSearchService.instance.autocompleteOnlineSemanticEnabled;

  Future<List<TagSuggestion>> searchOnlineTags(
    String query, {
    int limit = 8,
  }) async {
    final online = await DanbooruSearchService.instance.searchTags(
      query,
      limit: limit,
      useSegmentation: false,
      allowRerank: false,
    );
    return [for (final r in online) r.toTagSuggestion()];
  }
}
