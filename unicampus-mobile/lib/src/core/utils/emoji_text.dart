import 'package:material_ui/material_ui.dart';

/// System color-emoji fallback chain so BMP symbols like `❤️` (U+2764) are
/// rendered in full color instead of being hijacked by Inter's monochrome glyph.
const List<String> kEmojiFontFallback = [
  'Noto Color Emoji',
  'Apple Color Emoji',
  'Segoe UI Emoji',
];

final RegExp _emojiRunPattern = RegExp(
  r'(?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF\u231A-\u23FA\u2B05-\u2B55\u3030\u303D\u3297\u3299])(?:\uFE0F|\u200D(?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF\u231A-\u23FA\u2B05-\u2B55\u3030\u303D\u3297\u3299])\uFE0F?)*',
);

/// Returns a [TextStyle] that bypasses Inter and renders emoji glyphs via the
/// platform color-emoji font.
TextStyle emojiTextStyle({double fontSize = 20, double? height}) {
  return TextStyle(
    fontSize: fontSize,
    height: height,
    fontFamily: '',
    fontFamilyFallback: kEmojiFontFallback,
  );
}

/// Splits [text] into normal text spans and emoji-fallback spans so mixed
/// messages like `"Good night ❤️"` keep Inter for text and full color for `❤️`.
TextSpan buildEmojiSafeTextSpan(String text, TextStyle baseStyle) {
  if (text.isEmpty || !_emojiRunPattern.hasMatch(text)) {
    return TextSpan(text: text, style: baseStyle);
  }

  final emojiStyle = baseStyle.copyWith(
    fontFamily: '',
    fontFamilyFallback: kEmojiFontFallback,
  );
  final children = <InlineSpan>[];
  var cursor = 0;

  for (final match in _emojiRunPattern.allMatches(text)) {
    if (match.start > cursor) {
      children.add(
        TextSpan(
          text: text.substring(cursor, match.start),
          style: baseStyle,
        ),
      );
    }
    children.add(
      TextSpan(
        text: match.group(0),
        style: emojiStyle,
      ),
    );
    cursor = match.end;
  }

  if (cursor < text.length) {
    children.add(
      TextSpan(
        text: text.substring(cursor),
        style: baseStyle,
      ),
    );
  }

  return TextSpan(style: baseStyle, children: children);
}
