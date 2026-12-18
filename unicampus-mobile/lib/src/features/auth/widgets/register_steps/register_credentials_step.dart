import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme.dart';
import '../../../../widgets/common/uc_button.dart';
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
                _tabBtn(colors, 'Undergrad *', _teacherTab == 0,
                    () => setState(() => _teacherTab = 0)),
                _tabBtn(colors, 'Postgrad', _teacherTab == 1,
                    () => setState(() => _teacherTab = 1)),
                _tabBtn(colors, 'CV / Docs *', _teacherTab == 2,
                    () => setState(() => _teacherTab = 2)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (_teacherTab == 0) ...[
            AuthTextField(
              label: 'Undergraduate Degree *',
              hintText: 'e.g. B.Sc. in CSE',
              controller: widget.teachUgDegreeController,
            ),
            const SizedBox(height: 12),
            AuthTextField(
              label: 'University *',
              hintText: 'e.g. BUET / University of Dhaka',
              controller: widget.teachUgUniController,
            ),
            const SizedBox(height: 12),
            AuthTextField(
              label: 'Passing Year *',
              hintText: 'e.g. 2018',
              controller: widget.teachUgYearController,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            AuthTextField(
              label: 'CGPA (Out of 4.00) *',
              hintText: 'e.g. 3.85',
              controller: widget.teachUgCgpaController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
          ] else if (_teacherTab == 1) ...[
            AuthTextField(
              label: 'Postgraduate Degree',
              hintText: 'e.g. M.Sc. / M.A. / Ph.D.',
              controller: widget.teachPgDegreeController,
            ),
            const SizedBox(height: 12),
            AuthTextField(
              label: 'University',
              hintText: 'e.g. University of Dhaka',
              controller: widget.teachPgUniController,
            ),
            const SizedBox(height: 12),
            AuthTextField(
              label: 'Passing Year',
              hintText: 'e.g. 2021',
              controller: widget.teachPgYearController,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            AuthTextField(
              label: 'Postgraduate CGPA (Optional)',
              hintText: 'e.g. 3.90',
              controller: widget.teachPgCgpaController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
          ] else ...[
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
            height: 52,
            borderRadius: 16,
            onPressed: widget.onContinue,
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
          const SizedBox(height: 28),
          UcButton(
            label: 'Continue',
            width: double.infinity,
            height: 52,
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
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 20),
        ],
        if (activeTab == 'SSC') ...[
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
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'School / Institution Name',
            hintText: 'e.g. Dhaka Residential Model College',
            controller: widget.sscInstController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'SSC Roll No. *',
            hintText: '6-digit roll',
            controller: widget.sscRollController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Registration No. *',
            hintText: '10-digit reg no.',
            controller: widget.sscRegController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'GPA (Out of 5.00) *',
            hintText: 'e.g. 5.00',
            controller: widget.sscGpaController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
        ] else if (activeTab == 'HSC') ...[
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
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'College / Institution Name',
            hintText: 'e.g. Notre Dame College, Dhaka',
            controller: widget.hscInstController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'HSC Roll No. *',
            hintText: '6-digit roll',
            controller: widget.hscRollController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Registration No. *',
            hintText: '10-digit reg no.',
            controller: widget.hscRegController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'GPA (Out of 5.00) *',
            hintText: 'e.g. 5.00',
            controller: widget.hscGpaController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
        ] else ...[
          AuthTextField(
            label: 'Undergraduate Degree *',
            hintText: 'e.g. B.Sc. in CSE',
            controller: widget.studUgDegreeController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'University / Institution *',
            hintText: 'e.g. University of Dhaka / BUET',
            controller: widget.studUgUniController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Department / Major',
            hintText: 'e.g. CSE / Finance',
            controller: widget.studUgDeptController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Passing Year *',
            hintText: 'e.g. 2025',
            controller: widget.studUgYearController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'CGPA (Out of 4.00) *',
            hintText: 'e.g. 3.65',
            controller: widget.studUgCgpaController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
        const SizedBox(height: 28),
        UcButton(
          label: 'Continue',
          width: double.infinity,
          height: 52,
          borderRadius: 16,
          onPressed: widget.onContinue,
        ),
        const SizedBox(height: 24),
        widget.footer,
      ],
    );
  }

  Widget _tabBtn(
    AppColors colors,
    String label,
    bool active,
    VoidCallback onTap,
  ) {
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
      ),
    );
  }
}
