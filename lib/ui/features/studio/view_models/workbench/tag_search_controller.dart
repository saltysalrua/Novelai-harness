import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/danbooru_search_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';

/// 标签词典查询与在线语义补全控制器：
/// 封装 `TagDictionaryService` 与 `DanbooruSearchService`，
/// 使提示词编辑器、标签自动补全浮层与标签浏览器不直接依赖底层服务。
class TagSearchController {
  TagSearchController({
    TagDictionaryService? tagDictionaryService,
    DanbooruSearchService? danbooruSearchService,
  }) : _tagDictionaryService =
           tagDictionaryService ?? TagDictionaryService.instance,
       _danbooruSearchService =
           danbooruSearchService ?? DanbooruSearchService.instance;

  final TagDictionaryService _tagDictionaryService;
  final DanbooruSearchService _danbooruSearchService;

  int get dictionaryRevision => _tagDictionaryService.revision;

  DanbooruTagCategory? categoryOf(String name) =>
      _tagDictionaryService.categoryOf(name);

  Future<List<TagSuggestion>> searchOfflineTags(
    String query, {
    int limit = 8,
  }) => _tagDictionaryService.search(query, limit: limit);

  bool isCjkQuery(String query) => _danbooruSearchService.isCjkQuery(query);

  bool get isOnlineSemanticEnabled =>
      _danbooruSearchService.autocompleteOnlineSemanticEnabled;

  Future<List<TagSuggestion>> searchOnlineTags(
    String query, {
    int limit = 8,
  }) async {
    final online = await _danbooruSearchService.searchTags(
      query,
      limit: limit,
      useSegmentation: false,
      allowRerank: false,
    );
    return [for (final r in online) r.toTagSuggestion()];
  }
}
