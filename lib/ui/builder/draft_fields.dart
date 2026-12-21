import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';

/// Text field with − and + for one value of a step.
///
/// Valid input applies while typing; leaving the field snaps to the allowed
/// range and tidies the text, so the draft never holds an invalid value.
class StepperField<T extends num> extends StatefulWidget {
  const StepperField({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.format,
    required this.parse,
    required this.onChanged,
    this.onCleared,
    this.suffix,
    this.helper,
    this.width = 190,
  });

  final String label;

  /// Null shows an empty field (only with [onCleared]).
  final T? value;
  final T min;
  final T max;

  /// Next value for a press on − (-1) or + (1).
  final T Function(T? value, int direction) step;
  final String Function(T value) format;
  final T? Function(String text) parse;
  final ValueChanged<T> onChanged;

  /// Allows an empty field, meaning "no value".
  final VoidCallback? onCleared;
  final String? suffix;
  final String? helper;
  final double width;

  @override
  State<StepperField<T>> createState() => _StepperFieldState<T>();
}

class _StepperFieldState<T extends num> extends State<StepperField<T>> {
  late final _text = TextEditingController(text: _shown);
  late final _focus = FocusNode()..addListener(_focusChanged);

  String get _shown {
    final v = widget.value;
    return v == null ? '' : widget.format(v);
  }

  @override
  void didUpdateWidget(StepperField<T> old) {
    super.didUpdateWidget(old);
    // Don't rewrite what is being typed.
    if (!_focus.hasFocus && _text.text != _shown) _text.text = _shown;
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      _text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _text.text.length,
      );
    } else {
      _finish();
    }
  }

  void _typed(String s) {
    if (s.trim().isEmpty) {
      widget.onCleared?.call();
      return;
    }
    final v = widget.parse(s);
    if (v != null && v >= widget.min && v <= widget.max) widget.onChanged(v);
  }

  T _clamp(T v) => v < widget.min
      ? widget.min
      : v > widget.max
      ? widget.max
      : v;

  void _finish() {
    final s = _text.text;
    if (s.trim().isEmpty && widget.onCleared != null) return;
    final v = widget.parse(s);
    if (v == null) {
      _text.text = _shown;
      return;
    }
    final c = _clamp(v);
    if (c != widget.value) widget.onChanged(c);
    _text.text = widget.format(c);
  }

  void _nudge(int direction) {
    final v = _clamp(widget.step(widget.value, direction));
    widget.onChanged(v);
    _text.text = widget.format(v);
  }

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String what, int dir) => IconButton(
      tooltip: '${widget.label} $what',
      icon: Icon(icon, size: 18),
      visualDensity: VisualDensity.compact,
      onPressed: () => _nudge(dir),
    );
    return SizedBox(
      width: widget.width,
      child: TextField(
        controller: _text,
        focusNode: _focus,
        onChanged: _typed,
        onSubmitted: (_) => _finish(),
        decoration: InputDecoration(
          labelText: widget.label,
          suffixText: widget.suffix,
          helperText: widget.helper,
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              button(Icons.remove, 'verringern', -1),
              button(Icons.add, 'erhöhen', 1),
            ],
          ),
        ),
      ),
    );
  }
}

/// Text field that keeps its own controller and reports every change.
class DraftTextField extends StatefulWidget {
  const DraftTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.error,
    this.hint,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? error;
  final String? hint;
  final int? minLines;
  final int maxLines;
  final int? maxLength;

  @override
  State<DraftTextField> createState() => _DraftTextFieldState();
}

class _DraftTextFieldState extends State<DraftTextField> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(DraftTextField old) {
    super.didUpdateWidget(old);
    if (_text.text != widget.value) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    onChanged: widget.onChanged,
    minLines: widget.minLines,
    maxLines: widget.maxLines,
    maxLength: widget.maxLength,
    decoration: InputDecoration(
      labelText: widget.label,
      hintText: widget.hint,
      errorText: widget.error,
      counterText: '',
      counterStyle: KkType.label,
    ),
  );
}
