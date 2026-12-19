import React from "react";

const EMOJI_RUN_REGEX =
  /((?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF\u231A-\u23FA\u2B05-\u2B55\u3030\u303D\u3297\u3299])(?:\uFE0F|\u200D(?:[\uD83C-\uDBFF][\uDC00-\uDFFF]|[\u2600-\u27BF\u231A-\u23FA\u2B05-\u2B55\u3030\u303D\u3297\u3299])\uFE0F?)*)/g;

/**
 * Splits text so Unicode emoji sequences (including BMP symbols like ❤️ U+2764)
 * are wrapped in `.emoji-glyph`, preventing Inter from rendering monochrome glyphs.
 */
export function renderEmojiText(text: string): React.ReactNode {
  if (!text) return text;
  const parts = text.split(EMOJI_RUN_REGEX);
  if (parts.length === 1) return text;

  return parts.map((part, idx) =>
    idx % 2 === 1 ? (
      <span key={idx} className="emoji-glyph">
        {part}
      </span>
    ) : (
      <React.Fragment key={idx}>{part}</React.Fragment>
    )
  );
}
