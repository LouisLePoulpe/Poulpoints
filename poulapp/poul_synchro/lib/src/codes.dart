/// Keys and codes that people copy by hand.
library;

/// Without I, L, O and U, which are easily misread.
const codeLetters = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// Dashes, spaces, case and look-alike letters do not matter.
String tidyCode(String text) => text
    .toUpperCase()
    .replaceAll(RegExp(r'[^0-9A-Z]'), '')
    .replaceAll('O', '0')
    .replaceAll(RegExp('[IL]'), '1');

/// By four, to read and to copy.
String grouped(String letters) => [
  for (var i = 0; i < letters.length; i += 4) letters.substring(i, i + 4),
].join('-');
