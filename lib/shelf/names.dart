import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Asks for a name. Null when the person did not give one.
Future<String?> askName(BuildContext context, {required String title, String now = '', String hint = 'Name'}) =>
    showYfSheet<String>(
      context,
      builder: (_) => _Name(title: title, now: now, hint: hint),
    );

class _Name extends StatefulWidget {
  const _Name({required this.title, required this.now, required this.hint});
  final String title;
  final String now;
  final String hint;

  @override
  State<_Name> createState() => _NameState();
}

class _NameState extends State<_Name> {
  late final _text = TextEditingController(text: widget.now)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.now.length);

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _name => _text.text.trim();

  void _done() {
    if (_name.isNotEmpty) Navigator.pop(context, _name.length > 40 ? _name.substring(0, 40) : _name);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      YfText(widget.title, style: YfType.heading.copyWith(color: context.yf.ink)),
      const SizedBox(height: 14),
      YfField(controller: _text, hint: widget.hint, autofocus: true, onSubmitted: (_) => _done()),
      const SizedBox(height: 14),
      YfPrimaryButton(label: 'Save', onTap: _name.isEmpty ? null : _done),
    ],
  );
}
