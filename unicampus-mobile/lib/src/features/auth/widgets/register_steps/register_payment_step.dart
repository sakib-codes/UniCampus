import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme.dart';
import '../../../../widgets/common/uc_button.dart';
import '../auth_text_field.dart';
import 'register_file_row.dart';

class RegisterPaymentStep extends StatelessWidget {
  final String paymentMethod;
  final ValueChanged<String> onPaymentMethodChanged;
  final TextEditingController trxController;
  final TextEditingController amountController;
  final String paidDate;
  final ValueChanged<String> onPaidDateChanged;
  final String? slipFileName;
  final ValueChanged<PlatformFile> onSlipPicked;
  final VoidCallback onContinue;
  final Widget footer;

  const RegisterPaymentStep({
    super.key,
    required this.paymentMethod,
    required this.onPaymentMethodChanged,
    required this.trxController,
    required this.amountController,
    required this.paidDate,
    required this.onPaidDateChanged,
    required this.slipFileName,
    required this.onSlipPicked,
    required this.onContinue,
    required this.footer,
  });

  static const List<String> _methods = [
    'bKash',
    'Nagad',
    'Rocket',
    'Bank Deposit / Pay Slip',
  ];

  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(paidDate) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (picked != null) {
      final y = picked.year.toString().padLeft(4, '0');
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      onPaidDateChanged('$y-$m-$d');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Column(
      key: const ValueKey('payment_step'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Admission Payment',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
        ),
        const SizedBox(height: 24),
        AuthTextField(
          label: 'Payment Method *',
          hintText: 'Select payment method',
          dropdownItems: _methods,
          selectedDropdownValue: paymentMethod,
          onDropdownChanged: (val) {
            if (val != null) onPaymentMethodChanged(val);
          },
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Transaction ID (TrxID) / Slip No. *',
          hintText: 'e.g. BKH89A42K1',
          controller: trxController,
          autofocus: true,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        AuthTextField(
          label: 'Amount Paid (BDT) *',
          hintText: 'e.g. 15000',
          controller: amountController,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => onContinue(),
        ),
        const SizedBox(height: 16),
        Text(
          'Payment Date',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => _pickDate(context),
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
                Icon(Icons.event_outlined, size: 18, color: colors.brand),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    paidDate.isEmpty ? 'Select payment date' : paidDate,
                    style: TextStyle(
                      fontSize: 14,
                      color: paidDate.isEmpty ? colors.fgMuted : colors.fg,
                      fontWeight:
                          paidDate.isEmpty ? FontWeight.w400 : FontWeight.w600,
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
        RegisterFileRow(
          label: 'Admission Pay Slip (Screenshot / PDF)',
          required: true,
          placeholder: 'Upload Pay Slip (PDF/JPG/PNG)',
          fileName: slipFileName,
          onPicked: onSlipPicked,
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
