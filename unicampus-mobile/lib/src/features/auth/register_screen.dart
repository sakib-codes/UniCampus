import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/academic_programs.dart';
import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/common/uc_button.dart';
import 'controllers/auth_controller.dart';
import 'widgets/auth_text_field.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailOtpController = TextEditingController();
  final TextEditingController _phoneOtpController = TextEditingController();

  final TextEditingController _rollNoController = TextEditingController();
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
  final TextEditingController _admPayAmountController = TextEditingController();

  // Optional Faculty Qualifications controllers (Teacher)
  final TextEditingController _qualDegreeController = TextEditingController();
  final TextEditingController _qualInstitutionController =
      TextEditingController();
  final TextEditingController _qualSpecController = TextEditingController();
  final TextEditingController _qualExpController = TextEditingController();

  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  int _currentStep = 0; // 0: Role, 1: Info, 2: Academic, 3: Password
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
  String _selectedIdDocType = 'NID';
  String _selectedBoardExamType = 'SSC';
  String _selectedAdmPayMethod = 'bKash';
  bool _showExtraCredentials = false;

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
    _rollNoController.dispose();
    _designationController.dispose();
    _academicYearController.dispose();
    _nidOrBirthCertController.dispose();
    _boardNameController.dispose();
    _boardYearController.dispose();
    _boardRollController.dispose();
    _boardGpaController.dispose();
    _admPayTrxController.dispose();
    _admPayAmountController.dispose();
    _qualDegreeController.dispose();
    _qualInstitutionController.dispose();
    _qualSpecController.dispose();
    _qualExpController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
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

  void _nextStep() {
    setState(() {
      _isGoingBack = false;
      _currentStep++;
    });
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() {
        _isGoingBack = true;
        _currentStep--;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleRegister() async {
    if (_isSubmitting) return;

    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    if (password.length < 6) {
      _showMessage(
        'Password must be at least 6 characters long',
        isError: true,
      );
      return;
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
    Map<String, dynamic>? admissionPayment;
    Map<String, dynamic>? teacherQualifications;

    if (_role == UserRole.student) {
      final bRoll = _boardRollController.text.trim();
      final bGpa = _boardGpaController.text.trim();
      final bYear = _boardYearController.text.trim();
      final bName = _boardNameController.text.trim();
      if (bRoll.isNotEmpty || bGpa.isNotEmpty || bYear.isNotEmpty) {
        boardExams = [
          <String, dynamic>{
            'exam': _selectedBoardExamType,
            if (bName.isNotEmpty) 'board': bName,
            if (bYear.isNotEmpty) 'passing_year': int.tryParse(bYear) ?? bYear,
            if (bRoll.isNotEmpty) 'roll': bRoll,
            if (bGpa.isNotEmpty) 'gpa': double.tryParse(bGpa) ?? bGpa,
          },
        ];
      }
      final trx = _admPayTrxController.text.trim();
      final amt = double.tryParse(_admPayAmountController.text.trim());
      if (trx.isNotEmpty || (amt != null && amt > 0)) {
        admissionPayment = <String, dynamic>{
          'method': _selectedAdmPayMethod,
          if (trx.isNotEmpty) 'transaction_id': trx,
          if (amt != null && amt > 0) 'amount': amt,
        };
      }
    } else {
      final deg = _qualDegreeController.text.trim();
      final inst = _qualInstitutionController.text.trim();
      final spec = _qualSpecController.text.trim();
      final exp = _qualExpController.text.trim();
      if (deg.isNotEmpty ||
          inst.isNotEmpty ||
          spec.isNotEmpty ||
          exp.isNotEmpty) {
        teacherQualifications = <String, dynamic>{
          if (deg.isNotEmpty) 'highest_degree': deg,
          if (inst.isNotEmpty) 'institution': inst,
          if (spec.isNotEmpty) 'specialization': spec,
          if (exp.isNotEmpty) 'experience_years': int.tryParse(exp) ?? exp,
        };
      }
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
      rollNumber: _rollNoController.text.trim(),
      designation: _designationController.text.trim(),
      programId: prog?['id']?.toString(),
      programName: _selectedProgramName,
      phone: _phoneController.text.trim(),
      academicGroup: _selectedAcademicGroup,
      idDocumentType: _nidOrBirthCertController.text.trim().isNotEmpty
          ? _selectedIdDocType
          : null,
      nidOrBirthCert: _nidOrBirthCertController.text.trim(),
      academicYear: _academicYearController.text.trim(),
      emailVerified: _emailVerified,
      phoneVerified: _phoneVerified,
      boardExams: boardExams,
      teacherQualifications: teacherQualifications,
      admissionPayment: admissionPayment,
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
    _redirectTimer = Timer(const Duration(milliseconds: 1000), () {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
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
              tween: Tween<double>(end: (_currentStep + 1) / 4),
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
                    'Step ${_currentStep + 1} of 4',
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
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 12),

                    // App Logo
                    const BrandLogo(size: 80, withOuterContainer: true),
                    const SizedBox(height: 20),

                    // Welcome Text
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
        return _buildAcademicStep();
      case 3:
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
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Email Address',
          hintText: 'Enter email address',
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Phone Number (Optional)',
          hintText: 'e.g. 017XXXXXXXX',
          controller: _phoneController,
          keyboardType: TextInputType.phone,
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
          onPressed: () {
            final fullName = _fullNameController.text.trim();
            final email = _emailController.text.trim();
            if (fullName.isEmpty || email.isEmpty) {
              _showMessage('Please fill in all fields', isError: true);
              return;
            }
            if (!email.contains('@')) {
              _showMessage(
                'Please enter a valid email address',
                isError: true,
              );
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
          AuthTextField(
            label: 'Roll Number',
            hintText: 'Enter student academic ID',
            controller: _rollNoController,
          ),
          const SizedBox(height: 16),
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
          if (_isSchoolOrCollegeProgram) ...[
            const SizedBox(height: 16),
            AuthTextField(
              label: 'Academic Group',
              hintText: 'Select group (optional)',
              dropdownItems: const ['Science', 'Commerce', 'Humanities'],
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
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () =>
                setState(() => _showExtraCredentials = !_showExtraCredentials),
            icon: Icon(
              _showExtraCredentials
                  ? Icons.expand_less
                  : Icons.school_outlined,
              size: 18,
            ),
            label: Text(
              _showExtraCredentials
                  ? 'Hide Board Exam & Admission Payment'
                  : 'Board Exams & Admission Payment (Optional)',
            ),
          ),
          if (_showExtraCredentials) ...[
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
                  Text(
                    'Previous Board Exam (SSC / HSC / Equivalent)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Exam Type',
                    hintText: 'Select exam',
                    dropdownItems: const ['SSC', 'HSC', 'Dakhil', 'Alim'],
                    selectedDropdownValue: _selectedBoardExamType,
                    onDropdownChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedBoardExamType = val);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Education Board',
                    hintText: 'e.g. Dhaka, Rajshahi, Technical',
                    controller: _boardNameController,
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Passing Year',
                    hintText: 'e.g. 2024',
                    controller: _boardYearController,
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Board Roll No.',
                    hintText: 'Enter board roll',
                    controller: _boardRollController,
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Board GPA',
                    hintText: 'e.g. 5.00',
                    controller: _boardGpaController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Admission Fee Payment (Optional)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Admission Payment Method',
                    hintText: 'Select payment method',
                    dropdownItems: const [
                      'bKash',
                      'Nagad',
                      'SSLCommerz',
                      'Bank Transfer',
                    ],
                    selectedDropdownValue: _selectedAdmPayMethod,
                    onDropdownChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedAdmPayMethod = val);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Admission Payment TrxID',
                    hintText: 'Enter TrxID / Bank Slip No.',
                    controller: _admPayTrxController,
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Admission Amount (BDT)',
                    hintText: 'e.g. 5000',
                    controller: _admPayAmountController,
                    keyboardType: TextInputType.number,
                  ),
                ],
              ),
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
            label: 'NID / Birth Certificate No. (Optional)',
            hintText: 'Enter NID number',
            controller: _nidOrBirthCertController,
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () =>
                setState(() => _showExtraCredentials = !_showExtraCredentials),
            icon: Icon(
              _showExtraCredentials
                  ? Icons.expand_less
                  : Icons.workspace_premium_outlined,
              size: 18,
            ),
            label: Text(
              _showExtraCredentials
                  ? 'Hide Academic Qualifications'
                  : 'Academic Qualifications (Optional)',
            ),
          ),
          if (_showExtraCredentials) ...[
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
                  AuthTextField(
                    label: 'Highest Degree',
                    hintText: 'e.g. Ph.D. in CSE / M.Sc.',
                    controller: _qualDegreeController,
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Awarding Institution',
                    hintText: 'e.g. BUET / University of Dhaka',
                    controller: _qualInstitutionController,
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Specialization',
                    hintText: 'e.g. Distributed Systems',
                    controller: _qualSpecController,
                  ),
                  const SizedBox(height: 10),
                  AuthTextField(
                    label: 'Teaching Experience (Years)',
                    hintText: 'e.g. 5',
                    controller: _qualExpController,
                    keyboardType: TextInputType.number,
                  ),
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
    return Column(
      key: const ValueKey('password_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Set Password',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: context.appColors.fg,
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthTextField(
          label: 'New Password',
          hintText: 'New password (min 6 characters)',
          controller: _passwordController,
          isPassword: true,
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Confirm Password',
          hintText: 'Confirm password',
          controller: _confirmPasswordController,
          isPassword: true,
        ),
        const SizedBox(height: 28),
        UcButton(
          label: 'Create Account',
          onPressed: _isSubmitting ? null : _handleRegister,
          isLoading: _isSubmitting,
          width: double.infinity,
          height: 52,
          borderRadius: 16,
        ),
        const SizedBox(height: 28),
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
