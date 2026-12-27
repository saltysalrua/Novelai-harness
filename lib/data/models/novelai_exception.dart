/// NovelAI 官方服务调用异常（凭证缺失、HTTP 错误、Vibe 编码或 ZIP 解包失败）。
class NovelAiException implements Exception {
  final String message;

  /// HTTP 状态码（非 HTTP 错误时为 null）
  final int? statusCode;

  const NovelAiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}
