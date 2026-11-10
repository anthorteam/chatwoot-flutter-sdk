// F9: measures which packages are reachable from the client entry points.
//
// The session library (`chatwoot_session.dart`) must not reach riverpod nor the
// WebView widget; `chatwoot_client.dart` (for `ChatwootClient.fromSession`)
// must not reach the WebView widget. riverpod stays in `chatwoot_client.dart`
// because the legacy `ChatwootClient.create` and the public
// `providerContainerMap` are built on `ProviderContainer`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// Every `package:` uri reachable from [entry] through this package's files.
Set<String> reachablePackages(String entry) {
  final seen = <String>{};
  final packages = <String>{};
  final pending = <String>[File(entry).absolute.path];
  while (pending.isNotEmpty) {
    final path = pending.removeLast();
    if (!seen.add(path)) continue;
    final file = File(path);
    if (!file.existsSync()) continue;
    for (final match in _directive.allMatches(file.readAsStringSync())) {
      final uri = match.group(1)!;
      if (uri.startsWith('package:chatwoot_client_sdk/')) {
        pending.add(
          File(
            'lib/${uri.substring('package:chatwoot_client_sdk/'.length)}',
          ).absolute.path,
        );
      } else if (uri.startsWith('package:')) {
        packages.add(uri.substring(8).split('/').first);
      } else if (!uri.startsWith('dart:')) {
        pending.add(File.fromUri(file.uri.resolve(uri)).absolute.path);
      }
    }
  }
  return packages;
}

void main() {
  test('the session library reaches neither riverpod nor the WebView', () {
    final packages = reachablePackages('lib/chatwoot_session.dart');

    expect(packages, contains('dio'), reason: 'control: the walk works');
    expect(packages, isNot(contains('riverpod')));
    expect(packages, isNot(contains('flutter_inappwebview')));
  });

  test('chatwoot_client.dart does not reach the WebView widget', () {
    final packages = reachablePackages('lib/chatwoot_client.dart');

    expect(packages, contains('riverpod'), reason: 'legacy ChatwootClient');
    expect(packages, isNot(contains('flutter_inappwebview')));
    expect(packages, isNot(contains('url_launcher')));
  });

  test('control: the full barrel still exports the WebView widget', () {
    expect(
      reachablePackages('lib/chatwoot_client_sdk.dart'),
      contains('flutter_inappwebview'),
    );
  });
}
