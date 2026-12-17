// Pure Bangladesh Multi-Tier Academic Programs Registry & Helpers.
// Mirrors unicampus-web/src/lib/academicPrograms.ts without Flutter/network dependencies.

const Map<String, String> schoolTerminology = {
  'termLabel': 'Class',
  'termLabelPlural': 'Classes',
  'unitLabel': 'Group / Wing',
  'unitLabelPlural': 'Classes & Groups',
  'facultyLabel': 'Teacher',
  'facultyLabelPlural': 'Teachers',
  'studentIdLabel': 'Roll No.',
  'courseLabel': 'Subject',
  'courseLabelPlural': 'Subjects',
  'gpaLabel': 'GPA',
  'advisingClosedLabel': 'My Subjects',
};

const Map<String, String> collegeTerminology = {
  'termLabel': 'Year',
  'termLabelPlural': 'Years',
  'unitLabel': 'Group',
  'unitLabelPlural': 'Groups',
  'facultyLabel': 'Lecturer',
  'facultyLabelPlural': 'Teachers',
  'studentIdLabel': 'Roll No.',
  'courseLabel': 'Subject',
  'courseLabelPlural': 'Subjects',
  'gpaLabel': 'GPA',
  'advisingClosedLabel': 'My Subjects',
};

const Map<String, String> universityTerminology = {
  'termLabel': 'Semester',
  'termLabelPlural': 'Semesters',
  'unitLabel': 'Department',
  'unitLabelPlural': 'Departments',
  'facultyLabel': 'Faculty',
  'facultyLabelPlural': 'Faculty',
  'studentIdLabel': 'Student ID',
  'courseLabel': 'Course',
  'courseLabelPlural': 'Courses',
  'gpaLabel': 'CGPA',
  'advisingClosedLabel': 'My Courses',
};

class AcademicProgramItem {
  static const Set<String> allowedTierCategories = {
    'primary',
    'secondary',
    'higher_secondary',
    'undergraduate',
    'postgraduate',
    'custom',
  };

  static const Set<String> allowedTermTypes = {'class', 'year', 'semester'};
  static const Set<String> allowedCreditModes = {'closed', 'open', 'hybrid'};
  static const Set<String> allowedGradingScales = {'gpa_5', 'cgpa_4'};
  static const Set<String> allowedBillingModels = {
    'monthly',
    'fixed_term',
    'per_credit',
  };

  final String id;
  final String slug;
  final String name;
  final String shortLabel;
  final String tierCategory;
  final bool isBuiltIn;
  final bool isEnabled;
  final String termType;
  final List<String> termLabels;
  final String defaultCreditMode;
  final int minCredits;
  final int maxCredits;
  final int honorMaxCredits;
  final String gradingScale;
  final String? boardExamName;
  final List<String> requiredPriorExams;
  final String billingModel;
  final double defaultTuitionAmount;
  final double perCreditRate;
  final double baseTermFee;
  final Map<String, String> terminology;
  final int sortOrder;

  const AcademicProgramItem({
    required this.id,
    required this.slug,
    required this.name,
    required this.shortLabel,
    required this.tierCategory,
    required this.isBuiltIn,
    required this.isEnabled,
    required this.termType,
    required this.termLabels,
    required this.defaultCreditMode,
    required this.minCredits,
    required this.maxCredits,
    required this.honorMaxCredits,
    required this.gradingScale,
    this.boardExamName,
    this.requiredPriorExams = const [],
    required this.billingModel,
    required this.defaultTuitionAmount,
    required this.perCreditRate,
    required this.baseTermFee,
    required this.terminology,
    required this.sortOrder,
  });

  static double _safeDouble(dynamic raw, [double fallback = 0.0]) {
    if (raw == null) return fallback;
    final parsed = raw is num
        ? raw.toDouble()
        : double.tryParse(raw.toString()) ?? fallback;
    return parsed.isFinite ? parsed : fallback;
  }

  static int _safeInt(dynamic raw, [int fallback = 0]) {
    if (raw == null) return fallback;
    if (raw is int) return raw;
    if (raw is num) return raw.isFinite ? raw.round() : fallback;
    return int.tryParse(raw.toString()) ?? fallback;
  }

  static List<String> _parseStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static Map<String, String> _parseTerminology(
    dynamic raw,
    String termType,
  ) {
    if (raw is Map && raw.isNotEmpty) {
      return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
    }
    if (termType == 'class') return schoolTerminology;
    if (termType == 'year') return collegeTerminology;
    return universityTerminology;
  }

  factory AcademicProgramItem.fromSupabase(Map<String, dynamic> row) {
    final rawTermType = (row['term_type'] ?? 'semester').toString();
    final safeTermType =
        allowedTermTypes.contains(rawTermType) ? rawTermType : 'semester';
    final rawTier = (row['tier_category'] ?? 'custom').toString();
    final safeTier =
        allowedTierCategories.contains(rawTier) ? rawTier : 'custom';
    final rawCreditMode = (row['default_credit_mode'] ?? 'closed').toString();
    final safeCreditMode =
        allowedCreditModes.contains(rawCreditMode) ? rawCreditMode : 'closed';
    final rawScale = (row['grading_scale'] ?? 'cgpa_4').toString();
    final safeScale =
        allowedGradingScales.contains(rawScale) ? rawScale : 'cgpa_4';
    final rawBilling = (row['billing_model'] ?? 'fixed_term').toString();
    final safeBilling =
        allowedBillingModels.contains(rawBilling) ? rawBilling : 'fixed_term';
    final board = row['board_exam_name']?.toString().trim();

    return AcademicProgramItem(
      id: (row['id'] ?? row['slug'] ?? '').toString(),
      slug: (row['slug'] ?? '').toString(),
      name: (row['name'] ?? 'Academic Program').toString(),
      shortLabel: (row['short_label'] ?? row['name'] ?? 'Program').toString(),
      tierCategory: safeTier,
      isBuiltIn: row['is_built_in'] == true,
      isEnabled: row['is_enabled'] == true,
      termType: safeTermType,
      termLabels: _parseStringList(row['term_labels']),
      defaultCreditMode: safeCreditMode,
      minCredits: _safeInt(row['min_credits']),
      maxCredits: _safeInt(row['max_credits']),
      honorMaxCredits: _safeInt(row['honor_max_credits']),
      gradingScale: safeScale,
      boardExamName: (board != null && board.isNotEmpty) ? board : null,
      requiredPriorExams: _parseStringList(row['required_prior_exams']),
      billingModel: safeBilling,
      defaultTuitionAmount: _safeDouble(row['default_tuition_amount']),
      perCreditRate: _safeDouble(row['per_credit_rate']),
      baseTermFee: _safeDouble(row['base_term_fee']),
      terminology: _parseTerminology(row['terminology'], safeTermType),
      sortOrder: _safeInt(row['sort_order'], 99),
    );
  }

  Map<String, dynamic> toSupabaseMap({bool includeId = false}) {
    final map = <String, dynamic>{
      'slug': slug,
      'name': name,
      'short_label': shortLabel,
      'tier_category': tierCategory,
      'is_built_in': isBuiltIn,
      'is_enabled': isEnabled,
      'term_type': termType,
      'term_labels': termLabels,
      'default_credit_mode': defaultCreditMode,
      'min_credits': minCredits,
      'max_credits': maxCredits,
      'honor_max_credits': honorMaxCredits,
      'grading_scale': gradingScale,
      'board_exam_name': boardExamName,
      'required_prior_exams': requiredPriorExams,
      'billing_model': billingModel,
      'default_tuition_amount':
          defaultTuitionAmount.isFinite ? defaultTuitionAmount : 0.0,
      'per_credit_rate': perCreditRate.isFinite ? perCreditRate : 0.0,
      'base_term_fee': baseTermFee.isFinite ? baseTermFee : 0.0,
      'terminology': terminology,
      'sort_order': sortOrder,
    };
    if (includeId && id.isNotEmpty) {
      map['id'] = id;
    }
    return map;
  }

  AcademicProgramItem copyWith({
    String? id,
    String? slug,
    String? name,
    String? shortLabel,
    String? tierCategory,
    bool? isBuiltIn,
    bool? isEnabled,
    String? termType,
    List<String>? termLabels,
    String? defaultCreditMode,
    int? minCredits,
    int? maxCredits,
    int? honorMaxCredits,
    String? gradingScale,
    String? boardExamName,
    bool clearBoardExamName = false,
    List<String>? requiredPriorExams,
    String? billingModel,
    double? defaultTuitionAmount,
    double? perCreditRate,
    double? baseTermFee,
    Map<String, String>? terminology,
    int? sortOrder,
  }) {
    return AcademicProgramItem(
      id: id ?? this.id,
      slug: slug ?? this.slug,
      name: name ?? this.name,
      shortLabel: shortLabel ?? this.shortLabel,
      tierCategory: tierCategory ?? this.tierCategory,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      isEnabled: isEnabled ?? this.isEnabled,
      termType: termType ?? this.termType,
      termLabels: termLabels ?? this.termLabels,
      defaultCreditMode: defaultCreditMode ?? this.defaultCreditMode,
      minCredits: minCredits ?? this.minCredits,
      maxCredits: maxCredits ?? this.maxCredits,
      honorMaxCredits: honorMaxCredits ?? this.honorMaxCredits,
      gradingScale: gradingScale ?? this.gradingScale,
      boardExamName:
          clearBoardExamName ? null : (boardExamName ?? this.boardExamName),
      requiredPriorExams: requiredPriorExams ?? this.requiredPriorExams,
      billingModel: billingModel ?? this.billingModel,
      defaultTuitionAmount: defaultTuitionAmount ?? this.defaultTuitionAmount,
      perCreditRate: perCreditRate ?? this.perCreditRate,
      baseTermFee: baseTermFee ?? this.baseTermFee,
      terminology: terminology ?? this.terminology,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

const List<AcademicProgramItem> builtInAcademicPrograms = [
  AcademicProgramItem(
    id: 'prog-primary',
    slug: 'primary',
    name: 'Primary School (Play – Class 5)',
    shortLabel: 'Primary',
    tierCategory: 'primary',
    isBuiltIn: true,
    isEnabled: false,
    termType: 'class',
    termLabels: [
      'Play',
      'Nursery',
      'KG',
      'Class 1',
      'Class 2',
      'Class 3',
      'Class 4',
      'Class 5',
    ],
    defaultCreditMode: 'closed',
    minCredits: 0,
    maxCredits: 0,
    honorMaxCredits: 0,
    gradingScale: 'gpa_5',
    boardExamName: 'Primary Completion',
    requiredPriorExams: [],
    billingModel: 'monthly',
    defaultTuitionAmount: 3500,
    perCreditRate: 0,
    baseTermFee: 1500,
    terminology: schoolTerminology,
    sortOrder: 1,
  ),
  AcademicProgramItem(
    id: 'prog-secondary-ssc',
    slug: 'secondary_ssc',
    name: 'Secondary / High School (Class 6 – 10 · SSC)',
    shortLabel: 'Secondary / SSC',
    tierCategory: 'secondary',
    isBuiltIn: true,
    isEnabled: false,
    termType: 'class',
    termLabels: ['Class 6', 'Class 7', 'Class 8', 'Class 9', 'Class 10'],
    defaultCreditMode: 'closed',
    minCredits: 0,
    maxCredits: 0,
    honorMaxCredits: 0,
    gradingScale: 'gpa_5',
    boardExamName: 'SSC',
    requiredPriorExams: [],
    billingModel: 'monthly',
    defaultTuitionAmount: 4500,
    perCreditRate: 0,
    baseTermFee: 2000,
    terminology: schoolTerminology,
    sortOrder: 2,
  ),
  AcademicProgramItem(
    id: 'prog-hsc',
    slug: 'hsc',
    name: 'Higher Secondary College (Class 11 – 12 · HSC)',
    shortLabel: 'HSC College',
    tierCategory: 'higher_secondary',
    isBuiltIn: true,
    isEnabled: false,
    termType: 'year',
    termLabels: ['HSC 1st Year', 'HSC 2nd Year'],
    defaultCreditMode: 'closed',
    minCredits: 0,
    maxCredits: 0,
    honorMaxCredits: 0,
    gradingScale: 'gpa_5',
    boardExamName: 'HSC',
    requiredPriorExams: ['SSC'],
    billingModel: 'monthly',
    defaultTuitionAmount: 5500,
    perCreditRate: 0,
    baseTermFee: 3000,
    terminology: collegeTerminology,
    sortOrder: 3,
  ),
  AcademicProgramItem(
    id: 'prog-undergraduate',
    slug: 'undergraduate',
    name: 'Undergraduate (B.Sc. / B.A. / BBA / Honours)',
    shortLabel: 'Undergraduate',
    tierCategory: 'undergraduate',
    isBuiltIn: true,
    isEnabled: true,
    termType: 'semester',
    termLabels: [
      '1st Semester',
      '2nd Semester',
      '3rd Semester',
      '4th Semester',
      '5th Semester',
      '6th Semester',
      '7th Semester',
      '8th Semester',
    ],
    defaultCreditMode: 'hybrid',
    minCredits: 9,
    maxCredits: 18,
    honorMaxCredits: 21,
    gradingScale: 'cgpa_4',
    boardExamName: null,
    requiredPriorExams: ['SSC', 'HSC'],
    billingModel: 'per_credit',
    defaultTuitionAmount: 45000,
    perCreditRate: 3000,
    baseTermFee: 6500,
    terminology: universityTerminology,
    sortOrder: 4,
  ),
  AcademicProgramItem(
    id: 'prog-postgraduate',
    slug: 'postgraduate',
    name: 'Postgraduate (M.Sc. / M.A. / MBA / Masters)',
    shortLabel: 'Postgraduate',
    tierCategory: 'postgraduate',
    isBuiltIn: true,
    isEnabled: true,
    termType: 'semester',
    termLabels: [
      '1st Semester',
      '2nd Semester',
      '3rd Semester',
      '4th Semester',
    ],
    defaultCreditMode: 'open',
    minCredits: 6,
    maxCredits: 15,
    honorMaxCredits: 18,
    gradingScale: 'cgpa_4',
    boardExamName: null,
    requiredPriorExams: ['SSC', 'HSC', 'UNDERGRAD'],
    billingModel: 'per_credit',
    defaultTuitionAmount: 38000,
    perCreditRate: 3500,
    baseTermFee: 6000,
    terminology: universityTerminology,
    sortOrder: 5,
  ),
];

class InstitutionPresetDef {
  final String key;
  final String label;
  final String shortDescription;
  final List<String> enabledProgramSlugs;
  final String recommendedTagline;

  const InstitutionPresetDef({
    required this.key,
    required this.label,
    required this.shortDescription,
    required this.enabledProgramSlugs,
    required this.recommendedTagline,
  });
}

const Map<String, InstitutionPresetDef> institutionPresets = {
  'primary_school': InstitutionPresetDef(
    key: 'primary_school',
    label: 'Primary School',
    shortDescription: 'Play – Class 5 with monthly tuition and GPA 5.00 grading.',
    enabledProgramSlugs: ['primary'],
    recommendedTagline: 'Primary School Academic Portal',
  ),
  'full_school': InstitutionPresetDef(
    key: 'full_school',
    label: 'Full School (Play – Class 10)',
    shortDescription:
        'Primary + Secondary / SSC with NCTB groups and fixed curriculum.',
    enabledProgramSlugs: ['primary', 'secondary_ssc'],
    recommendedTagline: 'School Management & Academic Portal',
  ),
  'school_and_college': InstitutionPresetDef(
    key: 'school_and_college',
    label: 'School & College (Play – HSC)',
    shortDescription:
        'Play – Class 10 (SSC) plus HSC 1st & 2nd Year college groups.',
    enabledProgramSlugs: ['primary', 'secondary_ssc', 'hsc'],
    recommendedTagline: 'School & College Academic ERP',
  ),
  'degree_college': InstitutionPresetDef(
    key: 'degree_college',
    label: 'Degree College (HSC + Hons + Masters)',
    shortDescription:
        'HSC College alongside National University Honours & Masters.',
    enabledProgramSlugs: ['hsc', 'undergraduate', 'postgraduate'],
    recommendedTagline: 'Degree College & University Portal',
  ),
  'university': InstitutionPresetDef(
    key: 'university',
    label: 'University (BSc + MSc)',
    shortDescription:
        'Undergraduate & Postgraduate with Open/Hybrid credit advising & CGPA 4.00.',
    enabledProgramSlugs: ['undergraduate', 'postgraduate'],
    recommendedTagline: 'University Academic ERP',
  ),
  'full_campus': InstitutionPresetDef(
    key: 'full_campus',
    label: 'Full Multi-Tier Campus',
    shortDescription:
        'All 5 tiers active: Primary, Secondary/SSC, HSC, Undergraduate & Postgraduate.',
    enabledProgramSlugs: [
      'primary',
      'secondary_ssc',
      'hsc',
      'undergraduate',
      'postgraduate',
    ],
    recommendedTagline: 'Unified Multi-Tier Education ERP',
  ),
};

class SeedSubjectTemplate {
  final String termName;
  final String code;
  final String title;
  final double credit;
  final String type;
  final String creditMode;
  final bool isOptionalSubject;

  const SeedSubjectTemplate({
    required this.termName,
    required this.code,
    required this.title,
    required this.credit,
    required this.type,
    this.creditMode = 'closed',
    this.isOptionalSubject = false,
  });
}

class SeedUnitTemplate {
  final String code;
  final String name;
  final String faculty;
  final String office;
  final String color;
  final List<String> termLabels;
  final String creditMode;
  final String billingModel;
  final double monthlyTuitionFee;
  final List<SeedSubjectTemplate> subjects;

  const SeedUnitTemplate({
    required this.code,
    required this.name,
    required this.faculty,
    required this.office,
    required this.color,
    required this.termLabels,
    this.creditMode = 'closed',
    this.billingModel = 'monthly',
    this.monthlyTuitionFee = 4500,
    required this.subjects,
  });
}

class BangladeshProgramSeedTemplate {
  final String programSlug;
  final String title;
  final String description;
  final List<SeedUnitTemplate> units;

  const BangladeshProgramSeedTemplate({
    required this.programSlug,
    required this.title,
    required this.description,
    required this.units,
  });
}

const Map<String, BangladeshProgramSeedTemplate>
    bangladeshProgramSeedTemplates = {
  'primary': BangladeshProgramSeedTemplate(
    programSlug: 'primary',
    title: 'Bangladesh Primary School Starter (Play – Class 5)',
    description:
        'Creates the Primary Wing covering Play through Class 5 with complete per-class Bangladesh NCTB subjects.',
    units: [
      SeedUnitTemplate(
        code: 'PRI',
        name: 'Primary Wing (Play – Class 5)',
        faculty: 'Primary Education Division',
        office: 'Primary Building, Ground Floor',
        color: 'emerald',
        termLabels: [
          'Play',
          'Nursery',
          'KG',
          'Class 1',
          'Class 2',
          'Class 3',
          'Class 4',
          'Class 5',
        ],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 3500,
        subjects: [
          SeedSubjectTemplate(termName: 'Play', code: 'PRI-P01', title: 'Bangla Rhymes & Alphabet', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Play', code: 'PRI-P02', title: 'English Rhymes & ABC', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Play', code: 'PRI-P03', title: 'Fun with Numbers & Counting', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Play', code: 'PRI-P04', title: 'Drawing & Creative Play', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Nursery', code: 'PRI-N01', title: 'Bangla Alphabet & Simple Words', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Nursery', code: 'PRI-N02', title: 'English Phonics & Writing', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Nursery', code: 'PRI-N03', title: 'Numbers, Shapes & Addition', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Nursery', code: 'PRI-N04', title: 'General Knowledge (Oral)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Nursery', code: 'PRI-N05', title: 'Art & Drawing', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'KG', code: 'PRI-K01', title: 'Bangla Reading & Handwriting', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'KG', code: 'PRI-K02', title: 'English Reading & Vocabulary', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'KG', code: 'PRI-K03', title: 'Basic Mathematics', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'KG', code: 'PRI-K04', title: 'Environment & General Knowledge', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'KG', code: 'PRI-K05', title: 'Moral & Religious Studies (Oral)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'KG', code: 'PRI-K06', title: 'Drawing & Craft', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 1', code: 'PRI-101', title: 'Amar Bangla Boi', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 1', code: 'PRI-102', title: 'English for Today', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 1', code: 'PRI-103', title: 'Elementary Mathematics', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 1', code: 'PRI-104', title: 'General Knowledge & Drawing', credit: 0, type: 'Lab', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'Class 2', code: 'PRI-201', title: 'Amar Bangla Boi (Class 2)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 2', code: 'PRI-202', title: 'English for Today (Class 2)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 2', code: 'PRI-203', title: 'Elementary Mathematics (Class 2)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 2', code: 'PRI-204', title: 'General Knowledge & Moral Studies', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'Class 3', code: 'PRI-301', title: 'Amar Bangla Boi (Class 3)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 3', code: 'PRI-302', title: 'English for Today (Class 3)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 3', code: 'PRI-303', title: 'Elementary Mathematics (Class 3)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 3', code: 'PRI-304', title: 'Elementary Science (Class 3)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 3', code: 'PRI-305', title: 'Bangladesh & Global Studies (Class 3)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 3', code: 'PRI-306', title: 'Religion & Moral Education (Class 3)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 4', code: 'PRI-401', title: 'Amar Bangla Boi (Class 4)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 4', code: 'PRI-402', title: 'English for Today (Class 4)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 4', code: 'PRI-403', title: 'Elementary Mathematics (Class 4)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 4', code: 'PRI-404', title: 'Elementary Science (Class 4)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 4', code: 'PRI-405', title: 'Bangladesh & Global Studies (Class 4)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 4', code: 'PRI-406', title: 'Religion & Moral Education (Class 4)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 5', code: 'PRI-501', title: 'Amar Bangla Boi (Class 5)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 5', code: 'PRI-502', title: 'English for Today (Class 5)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 5', code: 'PRI-503', title: 'Elementary Mathematics (Class 5)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 5', code: 'PRI-504', title: 'Elementary Science (Class 5)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 5', code: 'PRI-505', title: 'Bangladesh & Global Studies (Class 5)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 5', code: 'PRI-506', title: 'Religion & Moral Education (Class 5)', credit: 0, type: 'Theory'),
        ],
      ),
    ],
  ),
  'secondary_ssc': BangladeshProgramSeedTemplate(
    programSlug: 'secondary_ssc',
    title: 'Bangladesh Secondary / SSC Starter (Class 6 – 10)',
    description:
        'Creates Junior Secondary (Class 6–8) plus SSC Science, Business Studies, and Humanities groups with complete per-class NCTB subjects.',
    units: [
      SeedUnitTemplate(
        code: 'JSC',
        name: 'Junior Secondary (Class 6 – 8)',
        faculty: 'Secondary School Division',
        office: 'Academic Block A, Floor 2',
        color: 'cyan',
        termLabels: ['Class 6', 'Class 7', 'Class 8'],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 4200,
        subjects: [
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-601', title: 'Bangla 1st & 2nd Paper (Class 6)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-602', title: 'English 1st & 2nd Paper (Class 6)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-603', title: 'Mathematics (Class 6)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-604', title: 'General Science (Class 6)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-605', title: 'Information & Communication Technology (Class 6)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-606', title: 'Bangladesh & Global Studies (Class 6)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-607', title: 'Religion & Moral Education (Class 6)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 6', code: 'JSC-608', title: 'Agriculture Studies / Home Science (Class 6)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-701', title: 'Bangla 1st & 2nd Paper (Class 7)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-702', title: 'English 1st & 2nd Paper (Class 7)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-703', title: 'Mathematics (Class 7)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-704', title: 'General Science (Class 7)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-705', title: 'Information & Communication Technology (Class 7)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-706', title: 'Bangladesh & Global Studies (Class 7)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-707', title: 'Religion & Moral Education (Class 7)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 7', code: 'JSC-708', title: 'Agriculture Studies / Home Science (Class 7)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-801', title: 'Bangla 1st & 2nd Paper (Class 8)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-802', title: 'English 1st & 2nd Paper (Class 8)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-803', title: 'Mathematics (Class 8)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-804', title: 'General Science (Class 8)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-805', title: 'Bangladesh & Global Studies (Class 8)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-806', title: 'Information & Communication Technology (Class 8)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-807', title: 'Religion & Moral Education (Class 8)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 8', code: 'JSC-808', title: 'Agriculture Studies / Home Science (Class 8)', credit: 0, type: 'Theory', isOptionalSubject: true),
        ],
      ),
      SeedUnitTemplate(
        code: 'SSC-SCI',
        name: 'Science Group (SSC)',
        faculty: 'Secondary School Division',
        office: 'Science Wing, Floor 3',
        color: 'indigo',
        termLabels: ['Class 9', 'Class 10'],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 4800,
        subjects: [
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-101', title: 'Bangla 1st & 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-107', title: 'English 1st & 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-109', title: 'General Mathematics', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-154', title: 'Information & Communication Technology (ICT)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-111', title: 'Religion & Moral Education', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-150', title: 'Bangladesh & Global Studies (BGS)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-136', title: 'Physics', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-137', title: 'Chemistry', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-138', title: 'Biology', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'SSC-126', title: 'Higher Mathematics (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-201', title: 'Bangla 1st & 2nd Paper (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-207', title: 'English 1st & 2nd Paper (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-209', title: 'General Mathematics (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-254', title: 'ICT & Practical (SSC)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-211', title: 'Religion & Moral Education (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-250', title: 'Bangladesh & Global Studies (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-236', title: 'Physics & Practical (SSC)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-237', title: 'Chemistry & Practical (SSC)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-238', title: 'Biology & Practical (SSC)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'SSC-226', title: 'Higher Mathematics (4th Subject · SSC)', credit: 0, type: 'Theory', isOptionalSubject: true),
        ],
      ),
      SeedUnitTemplate(
        code: 'SSC-BUS',
        name: 'Business Studies Group (SSC)',
        faculty: 'Secondary School Division',
        office: 'Commerce Wing, Floor 2',
        color: 'amber',
        termLabels: ['Class 9', 'Class 10'],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 4500,
        subjects: [
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-101', title: 'Bangla 1st & 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-107', title: 'English 1st & 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-109', title: 'General Mathematics', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-154', title: 'Information & Communication Technology (ICT)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-111', title: 'Religion & Moral Education', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-127', title: 'General Science', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-146', title: 'Accounting', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-152', title: 'Finance & Banking', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-143', title: 'Business Entrepreneurship', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'BUS-134', title: 'Agriculture Studies (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-201', title: 'Bangla 1st & 2nd Paper (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-207', title: 'English 1st & 2nd Paper (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-209', title: 'General Mathematics (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-254', title: 'ICT & Practical (SSC)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-246', title: 'Accounting (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-252', title: 'Finance & Banking (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-243', title: 'Business Entrepreneurship (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'BUS-234', title: 'Agriculture Studies (4th Subject · SSC)', credit: 0, type: 'Theory', isOptionalSubject: true),
        ],
      ),
      SeedUnitTemplate(
        code: 'SSC-HUM',
        name: 'Humanities Group (SSC)',
        faculty: 'Secondary School Division',
        office: 'Arts Wing, Floor 2',
        color: 'rose',
        termLabels: ['Class 9', 'Class 10'],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 4400,
        subjects: [
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-101', title: 'Bangla 1st & 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-107', title: 'English 1st & 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-109', title: 'General Mathematics', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-154', title: 'Information & Communication Technology (ICT)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-111', title: 'Religion & Moral Education', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-127', title: 'General Science', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-153', title: 'History of Bangladesh & World Civilization', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-140', title: 'Civics & Citizenship', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-110', title: 'Geography & Environment', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 9', code: 'HUM-134', title: 'Agriculture / Home Science (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-201', title: 'Bangla 1st & 2nd Paper (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-207', title: 'English 1st & 2nd Paper (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-209', title: 'General Mathematics (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-254', title: 'ICT & Practical (SSC)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-253', title: 'History of Bangladesh & World Civilization (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-240', title: 'Civics & Citizenship (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-210', title: 'Geography & Environment (SSC)', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'Class 10', code: 'HUM-234', title: 'Agriculture / Home Science (4th Subject · SSC)', credit: 0, type: 'Theory', isOptionalSubject: true),
        ],
      ),
    ],
  ),
  'hsc': BangladeshProgramSeedTemplate(
    programSlug: 'hsc',
    title: 'Bangladesh HSC College Starter (Class 11 – 12)',
    description:
        'Creates HSC Science, Business Studies, and Humanities groups for HSC 1st & 2nd Year with complete NCTB subjects.',
    units: [
      SeedUnitTemplate(
        code: 'HSC-SCI',
        name: 'HSC Science',
        faculty: 'Higher Secondary College',
        office: 'College Science Block, Floor 2',
        color: 'indigo',
        termLabels: ['HSC 1st Year', 'HSC 2nd Year'],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 5800,
        subjects: [
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HSC-101', title: 'Bangla 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HSC-107', title: 'English 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HSC-275', title: 'Information & Communication Technology (ICT)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HSC-174', title: 'Physics 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HSC-176', title: 'Chemistry 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HSC-265', title: 'Higher Mathematics 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HSC-178', title: 'Biology 1st Paper (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HSC-102', title: 'Bangla 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HSC-108', title: 'English 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HSC-175', title: 'Physics 2nd Paper & Practical', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HSC-177', title: 'Chemistry 2nd Paper & Practical', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HSC-266', title: 'Higher Mathematics 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HSC-179', title: 'Biology 2nd Paper (4th Subject)', credit: 0, type: 'Lab', isOptionalSubject: true),
        ],
      ),
      SeedUnitTemplate(
        code: 'HSC-BUS',
        name: 'HSC Business Studies',
        faculty: 'Higher Secondary College',
        office: 'College Commerce Block, Floor 2',
        color: 'amber',
        termLabels: ['HSC 1st Year', 'HSC 2nd Year'],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 5500,
        subjects: [
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HBU-101', title: 'Bangla 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HBU-107', title: 'English 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HBU-275', title: 'Information & Communication Technology (ICT)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HBU-253', title: 'Accounting 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HBU-277', title: 'Business Organization & Management 1st', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HBU-292', title: 'Finance, Banking & Insurance 1st', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HBU-286', title: 'Production Management & Marketing 1st (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HBU-102', title: 'Bangla 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HBU-108', title: 'English 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HBU-254', title: 'Accounting 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HBU-278', title: 'Business Organization & Management 2nd', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HBU-293', title: 'Finance, Banking & Insurance 2nd', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HBU-287', title: 'Production Management & Marketing 2nd (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
        ],
      ),
      SeedUnitTemplate(
        code: 'HSC-HUM',
        name: 'HSC Humanities',
        faculty: 'Higher Secondary College',
        office: 'College Arts Block, Floor 2',
        color: 'rose',
        termLabels: ['HSC 1st Year', 'HSC 2nd Year'],
        creditMode: 'closed',
        billingModel: 'monthly',
        monthlyTuitionFee: 5200,
        subjects: [
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HHU-101', title: 'Bangla 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HHU-107', title: 'English 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HHU-275', title: 'Information & Communication Technology (ICT)', credit: 0, type: 'Lab'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HHU-269', title: 'Civics & Good Governance 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HHU-109', title: 'Economics 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HHU-304', title: 'History 1st Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 1st Year', code: 'HHU-121', title: 'Logic 1st Paper (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HHU-102', title: 'Bangla 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HHU-108', title: 'English 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HHU-270', title: 'Civics & Good Governance 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HHU-110', title: 'Economics 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HHU-305', title: 'History 2nd Paper', credit: 0, type: 'Theory'),
          SeedSubjectTemplate(termName: 'HSC 2nd Year', code: 'HHU-122', title: 'Logic 2nd Paper (4th Subject)', credit: 0, type: 'Theory', isOptionalSubject: true),
        ],
      ),
    ],
  ),
  'postgraduate': BangladeshProgramSeedTemplate(
    programSlug: 'postgraduate',
    title: 'Postgraduate Starter (M.Sc. / MBA)',
    description:
        'Creates M.Sc. in CSE and MBA departments with 4 graduate semesters and open-credit courses.',
    units: [
      SeedUnitTemplate(
        code: 'MSC-CSE',
        name: 'M.Sc. in Computer Science & Engineering',
        faculty: 'School of Graduate Studies',
        office: 'Graduate Wing, Room 602',
        color: 'indigo',
        termLabels: [
          '1st Semester',
          '2nd Semester',
          '3rd Semester',
          '4th Semester',
        ],
        creditMode: 'open',
        billingModel: 'per_credit',
        monthlyTuitionFee: 0,
        subjects: [
          SeedSubjectTemplate(termName: '1st Semester', code: 'CSE-6101', title: 'Advanced Algorithms & Complexity', credit: 3, type: 'Theory', creditMode: 'open'),
          SeedSubjectTemplate(termName: '1st Semester', code: 'CSE-6102', title: 'Distributed Systems & Cloud Architecture', credit: 3, type: 'Theory', creditMode: 'open'),
          SeedSubjectTemplate(termName: '1st Semester', code: 'CSE-6103', title: 'Deep Learning & Neural Computation', credit: 3, type: 'Theory', creditMode: 'open'),
          SeedSubjectTemplate(termName: '2nd Semester', code: 'CSE-6201', title: 'Research Methodology & Technical Writing', credit: 3, type: 'Theory', creditMode: 'closed'),
        ],
      ),
      SeedUnitTemplate(
        code: 'MBA',
        name: 'Master of Business Administration',
        faculty: 'Graduate School of Business',
        office: 'Business Tower, Room 504',
        color: 'amber',
        termLabels: [
          '1st Semester',
          '2nd Semester',
          '3rd Semester',
          '4th Semester',
        ],
        creditMode: 'open',
        billingModel: 'per_credit',
        monthlyTuitionFee: 0,
        subjects: [
          SeedSubjectTemplate(termName: '1st Semester', code: 'MBA-6101', title: 'Strategic Management & Leadership', credit: 3, type: 'Theory', creditMode: 'open'),
          SeedSubjectTemplate(termName: '1st Semester', code: 'MBA-6102', title: 'Corporate Finance & Valuation', credit: 3, type: 'Theory', creditMode: 'open'),
          SeedSubjectTemplate(termName: '2nd Semester', code: 'MBA-6201', title: 'Business Analytics & Decision Modeling', credit: 3, type: 'Theory', creditMode: 'open'),
        ],
      ),
    ],
  ),
};

String resolveEffectiveGradingScale(
  AcademicProgramItem? program, {
  Map<String, dynamic>? department,
}) {
  if (program != null) return program.gradingScale;
  final deptScale = department?['grading_scale']?.toString().trim();
  if (deptScale == 'gpa_5' || deptScale == 'cgpa_4') {
    return deptScale!;
  }
  return 'cgpa_4';
}

String resolveEffectiveGradingScaleFromMap({
  Map<String, dynamic>? program,
  Map<String, dynamic>? department,
  List<Map<String, dynamic>>? gradeRows,
}) {
  final progScale = program?['grading_scale']?.toString().trim();
  if (progScale == 'gpa_5' || progScale == 'cgpa_4') {
    return progScale!;
  }
  final deptScale = department?['grading_scale']?.toString().trim();
  if (deptScale == 'gpa_5' || deptScale == 'cgpa_4') {
    return deptScale!;
  }
  final termType = program?['term_type']?.toString().trim();
  final tier = program?['tier_category']?.toString().trim();
  if (termType == 'class' ||
      termType == 'year' ||
      tier == 'primary' ||
      tier == 'secondary' ||
      tier == 'higher_secondary') {
    return 'gpa_5';
  }
  if (gradeRows != null) {
    for (final row in gradeRows) {
      final rowScale = row['grading_scale']?.toString().trim();
      if (rowScale == 'gpa_5' || rowScale == 'cgpa_4') {
        return rowScale!;
      }
    }
  }
  return 'cgpa_4';
}

String resolveEffectiveBillingModel(
  AcademicProgramItem? program,
  Map<String, dynamic>? department,
) {
  final deptModel = department?['billing_model']?.toString().trim();
  if (deptModel != null && deptModel.isNotEmpty && deptModel != 'inherit') {
    return deptModel;
  }
  return program?.billingModel ?? 'fixed_term';
}

String sanitizeProgramSlug(String input) {
  final lower = input.trim().toLowerCase();
  final replaced = lower.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  final collapsed = replaced.replaceAll(RegExp(r'^_+|_+$'), '');
  return collapsed.isEmpty ? 'custom_program' : collapsed;
}

({
  List<AcademicProgramItem> turningOn,
  List<AcademicProgramItem> turningOff,
  List<AcademicProgramItem> unchangedOn,
}) computePresetDiff(
  List<AcademicProgramItem> programs,
  InstitutionPresetDef preset,
) {
  final target = preset.enabledProgramSlugs.toSet();
  final turningOn = <AcademicProgramItem>[];
  final turningOff = <AcademicProgramItem>[];
  final unchangedOn = <AcademicProgramItem>[];

  for (final p in programs) {
    final shouldBeOn = target.contains(p.slug);
    if (shouldBeOn && !p.isEnabled) {
      turningOn.add(p);
    } else if (!shouldBeOn && p.isEnabled && p.isBuiltIn) {
      turningOff.add(p);
    } else if (shouldBeOn && p.isEnabled) {
      unchangedOn.add(p);
    }
  }

  return (
    turningOn: turningOn,
    turningOff: turningOff,
    unchangedOn: unchangedOn,
  );
}
