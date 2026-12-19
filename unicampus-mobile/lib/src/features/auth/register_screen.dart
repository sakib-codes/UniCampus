import 'dart:async';

import 'package:animations/animations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/academic_programs.dart';
import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';
import '../../widgets/common/uc_button.dart';
import 'controllers/auth_controller.dart';
import 'account_status_screen.dart';
import 'utils/registration_validators.dart';
import 'widgets/auth_text_field.dart';
import 'widgets/register_steps/register_credentials_step.dart';
import 'widgets/register_steps/register_guardian_address_step.dart';
import 'widgets/register_steps/register_identity_step.dart';
import 'widgets/register_steps/register_payment_step.dart';

class RegisterScreen extends StatefulWidget {
  final String? initialEmail;
  final String? initialName;
  final bool isOAuthRegistration;

  const RegisterScreen({
    super.key,
    this.initialEmail,
    this.initialName,
    this.isOAuthRegistration = false,
  });

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailOtpController = TextEditingController();
  final TextEditingController _phoneOtpController = TextEditingController();

  final TextEditingController _designationController = TextEditingController();
  final TextEditingController _academicYearController =
      TextEditingController(text: DateTime.now().year.toString());
  final TextEditingController _nidOrBirthCertController =
      TextEditingController();

  // Optional BD Board Exam & Admission Payment controllers (Student)
  final TextEditingController _boardNameController =
      TextEditingController(text: 'Dhaka');
  final TextEditingController _boardYearController = TextEditingController();
  final TextEditingController _boardRollController = TextEditingController();
  final TextEditingController _boardGpaController = TextEditingController();
  final TextEditingController _admPayTrxController = TextEditingController();
  final TextEditingController _admPayAmountController =
      TextEditingController(text: '15000');

  // Identity, Guardian & Address controllers
  final TextEditingController _fatherNameController = TextEditingController();
  final TextEditingController _fatherPhoneController = TextEditingController();
  final TextEditingController _fatherNidController = TextEditingController();
  final TextEditingController _motherNameController = TextEditingController();
  final TextEditingController _motherPhoneController = TextEditingController();
  final TextEditingController _motherNidController = TextEditingController();
  final TextEditingController _localGuardianNameController =
      TextEditingController();
  final TextEditingController _localGuardianRelationController =
      TextEditingController();
  final TextEditingController _localGuardianPhoneController =
      TextEditingController();
  final TextEditingController _localGuardianNidController =
      TextEditingController();
  final TextEditingController _nationalityController =
      TextEditingController(text: 'Bangladeshi');
  final TextEditingController _emergencyPhoneController =
      TextEditingController();
  final TextEditingController _presentAddressController =
      TextEditingController();
  final TextEditingController _permanentAddressController =
      TextEditingController();

  // Primary/Secondary & SSC/HSC/Undergrad controllers
  final TextEditingController _prevSchoolController = TextEditingController();
  final TextEditingController _prevClassController = TextEditingController();
  final TextEditingController _sscYearController =
      TextEditingController(text: '2022');
  final TextEditingController _sscInstController = TextEditingController();
  final TextEditingController _sscRollController = TextEditingController();
  final TextEditingController _sscRegController = TextEditingController();
  final TextEditingController _sscGpaController = TextEditingController();
  final TextEditingController _hscYearController =
      TextEditingController(text: '2024');
  final TextEditingController _hscInstController = TextEditingController();
  final TextEditingController _hscRollController = TextEditingController();
  final TextEditingController _hscRegController = TextEditingController();
  final TextEditingController _hscGpaController = TextEditingController();
  final TextEditingController _studUgDegreeController = TextEditingController();
  final TextEditingController _studUgUniController = TextEditingController();
  final TextEditingController _studUgDeptController = TextEditingController();
  final TextEditingController _studUgYearController =
      TextEditingController(text: '2025');
  final TextEditingController _studUgCgpaController = TextEditingController();

  // Optional Faculty Qualifications controllers (Teacher)
  final TextEditingController _qualDegreeController = TextEditingController();
  final TextEditingController _qualInstitutionController =
      TextEditingController();
  final TextEditingController _qualSpecController = TextEditingController();
  final TextEditingController _qualExpController =
      TextEditingController(text: '2');
  final TextEditingController _teachUgYearController =
      TextEditingController(text: '2018');
  final TextEditingController _teachUgCgpaController = TextEditingController();
  final TextEditingController _teachPgDegreeController =
      TextEditingController();
  final TextEditingController _teachPgUniController = TextEditingController();
  final TextEditingController _teachPgYearController = TextEditingController();
  final TextEditingController _teachPgCgpaController = TextEditingController();
  final TextEditingController _ntrcaController = TextEditingController();
  final TextEditingController _researchUrlController = TextEditingController();

  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  int _currentStep = 0; // Student: 0..7 (8 steps), Teacher: 0..6 (7 steps)
  final ScrollController _scrollController = ScrollController();
  bool _isGoingBack = false;
  bool _isSubmitting = false;
  bool _isLoadingOptions = false;
  String? _optionsError;
  UserRole _role = UserRole.student;
  Timer? _redirectTimer;

  List<Map<String, dynamic>> _programs = const [];
  List<Map<String, dynamic>> _departments = const [];
  List<Map<String, dynamic>> _semesters = const [];

  String? _selectedProgramName;
  String? _selectedDepartmentName;
  String? _selectedSemesterName;
  String? _selectedAcademicGroup;
  String _selectedVersionMedium = 'Bangla Version';
  String _selectedShift = 'Morning';
  String _dateOfBirth = '';
  String _gender = 'Male';
  String _bloodGroup = 'B+';
  String _religion = 'Islam';
  String _selectedEmploymentType = 'Full-Time';
  bool _sameAddress = true;
  String _selectedIdDocType = 'Birth Certificate';
  String _sscBoard = 'Dhaka';
  String _sscGroup = 'Science';
  String _hscBoard = 'Dhaka';
  String _hscGroup = 'Science';
  String _selectedAdmPayMethod = 'bKash';
  String _admPaidDate = '';
  final Map<String, PlatformFile> _pickedFiles = <String, PlatformFile>{};

  int get _totalSteps => _role == UserRole.student ? 8 : 7;

  bool _showOtpSection = false;
  bool _emailOtpSent = false;
  bool _phoneOtpSent = false;
  bool _emailVerified = false;
  bool _phoneVerified = false;
  bool _isSendingEmailOtp = false;
  bool _isVerifyingEmailOtp = false;
  bool _isSendingPhoneOtp = false;
  bool _isVerifyingPhoneOtp = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialEmail != null && widget.initialEmail!.isNotEmpty) {
      _emailController.text = widget.initialEmail!;
      if (widget.isOAuthRegistration) _emailVerified = true;
    }
    if (widget.initialName != null && widget.initialName!.isNotEmpty) {
      _fullNameController.text = widget.initialName!;
    }
    _loadAcademicOptions();
  }

  List<Map<String, dynamic>> get _filteredDepartments {
    if (_selectedProgramName == null) return _departments;
    final prog = _programs.firstWhere(
      (p) => p['name']?.toString() == _selectedProgramName,
      orElse: () => const {},
    );
    final pid = prog['id']?.toString();
    final pslug = prog['slug']?.toString();
    if ((pid == null || pid.isEmpty) && (pslug == null || pslug.isEmpty)) {
      return _departments;
    }
    return _departments.where((d) {
      final dPid = d['program_id']?.toString();
      final dSlug = d['program_slug']?.toString();
      if (pid != null && pid.isNotEmpty && dPid != null && dPid.isNotEmpty) {
        return dPid == pid;
      }
      if (pslug != null &&
          pslug.isNotEmpty &&
          dSlug != null &&
          dSlug.isNotEmpty) {
        return dSlug == pslug;
      }
      return false;
    }).toList();
  }

  Map<String, dynamic>? get _selectedProgram {
    if (_selectedProgramName == null) return null;
    for (final p in _programs) {
      if (p['name']?.toString() == _selectedProgramName) return p;
    }
    return null;
  }

  bool get _isSchoolOrCollegeProgram {
    final tier =
        (_selectedProgram?['tier_category'] ?? '').toString().toLowerCase();
    return tier == 'primary' ||
        tier == 'secondary' ||
        tier == 'higher_secondary';
  }

  Future<void> _loadAcademicOptions() async {
    if (!SupabaseService.instance.isLiveMode) {
      final demoProgs = builtInAcademicPrograms
          .map((p) => <String, dynamic>{
                'id': p.id,
                'slug': p.slug,
                'name': p.name,
                'tier_category': p.tierCategory,
                'term_labels': p.termLabels,
                'grading_scale': p.gradingScale,
              })
          .toList();
      final demoDepts = <Map<String, dynamic>>[
        const {
          'id': 'dept-cse',
          'code': 'CSE',
          'name': 'Computer Science & Engineering',
          'program_id': 'prog-undergraduate',
          'program_slug': 'undergraduate',
        },
        const {
          'id': 'dept-bba',
          'code': 'BBA',
          'name': 'Business Administration',
          'program_id': 'prog-undergraduate',
          'program_slug': 'undergraduate',
        },
        const {
          'id': 'dept-msc-cse',
          'code': 'MS-CSE',
          'name': 'M.Sc. in Computer Science',
          'program_id': 'prog-postgraduate',
          'program_slug': 'postgraduate',
        },
        const {
          'id': 'dept-mba',
          'code': 'MBA',
          'name': 'Master of Business Administration (MBA)',
          'program_id': 'prog-postgraduate',
          'program_slug': 'postgraduate',
        },
        const {
          'id': 'dept-hsc-sci',
          'code': 'HSC-SCI',
          'name': 'HSC Science',
          'program_id': 'prog-hsc',
          'program_slug': 'hsc',
        },
        const {
          'id': 'dept-sec-sci',
          'code': 'SEC-SCI',
          'name': 'Secondary Science (Class 6–10)',
          'program_id': 'prog-secondary-ssc',
          'program_slug': 'secondary_ssc',
        },
        const {
          'id': 'dept-pri-gen',
          'code': 'PRI-GEN',
          'name': 'Primary General (Class 1–5)',
          'program_id': 'prog-primary',
          'program_slug': 'primary',
        },
      ];
      final ugProg = demoProgs.firstWhere(
        (p) => p['slug'] == 'undergraduate',
        orElse: () => demoProgs.first,
      );
      final ugPid = ugProg['id']?.toString();
      final ugDepts = demoDepts
          .where((d) => d['program_id']?.toString() == ugPid)
          .toList();
      final defaultDept = ugDepts.isNotEmpty ? ugDepts.first : demoDepts.first;
      final ugLabels = (ugProg['term_labels'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList();
      final demoSems = List.generate(
        ugLabels.length,
        (i) => <String, dynamic>{
          'id': 'sem-demo-${i + 1}',
          'name': ugLabels[i],
        },
      );
      if (!mounted) return;
      setState(() {
        _programs = demoProgs;
        _departments = demoDepts;
        _selectedProgramName = ugProg['name']?.toString();
        _selectedDepartmentName = defaultDept['name']?.toString();
        _semesters = demoSems;
        _selectedSemesterName =
            demoSems.isNotEmpty ? demoSems.first['name']?.toString() : null;
        _isLoadingOptions = false;
        _optionsError = null;
      });
      return;
    }

    setState(() {
      _isLoadingOptions = true;
      _optionsError = null;
    });
    try {
      final results = await Future.wait([
        SupabaseService.instance.fetchAcademicPrograms(activeOnly: true),
        SupabaseService.instance.fetchDepartments(),
      ]);
      if (!mounted) return;
      final progs = results[0];
      final depts = results[1];

      Map<String, dynamic>? initialProg = progs.isNotEmpty ? progs.first : null;
      if (progs.isNotEmpty && depts.isNotEmpty) {
        for (final p in progs) {
          final pid = p['id']?.toString();
          if (pid != null &&
              pid.isNotEmpty &&
              depts.any((d) => d['program_id']?.toString() == pid)) {
            initialProg = p;
            break;
          }
        }
      }
      final firstProgName = initialProg?['name']?.toString();
      final firstProgId = initialProg?['id']?.toString();
      final initialDepts = (firstProgId != null && firstProgId.isNotEmpty)
          ? depts
              .where((d) => d['program_id']?.toString() == firstProgId)
              .toList()
          : depts;

      List<Map<String, dynamic>> sems = const [];
      String? firstDeptName;
      if (initialDepts.isNotEmpty) {
        firstDeptName = initialDepts.first['name']?.toString();
        final firstDeptId = initialDepts.first['id']?.toString();
        if (firstDeptId != null && firstDeptId.isNotEmpty) {
          sems = await SupabaseService.instance.fetchSemesters(
            departmentId: firstDeptId,
          );
        }
      }
      if (!mounted) return;

      setState(() {
        _programs = progs;
        _departments = depts;
        _selectedProgramName = firstProgName;
        _selectedDepartmentName = firstDeptName;
        _semesters = sems;
        _selectedSemesterName =
            sems.isNotEmpty ? sems.first['name']?.toString() : null;
        _isLoadingOptions = false;
        if (depts.isEmpty) {
          _optionsError =
              'No departments configured yet. Tap Retry once an admin adds departments.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingOptions = false;
        _optionsError = 'Failed to load academic options: $e';
      });
    }
  }

  Future<void> _onProgramChanged(String? programName) async {
    setState(() {
      _selectedProgramName = programName;
      _selectedAcademicGroup = null;
      _semesters = const [];
      _selectedSemesterName = null;
    });
    final filtered = _filteredDepartments;
    final nextDept =
        filtered.isNotEmpty ? filtered.first['name']?.toString() : null;
    await _onDepartmentChanged(nextDept);
  }

  Future<void> _onDepartmentChanged(String? departmentName) async {
    setState(() {
      _selectedDepartmentName = departmentName;
      _semesters = const [];
      _selectedSemesterName = null;
    });
    if (departmentName == null) return;
    if (!SupabaseService.instance.isLiveMode) {
      final prog = _selectedProgram;
      final labels = (prog?['term_labels'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList();
      final demoSems = List.generate(
        labels.length,
        (i) => <String, dynamic>{'id': 'sem-demo-${i + 1}', 'name': labels[i]},
      );
      setState(() {
        _semesters = demoSems;
        _selectedSemesterName =
            demoSems.isNotEmpty ? demoSems.first['name']?.toString() : null;
      });
      return;
    }

    final dept = _filteredDepartments.firstWhere(
      (d) => d['name']?.toString() == departmentName,
      orElse: () => _departments.firstWhere(
        (d) => d['name']?.toString() == departmentName,
        orElse: () => const {},
      ),
    );
    final deptId = dept['id']?.toString();
    if (deptId == null || deptId.isEmpty) return;

    try {
      final sems = await SupabaseService.instance.fetchSemesters(
        departmentId: deptId,
      );
      if (!mounted || _selectedDepartmentName != departmentName) return;
      setState(() {
        _semesters = sems;
        _selectedSemesterName =
            sems.isNotEmpty ? sems.first['name']?.toString() : null;
      });
    } catch (_) {
      if (!mounted || _selectedDepartmentName != departmentName) return;
      setState(() {
        _semesters = const [];
        _selectedSemesterName = null;
      });
    }
  }

  Future<void> _sendOtp(String channel) async {
    final target = channel == 'email'
        ? _emailController.text.trim()
        : _phoneController.text.trim();
    if (target.isEmpty) {
      _showMessage(
        channel == 'email'
            ? 'Enter your email address first'
            : 'Enter your phone number first',
        isError: true,
      );
      return;
    }
    setState(() {
      if (channel == 'email') {
        _isSendingEmailOtp = true;
      } else {
        _isSendingPhoneOtp = true;
      }
    });
    try {
      final res = await SupabaseService.instance.sendRegistrationOtp(
        channel: channel,
        target: target,
      );
      if (!mounted) return;
      final sandboxCode = res['sandboxCode']?.toString();
      setState(() {
        if (channel == 'email') {
          _emailOtpSent = true;
          if (sandboxCode != null && sandboxCode.isNotEmpty) {
            _emailOtpController.text = sandboxCode;
          }
        } else {
          _phoneOtpSent = true;
          if (sandboxCode != null && sandboxCode.isNotEmpty) {
            _phoneOtpController.text = sandboxCode;
          }
        }
      });
      _showMessage(
        sandboxCode != null && sandboxCode.isNotEmpty
            ? 'Verification code sent (sandbox: $sandboxCode)'
            : 'Verification code sent to $target',
      );
    } catch (e) {
      _showMessage('Failed to send OTP: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          if (channel == 'email') {
            _isSendingEmailOtp = false;
          } else {
            _isSendingPhoneOtp = false;
          }
        });
      }
    }
  }

  Future<void> _verifyOtp(String channel) async {
    final target = channel == 'email'
        ? _emailController.text.trim()
        : _phoneController.text.trim();
    final code = channel == 'email'
        ? _emailOtpController.text.trim()
        : _phoneOtpController.text.trim();
    if (target.isEmpty || code.length != 6) {
      _showMessage('Enter the 6-digit verification code', isError: true);
      return;
    }
    setState(() {
      if (channel == 'email') {
        _isVerifyingEmailOtp = true;
      } else {
        _isVerifyingPhoneOtp = true;
      }
    });
    try {
      final res = await SupabaseService.instance.verifyRegistrationOtp(
        channel: channel,
        target: target,
        code: code,
      );
      if (!mounted) return;
      if (res['verified'] == true) {
        setState(() {
          if (channel == 'email') {
            _emailVerified = true;
          } else {
            _phoneVerified = true;
          }
        });
        _showMessage('${channel == 'email' ? 'Email' : 'Phone'} verified!');
      } else {
        _showMessage('Verification failed', isError: true);
      }
    } catch (e) {
      _showMessage('Verification failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          if (channel == 'email') {
            _isVerifyingEmailOtp = false;
          } else {
            _isVerifyingPhoneOtp = false;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _redirectTimer?.cancel();
    _fullNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _emailOtpController.dispose();
    _phoneOtpController.dispose();
    _designationController.dispose();
    _academicYearController.dispose();
    _nidOrBirthCertController.dispose();
    _boardNameController.dispose();
    _boardYearController.dispose();
    _boardRollController.dispose();
    _boardGpaController.dispose();
    _admPayTrxController.dispose();
    _admPayAmountController.dispose();
    _fatherNameController.dispose();
    _fatherPhoneController.dispose();
    _fatherNidController.dispose();
    _motherNameController.dispose();
    _motherPhoneController.dispose();
    _motherNidController.dispose();
    _localGuardianNameController.dispose();
    _localGuardianRelationController.dispose();
    _localGuardianPhoneController.dispose();
    _localGuardianNidController.dispose();
    _nationalityController.dispose();
    _emergencyPhoneController.dispose();
    _presentAddressController.dispose();
    _permanentAddressController.dispose();
    _prevSchoolController.dispose();
    _prevClassController.dispose();
    _sscYearController.dispose();
    _sscInstController.dispose();
    _sscRollController.dispose();
    _sscRegController.dispose();
    _sscGpaController.dispose();
    _hscYearController.dispose();
    _hscInstController.dispose();
    _hscRollController.dispose();
    _hscRegController.dispose();
    _hscGpaController.dispose();
    _studUgDegreeController.dispose();
    _studUgUniController.dispose();
    _studUgDeptController.dispose();
    _studUgYearController.dispose();
    _studUgCgpaController.dispose();
    _qualDegreeController.dispose();
    _qualInstitutionController.dispose();
    _qualSpecController.dispose();
    _qualExpController.dispose();
    _teachUgYearController.dispose();
    _teachUgCgpaController.dispose();
    _teachPgDegreeController.dispose();
    _teachPgUniController.dispose();
    _teachPgYearController.dispose();
    _teachPgCgpaController.dispose();
    _ntrcaController.dispose();
    _researchUrlController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    final colors = context.appColors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? colors.danger : colors.success,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  void _scrollToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _nextStep() {
    setState(() {
      _isGoingBack = false;
      _currentStep++;
    });
    _scrollToTop();
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() {
        _isGoingBack = true;
        _currentStep--;
      });
      _scrollToTop();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleRegister() async {
    if (_isSubmitting) return;

    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    final wantsPassword =
        !widget.isOAuthRegistration || password.isNotEmpty || confirm.isNotEmpty;
    if (wantsPassword) {
      final pwErr = RegistrationValidators.validatePassword(password);
      if (pwErr != null) {
        _showMessage(pwErr, isError: true);
        return;
      }
    }
    if (password != confirm) {
      _showMessage('Passwords do not match', isError: true);
      return;
    }

    final prog = _selectedProgram;
    final dept = _filteredDepartments.firstWhere(
      (d) => d['name']?.toString() == _selectedDepartmentName,
      orElse: () => _departments.firstWhere(
        (d) => d['name']?.toString() == _selectedDepartmentName,
        orElse: () => const {},
      ),
    );
    final sem = _semesters.firstWhere(
      (s) => s['name']?.toString() == _selectedSemesterName,
      orElse: () => const {},
    );

    List<Map<String, dynamic>>? boardExams;
    Map<String, dynamic>? undergradDossier;
    Map<String, dynamic>? admissionPayment;
    Map<String, dynamic>? teacherQualifications;
    Map<String, dynamic>? verificationDocuments;

    final reqExams = (_selectedProgram?['required_prior_exams'] as List<dynamic>? ??
            const ['SSC', 'HSC'])
        .map((e) => e.toString())
        .toList();

    if (_role == UserRole.student) {
      final list = <Map<String, dynamic>>[];
      if (reqExams.contains('SSC') && _sscRollController.text.trim().isNotEmpty) {
        list.add(<String, dynamic>{
          'exam': 'SSC',
          'board': _sscBoard,
          'group': _sscGroup,
          'passing_year': _sscYearController.text.trim(),
          'roll_number': _sscRollController.text.trim(),
          'registration_number': _sscRegController.text.trim(),
          'gpa': _sscGpaController.text.trim(),
          if (_sscInstController.text.trim().isNotEmpty)
            'institution': _sscInstController.text.trim(),
          if (_pickedFiles['sscMarksheetFile'] != null)
            'marksheet_filename': _pickedFiles['sscMarksheetFile']!.name,
        });
      }
      if (reqExams.contains('HSC') && _hscRollController.text.trim().isNotEmpty) {
        list.add(<String, dynamic>{
          'exam': 'HSC',
          'board': _hscBoard,
          'group': _hscGroup,
          'passing_year': _hscYearController.text.trim(),
          'roll_number': _hscRollController.text.trim(),
          'registration_number': _hscRegController.text.trim(),
          'gpa': _hscGpaController.text.trim(),
          if (_hscInstController.text.trim().isNotEmpty)
            'institution': _hscInstController.text.trim(),
          if (_pickedFiles['hscMarksheetFile'] != null)
            'marksheet_filename': _pickedFiles['hscMarksheetFile']!.name,
        });
      }
      if (list.isNotEmpty) boardExams = list;

      if (reqExams.contains('UNDERGRAD') &&
          _studUgDegreeController.text.trim().isNotEmpty) {
        undergradDossier = <String, dynamic>{
          'degree': _studUgDegreeController.text.trim(),
          'university': _studUgUniController.text.trim(),
          if (_studUgDeptController.text.trim().isNotEmpty)
            'department': _studUgDeptController.text.trim(),
          'passing_year': _studUgYearController.text.trim(),
          'cgpa': _studUgCgpaController.text.trim(),
          if (_pickedFiles['undergradTranscriptFile'] != null)
            'transcript_filename': _pickedFiles['undergradTranscriptFile']!.name,
        };
      }

      final trx = _admPayTrxController.text.trim();
      final amt = double.tryParse(_admPayAmountController.text.trim());
      if (trx.isNotEmpty || (amt != null && amt > 0)) {
        admissionPayment = <String, dynamic>{
          'method': _selectedAdmPayMethod,
          if (trx.isNotEmpty) 'trx_id': trx,
          if (amt != null && amt > 0) 'amount': amt.toStringAsFixed(0),
          if (_admPaidDate.isNotEmpty) 'paid_date': _admPaidDate,
          if (_pickedFiles['paymentSlipFile'] != null)
            'slip_filename': _pickedFiles['paymentSlipFile']!.name,
        };
      }

      final lgName = _localGuardianNameController.text.trim();
      final lgRel = _localGuardianRelationController.text.trim();
      final lgPhone = _localGuardianPhoneController.text.trim();
      final lgNid = _localGuardianNidController.text.trim();
      verificationDocuments = <String, dynamic>{
        if (_fatherNidController.text.trim().isNotEmpty)
          'father_nid_no': _fatherNidController.text.trim(),
        if (_motherNidController.text.trim().isNotEmpty)
          'mother_nid_no': _motherNidController.text.trim(),
        if (_prevSchoolController.text.trim().isNotEmpty)
          'previous_school': _prevSchoolController.text.trim(),
        if (_prevClassController.text.trim().isNotEmpty)
          'previous_class': _prevClassController.text.trim(),
        if (lgName.isNotEmpty || lgPhone.isNotEmpty)
          'local_guardian': <String, dynamic>{
            if (lgName.isNotEmpty) 'name': lgName,
            if (lgRel.isNotEmpty) 'relation': lgRel,
            if (lgPhone.isNotEmpty) 'phone': lgPhone,
            if (lgNid.isNotEmpty) 'nid_no': lgNid,
          },
      };
    } else {
      final deg = _qualDegreeController.text.trim();
      final inst = _qualInstitutionController.text.trim();
      final spec = _qualSpecController.text.trim();
      final exp = _qualExpController.text.trim();
      final desig = _designationController.text.trim();
      teacherQualifications = <String, dynamic>{
        if (desig.isNotEmpty) 'designation': desig,
        'employment_type': _selectedEmploymentType,
        if (deg.isNotEmpty) 'highest_degree': deg,
        if (deg.isNotEmpty) 'undergrad_degree': deg,
        if (inst.isNotEmpty) 'undergrad_university': inst,
        if (_teachUgYearController.text.trim().isNotEmpty)
          'undergrad_year': _teachUgYearController.text.trim(),
        if (_teachUgCgpaController.text.trim().isNotEmpty)
          'undergrad_cgpa': _teachUgCgpaController.text.trim(),
        if (_teachPgDegreeController.text.trim().isNotEmpty)
          'postgrad_degree': _teachPgDegreeController.text.trim(),
        if (_teachPgUniController.text.trim().isNotEmpty)
          'postgrad_university': _teachPgUniController.text.trim(),
        if (_teachPgYearController.text.trim().isNotEmpty)
          'postgrad_year': _teachPgYearController.text.trim(),
        if (_teachPgCgpaController.text.trim().isNotEmpty)
          'postgrad_cgpa': _teachPgCgpaController.text.trim(),
        if (spec.isNotEmpty) 'specialization': spec,
        if (exp.isNotEmpty) 'experience_years': exp,
        if (_pickedFiles['cvFile'] != null)
          'cv_filename': _pickedFiles['cvFile']!.name,
        if (_pickedFiles['certificateFile'] != null)
          'certificate_filename': _pickedFiles['certificateFile']!.name,
      };
      verificationDocuments = <String, dynamic>{
        if (_ntrcaController.text.trim().isNotEmpty)
          'ntrca_or_index_no': _ntrcaController.text.trim(),
        if (_researchUrlController.text.trim().isNotEmpty)
          'research_profile_url': _researchUrlController.text.trim(),
      };
    }

    setState(() => _isSubmitting = true);
    final result = await AuthController.instance.register(
      fullName: _fullNameController.text,
      email: _emailController.text,
      password: password,
      role: _role,
      departmentId: dept['id']?.toString(),
      departmentName: _selectedDepartmentName,
      departmentCode: dept['code']?.toString(),
      semesterId: sem['id']?.toString(),
      semesterName: _selectedSemesterName,
      designation: _designationController.text.trim(),
      programId: prog?['id']?.toString(),
      programName: _selectedProgramName,
      phone: _phoneController.text.trim(),
      academicGroup: _selectedAcademicGroup,
      shiftName: _isSchoolOrCollegeProgram ? _selectedShift : 'Morning',
      versionMedium: _isSchoolOrCollegeProgram ? _selectedVersionMedium : null,
      idDocumentType: _nidOrBirthCertController.text.trim().isNotEmpty
          ? _selectedIdDocType
          : null,
      nidOrBirthCert: _nidOrBirthCertController.text.trim(),
      academicYear: _academicYearController.text.trim(),
      dateOfBirth: _dateOfBirth,
      gender: _gender,
      bloodGroup: _bloodGroup,
      religion: _religion,
      nationality: _nationalityController.text.trim().isNotEmpty
          ? _nationalityController.text.trim()
          : 'Bangladeshi',
      fatherName: _fatherNameController.text.trim(),
      fatherPhone: _fatherPhoneController.text.trim(),
      motherName: _motherNameController.text.trim(),
      motherPhone: _motherPhoneController.text.trim(),
      emergencyPhone: _role == UserRole.student
          ? _fatherPhoneController.text.trim()
          : _emergencyPhoneController.text.trim(),
      presentAddress: _presentAddressController.text.trim(),
      permanentAddress: _sameAddress
          ? _presentAddressController.text.trim()
          : _permanentAddressController.text.trim(),
      emailVerified: _emailVerified,
      phoneVerified: _phoneVerified,
      isOAuthRegistration: widget.isOAuthRegistration,
      boardExams: boardExams,
      undergradDossier: undergradDossier,
      teacherQualifications: teacherQualifications,
      admissionPayment: admissionPayment,
      verificationDocuments: verificationDocuments,
      files: _pickedFiles.isNotEmpty ? _pickedFiles : null,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (!result.success) {
      _showMessage(
        result.message ?? 'Registration failed. Please check your inputs.',
        isError: true,
      );
      return;
    }

    _showMessage(result.message ?? 'Account created successfully!');
    _redirectTimer?.cancel();
    _redirectTimer = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      if (SupabaseService.instance.isLiveMode) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => const AccountStatusScreen(
              initialState: AuthGateState.pendingApproval,
            ),
          ),
          (_) => false,
        );
      } else {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            // Thin top onboarding progress bar (Slack / Google progressive flow)
            TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              tween: Tween<double>(end: (_currentStep + 1) / _totalSteps),
              builder: (context, value, _) {
                return LinearProgressIndicator(
                  value: value,
                  minHeight: 3.5,
                  backgroundColor: colors.line,
                  valueColor: AlwaysStoppedAnimation<Color>(colors.brand),
                );
              },
            ),

            // Custom Back Navigation + Step Indicator
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colors.line,
                        width: 1.0,
                      ),
                    ),
                    child: IconButton(
                      onPressed: _prevStep,
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 18,
                      ),
                      color: colors.fg,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ),
                  Text(
                    'Step ${_currentStep + 1} of $_totalSteps',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.fgMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),

            // Main Content
            Expanded(
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (_currentStep == 0) ...[
                      const SizedBox(height: 12),
                      // Rocket Lottie animation (shown only on Step 1 so form steps stay in view)
                      SizedBox(
                        width: 88,
                        height: 88,
                        child: Lottie.asset(
                          'assets/lottie/rocket.lottie',
                          fit: BoxFit.contain,
                          animate: !MediaQuery.disableAnimationsOf(context),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Join UniCampus',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 28),
                    ] else
                      const SizedBox(height: 8),

                    // Content area - conditionally wrapped
                    if (_currentStep == 0)
                      // Role selection renders WITHOUT the outer white card
                      PageTransitionSwitcher(
                        duration: const Duration(milliseconds: 180),
                        reverse: _isGoingBack,
                        transitionBuilder: (
                          Widget child,
                          Animation<double> animation,
                          Animation<double> secondaryAnimation,
                        ) {
                          return SharedAxisTransition(
                            animation: animation,
                            secondaryAnimation: secondaryAnimation,
                            transitionType: SharedAxisTransitionType.horizontal,
                            fillColor: Colors.transparent,
                            child: child,
                          );
                        },
                        child: _buildCurrentStep(),
                      )
                    else
                      // Other steps render inside the surface card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: colors.line, width: 1.0),
                          boxShadow: AppShadows.subtle(context),
                        ),
                        child: PageTransitionSwitcher(
                          duration: const Duration(milliseconds: 400),
                          reverse: _isGoingBack,
                          transitionBuilder: (
                            Widget child,
                            Animation<double> animation,
                            Animation<double> secondaryAnimation,
                          ) {
                            return SharedAxisTransition(
                              animation: animation,
                              secondaryAnimation: secondaryAnimation,
                              transitionType:
                                  SharedAxisTransitionType.horizontal,
                              fillColor: colors.surface,
                              child: child,
                            );
                          },
                          child: _buildCurrentStep(),
                        ),
                      ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentStep() {
    switch (_currentStep) {
      case 0:
        return _buildRoleSelectionStep();
      case 1:
        return _buildInfoStep();
      case 2:
        return RegisterIdentityStep(
          isStudent: _role == UserRole.student,
          dateOfBirth: _dateOfBirth,
          onDateOfBirthChanged: (v) => setState(() => _dateOfBirth = v),
          gender: _gender,
          onGenderChanged: (v) => setState(() => _gender = v),
          bloodGroup: _bloodGroup,
          onBloodGroupChanged: (v) => setState(() => _bloodGroup = v),
          religion: _religion,
          onReligionChanged: (v) => setState(() => _religion = v),
          nationalityController: _nationalityController,
          idDocumentType: _selectedIdDocType,
          onIdDocumentTypeChanged: (v) => setState(() => _selectedIdDocType = v),
          nidController: _nidOrBirthCertController,
          idDocFileName: _pickedFiles[_role == UserRole.student
                  ? 'studentIdDocFile'
                  : 'teacherNidFile']
              ?.name,
          onIdDocPicked: (file) => setState(() {
            _pickedFiles[_role == UserRole.student
                ? 'studentIdDocFile'
                : 'teacherNidFile'] = file;
          }),
          bloodGroupProofFileName: _pickedFiles['bloodGroupProofFile']?.name,
          onBloodGroupProofPicked: (file) => setState(() {
            _pickedFiles['bloodGroupProofFile'] = file;
          }),
          onContinue: () {
            final dobErr = RegistrationValidators.validateDateOfBirth(
              _dateOfBirth,
              isTeacher: _role == UserRole.teacher,
            );
            if (dobErr != null) {
              _showMessage(dobErr, isError: true);
              return;
            }
            final idErr = RegistrationValidators.validateNidOrBirthCert(
              _nidOrBirthCertController.text,
              docType: _role == UserRole.student ? _selectedIdDocType : 'NID',
            );
            if (idErr != null) {
              _showMessage(idErr, isError: true);
              return;
            }
            _nextStep();
          },
          footer: _buildFooter(),
        );
      case 3:
        return RegisterGuardianAddressStep(
          isStudent: _role == UserRole.student,
          fatherNameController: _fatherNameController,
          fatherPhoneController: _fatherPhoneController,
          fatherNidController: _fatherNidController,
          fatherNidFileName: _pickedFiles['fatherNidFile']?.name,
          onFatherNidPicked: (f) =>
              setState(() => _pickedFiles['fatherNidFile'] = f),
          motherNameController: _motherNameController,
          motherPhoneController: _motherPhoneController,
          motherNidController: _motherNidController,
          motherNidFileName: _pickedFiles['motherNidFile']?.name,
          onMotherNidPicked: (f) =>
              setState(() => _pickedFiles['motherNidFile'] = f),
          localGuardianNameController: _localGuardianNameController,
          localGuardianRelationController: _localGuardianRelationController,
          localGuardianPhoneController: _localGuardianPhoneController,
          localGuardianNidController: _localGuardianNidController,
          emergencyPhoneController: _emergencyPhoneController,
          presentAddressController: _presentAddressController,
          permanentAddressController: _permanentAddressController,
          sameAddress: _sameAddress,
          onSameAddressChanged: (v) => setState(() => _sameAddress = v),
          onValidationError: (msg) => _showMessage(msg, isError: true),
          onContinue: _nextStep,
          footer: _buildFooter(),
        );
      case 4:
        return _buildAcademicStep();
      case 5:
        final reqExams = (_selectedProgram?['required_prior_exams']
                    as List<dynamic>? ??
                const ['SSC', 'HSC'])
            .map((e) => e.toString())
            .toList();
        return RegisterCredentialsStep(
          isStudent: _role == UserRole.student,
          isSchoolOrCollege: _isSchoolOrCollegeProgram,
          requiredPriorExams: reqExams,
          prevSchoolController: _prevSchoolController,
          prevClassController: _prevClassController,
          transferCertFileName: _pickedFiles['transferCertFile']?.name,
          onTransferCertPicked: (f) =>
              setState(() => _pickedFiles['transferCertFile'] = f),
          sscBoard: _sscBoard,
          onSscBoardChanged: (v) => setState(() => _sscBoard = v),
          sscGroup: _sscGroup,
          onSscGroupChanged: (v) => setState(() => _sscGroup = v),
          sscYearController: _sscYearController,
          sscInstController: _sscInstController,
          sscRollController: _sscRollController,
          sscRegController: _sscRegController,
          sscGpaController: _sscGpaController,
          sscMarksheetFileName: _pickedFiles['sscMarksheetFile']?.name,
          onSscMarksheetPicked: (f) =>
              setState(() => _pickedFiles['sscMarksheetFile'] = f),
          sscRegCardFileName: _pickedFiles['sscRegCardFile']?.name,
          onSscRegCardPicked: (f) =>
              setState(() => _pickedFiles['sscRegCardFile'] = f),
          hscBoard: _hscBoard,
          onHscBoardChanged: (v) => setState(() => _hscBoard = v),
          hscGroup: _hscGroup,
          onHscGroupChanged: (v) => setState(() => _hscGroup = v),
          hscYearController: _hscYearController,
          hscInstController: _hscInstController,
          hscRollController: _hscRollController,
          hscRegController: _hscRegController,
          hscGpaController: _hscGpaController,
          hscMarksheetFileName: _pickedFiles['hscMarksheetFile']?.name,
          onHscMarksheetPicked: (f) =>
              setState(() => _pickedFiles['hscMarksheetFile'] = f),
          hscRegCardFileName: _pickedFiles['hscRegCardFile']?.name,
          onHscRegCardPicked: (f) =>
              setState(() => _pickedFiles['hscRegCardFile'] = f),
          studUgDegreeController: _studUgDegreeController,
          studUgUniController: _studUgUniController,
          studUgDeptController: _studUgDeptController,
          studUgYearController: _studUgYearController,
          studUgCgpaController: _studUgCgpaController,
          studUgTranscriptFileName:
              _pickedFiles['undergradTranscriptFile']?.name,
          onStudUgTranscriptPicked: (f) =>
              setState(() => _pickedFiles['undergradTranscriptFile'] = f),
          studUgCertFileName: _pickedFiles['undergradCertFile']?.name,
          onStudUgCertPicked: (f) =>
              setState(() => _pickedFiles['undergradCertFile'] = f),
          teachUgDegreeController: _qualDegreeController,
          teachUgUniController: _qualInstitutionController,
          teachUgYearController: _teachUgYearController,
          teachUgCgpaController: _teachUgCgpaController,
          teachPgDegreeController: _teachPgDegreeController,
          teachPgUniController: _teachPgUniController,
          teachPgYearController: _teachPgYearController,
          teachPgCgpaController: _teachPgCgpaController,
          cvFileName: _pickedFiles['cvFile']?.name,
          onCvPicked: (f) => setState(() => _pickedFiles['cvFile'] = f),
          certFileName: _pickedFiles['certificateFile']?.name,
          onCertPicked: (f) =>
              setState(() => _pickedFiles['certificateFile'] = f),
          extraDocFileName: _pickedFiles[_isSchoolOrCollegeProgram
                  ? 'bedMedFile'
                  : 'experienceLetterFile']
              ?.name,
          onExtraDocPicked: (f) => setState(() {
            _pickedFiles[_isSchoolOrCollegeProgram
                ? 'bedMedFile'
                : 'experienceLetterFile'] = f;
          }),
          onValidationError: (msg) => _showMessage(msg, isError: true),
          onContinue: _nextStep,
          footer: _buildFooter(),
        );
      case 6:
        if (_role == UserRole.student) {
          return RegisterPaymentStep(
            paymentMethod: _selectedAdmPayMethod,
            onPaymentMethodChanged: (v) =>
                setState(() => _selectedAdmPayMethod = v),
            trxController: _admPayTrxController,
            amountController: _admPayAmountController,
            paidDate: _admPaidDate,
            onPaidDateChanged: (v) => setState(() => _admPaidDate = v),
            slipFileName: _pickedFiles['paymentSlipFile']?.name,
            onSlipPicked: (f) =>
                setState(() => _pickedFiles['paymentSlipFile'] = f),
            onContinue: () {
              final trxErr = RegistrationValidators.validateTrxId(
                _admPayTrxController.text,
              );
              if (trxErr != null) {
                _showMessage(trxErr, isError: true);
                return;
              }
              final amtErr = RegistrationValidators.validateAmount(
                _admPayAmountController.text,
              );
              if (amtErr != null) {
                _showMessage(amtErr, isError: true);
                return;
              }
              if (_pickedFiles['paymentSlipFile'] == null) {
                _showMessage(
                  'Please upload your Admission Pay Slip (PDF or JPG).',
                  isError: true,
                );
                return;
              }
              _nextStep();
            },
            footer: _buildFooter(),
          );
        }
        return _buildPasswordStep();
      case 7:
      default:
        return _buildPasswordStep();
    }
  }

  Widget _buildRoleSelectionStep() {
    return Column(
      key: const ValueKey('role_step'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'Choose your role',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: context.appColors.fg,
          ),
        ),
        const SizedBox(height: 36),
        Row(
          children: [
            Expanded(
              child: _buildRoleCard(
                role: UserRole.student,
                imagePath: 'assets/images/role_student.png',
                label: 'Student',
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _buildRoleCard(
                role: UserRole.teacher,
                imagePath: 'assets/images/role_teacher.png',
                label: 'Teacher',
              ),
            ),
          ],
        ),
        const SizedBox(height: 36),
        UcButton(
          label: 'Continue',
          onPressed: _nextStep,
          width: double.infinity,
          height: 52,
          borderRadius: 16,
        ),
      ],
    );
  }

  Widget _buildRoleCard({
    required UserRole role,
    required String imagePath,
    required String label,
  }) {
    final colors = context.appColors;
    final bool isSelected = _role == role;

    return GestureDetector(
      onTap: () => setState(() => _role = role),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? colors.brand : colors.line,
            width: isSelected ? 2.0 : 1.0,
          ),
          boxShadow: AppShadows.subtle(context),
        ),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Image.asset(
              imagePath,
              width: 76,
              height: 76,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 16),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: isSelected ? colors.brand : colors.fg,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 16),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: isSelected ? 40 : 24,
              height: 4,
              decoration: BoxDecoration(
                color: isSelected ? colors.brand : colors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  void _validateAndAdvanceInfoStep() {
    final nameErr = RegistrationValidators.validateName(
      _fullNameController.text,
      fieldLabel: 'your full name',
    );
    if (nameErr != null) {
      _showMessage(nameErr, isError: true);
      return;
    }
    final emailErr = RegistrationValidators.validateEmail(
      _emailController.text,
    );
    if (emailErr != null) {
      _showMessage(emailErr, isError: true);
      return;
    }
    if (_phoneController.text.trim().isNotEmpty) {
      final phoneErr = RegistrationValidators.validatePhone(
        _phoneController.text,
        fieldLabel: 'your mobile number',
      );
      if (phoneErr != null) {
        _showMessage(phoneErr, isError: true);
        return;
      }
    }
    _nextStep();
  }

  Widget _buildInfoStep() {
    final colors = context.appColors;
    final hasOtpTransport = SupabaseService.instance.hasPortalLookupTransport;
    return Column(
      key: const ValueKey('info_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Basic Info',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthTextField(
          label: 'Full Name',
          hintText: 'Enter full name',
          controller: _fullNameController,
          autofocus: true,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Email Address',
          hintText: 'Enter email address',
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Phone Number (Optional)',
          hintText: 'e.g. 017XXXXXXXX',
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _validateAndAdvanceInfoStep(),
        ),
        if (hasOtpTransport) ...[
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => setState(() => _showOtpSection = !_showOtpSection),
            icon: Icon(
              _showOtpSection ? Icons.expand_less : Icons.verified_user_outlined,
              size: 18,
            ),
            label: Text(
              _showOtpSection
                  ? 'Hide Contact Verification'
                  : 'Verify Email / Phone via OTP (Optional)',
            ),
          ),
          if (_showOtpSection) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _emailVerified
                              ? 'Email Verified'
                              : 'Email Verification',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _emailVerified ? colors.success : colors.fg,
                          ),
                        ),
                      ),
                      UcButton(
                        label: _emailOtpSent ? 'Resend' : 'Send Code',
                        height: 44,
                        variant: UcButtonVariant.outline,
                        isLoading: _isSendingEmailOtp,
                        onPressed:
                            _emailVerified ? null : () => _sendOtp('email'),
                      ),
                    ],
                  ),
                  if (_emailOtpSent && !_emailVerified) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _emailOtpController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              hintText: '6-digit email OTP',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        UcButton(
                          label: 'Verify',
                          height: 44,
                          isLoading: _isVerifyingEmailOtp,
                          onPressed: () => _verifyOtp('email'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _phoneVerified
                              ? 'Phone Verified'
                              : 'Phone Verification',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _phoneVerified ? colors.success : colors.fg,
                          ),
                        ),
                      ),
                      UcButton(
                        label: _phoneOtpSent ? 'Resend' : 'Send Code',
                        height: 44,
                        variant: UcButtonVariant.outline,
                        isLoading: _isSendingPhoneOtp,
                        onPressed:
                            _phoneVerified ? null : () => _sendOtp('phone'),
                      ),
                    ],
                  ),
                  if (_phoneOtpSent && !_phoneVerified) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _phoneOtpController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              hintText: '6-digit phone OTP',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        UcButton(
                          label: 'Verify',
                          height: 44,
                          isLoading: _isVerifyingPhoneOtp,
                          onPressed: () => _verifyOtp('phone'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 28),
        UcButton(
          label: 'Continue',
          width: double.infinity,
          height: 52,
          borderRadius: 16,
          onPressed: _validateAndAdvanceInfoStep,
        ),
        const SizedBox(height: 28),
        _buildFooter(),
      ],
    );
  }

  Widget _buildAcademicStep() {
    final colors = context.appColors;
    final programNames = _programs
        .map((p) => p['name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    final departmentNames = _filteredDepartments
        .map((d) => d['name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    final semesterNames = _semesters
        .map((s) => s['name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    final isLive = SupabaseService.instance.isLiveMode;

    return Column(
      key: const ValueKey('academic_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            _role == UserRole.student ? 'Student Portal' : 'Teacher Portal',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 32),
        if (_isLoadingOptions) ...[
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 16),
        ] else if (_optionsError != null && isLive) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.warningSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.warning),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _optionsError!,
                  style: TextStyle(fontSize: 12, color: colors.fg),
                ),
                const SizedBox(height: 8),
                UcButton(
                  label: 'Retry Loading Options',
                  height: 44,
                  variant: UcButtonVariant.outline,
                  onPressed: _loadAcademicOptions,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_role == UserRole.student) ...[
          if (programNames.isNotEmpty) ...[
            AuthTextField(
              label: 'Academic Program',
              hintText: 'Select program',
              dropdownItems: programNames,
              selectedDropdownValue: programNames.contains(_selectedProgramName)
                  ? _selectedProgramName
                  : null,
              onDropdownChanged: _onProgramChanged,
            ),
            const SizedBox(height: 16),
          ],
          AuthTextField(
            label: 'Department',
            hintText: 'Select department',
            dropdownItems: departmentNames,
            selectedDropdownValue:
                departmentNames.contains(_selectedDepartmentName)
                    ? _selectedDepartmentName
                    : null,
            onDropdownChanged: _onDepartmentChanged,
          ),
          const SizedBox(height: 16),
          AuthTextField(
            label: 'Semester',
            hintText: 'Select semester',
            dropdownItems: semesterNames,
            selectedDropdownValue: semesterNames.contains(_selectedSemesterName)
                ? _selectedSemesterName
                : null,
            onDropdownChanged: (val) {
              setState(() => _selectedSemesterName = val);
            },
          ),
          if (_isSchoolOrCollegeProgram &&
              (_selectedProgram?['tier_category'] ?? '').toString().toLowerCase() != 'primary') ...[
            const SizedBox(height: 16),
            AuthTextField(
              label: 'Academic Group',
              hintText: 'Select group (optional)',
              dropdownItems: const ['Science', 'Business Studies', 'Humanities'],
              selectedDropdownValue: _selectedAcademicGroup,
              onDropdownChanged: (val) {
                setState(() => _selectedAcademicGroup = val);
              },
            ),
          ],
          const SizedBox(height: 16),
          AuthTextField(
            label: 'Academic Year',
            hintText: 'e.g. 2026',
            controller: _academicYearController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 16),
          AuthTextField(
            label: 'ID Document Type',
            hintText: 'Select ID type',
            dropdownItems: const ['NID', 'Birth Certificate'],
            selectedDropdownValue: _selectedIdDocType,
            onDropdownChanged: (val) {
              if (val != null) setState(() => _selectedIdDocType = val);
            },
          ),
          const SizedBox(height: 16),
          AuthTextField(
            label: 'NID / Birth Certificate No. (Optional)',
            hintText: 'Enter NID or Birth Registration number',
            controller: _nidOrBirthCertController,
          ),
          if (_isSchoolOrCollegeProgram) ...[
            const SizedBox(height: 16),
            AuthTextField(
              label: 'Version / Medium',
              hintText: 'Select version',
              dropdownItems: const ['Bangla Version', 'English Version'],
              selectedDropdownValue: _selectedVersionMedium,
              onDropdownChanged: (val) {
                if (val != null) setState(() => _selectedVersionMedium = val);
              },
            ),
            const SizedBox(height: 16),
            AuthTextField(
              label: 'Shift',
              hintText: 'Select shift',
              dropdownItems: const ['Morning', 'Day'],
              selectedDropdownValue: _selectedShift,
              onDropdownChanged: (val) {
                if (val != null) setState(() => _selectedShift = val);
              },
            ),
          ],
        ] else ...[
          if (programNames.isNotEmpty) ...[
            AuthTextField(
              label: 'Academic Program',
              hintText: 'Select program',
              dropdownItems: programNames,
              selectedDropdownValue: programNames.contains(_selectedProgramName)
                  ? _selectedProgramName
                  : null,
              onDropdownChanged: _onProgramChanged,
            ),
            const SizedBox(height: 16),
          ],
          AuthTextField(
            label: 'Department',
            hintText: 'Select department',
            dropdownItems: departmentNames,
            selectedDropdownValue:
                departmentNames.contains(_selectedDepartmentName)
                    ? _selectedDepartmentName
                    : null,
            onDropdownChanged: _onDepartmentChanged,
          ),
          const SizedBox(height: 16),
          AuthTextField(
            label: 'Designation',
            hintText: 'e.g. Assistant Professor',
            controller: _designationController,
          ),
          const SizedBox(height: 16),
          AuthTextField(
            label: 'Employment Type',
            hintText: 'Select employment type',
            dropdownItems: const ['Full-Time', 'Adjunct', 'Visiting'],
            selectedDropdownValue: _selectedEmploymentType,
            onDropdownChanged: (v) {
              if (v != null) setState(() => _selectedEmploymentType = v);
            },
          ),
          const SizedBox(height: 16),
          AuthTextField(
            label: _isSchoolOrCollegeProgram
                ? 'NTRCA Reg. / MPO Index No. (Optional)'
                : 'Google Scholar / ORCID URL (Optional)',
            hintText: _isSchoolOrCollegeProgram
                ? 'e.g. NTRCA-2019-10482'
                : 'https://scholar.google.com/...',
            controller: _isSchoolOrCollegeProgram
                ? _ntrcaController
                : _researchUrlController,
          ),
        ],
        const SizedBox(height: 28),
        UcButton(
          label: 'Continue',
          width: double.infinity,
          height: 52,
          borderRadius: 16,
          onPressed: () {
            if ((isLive || departmentNames.isNotEmpty) &&
                (_selectedDepartmentName == null ||
                    _selectedDepartmentName!.isEmpty)) {
              _showMessage('Please select a department', isError: true);
              return;
            }
            if (_role == UserRole.teacher &&
                _designationController.text.trim().isEmpty) {
              _showMessage('Please enter your designation', isError: true);
              return;
            }
            _nextStep();
          },
        ),
        const SizedBox(height: 28),
        _buildFooter(),
      ],
    );
  }

  Widget _buildPasswordStep() {
    final isOAuth = widget.isOAuthRegistration;
    final colors = context.appColors;
    return Column(
      key: const ValueKey('password_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            isOAuth ? 'Complete Registration' : 'Set Password',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        if (isOAuth) ...[
          const SizedBox(height: 8),
          Center(
            child: Text(
              'You are signed in with Google. Adding a password is optional.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: colors.fgMuted,
                height: 1.45,
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        AuthTextField(
          label: isOAuth ? 'Password (Optional)' : 'New Password',
          hintText: isOAuth
              ? 'Optional (min 8 characters)'
              : 'Min 8 chars, A-z & number',
          controller: _passwordController,
          isPassword: true,
          autofocus: true,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _passwordController,
          builder: (context, val, _) {
            final pw = val.text;
            final rules = <(String, bool)>[
              ('At least 8 characters', RegistrationValidators.hasPasswordMinLength(pw)),
              ('Uppercase letter (A-Z)', RegistrationValidators.hasPasswordUppercase(pw)),
              ('Lowercase letter (a-z)', RegistrationValidators.hasPasswordLowercase(pw)),
              ('Number (0-9)', RegistrationValidators.hasPasswordDigit(pw)),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: rules
                  .map(
                    (r) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Icon(
                            r.$2 ? Icons.check_circle : Icons.circle_outlined,
                            size: 14,
                            color: r.$2 ? colors.success : colors.fgMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            r.$1,
                            style: TextStyle(
                              fontSize: 12,
                              color: r.$2 ? colors.success : colors.fgMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 14),
        AuthTextField(
          label: isOAuth ? 'Confirm Password (Optional)' : 'Confirm Password',
          hintText: 'Re-enter password',
          controller: _confirmPasswordController,
          isPassword: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) {
            if (!_isSubmitting) _handleRegister();
          },
        ),
        const SizedBox(height: 24),
        UcButton(
          label: isOAuth ? 'Submit Application' : 'Create Account',
          onPressed: _isSubmitting ? null : _handleRegister,
          isLoading: _isSubmitting,
          width: double.infinity,
          height: 50,
          borderRadius: 16,
        ),
        const SizedBox(height: 20),
        _buildFooter(),
      ],
    );
  }

  Widget _buildFooter() {
    final colors = context.appColors;
    return Column(
      children: [
        Center(
          child: GestureDetector(
            onTap: () {
              Navigator.of(context).popUntil((route) => route.isFirst);
            },
            child: RichText(
              text: TextSpan(
                text: 'Already have an account? ',
                style: TextStyle(
                  color: colors.fgMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                children: [
                  TextSpan(
                    text: 'Sign In',
                    style: TextStyle(
                      color: colors.fg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
