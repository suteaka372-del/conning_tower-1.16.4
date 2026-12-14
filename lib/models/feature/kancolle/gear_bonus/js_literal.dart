// KC3Kai (MIT) のソースに書かれている表 (JavaScript のオブジェクトの書き方) を、実行せずにデータとして読む。
// 読めるのは、オブジェクト・配列・文字列・数・true/false/null と、コメント・引用符なしのキー・末尾のカンマだけ。
// それ以外 (関数の呼び出しなど) があれば FormatException にする (知らないものを動かさないため)。

/// [text] の [start] から始まる値を1つ読む。戻り値は (値, 読み終わった位置)
(Object?, int) parseJsLiteral(String text, [int start = 0]) {
  final parser = _JsLiteralParser(text, start);
  final value = parser.value();
  return (value, parser.i);
}

/// [source] の中の [marker] のすぐ後ろにある値を読む (例: 'countryCtypeMap:' のあとの {...})
Object? parseJsLiteralAfter(String source, String marker) {
  final at = source.indexOf(marker);
  if (at < 0) throw FormatException('not found: $marker');
  return parseJsLiteral(source, at + marker.length).$1;
}

/// KC3Kai の GearBonus.js から、装備ボーナスの表を取り出す
Map<String, dynamic> parseKc3GearBonus(String source) {
  const marker = 'KC3GearBonus.explicitStatsBonusGears = function(){';
  final at = source.indexOf(marker);
  if (at < 0) throw const FormatException('GearBonus.js: table not found');
  final ret = source.indexOf('return', at);
  if (ret < 0) throw const FormatException('GearBonus.js: return not found');
  final value = parseJsLiteral(source, ret + 'return'.length).$1;
  if (value is! Map<String, dynamic>) throw const FormatException('GearBonus.js: not an object');
  return value;
}

/// KC3Kai の Meta.js から、艦型 → 国の表を取り出す
Map<String, List<int>> parseKc3CountryMap(String source) {
  final value = parseJsLiteralAfter(source, 'countryCtypeMap:');
  if (value is! Map) throw const FormatException('Meta.js: countryCtypeMap not found');
  return {
    for (final e in value.entries)
      if (e.value is List) '${e.key}': [for (final v in e.value as List) if (v is num) v.toInt()],
  };
}

class _JsLiteralParser {
  _JsLiteralParser(this.text, this.i);

  final String text;
  int i;

  Never _fail(String message) {
    final line = '\n'.allMatches(text.substring(0, i.clamp(0, text.length))).length + 1;
    final end = (i + 30).clamp(0, text.length);
    throw FormatException('$message (line $line: ${text.substring(i.clamp(0, text.length), end)})');
  }

  static bool _isSpace(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0xA0 || c == 0xFEFF;
  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
  static bool _isIdentStart(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F || c == 0x24;
  static bool _isIdentPart(int c) => _isIdentStart(c) || _isDigit(c);

  void skip() {
    while (i < text.length) {
      final c = text.codeUnitAt(i);
      if (_isSpace(c)) {
        i++;
      } else if (text.startsWith('//', i)) {
        final end = text.indexOf('\n', i);
        i = end < 0 ? text.length : end;
      } else if (text.startsWith('/*', i)) {
        final end = text.indexOf('*/', i + 2);
        if (end < 0) _fail('unclosed comment');
        i = end + 2;
      } else {
        return;
      }
    }
  }

  Object? value() {
    skip();
    if (i >= text.length) _fail('unexpected end');
    final c = text[i];
    if (c == '{') return _object();
    if (c == '[') return _array();
    if (c == '"' || c == "'") return _string();
    if (c == '-' || c == '.' || _isDigit(text.codeUnitAt(i))) return _number();
    final id = _ident();
    switch (id) {
      case 'true':
        return true;
      case 'false':
        return false;
      case 'null':
        return null;
    }
    i -= id.length;
    _fail('unexpected identifier $id');
  }

  String _string() {
    final quote = text[i++];
    final out = StringBuffer();
    while (i < text.length && text[i] != quote) {
      final c = text[i];
      if (c == '\\') {
        if (i + 1 >= text.length) _fail('bad escape');
        final e = text[i + 1];
        if (e == 'u') {
          final hex = int.tryParse(text.substring(i + 2, (i + 6).clamp(0, text.length)), radix: 16);
          if (hex == null) _fail('bad unicode escape');
          out.writeCharCode(hex);
          i += 6;
          continue;
        }
        const map = {'n': '\n', 't': '\t', 'r': '\r', '\\': '\\', "'": "'", '"': '"', '/': '/'};
        final mapped = map[e];
        if (mapped == null) _fail('unknown escape \\$e');
        out.write(mapped);
        i += 2;
        continue;
      }
      if (c == '\n') _fail('newline in string');
      out.write(c);
      i++;
    }
    if (i >= text.length) _fail('unclosed string');
    i++;
    return out.toString();
  }

  static final _numberPattern = RegExp(r'-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?');

  num _number() {
    final match = _numberPattern.matchAsPrefix(text, i);
    if (match == null) _fail('bad number');
    i = match.end;
    final s = match.group(0)!;
    return int.tryParse(s) ?? double.parse(s);
  }

  String _ident() {
    final start = i;
    if (i >= text.length || !_isIdentStart(text.codeUnitAt(i))) _fail('expected a name');
    while (i < text.length && _isIdentPart(text.codeUnitAt(i))) {
      i++;
    }
    return text.substring(start, i);
  }

  Map<String, dynamic> _object() {
    i++; // {
    final out = <String, dynamic>{};
    while (true) {
      skip();
      if (i >= text.length) _fail('unclosed object');
      if (text[i] == '}') {
        i++;
        return out;
      }
      final String key;
      final c = text[i];
      if (c == '"' || c == "'") {
        key = _string();
      } else if (_isDigit(text.codeUnitAt(i))) {
        key = '${_number()}';
      } else {
        key = _ident();
      }
      skip();
      if (i >= text.length || text[i] != ':') _fail('expected :');
      i++;
      if (out.containsKey(key)) _fail('duplicate key $key');
      out[key] = value();
      skip();
      if (i < text.length && text[i] == ',') {
        i++;
        continue;
      }
      if (i < text.length && text[i] == '}') {
        i++;
        return out;
      }
      _fail('expected , or }');
    }
  }

  List<Object?> _array() {
    i++; // [
    final out = <Object?>[];
    while (true) {
      skip();
      if (i >= text.length) _fail('unclosed array');
      if (text[i] == ']') {
        i++;
        return out;
      }
      out.add(value());
      skip();
      if (i < text.length && text[i] == ',') {
        i++;
        continue;
      }
      if (i < text.length && text[i] == ']') {
        i++;
        return out;
      }
      _fail('expected , or ]');
    }
  }
}
