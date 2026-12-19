import 'package:material_ui/material_ui.dart';
import '../../../core/theme.dart';

class AuthTextField extends StatefulWidget {
  final String label;
  final String hintText;
  final bool isPassword;
  final TextEditingController? controller;
  final TextInputType keyboardType;
  final List<String>? dropdownItems;
  final String? selectedDropdownValue;
  final ValueChanged<String?>? onDropdownChanged;
  final String? Function(String?)? validator;
  final FocusNode? focusNode;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;

  const AuthTextField({
    super.key,
    required this.label,
    required this.hintText,
    this.isPassword = false,
    this.controller,
    this.keyboardType = TextInputType.text,
    this.dropdownItems,
    this.selectedDropdownValue,
    this.onDropdownChanged,
    this.validator,
    this.focusNode,
    this.autofocus = false,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints,
  });

  @override
  State<AuthTextField> createState() => _AuthTextFieldState();
}

class _AuthTextFieldState extends State<AuthTextField> {
  bool _obscured = true;
  bool _isFocused = false;
  FocusNode? _internalFocusNode;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveFocusNode.addListener(_handleFocusChange);
    _isFocused = _effectiveFocusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant AuthTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocusNode)
          ?.removeListener(_handleFocusChange);
      if (oldWidget.focusNode == null && widget.focusNode != null) {
        _internalFocusNode?.dispose();
        _internalFocusNode = null;
      }
      _effectiveFocusNode.addListener(_handleFocusChange);
      _isFocused = _effectiveFocusNode.hasFocus;
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_handleFocusChange);
    _internalFocusNode?.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    final hasFocus = _effectiveFocusNode.hasFocus;
    if (mounted && _isFocused != hasFocus) {
      setState(() => _isFocused = hasFocus);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final effectiveAction = widget.textInputAction ?? TextInputAction.next;
    final isDropdown = widget.dropdownItems != null;

    final fieldBox = Container(
      height: 52,
      padding: EdgeInsets.only(
        left: 16,
        right: (!isDropdown && widget.isPassword) ? 4 : 16,
      ),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isFocused ? colors.brand : colors.line,
          width: _isFocused ? 1.5 : 1.0,
        ),
      ),
      child: isDropdown
          ? DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: widget.selectedDropdownValue,
                dropdownColor: colors.surface,
                hint: Text(
                  widget.hintText,
                  style: TextStyle(
                    color: colors.fgSubtle,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                isExpanded: true,
                icon: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: colors.fgMuted,
                ),
                items: widget.dropdownItems!.map((item) {
                  return DropdownMenuItem<String>(
                    value: item,
                    child: Text(
                      item,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                  );
                }).toList(),
                onChanged: widget.onDropdownChanged,
              ),
            )
          : TextField(
              controller: widget.controller,
              focusNode: _effectiveFocusNode,
              autofocus: widget.autofocus,
              keyboardType: widget.keyboardType,
              textInputAction: effectiveAction,
              maxLines: 1,
              textAlignVertical: TextAlignVertical.center,
              onEditingComplete:
                  effectiveAction == TextInputAction.next ? () {} : null,
              onSubmitted: (value) {
                if (widget.onSubmitted != null) {
                  widget.onSubmitted!(value);
                } else if (effectiveAction == TextInputAction.next) {
                  FocusScope.of(context).nextFocus();
                }
              },
              autofillHints: widget.autofillHints,
              obscureText: widget.isPassword && _obscured,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.fg,
              ),
              decoration: InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                hintText: widget.hintText,
                hintStyle: TextStyle(
                  color: colors.fgSubtle,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
                suffixIcon: widget.isPassword
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          setState(() {
                            _obscured = !_obscured;
                          });
                        },
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(
                            child: Icon(
                              _obscured
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                              color: colors.fgSubtle,
                            ),
                          ),
                        ),
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
              ),
            ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Label
        Text(
          widget.label.toUpperCase(),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
            color: colors.fgMuted,
          ),
        ),
        const SizedBox(height: 8),

        // Field Container (full-box single-tap focus target)
        if (isDropdown)
          fieldBox
        else
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (!_effectiveFocusNode.hasFocus) {
                _effectiveFocusNode.requestFocus();
              }
            },
            child: fieldBox,
          ),
      ],
    );
  }
}
