import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme.dart';
import '../../../../widgets/common/uc_button.dart';
import '../../utils/registration_validators.dart';
import '../auth_text_field.dart';
import 'register_file_row.dart';

class RegisterCredentialsStep extends StatefulWidget {
  final bool isStudent;
  final bool isSchoolOrCollege;
  final List<String> requiredPriorExams;

  // Student Primary/Secondary
  final TextEditingController prevSchoolController;
  final TextEditingController prevClassController;
  final String? transferCertFileName;
  final ValueChanged<PlatformFile> onTransferCertPicked;

  // Student SSC
  final String sscBoard;
  final ValueChanged<String> onSscBoardChanged;
  final String sscGroup;
  final ValueChanged<String> onSscGroupChanged;
  final TextEditingController sscYearController;
  final TextEditingController sscInstController;
  final TextEditingController sscRollController;
  final TextEditingController sscRegController;
  final TextEditingController sscGpaController;
  final String? sscMarksheetFileName;
  final ValueChanged<PlatformFile> onSscMarksheetPicked;
  final String? sscRegCardFileName;
  final ValueChanged<PlatformFile> onSscRegCardPicked;

  // Student HSC
  final String hscBoard;
  final ValueChanged<String> onHscBoardChanged;
  final String hscGroup;
  final ValueChanged<String> onHscGroupChanged;
  final TextEditingController hscYearController;
  final TextEditingController hscInstController;
  final TextEditingController hscRollController;
  final TextEditingController hscRegController;
  final TextEditingController hscGpaController;
  final String? hscMarksheetFileName;
  final ValueChanged<PlatformFile> onHscMarksheetPicked;
  final String? hscRegCardFileName;
  final ValueChanged<PlatformFile> onHscRegCardPicked;

  // Student Undergrad (Postgrad applicants)
  final TextEditingController studUgDegreeController;
  final TextEditingController studUgUniController;
  final TextEditingController studUgDeptController;
  final TextEditingController studUgYearController;
  final TextEditingController studUgCgpaController;
  final String? studUgTranscriptFileName;
  final ValueChanged<PlatformFile> onStudUgTranscriptPicked;
  final String? studUgCertFileName;
  final ValueChanged<PlatformFile> onStudUgCertPicked;

  // Teacher Undergrad / Postgrad / Docs
  final TextEditingController teachUgDegreeController;
  final TextEditingController teachUgUniController;
  final TextEditingController teachUgYearController;
  final TextEditingController teachUgCgpaController;
  final TextEditingController teachPgDegreeController;
  final TextEditingController teachPgUniController;
  final TextEditingController teachPgYearController;
  final TextEditingController teachPgCgpaController;
  final String? cvFileName;
  final ValueChanged<PlatformFile> onCvPicked;
  final String? certFileName;
  final ValueChanged<PlatformFile> onCertPicked;
  final String? extraDocFileName;
  final ValueChanged<PlatformFile> onExtraDocPicked;

  final VoidCallback onContinue;
  final ValueChanged<String>? onValidationError;
  final Widget footer;

  const RegisterCredentialsStep({
    super.key,
    required this.isStudent,
    required this.isSchoolOrCollege,
    required this.requiredPriorExams,
    required this.prevSchoolController,
    required this.prevClassController,
    required this.transferCertFileName,
    required this.onTransferCertPicked,
    required this.sscBoard,
    required this.onSscBoardChanged,
    required this.sscGroup,
    required this.onSscGroupChanged,
    required this.sscYearController,
    required this.sscInstController,
    required this.sscRollController,
    required this.sscRegController,
    required this.sscGpaController,
    required this.sscMarksheetFileName,
    required this.onSscMarksheetPicked,
    required this.sscRegCardFileName,
    required this.onSscRegCardPicked,
    required this.hscBoard,
    required this.onHscBoardChanged,
    required this.hscGroup,
    required this.onHscGroupChanged,
    required this.hscYearController,
    required this.hscInstController,
    required this.hscRollController,
    required this.hscRegController,
    required this.hscGpaController,
    required this.hscMarksheetFileName,
    required this.onHscMarksheetPicked,
    required this.hscRegCardFileName,
    required this.onHscRegCardPicked,
    required this.studUgDegreeController,
    required this.studUgUniController,
    required this.studUgDeptController,
    required this.studUgYearController,
    required this.studUgCgpaController,
    required this.studUgTranscriptFileName,
    required this.onStudUgTranscriptPicked,
    required this.studUgCertFileName,
    required this.onStudUgCertPicked,
    required this.teachUgDegreeController,
    required this.teachUgUniController,
    required this.teachUgYearController,
    required this.teachUgCgpaController,
    required this.teachPgDegreeController,
    required this.teachPgUniController,
    required this.teachPgYearController,
    required this.teachPgCgpaController,
    required this.cvFileName,
    required this.onCvPicked,
    required this.certFileName,
    required this.onCertPicked,
    required this.extraDocFileName,
    required this.onExtraDocPicked,
    required this.onContinue,
    this.onValidationError,
    required this.footer,
  });

  @override
  State<RegisterCredentialsStep> createState() =>
      _RegisterCredentialsStepState();
}

class _RegisterCredentialsStepState extends State<RegisterCredentialsStep> {
  static const List<String> _boards = [
    'Dhaka',
    'Rajshahi',
    'Cumilla',
    'Jashore',
    'Chattogram',
    'Barishal',
    'Sylhet',
    'Dinajpur',
    'Mymensingh',
    'Madrasah',
    'Technical',
    'Edexcel / Cambridge',
  ];

  static const List<String> _groups = [
    'Science',
    'Business Studies',
    'Humanities',
    'Technical / Diploma',
  ];

  String _studentTab = 'SSC';
  int _teacherTab = 0; // 0: Undergrad, 1: Postgrad, 2: CV & Docs

  void _emitError(String msg) {
    if (widget.onValidationError != null) {
      widget.onValidationError!(msg);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  String? _validateTeacherUndergrad() {
    if (widget.teachUgDegreeController.text.trim().length < 2) {
      return 'Enter your undergraduate degree (e.g. B.Sc. in CSE).';
    }
    if (widget.teachUgUniController.text.trim().length < 2) {
      return 'Enter your undergraduate university or institution.';
    }
    final yearErr = RegistrationValidators.validatePassingYear(
      widget.teachUgYearController.text,
      fieldLabel: 'Undergraduate passing year',
    );
    if (yearErr != null) return yearErr;
    final cgpaErr = RegistrationValidators.validateCgpa4(
      widget.teachUgCgpaController.text,
      label: 'Undergraduate CGPA',
    );
    if (cgpaErr != null) return cgpaErr;
    return null;
  }

  String? _validateTeacherPostgrad() {
    final anyFilled = widget.teachPgDegreeController.text.trim().isNotEmpty ||
        widget.teachPgUniController.text.trim().isNotEmpty ||
        widget.teachPgYearController.text.trim().isNotEmpty ||
        widget.teachPgCgpaController.text.trim().isNotEmpty;
    if (!anyFilled) return null;
    if (widget.teachPgDegreeController.text.trim().length < 2) {
      return 'Enter your postgraduate degree title.';
    }
    if (widget.teachPgYearController.text.trim().isNotEmpty) {
      final yearErr = RegistrationValidators.validatePassingYear(
        widget.teachPgYearController.text,
        fieldLabel: 'Postgraduate passing year',
      );
      if (yearErr != null) return yearErr;
    }
    if (widget.teachPgCgpaController.text.trim().isNotEmpty) {
      final cgpaErr = RegistrationValidators.validateCgpa4(
        widget.teachPgCgpaController.text,
        label: 'Postgraduate CGPA',
      );
      if (cgpaErr != null) return cgpaErr;
    }
    return null;
  }

  String? _validateTeacherDocs() {
    if (widget.cvFileName == null || widget.cvFileName!.trim().isEmpty) {
      return 'Please upload your Academic CV / Resume.';
    }
    if (widget.certFileName == null || widget.certFileName!.trim().isEmpty) {
      return 'Please upload your Highest Degree Certificate.';
    }
    return null;
  }

  void _handleTeacherContinue() {
    if (_teacherTab == 0) {
      final err = _validateTeacherUndergrad();
      if (err != null) {
        _emitError(err);
        return;
      }
      setState(() => _teacherTab = 1);
      return;
    }
    if (_teacherTab == 1) {
      final err = _validateTeacherPostgrad();
      if (err != null) {
        _emitError(err);
        return;
      }
      setState(() => _teacherTab = 2);
      return;
    }
    final docsErr = _validateTeacherDocs();
    if (docsErr != null) {
      _emitError(docsErr);
      return;
    }
    final ugErr = _validateTeacherUndergrad();
    if (ugErr != null) {
      setState(() => _teacherTab = 0);
      _emitError(ugErr);
      return;
    }
    final pgErr = _validateTeacherPostgrad();
    if (pgErr != null) {
      setState(() => _teacherTab = 1);
      _emitError(pgErr);
      return;
    }
    widget.onContinue();
  }

  String? _validateStudentExamTab(String tab) {
    if (tab == 'SSC') {
      final yearErr = RegistrationValidators.validatePassingYear(
        widget.sscYearController.text,
        fieldLabel: 'SSC passing year',
      );
      if (yearErr != null) return yearErr;
      final rollErr = RegistrationValidators.validateBoardRoll(
        widget.sscRollController.text,
        exam: 'SSC',
      );
      if (rollErr != null) return rollErr;
      final regErr = RegistrationValidators.validateBoardReg(
        widget.sscRegController.text,
        exam: 'SSC',
      );
      if (regErr != null) return regErr;
      return RegistrationValidators.validateGpa5(
        widget.sscGpaController.text,
        exam: 'SSC',
      );
    }
    if (tab == 'HSC') {
      final yearErr = RegistrationValidators.validatePassingYear(
        widget.hscYearController.text,
        fieldLabel: 'HSC passing year',
      );
      if (yearErr != null) return yearErr;
      final rollErr = RegistrationValidators.validateBoardRoll(
        widget.hscRollController.text,
        exam: 'HSC',
      );
      if (rollErr != null) return rollErr;
      final regErr = RegistrationValidators.validateBoardReg(
        widget.hscRegController.text,
        exam: 'HSC',
      );
      if (regErr != null) return regErr;
      return RegistrationValidators.validateGpa5(
        widget.hscGpaController.text,
        exam: 'HSC',
      );
    }
    if (widget.studUgDegreeController.text.trim().length < 2) {
      return 'Enter your undergraduate degree (e.g. B.Sc. in CSE).';
    }
    if (widget.studUgUniController.text.trim().length < 2) {
      return 'Enter your undergraduate university or institution.';
    }
    final yearErr = RegistrationValidators.validatePassingYear(
      widget.studUgYearController.text,
      fieldLabel: 'Undergraduate passing year',
    );
    if (yearErr != null) return yearErr;
    return RegistrationValidators.validateCgpa4(
      widget.studUgCgpaController.text,
      label: 'Undergraduate CGPA',
    );
  }

  void _handleStudentContinue(List<String> tabs, String activeTab) {
    final err = _validateStudentExamTab(activeTab);
    if (err != null) {
      _emitError(err);
      return;
    }
    final currentIdx = tabs.indexOf(activeTab);
    if (currentIdx >= 0 && currentIdx < tabs.length - 1) {
      setState(() => _studentTab = tabs[currentIdx + 1]);
      return;
    }
    for (final tab in tabs) {
      final tabErr = _validateStudentExamTab(tab);
      if (tabErr != null) {
        setState(() => _studentTab = tab);
        _emitError(tabErr);
        return;
      }
    }
    widget.onContinue();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    if (!widget.isStudent) {
      return Column(
        key: const ValueKey('teacher_credentials_step'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'Degrees & Documents',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              children: [
                _tabBtn(
                  colors,
                  'Undergrad *',
                  _teacherTab == 0,
                  () => setState(() => _teacherTab = 0),
                  done: _validateTeacherUndergrad() == null,
                ),
                _tabBtn(
                  colors,
                  'Postgrad',
                  _teacherTab == 1,
                  () => setState(() => _teacherTab = 1),
                  done: widget.teachPgDegreeController.text.trim().isNotEmpty &&
                      _validateTeacherPostgrad() == null,
                ),
                _tabBtn(
                  colors,
                  'CV / Docs *',
                  _teacherTab == 2,
                  () => setState(() => _teacherTab = 2),
                  done: _validateTeacherDocs() == null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (_teacherTab == 0)
            Column(
              key: const ValueKey('t_ug_tab'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AuthTextField(
                  label: 'Undergraduate Degree *',
                  hintText: 'e.g. B.Sc. in CSE',
                  controller: widget.teachUgDegreeController,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                AuthTextField(
                  label: 'University *',
                  hintText: 'e.g. BUET / University of Dhaka',
                  controller: widget.teachUgUniController,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                AuthTextField(
                  label: 'Passing Year *',
                  hintText: 'e.g. 2018',
                  controller: widget.teachUgYearController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                AuthTextField(
                  label: 'CGPA (Out of 4.00) *',
                  hintText: 'e.g. 3.85',
                  controller: widget.teachUgCgpaController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _handleTeacherContinue(),
                ),
              ],
            )
          else if (_teacherTab == 1)
            Column(
              key: const ValueKey('t_pg_tab'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AuthTextField(
                  label: 'Postgraduate Degree',
                  hintText: 'e.g. M.Sc. / M.A. / Ph.D.',
                  controller: widget.teachPgDegreeController,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                AuthTextField(
                  label: 'University',
                  hintText: 'e.g. University of Dhaka',
                  controller: widget.teachPgUniController,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                AuthTextField(
                  label: 'Passing Year',
                  hintText: 'e.g. 2021',
                  controller: widget.teachPgYearController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 12),
                AuthTextField(
                  label: 'Postgraduate CGPA (Optional)',
                  hintText: 'e.g. 3.90',
                  controller: widget.teachPgCgpaController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _handleTeacherContinue(),
                ),
              ],
            )
          else ...[
            RegisterFileRow(
              label: 'Academic CV / Resume',
              required: true,
              placeholder: 'Upload CV (PDF/JPG/PNG)',
              fileName: widget.cvFileName,
              onPicked: widget.onCvPicked,
            ),
            const SizedBox(height: 14),
            RegisterFileRow(
              label: 'Highest Degree Certificate',
              required: true,
              placeholder: 'Upload Certificate (PDF/JPG)',
              fileName: widget.certFileName,
              onPicked: widget.onCertPicked,
            ),
            const SizedBox(height: 14),
            RegisterFileRow(
              label: widget.isSchoolOrCollege
                  ? 'B.Ed. / M.Ed. Certificate (Optional)'
                  : 'Experience / Appointment Letter (Optional)',
              placeholder: 'Upload document (PDF/JPG)',
              fileName: widget.extraDocFileName,
              onPicked: widget.onExtraDocPicked,
            ),
          ],
          const SizedBox(height: 28),
          UcButton(
            label: 'Continue',
            width: double.infinity,
            height: 50,
            borderRadius: 16,
            onPressed: _handleTeacherContinue,
          ),
          const SizedBox(height: 24),
          widget.footer,
        ],
      );
    }

    // Student mode
    if (widget.requiredPriorExams.isEmpty) {
      return Column(
        key: const ValueKey('student_primary_credentials_step'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'Previous School Details',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.brandSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.brand.withValues(alpha: 0.25)),
            ),
            child: Text(
              'No public board exam results are required for this level. You may optionally provide previous school and transfer details.',
              style: TextStyle(fontSize: 12, color: colors.fg),
            ),
          ),
          const SizedBox(height: 16),
          AuthTextField(
            label: 'Previous School / Institution (Optional)',
            hintText: 'e.g. Ideal School & College',
            controller: widget.prevSchoolController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Last Completed Class / Grade (Optional)',
            hintText: 'e.g. Class 5 or KG',
            controller: widget.prevClassController,
          ),
          const SizedBox(height: 14),
          RegisterFileRow(
            label: 'Transfer Certificate / Progress Report (Optional)',
            placeholder: 'Upload TC or Report Card (PDF/JPG)',
            fileName: widget.transferCertFileName,
            onPicked: widget.onTransferCertPicked,
          ),
          const SizedBox(height: 24),
          UcButton(
            label: 'Continue',
            width: double.infinity,
            height: 50,
            borderRadius: 16,
            onPressed: widget.onContinue,
          ),
          const SizedBox(height: 24),
          widget.footer,
        ],
      );
    }

    final tabs = <String>[
      if (widget.requiredPriorExams.contains('SSC')) 'SSC',
      if (widget.requiredPriorExams.contains('HSC')) 'HSC',
      if (widget.requiredPriorExams.contains('UNDERGRAD')) 'UNDERGRAD',
    ];
    final activeTab = tabs.contains(_studentTab) ? _studentTab : tabs.first;

    return Column(
      key: const ValueKey('student_exam_credentials_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Academic Credentials',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (tabs.length > 1) ...[
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              children: tabs
                  .map(
                    (t) => _tabBtn(
                      colors,
                      t == 'UNDERGRAD' ? 'Undergrad *' : '$t *',
                      activeTab == t,
                      () => setState(() => _studentTab = t),
                      done: _validateStudentExamTab(t) == null,
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 20),
        ],
        if (activeTab == 'SSC')
          Column(
            key: const ValueKey('ssc_tab'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AuthTextField(
                label: 'SSC Board *',
                hintText: 'Select board',
                dropdownItems: _boards,
                selectedDropdownValue: widget.sscBoard,
                onDropdownChanged: (v) {
                  if (v != null) widget.onSscBoardChanged(v);
                },
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'SSC Group *',
                hintText: 'Select group',
                dropdownItems: _groups,
                selectedDropdownValue: widget.sscGroup,
                onDropdownChanged: (v) {
                  if (v != null) widget.onSscGroupChanged(v);
                },
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'Passing Year *',
                hintText: 'e.g. 2022',
                controller: widget.sscYearController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'School / Institution Name',
                hintText: 'e.g. Dhaka Residential Model College',
                controller: widget.sscInstController,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'SSC Roll No. *',
                hintText: '6-digit roll',
                controller: widget.sscRollController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'Registration No. *',
                hintText: '10-digit reg no.',
                controller: widget.sscRegController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'GPA (Out of 5.00) *',
                hintText: 'e.g. 5.00',
                controller: widget.sscGpaController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _handleStudentContinue(tabs, activeTab),
              ),
              const SizedBox(height: 14),
              RegisterFileRow(
                label: 'SSC Marksheet / Transcript',
                placeholder: 'Upload Marksheet (PDF/JPG)',
                fileName: widget.sscMarksheetFileName,
                onPicked: widget.onSscMarksheetPicked,
              ),
              const SizedBox(height: 12),
              RegisterFileRow(
                label: 'SSC Registration Card',
                placeholder: 'Upload Reg Card (PDF/JPG)',
                fileName: widget.sscRegCardFileName,
                onPicked: widget.onSscRegCardPicked,
              ),
            ],
          )
        else if (activeTab == 'HSC')
          Column(
            key: const ValueKey('hsc_tab'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AuthTextField(
                label: 'HSC Board *',
                hintText: 'Select board',
                dropdownItems: _boards,
                selectedDropdownValue: widget.hscBoard,
                onDropdownChanged: (v) {
                  if (v != null) widget.onHscBoardChanged(v);
                },
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'HSC Group *',
                hintText: 'Select group',
                dropdownItems: _groups,
                selectedDropdownValue: widget.hscGroup,
                onDropdownChanged: (v) {
                  if (v != null) widget.onHscGroupChanged(v);
                },
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'Passing Year *',
                hintText: 'e.g. 2024',
                controller: widget.hscYearController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'College / Institution Name',
                hintText: 'e.g. Notre Dame College, Dhaka',
                controller: widget.hscInstController,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'HSC Roll No. *',
                hintText: '6-digit roll',
                controller: widget.hscRollController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'Registration No. *',
                hintText: '10-digit reg no.',
                controller: widget.hscRegController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'GPA (Out of 5.00) *',
                hintText: 'e.g. 5.00',
                controller: widget.hscGpaController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _handleStudentContinue(tabs, activeTab),
              ),
              const SizedBox(height: 14),
              RegisterFileRow(
                label: 'HSC Marksheet / Transcript',
                placeholder: 'Upload Marksheet (PDF/JPG)',
                fileName: widget.hscMarksheetFileName,
                onPicked: widget.onHscMarksheetPicked,
              ),
              const SizedBox(height: 12),
              RegisterFileRow(
                label: 'HSC Reg Card / Testimonial',
                placeholder: 'Upload Reg Card (PDF/JPG)',
                fileName: widget.hscRegCardFileName,
                onPicked: widget.onHscRegCardPicked,
              ),
            ],
          )
        else
          Column(
            key: const ValueKey('ug_tab'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AuthTextField(
                label: 'Undergraduate Degree *',
                hintText: 'e.g. B.Sc. in CSE',
                controller: widget.studUgDegreeController,
                autofocus: true,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'University / Institution *',
                hintText: 'e.g. University of Dhaka / BUET',
                controller: widget.studUgUniController,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'Department / Major',
                hintText: 'e.g. CSE / Finance',
                controller: widget.studUgDeptController,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'Passing Year *',
                hintText: 'e.g. 2025',
                controller: widget.studUgYearController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: 'CGPA (Out of 4.00) *',
                hintText: 'e.g. 3.65',
                controller: widget.studUgCgpaController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _handleStudentContinue(tabs, activeTab),
              ),
              const SizedBox(height: 14),
              RegisterFileRow(
                label: 'Undergraduate Transcript',
                placeholder: 'Upload Transcript (PDF/JPG)',
                fileName: widget.studUgTranscriptFileName,
                onPicked: widget.onStudUgTranscriptPicked,
              ),
              const SizedBox(height: 12),
              RegisterFileRow(
                label: 'Provisional / Main Certificate',
                placeholder: 'Upload Certificate (PDF/JPG)',
                fileName: widget.studUgCertFileName,
                onPicked: widget.onStudUgCertPicked,
              ),
            ],
          ),
        const SizedBox(height: 24),
        UcButton(
          label: 'Continue',
          width: double.infinity,
          height: 50,
          borderRadius: 16,
          onPressed: () => _handleStudentContinue(tabs, activeTab),
        ),
        const SizedBox(height: 20),
        widget.footer,
      ],
    );
  }

  Widget _tabBtn(
    AppColors colors,
    String label,
    bool active,
    VoidCallback onTap, {
    bool done = false,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: active ? Border.all(color: colors.line) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (done) ...[
                Icon(Icons.check_circle, size: 13, color: colors.success),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: active ? colors.fg : colors.fgMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
