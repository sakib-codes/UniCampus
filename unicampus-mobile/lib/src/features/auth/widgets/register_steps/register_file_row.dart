import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme.dart';

class RegisterFileRow extends StatelessWidget {
  final String label;
  final String placeholder;
  final String? fileName;
  final bool required;
  final ValueChanged<PlatformFile> onPicked;

  const RegisterFileRow({
    super.key,
    required this.label,
    required this.placeholder,
    required this.onPicked,
    this.fileName,
    this.required = false,
  });

  Future<void> _pickFile(BuildContext context) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
    );
    if (files.isNotEmpty) {
      onPicked(files.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final hasFile = fileName != null && fileName!.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          required ? '$label *' : label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => _pickFile(context),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: hasFile ? colors.success : colors.line,
                width: 1.0,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  hasFile
                      ? Icons.check_circle_outline_rounded
                      : Icons.upload_file_rounded,
                  size: 18,
                  color: hasFile ? colors.success : colors.brand,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hasFile ? fileName! : placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: hasFile ? FontWeight.w600 : FontWeight.w400,
                      color: hasFile ? colors.fg : colors.fgMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  hasFile ? 'Change' : 'Browse',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.brand,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
