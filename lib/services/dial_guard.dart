class DialGuard {
  DialGuard._();

  static const String blockedMessage = '依据合规限制，Simer 不支持拨打中国内地 (+86) 号码';

  static bool isChinaMainlandNumber(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\s\-\(\)\.\u200B-\u200D\uFEFF]'), '');
    if (cleaned.isEmpty) return false;

    if (cleaned.startsWith('+86')) return true;
    if (cleaned.startsWith('0086')) return true;
    if (cleaned.startsWith('00186')) return true;

    final digits = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('86') && digits.length >= 10) {
      final rest = digits.substring(2);
      if (rest.startsWith('1') && rest.length == 11) return true;
      if (rest.startsWith('0') || (rest.length >= 9 && rest.length <= 11)) return true;
    }
    return false;
  }

  static void assertAllowed(String raw) {
    if (isChinaMainlandNumber(raw)) {
      throw StateError(blockedMessage);
    }
  }
}
