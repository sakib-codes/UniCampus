import 'dart:async';
import 'dart:ui';

import 'package:animations/animations.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';
import '../../widgets/brand_logo.dart';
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

  final TextEditingController _rollNoController = TextEditingController();
  final TextEditingController _designationController = TextEditingController();

  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  int _currentStep = 0; // 0: Role, 1: Info, 2: Academic, 3: Password
  bool _isGoingBack = false;
  bool _isSubmitting = false;
  UserRole _role = UserRole.student;
  Timer? _redirectTimer;

  List<Map<String, dynamic>> _departments = const [
    {
      'id': 'dept_cse',
      'name': 'Computer Science & Engineering',
      'code': 'CSE',
    },
    {
      'id': 'dept_eee',
      'name': 'Electrical & Electronic Engineering',
      'code': 'EEE',
    },
    {
      'id': 'dept_bba',
      'name': 'Business Administration',
      'code': 'BBA',
    },
  ];

  List<Map<String, dynamic>> _semesters = const [
    {'id': 'sem_1', 'name': '1st Semester'},
    {'id': 'sem_2', 'name': '2nd Semester'},
    {'id': 'sem_3', 'name': '3rd Semester'},
    {'id': 'sem_4', 'name': '4th Semester'},
    {'id': 'sem_5', 'name': '5th Semester'},
    {'id': 'sem_6', 'name': '6th Semester'},
    {'id': 'sem_7', 'name': '7th Semester'},
    {'id': 'sem_8', 'name': '8th Semester'},
  ];

  String? _selectedDepartmentName;
  String? _selectedSemesterName;

  @override
  void initState() {
    super.initState();
    _selectedDepartmentName = _departments.first['name'] as String?;
    _selectedSemesterName = _semesters.first['name'] as String?;
    if (SupabaseService.instance.isLiveMode) {
      _loadAcademicOptions();
    }
  }

  Future<void> _loadAcademicOptions() async {
    try {
      final depts = await SupabaseService.instance.fetchDepartments();
      if (!mounted || depts.isEmpty) return;

      final firstDeptId = depts.first['id']?.toString();
      final sems = await SupabaseService.instance.fetchSemesters(
        departmentId: firstDeptId,
      );
      if (!mounted) return;

      setState(() {
        _departments = depts;
        _selectedDepartmentName = depts.first['name']?.toString();
        if (sems.isNotEmpty) {
          _semesters = sems;
          _selectedSemesterName = sems.first['name']?.toString();
        }
      });
    } catch (_) {
      // Keep fallback options cleanly on transient error.
    }
  }

  Future<void> _onDepartmentChanged(String? departmentName) async {
    setState(() {
      _selectedDepartmentName = departmentName;
    });
    if (!SupabaseService.instance.isLiveMode || departmentName == null) return;

    final dept = _departments.firstWhere(
      (d) => d['name']?.toString() == departmentName,
      orElse: () => const {},
    );
    final deptId = dept['id']?.toString();
    if (deptId == null || deptId.isEmpty) return;

    try {
      final sems = await SupabaseService.instance.fetchSemesters(
        departmentId: deptId,
      );
      if (!mounted || sems.isEmpty) return;
      setState(() {
        _semesters = sems;
        _selectedSemesterName = sems.first['name']?.toString();
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _redirectTimer?.cancel();
    _fullNameController.dispose();
    _emailController.dispose();
    _rollNoController.dispose();
    _designationController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? const Color(0xFFE5484D) : const Color(0xFF10B981),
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

    final dept = _departments.firstWhere(
      (d) => d['name']?.toString() == _selectedDepartmentName,
      orElse: () => const {},
    );
    final sem = _semesters.firstWhere(
      (s) => s['name']?.toString() == _selectedSemesterName,
      orElse: () => const {},
    );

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
            // Custom Back Navigation
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ClipOval(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.7),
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
                          size: 20,
                        ),
                        color: colors.fg,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ),
                  ),
                ),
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
                    const BrandLogo(size: 96, withOuterContainer: true),
                    const SizedBox(height: 24),

                    // Welcome Text
                    Text(
                      'Join UniCampus',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: colors.fg,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Content area - conditionally wrapped
                    if (_currentStep == 0)
                      // Role selection renders WITHOUT the outer white card
                      PageTransitionSwitcher(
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
                              fillColor: Colors.white,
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
        const Text(
          'Choose your role',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Color(0xFF0F172A),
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
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _nextStep,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF605BFF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              'Continue',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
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
                fontWeight: FontWeight.w800,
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
    return Column(
      key: const ValueKey('info_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Basic Info',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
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
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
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
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF605BFF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              'Continue',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        _buildFooter(),
      ],
    );
  }

  Widget _buildAcademicStep() {
    final departmentNames = _departments
        .map((d) => d['name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    final semesterNames = _semesters
        .map((s) => s['name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();

    return Column(
      key: const ValueKey('academic_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            _role == UserRole.student ? 'Student Portal' : 'Teacher Portal',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: Color(0xFF0F172A),
            ),
          ),
        ),
        const SizedBox(height: 32),
        if (_role == UserRole.student) ...[
          AuthTextField(
            label: 'Roll Number',
            hintText: 'e.g. 2023-1-60-042',
            controller: _rollNoController,
          ),
          const SizedBox(height: 16),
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
        ] else ...[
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
        ],
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: () {
              if (_selectedDepartmentName == null ||
                  _selectedDepartmentName!.isEmpty) {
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
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF605BFF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              'Continue',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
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
        const Center(
          child: Text(
            'Set Password',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: Color(0xFF0F172A),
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
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _isSubmitting ? null : _handleRegister,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF605BFF),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Text(
                    'Create Account',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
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
