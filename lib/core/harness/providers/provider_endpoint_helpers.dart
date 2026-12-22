/// 判断配置端点是否为 Google Interactions API (`/interactions`)。
bool isInteractionsEndpoint(String baseUrl) {
  final endpoint = baseUrl.trim();
  return endpoint.endsWith('/interactions') ||
      endpoint.endsWith('/interactions/');
}
