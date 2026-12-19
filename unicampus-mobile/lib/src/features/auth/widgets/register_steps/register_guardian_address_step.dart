import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme.dart';
import '../../../../widgets/common/uc_button.dart';
import '../../utils/registration_validators.dart';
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
  final TextEditingController? localGuardianNameController;
  final TextEditingController? localGuardianRelationController;
  final TextEditingController? localGuardianPhoneController;
  final TextEditingController? localGuardianNidController;
  final TextEditingController emergencyPhoneController;
  final TextEditingController presentAddressController;
  final TextEditingController permanentAddressController;
  final bool sameAddress;
  final ValueChanged<bool> onSameAddressChanged;
  final VoidCallback onContinue;
  final ValueChanged<String>? onValidationError;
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
    this.localGuardianNameController,
    this.localGuardianRelationController,
    this.localGuardianPhoneController,
    this.localGuardianNidController,
    required this.emergencyPhoneController,
    required this.presentAddressController,
    required this.permanentAddressController,
    required this.sameAddress,
    required this.onSameAddressChanged,
    required this.onContinue,
    this.onValidationError,
    required this.footer,
  });

  @override
  State<RegisterGuardianAddressStep> createState() =>
      _RegisterGuardianAddressStepState();
}

class _RegisterGuardianAddressStepState
    extends State<RegisterGuardianAddressStep> {
  int _tabIndex = 0; // 0: Father, 1: Mother, 2: Address
  bool _showLocalGuardian = false;

  void _emitError(String msg) {
    if (widget.onValidationError != null) {
      widget.onValidationError!(msg);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  String? _validateFatherTab() {
    final nameErr = RegistrationValidators.validateName(
      widget.fatherNameController.text,
      fieldLabel: "father's name",
    );
    if (nameErr != null) return nameErr;
    final phoneErr = RegistrationValidators.validatePhone(
      widget.fatherPhoneController.text,
      fieldLabel: "father's phone",
    );
    if (phoneErr != null) return phoneErr;
    final nidErr = RegistrationValidators.validateNidOrBirthCert(
      widget.fatherNidController.text,
      docType: 'NID',
      requiredField: false,
    );
    if (nidErr != null) return "Father's $nidErr";
    return null;
  }

  String? _validateMotherTab() {
    final nameErr = RegistrationValidators.validateName(
      widget.motherNameController.text,
      fieldLabel: "mother's name",
    );
    if (nameErr != null) return nameErr;
    final phoneErr = RegistrationValidators.validatePhone(
      widget.motherPhoneController.text,
      fieldLabel: "mother's phone",
    );
    if (phoneErr != null) return phoneErr;
    final nidErr = RegistrationValidators.validateNidOrBirthCert(
      widget.motherNidController.text,
      docType: 'NID',
      requiredField: false,
    );
    if (nidErr != null) return "Mother's $nidErr";
    return null;
  }

  String? _validateAddressTab() {
    final addrErr = RegistrationValidators.validateAddress(
      widget.presentAddressController.text,
      fieldLabel: 'present address',
    );
    if (addrErr != null) return addrErr;
    if (!widget.sameAddress &&
        widget.permanentAddressController.text.trim().isNotEmpty) {
      final permErr = RegistrationValidators.validateAddress(
        widget.permanentAddressController.text,
        fieldLabel: 'permanent address',
      );
      if (permErr != null) return permErr;
    }
    final lgName = widget.localGuardianNameController?.text.trim() ?? '';
    final lgPhone = widget.localGuardianPhoneController?.text.trim() ?? '';
    final lgNid = widget.localGuardianNidController?.text.trim() ?? '';
    if (lgName.isNotEmpty) {
      final err = RegistrationValidators.validateName(
        lgName,
        fieldLabel: 'local guardian name',
      );
      if (err != null) return err;
    }
    if (lgPhone.isNotEmpty) {
      final err = RegistrationValidators.validatePhone(
        lgPhone,
        fieldLabel: 'local guardian phone',
      );
      if (err != null) return err;
    }
    if (lgNid.isNotEmpty) {
      final err = RegistrationValidators.validateNidOrBirthCert(
        lgNid,
        docType: 'NID',
        requiredField: false,
      );
      if (err != null) return 'Local guardian $err';
    }
    return null;
  }

  bool get _fatherDone => _validateFatherTab() == null;
  bool get _motherDone => _validateMotherTab() == null;
  bool get _addressDone => _validateAddressTab() == null;

  void _handleStudentContinue() {
    if (_tabIndex == 0) {
      final err = _validateFatherTab();
      if (err != null) {
        _emitError(err);
        return;
      }
      setState(() => _tabIndex = 1);
      return;
    }
    if (_tabIndex == 1) {
      final err = _validateMotherTab();
      if (err != null) {
        _emitError(err);
        return;
      }
      setState(() => _tabIndex = 2);
      return;
    }

    // Tab 2 (Address): validate all required tabs before advancing main step.
    final addrErr = _validateAddressTab();
    if (addrErr != null) {
      _emitError(addrErr);
      return;
    }
    final fatherErr = _validateFatherTab();
    if (fatherErr != null) {
      setState(() => _tabIndex = 0);
      _emitError(fatherErr);
      return;
    }
    final motherErr = _validateMotherTab();
    if (motherErr != null) {
      setState(() => _tabIndex = 1);
      _emitError(motherErr);
      return;
    }
    widget.onContinue();
  }

  void _handleTeacherContinue() {
    final phoneErr = RegistrationValidators.validatePhone(
      widget.emergencyPhoneController.text,
      fieldLabel: 'emergency contact number',
    );
    if (phoneErr != null) {
      _emitError(phoneErr);
      return;
    }
    final addrErr = RegistrationValidators.validateAddress(
      widget.presentAddressController.text,
      fieldLabel: 'present address',
    );
    if (addrErr != null) {
      _emitError(addrErr);
      return;
    }
    if (!widget.sameAddress &&
        widget.permanentAddressController.text.trim().isNotEmpty) {
      final permErr = RegistrationValidators.validateAddress(
        widget.permanentAddressController.text,
        fieldLabel: 'permanent address',
      );
      if (permErr != null) {
        _emitError(permErr);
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
        key: const ValueKey('guardian_teacher_step'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              'Emergency & Address',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
          ),
          const SizedBox(height: 20),
          AuthTextField(
            label: 'Emergency Contact Number *',
            hintText: 'e.g. 018XXXXXXXX',
            controller: widget.emergencyPhoneController,
            keyboardType: TextInputType.phone,
            autofocus: true,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 14),
          ..._buildAddressFields(
            colors,
            onLastSubmitted: _handleTeacherContinue,
          ),
          const SizedBox(height: 24),
          UcButton(
            label: 'Continue',
            width: double.infinity,
            height: 50,
            borderRadius: 16,
            onPressed: _handleTeacherContinue,
          ),
          const SizedBox(height: 20),
          widget.footer,
        ],
      );
    }

    final hasLocalGuardianControls =
        widget.localGuardianNameController != null ||
            widget.localGuardianPhoneController != null;

    return Column(
      key: const ValueKey('guardian_student_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Parents & Address',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colors.surface2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              _buildTabButton(colors, 0, 'Father *', done: _fatherDone),
              _buildTabButton(colors, 1, 'Mother *', done: _motherDone),
              _buildTabButton(colors, 2, 'Address *', done: _addressDone),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_tabIndex == 0)
          Column(
            key: const ValueKey('father_tab'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AuthTextField(
                label: "Father's Name *",
                hintText: 'e.g. Md. Rafiqul Islam',
                controller: widget.fatherNameController,
                autofocus: true,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: "Father's Phone *",
                hintText: '017XXXXXXXX',
                controller: widget.fatherPhoneController,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: "Father's NID No.",
                hintText: '10, 13, or 17-digit NID',
                controller: widget.fatherNidController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _handleStudentContinue(),
              ),
              const SizedBox(height: 12),
              RegisterFileRow(
                label: "Father's NID Scan",
                placeholder: 'Upload NID (PDF/JPG)',
                fileName: widget.fatherNidFileName,
                onPicked: widget.onFatherNidPicked,
              ),
            ],
          )
        else if (_tabIndex == 1)
          Column(
            key: const ValueKey('mother_tab'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AuthTextField(
                label: "Mother's Name *",
                hintText: 'e.g. Mrs. Fatema Begum',
                controller: widget.motherNameController,
                autofocus: true,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: "Mother's Phone *",
                hintText: '018XXXXXXXX',
                controller: widget.motherPhoneController,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              AuthTextField(
                label: "Mother's NID No.",
                hintText: '10, 13, or 17-digit NID',
                controller: widget.motherNidController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _handleStudentContinue(),
              ),
              const SizedBox(height: 12),
              RegisterFileRow(
                label: "Mother's NID Scan",
                placeholder: 'Upload NID (PDF/JPG)',
                fileName: widget.motherNidFileName,
                onPicked: widget.onMotherNidPicked,
              ),
            ],
          )
        else
          Column(
            key: const ValueKey('address_tab'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._buildAddressFields(
                colors,
                autofocusPresent: true,
                onLastSubmitted: _handleStudentContinue,
              ),
              if (hasLocalGuardianControls) ...[
                const SizedBox(height: 12),
                InkWell(
                  onTap: () =>
                      setState(() => _showLocalGuardian = !_showLocalGuardian),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: colors.surface2,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.line),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Local Guardian (Optional)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                        ),
                        Icon(
                          _showLocalGuardian
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 20,
                          color: colors.fgMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showLocalGuardian) ...[
                  const SizedBox(height: 12),
                  if (widget.localGuardianNameController != null) ...[
                    AuthTextField(
                      label: 'Guardian Name',
                      hintText: 'e.g. Tariq Hasan',
                      controller: widget.localGuardianNameController,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (widget.localGuardianRelationController != null) ...[
                    AuthTextField(
                      label: 'Relation',
                      hintText: 'e.g. Uncle, Aunt, Elder Brother',
                      controller: widget.localGuardianRelationController,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (widget.localGuardianPhoneController != null) ...[
                    AuthTextField(
                      label: 'Guardian Phone',
                      hintText: '019XXXXXXXX',
                      controller: widget.localGuardianPhoneController,
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (widget.localGuardianNidController != null)
                    AuthTextField(
                      label: 'Guardian NID No.',
                      hintText: '10, 13, or 17-digit NID',
                      controller: widget.localGuardianNidController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _handleStudentContinue(),
                    ),
                ],
              ],
            ],
          ),
        const SizedBox(height: 24),
        UcButton(
          label: 'Continue',
          width: double.infinity,
          height: 50,
          borderRadius: 16,
          onPressed: _handleStudentContinue,
        ),
        const SizedBox(height: 20),
        widget.footer,
      ],
    );
  }

  Widget _buildTabButton(
    AppColors colors,
    int idx,
    String label, {
    bool done = false,
  }) {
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

  List<Widget> _buildAddressFields(
    AppColors colors, {
    bool autofocusPresent = false,
    VoidCallback? onLastSubmitted,
  }) {
    return [
      AuthTextField(
        label: 'Present Address *',
        hintText: 'House, Road, Thana, District',
        controller: widget.presentAddressController,
        autofocus: autofocusPresent,
        textInputAction:
            widget.sameAddress ? TextInputAction.done : TextInputAction.next,
        onSubmitted: widget.sameAddress && onLastSubmitted != null
            ? (_) => onLastSubmitted()
            : null,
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
          textInputAction: TextInputAction.done,
          onSubmitted: onLastSubmitted != null ? (_) => onLastSubmitted() : null,
        ),
      ],
    ];
  }
}
