/// Cloud provider kinds supported by YACM.
enum CloudProviderType { yandex, mailru, mega }

/// Classifies a user-supplied URL as a public share link of one of the
/// supported providers. Works purely on URL shapes — no network requests.
class LinkClassifier {
  const LinkClassifier._();

  static const Set<String> _megaHosts = {'mega.nz', 'mega.io', 'mega.co.nz'};
  static const Set<String> _yandexHosts = {
    'disk.yandex.ru',
    'yadi.sk',
    'disk.yandex.com',
  };
  static const Set<String> _mailruHosts = {'cloud.mail.ru'};

  /// Returns the provider for [url], or null when the URL is not a supported
  /// public link.
  static CloudProviderType? classify(String url) {
    final uri = normalize(url);
    if (uri == null) {
      return null;
    }
    final host = uri.host.toLowerCase();
    if (_megaHosts.contains(host) && _looksLikeMegaLink(uri)) {
      return CloudProviderType.mega;
    }
    if (_yandexHosts.contains(host) && uri.path.isNotEmpty) {
      return CloudProviderType.yandex;
    }
    if (_mailruHosts.contains(host) &&
        uri.path.toLowerCase().startsWith('/public/')) {
      return CloudProviderType.mailru;
    }
    return null;
  }

  static bool isValid(String url) => classify(url) != null;

  /// Human-readable validation error, or null when the URL is fine.
  static String? validationError(String url) {
    if (normalize(url) == null) {
      return 'Некорректный URL';
    }
    if (!isValid(url)) {
      return 'Не похоже на публичную ссылку mega.nz, disk.yandex.ru/yadi.sk или cloud.mail.ru';
    }
    return null;
  }

  /// Normalizes a raw input: trims, adds https:// when the scheme is missing,
  /// returns null for unparseable or hostless values.
  static Uri? normalize(String raw) {
    var value = raw.trim();
    if (value.isEmpty) {
      return null;
    }
    if (!value.contains('://')) {
      value = 'https://$value';
    }
    final Uri uri;
    try {
      uri = Uri.parse(value);
    } on FormatException {
      return null;
    }
    if (uri.host.isEmpty || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      return null;
    }
    return uri;
  }

  static bool _looksLikeMegaLink(Uri uri) {
    final path = uri.path.toLowerCase();
    if (path.startsWith('/folder/') || path.startsWith('/file/')) {
      return true;
    }
    final fragment = Uri.decodeComponent(uri.fragment);
    return fragment.startsWith('F!') ||
        fragment.startsWith('!') ||
        fragment.startsWith('P!');
  }
}
