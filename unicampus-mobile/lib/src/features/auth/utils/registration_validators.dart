/// Standard, strict registration validators shared across Mobile registration
/// steps. Every validator returns `null` when valid, or an actionable error
/// message stating the exact rule and how to fix it.
class RegistrationValidators {
  RegistrationValidators._();

  static final RegExp _emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');
  static final RegExp _bdPhoneRegex = RegExp(r'^(?:880)?0?1[3-9]\d{8}$');
  static final RegExp _digitsOnly = RegExp(r'\D');
  static final RegExp _allowedNameChars =
      RegExp(r"^[A-Za-z\u0980-\u09FF\s.\-']+$");
  static final RegExp _lettersOnly = RegExp(r'[A-Za-z\u0980-\u09FF]');
  static final RegExp _boardRollRegex = RegExp(r'^\d{4,10}$');
  static final RegExp _boardRegRegex = RegExp(r'^\d{6,14}$');
  static final RegExp _trxIdRegex = RegExp(r'^[A-Za-z0-9_-]{5,32}$');
  static final RegExp _upperRegex = RegExp(r'[A-Z]');
  static final RegExp _lowerRegex = RegExp(r'[a-z]');
  static final RegExp _digitRegex = RegExp(r'[0-9]');

  static String? validateName(String raw, {String fieldLabel = 'Name'}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Enter $fieldLabel.';
    }
    if (trimmed.length < 2) {
      return '$fieldLabel must be at least 2 characters.';
    }
    if (!_allowedNameChars.hasMatch(trimmed)) {
      return '$fieldLabel can only contain letters, spaces, dots, hyphens, or apostrophes.';
    }
    if (_lettersOnly.allMatches(trimmed).length < 2) {
      return '$fieldLabel must contain at least 2 letters.';
    }
    return null;
  }

  static String? validateEmail(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Enter your email address.';
    }
    if (!_emailRegex.hasMatch(trimmed)) {
      return 'Enter a valid email address (e.g. you@unicampus.edu).';
    }
    return null;
  }

  static String? validatePhone(
    String raw, {
    String fieldLabel = 'Mobile number',
  }) {
    final digits = raw.replaceAll(_digitsOnly, '');
    if (digits.isEmpty) {
      return 'Enter $fieldLabel.';
    }
    if (!_bdPhoneRegex.hasMatch(digits)) {
      return 'Enter a valid 11-digit Bangladesh mobile number (e.g. 017XXXXXXXX).';
    }
    return null;
  }

  static String? validateNidOrBirthCert(
    String raw, {
    required String docType,
    bool requiredField = true,
  }) {
    final digits = raw.replaceAll(_digitsOnly, '');
    if (digits.isEmpty) {
      if (!requiredField) return null;
      return docType == 'Birth Certificate'
          ? 'Enter your 17-digit Birth Certificate number.'
          : 'Enter your NID number (10, 13, or 17 digits).';
    }
    if (docType == 'Birth Certificate') {
      if (digits.length != 17) {
        return 'Birth Certificate number must be exactly 17 digits.';
      }
      return null;
    }
    if (digits.length != 10 && digits.length != 13 && digits.length != 17) {
      return 'NID number must be 10, 13, or 17 digits.';
    }
    return null;
  }

  static String? validateDateOfBirth(String raw, {required bool isTeacher}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Select your date of birth.';
    }
    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null) {
      return 'Select a valid date of birth (YYYY-MM-DD).';
    }
    final now = DateTime.now();
    if (parsed.isAfter(now)) {
      return 'Date of birth cannot be in the future.';
    }
    var age = now.year - parsed.year;
    if (now.month < parsed.month ||
        (now.month == parsed.month && now.day < parsed.day)) {
      age -= 1;
    }
    final minAge = isTeacher ? 18 : 5;
    final maxAge = isTeacher ? 85 : 100;
    if (age < minAge || age > maxAge) {
      return isTeacher
          ? 'Faculty age must be between 18 and 85 years.'
          : 'Student age must be between 5 and 100 years.';
    }
    return null;
  }

  static String? validateAddress(
    String raw, {
    String fieldLabel = 'Address',
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Enter $fieldLabel.';
    }
    if (trimmed.length < 5 || _lettersOnly.allMatches(trimmed).length < 2) {
      return 'Enter a complete $fieldLabel (e.g. House, Road, Area, District).';
    }
    return null;
  }

  static String? validatePassingYear(
    String raw, {
    String fieldLabel = 'Passing year',
  }) {
    final trimmed = raw.trim();
    final year = int.tryParse(trimmed);
    final maxYear = DateTime.now().year;
    if (trimmed.length != 4 || year == null || year < 1970 || year > maxYear) {
      return '$fieldLabel must be a 4-digit year between 1970 and $maxYear.';
    }
    return null;
  }

  static String? validateBoardRoll(String raw, {String exam = 'Exam'}) {
    final trimmed = raw.trim();
    if (!_boardRollRegex.hasMatch(trimmed)) {
      return '$exam Roll number must be 4 to 10 digits.';
    }
    return null;
  }

  static String? validateBoardReg(String raw, {String exam = 'Exam'}) {
    final trimmed = raw.trim();
    if (!_boardRegRegex.hasMatch(trimmed)) {
      return '$exam Registration number must be 6 to 14 digits.';
    }
    return null;
  }

  static String? validateGpa5(String raw, {String exam = 'Exam'}) {
    final n = double.tryParse(raw.trim());
    if (n == null || n < 1.0 || n > 5.0) {
      return '$exam GPA must be between 1.00 and 5.00.';
    }
    return null;
  }

  static String? validateCgpa4(String raw, {String label = 'CGPA'}) {
    final n = double.tryParse(raw.trim());
    if (n == null || n < 1.0 || n > 4.0) {
      return '$label must be between 1.00 and 4.00.';
    }
    return null;
  }

  static String? validateTrxId(String raw) {
    final trimmed = raw.trim();
    if (!_trxIdRegex.hasMatch(trimmed)) {
      return 'Transaction ID must be 5 to 32 letters, numbers, hyphens, or underscores.';
    }
    return null;
  }

  static String? validateAmount(String raw) {
    final trimmed = raw.trim().replaceAll(',', '');
    final amt = double.tryParse(trimmed);
    if (amt == null || amt <= 0 || amt > 1000000) {
      return 'Enter a valid payment amount between 1 and 1,000,000.';
    }
    return null;
  }

  static bool hasPasswordMinLength(String raw) => raw.length >= 8;
  static bool hasPasswordUppercase(String raw) => _upperRegex.hasMatch(raw);
  static bool hasPasswordLowercase(String raw) => _lowerRegex.hasMatch(raw);
  static bool hasPasswordDigit(String raw) => _digitRegex.hasMatch(raw);

  static String? validatePassword(String raw) {
    if (!hasPasswordMinLength(raw) ||
        !hasPasswordUppercase(raw) ||
        !hasPasswordLowercase(raw) ||
        !hasPasswordDigit(raw)) {
      return 'Password must be at least 8 characters and include an uppercase letter, a lowercase letter, and a number.';
    }
    return null;
  }
}
