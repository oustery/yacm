import 'package:flutter_test/flutter_test.dart';
import 'package:yacm/core/link_classifier.dart';
import '../ci_probe.dart';

void main() {
  probeSuite('unit/link_classifier_test.dart');
  tearDownAll(() => probeDone('unit/link_classifier_test.dart'));
  group('classify', () {
    test('yandex hosts', () {
      expect(LinkClassifier.classify('https://disk.yandex.ru/d/abc123'),
          CloudProviderType.yandex);
      expect(LinkClassifier.classify('https://yadi.sk/d/abc123'),
          CloudProviderType.yandex);
      expect(LinkClassifier.classify('https://disk.yandex.com/d/abc123'),
          CloudProviderType.yandex);
    });

    test('mail.ru public', () {
      expect(
        LinkClassifier.classify('https://cloud.mail.ru/public/AbCd/EfGh.jpg'),
        CloudProviderType.mailru,
      );
      expect(LinkClassifier.classify('https://cloud.mail.ru/home/xxx'), isNull);
    });

    test('mega new and legacy formats', () {
      expect(LinkClassifier.classify('https://mega.nz/folder/Hh#Kk'),
          CloudProviderType.mega);
      expect(LinkClassifier.classify('https://mega.nz/file/Hh#Kk'),
          CloudProviderType.mega);
      expect(LinkClassifier.classify('https://mega.nz/#F!Hh!Kk'),
          CloudProviderType.mega);
      expect(LinkClassifier.classify('https://mega.nz/#!Hh!Kk'),
          CloudProviderType.mega);
      expect(LinkClassifier.classify('https://mega.nz/#P!abc'),
          CloudProviderType.mega);
      expect(LinkClassifier.classify('https://mega.nz/other/xyz'), isNull);
    });

    test('invalid urls', () {
      expect(LinkClassifier.classify(''), isNull);
      expect(LinkClassifier.classify('   '), isNull);
      expect(LinkClassifier.classify('not a url'), isNull);
      expect(LinkClassifier.classify('https://google.com/search?q=x'), isNull);
      expect(LinkClassifier.classify('ftp://disk.yandex.ru/d/abc'), isNull);
    });

    test('normalizes scheme and whitespace', () {
      final uri = LinkClassifier.normalize(' disk.yandex.ru/d/abc ');
      expect(uri, isNotNull);
      expect(uri!.scheme, 'https');
      expect(uri.host, 'disk.yandex.ru');
    });

    test('validationError', () {
      expect(LinkClassifier.validationError('https://yadi.sk/d/abc'), isNull);
      expect(LinkClassifier.validationError('https://vk.com/feed'), isNotNull);
    });
  });
}
