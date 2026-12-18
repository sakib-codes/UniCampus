import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme.dart';
import '../../../../widgets/common/uc_button.dart';
import '../auth_text_field.dart';
import 'register_file_row.dart';

class RegisterGuardianAddressStep extends StatefulWidget {
  final bool isStudent;
  final TextEditingController fatherNameController;
  final TextEditingController fatherPhoneController;
  final TextEditingController fatherNidController;
  final String? fatherNidFileName;
  final ValueChanged<PlatformFile> onFatherNidPicked;
  final TextEditingController motherNameController;
  final TextEditingController motherPhoneController;
  final TextEditingController motherNidController;
  final String? motherNidFileName;
  final ValueChanged<PlatformFile> onMotherNidPicked;
  final TextEditingController emergencyPhoneController;
  final TextEditingController presentAddressController;
  final TextEditingController permanentAddressController;
  final bool sameAddress;
  final ValueChanged<bool> onSameAddressChanged;
  final VoidCallback onContinue;
  final Widget footer;

  const RegisterGuardianAddressStep({
    super.key,
    required this.isStudent,
    required this.fatherNameController,
    required this.fatherPhoneController,
    required this.fatherNidController,
    required this.fatherNidFileName,
    required this.onFatherNidPicked,
    required this.motherNameController,
    required this.motherPhoneController,
    required this.motherNidController,
    required this.motherNidFileName,
    required this.onMotherNidPicked,
    required this.emergencyPhoneController,
    required this.presentAddressController,
    required this.permanentAddressController,
    required this.sameAddress,
    required this.onSameAddressChanged,
    required this.onContinue,
    required this.footer,
  });

  @override
  State<RegisterGuardianAddressStep> createState() =>
      _RegisterGuardianAddressStepState();
}

class _RegisterGuardianAddressStepState
    extends State<RegisterGuardianAddressStep> {
  int _tabIndex = 0; // 0: Parents, 1: Address

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    if (!widget.isStudent) {
      return Column(
        key: const ValueKey('guardian_teacher_step'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'Emergency & Address',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
          ),
          const SizedBox(height: 24),
          AuthTextField(
            label: 'Emergency Contact Number *',
            hintText: 'e.g. 018XXXXXXXX',
            controller: widget.emergencyPhoneController,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 16),
          ..._buildAddressFields(colors),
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

    return Column(
      key: const ValueKey('guardian_student_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Parents & Address',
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
              _buildTabButton(colors, 0, 'Parents & NID *'),
              _buildTabButton(colors, 1, 'Address *'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_tabIndex == 0) ...[
          AuthTextField(
            label: 'Father\'s Name *',
            hintText: 'e.g. Md. Rafiqul Islam',
            controller: widget.fatherNameController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Father\'s Phone *',
            hintText: '017XXXXXXXX',
            controller: widget.fatherPhoneController,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Father\'s NID No.',
            hintText: '10 or 17-digit NID',
            controller: widget.fatherNidController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          RegisterFileRow(
            label: 'Father\'s NID Scan',
            placeholder: 'Upload NID (PDF/JPG)',
            fileName: widget.fatherNidFileName,
            onPicked: widget.onFatherNidPicked,
          ),
          const SizedBox(height: 18),
          AuthTextField(
            label: 'Mother\'s Name *',
            hintText: 'e.g. Mrs. Fatema Begum',
            controller: widget.motherNameController,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Mother\'s Phone *',
            hintText: '018XXXXXXXX',
            controller: widget.motherPhoneController,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 12),
          AuthTextField(
            label: 'Mother\'s NID No.',
            hintText: '10 or 17-digit NID',
            controller: widget.motherNidController,
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          RegisterFileRow(
            label: 'Mother\'s NID Scan',
            placeholder: 'Upload NID (PDF/JPG)',
            fileName: widget.motherNidFileName,
            onPicked: widget.onMotherNidPicked,
          ),
        ] else ...[
          ..._buildAddressFields(colors),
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

  Widget _buildTabButton(AppColors colors, int idx, String label) {
    final active = _tabIndex == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tabIndex = idx),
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

  List<Widget> _buildAddressFields(AppColors colors) {
    return [
      AuthTextField(
        label: 'Present Address *',
        hintText: 'House, Road, Thana, District',
        controller: widget.presentAddressController,
      ),
      const SizedBox(height: 10),
      InkWell(
        onTap: () => widget.onSameAddressChanged(!widget.sameAddress),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: widget.sameAddress,
                  onChanged: (v) => widget.onSameAddressChanged(v ?? true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Permanent address is the same as present address',
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
              ),
            ],
          ),
        ),
      ),
      if (!widget.sameAddress) ...[
        const SizedBox(height: 10),
        AuthTextField(
          label: 'Permanent Address',
          hintText: 'Village / Area, Upazila, District',
          controller: widget.permanentAddressController,
        ),
      ],
    ];
  }
}
