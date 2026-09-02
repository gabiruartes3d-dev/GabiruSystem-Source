import 'package:web/web.dart' as web;

void clearOAuthParametersFromAddressBar() {
  final parameters = Map<String, String>.from(Uri.base.queryParameters)
    ..remove('access_token')
    ..remove('oauth_ticket');
  // Passing null would preserve the current query. An empty map explicitly
  // removes the one-use OAuth ticket from browser history.
  final cleanUri = Uri.base.replace(queryParameters: parameters);
  web.window.history.replaceState(null, '', cleanUri.toString());
}
