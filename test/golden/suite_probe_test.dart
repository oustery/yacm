// TEMPORARY CI diagnostic: runs every test suite inside one file so that the
// "Regenerate missing goldens" step (which does not redirect stdout) prints
// full failure details into the job log. Removed before merge.
import 'package:flutter_test/flutter_test.dart';

import '../unit/link_classifier_test.dart' as link_classifier;
import '../unit/links_store_test.dart' as links_store;
import '../unit/listing_cache_test.dart' as listing_cache;
import '../unit/mailru_dispatcher_test.dart' as mailru_dispatcher;
import '../unit/mega_crypto_test.dart' as mega_crypto;
import '../unit/mega_provider_test.dart' as mega_provider;
import '../unit/mega_proxy_test.dart' as mega_proxy;
import '../unit/range_stream_test.dart' as range_stream;
import '../unit/rate_limiter_test.dart' as rate_limiter;
import '../unit/yandex_parser_test.dart' as yandex_parser;
import '../widget/links_screen_test.dart' as links_screen;
import '../widget/password_dialog_test.dart' as password_dialog;

void main() {
  group('suite: unit/link_classifier_test', link_classifier.main);
  group('suite: unit/links_store_test', links_store.main);
  group('suite: unit/listing_cache_test', listing_cache.main);
  group('suite: unit/mailru_dispatcher_test', mailru_dispatcher.main);
  group('suite: unit/mega_crypto_test', mega_crypto.main);
  group('suite: unit/mega_provider_test', mega_provider.main);
  group('suite: unit/mega_proxy_test', mega_proxy.main);
  group('suite: unit/range_stream_test', range_stream.main);
  group('suite: unit/rate_limiter_test', rate_limiter.main);
  group('suite: unit/yandex_parser_test', yandex_parser.main);
  group('suite: widget/links_screen_test', links_screen.main);
  group('suite: widget/password_dialog_test', password_dialog.main);
}
