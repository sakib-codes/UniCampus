import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme.dart';
import '../../../../widgets/common/uc_button.dart';
import '../auth_text_field.dart';
import 'register_file_row.dart';

class RegisterIdentityStep extends StatelessWidget {
  final bool isStudent;
  final String dateOfBirth;
  final ValueChanged<String> onDateOfBirthChanged;
  final String gender;
  final ValueChanged<String> onGenderChanged;
  final String bloodGroup;
  final ValueChanged<String> onBloodGroupChanged;
  final String religion;
  final ValueChanged<String> onReligionChanged;
  final TextEditingController? nationalityController;
  final String idDocumentType;
  final ValueChanged<String> onIdDocumentTypeChanged;
  final TextEditingController nidController;
  final String? idDocFileName;
  final ValueChanged<PlatformFile> onIdDocPicked;
  final String? bloodGroupProofFileName;
  final ValueChanged<PlatformFile>? onBloodGroupProofPicked;
  final VoidCallback onContinue;
  final Widget footer;

  const RegisterIdentityStep({
    super.key,
    required this.isStudent,
    required this.dateOfBirth,
    required this.onDateOfBirthChanged,
    required this.gender,
    required this.onGenderChanged,
    required this.bloodGroup,
    required this.onBloodGroupChanged,
    required this.religion,
    required this.onReligionChanged,
    this.nationalityController,
    required this.idDocumentType,
    required this.onIdDocumentTypeChanged,
    required this.nidController,
    required this.idDocFileName,
    required this.onIdDocPicked,
    this.bloodGroupProofFileName,
    this.onBloodGroupProofPicked,
    required this.onContinue,
    required this.footer,
  });

  static const List<String> _bloodGroups = [
    'A+',
    'A-',
    'B+',
    'B-',
    'O+',
    'O-',
    'AB+',
    'AB-',
  ];

  Future<void> _pickDob(BuildContext context) async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(dateOfBirth) ??
        DateTime(isStudent ? now.year - 18 : now.year - 28, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1950),
      lastDate: now,
    );
    if (picked != null) {
      final y = picked.year.toString().padLeft(4, '0');
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      onDateOfBirthChanged('$y-$m-$d');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      key: const ValueKey('identity_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Identity Details',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Date of Birth *',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => _pickDob(context),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.line),
            ),
            child: Row(
              children: [
                Icon(Icons.cake_outlined, size: 18, color: colors.brand),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    dateOfBirth.isEmpty ? 'Select date of birth' : dateOfBirth,
                    style: TextStyle(
                      fontSize: 14,
                      color: dateOfBirth.isEmpty ? colors.fgMuted : colors.fg,
                      fontWeight:
                          dateOfBirth.isEmpty ? FontWeight.w400 : FontWeight.w600,
                    ),
                  ),
                ),
                Icon(Icons.calendar_today_outlined,
                    size: 16, color: colors.fgMuted),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Gender *',
          hintText: 'Select gender',
          dropdownItems: const ['Male', 'Female', 'Other'],
          selectedDropdownValue: gender,
          onDropdownChanged: (val) {
            if (val != null) onGenderChanged(val);
          },
        ),
        const SizedBox(height: 16),
        Text(
          'Blood Group',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _bloodGroups.map((bg) {
            final selected = bloodGroup == bg;
            return InkWell(
              onTap: () => onBloodGroupChanged(bg),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 58,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? colors.brandSoft : colors.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? colors.brand : colors.line,
                  ),
                ),
                child: Text(
                  bg,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? colors.brand : colors.fgMuted,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        if (onBloodGroupProofPicked != null) ...[
          const SizedBox(height: 12),
          RegisterFileRow(
            label: 'Blood Group Medical Proof (Optional)',
            placeholder: 'Upload lab report / medical proof (PDF/JPG)',
            fileName: bloodGroupProofFileName,
            onPicked: onBloodGroupProofPicked!,
          ),
        ],
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Religion',
          hintText: 'Select religion',
          dropdownItems: const [
            'Islam',
            'Hinduism',
            'Buddhism',
            'Christianity',
            'Other',
          ],
          selectedDropdownValue: religion,
          onDropdownChanged: (val) {
            if (val != null) onReligionChanged(val);
          },
        ),
        if (nationalityController != null) ...[
          const SizedBox(height: 16),
          AuthTextField(
            label: 'Nationality',
            hintText: 'e.g. Bangladeshi',
            controller: nationalityController,
          ),
        ],
        const SizedBox(height: 16),
        if (isStudent) ...[
          AuthTextField(
            label: 'ID Document Type',
            hintText: 'Select ID type',
            dropdownItems: const ['Birth Certificate', 'NID'],
            selectedDropdownValue: idDocumentType,
            onDropdownChanged: (val) {
              if (val != null) onIdDocumentTypeChanged(val);
            },
          ),
          const SizedBox(height: 16),
        ],
        AuthTextField(
          label: idDocumentType == 'Birth Certificate' && isStudent
              ? 'Birth Certificate Number *'
              : 'National ID (NID) Number *',
          hintText: idDocumentType == 'Birth Certificate' && isStudent
              ? '17-digit Birth Registration number'
              : '10, 13, or 17-digit NID number',
          controller: nidController,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => onContinue(),
        ),
        const SizedBox(height: 16),
        RegisterFileRow(
          label: idDocumentType == 'Birth Certificate' && isStudent
              ? 'Birth Certificate Scan'
              : 'National ID (NID) Scan',
          placeholder: 'Upload scan (PDF, JPG, PNG)',
          fileName: idDocFileName,
          onPicked: onIdDocPicked,
        ),
        const SizedBox(height: 28),
        UcButton(
          label: 'Continue',
          width: double.infinity,
          height: 52,
          borderRadius: 16,
          onPressed: onContinue,
        ),
        const SizedBox(height: 24),
        footer,
      ],
    );
  }
}
