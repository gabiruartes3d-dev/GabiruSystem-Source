import 'package:web/web.dart' as web;

void clearOAuthTokenFromAddressBar() {
  final parameters = Map<String, String>.from(Uri.base.queryParameters)
    ..remove('access_token');
  // Passing null would preserve the current query. An empty map explicitly
  // removes it, so the bearer token never remains visible in browser history.
  final cleanUri = Uri.base.replace(queryParameters: parameters);
  web.window.history.replaceState(null, '', cleanUri.toString());
}
