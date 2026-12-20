import 'package:material_ui/material_ui.dart';

import 'visit_store.dart';

class LogVisitScreen extends StatefulWidget {
  const LogVisitScreen({super.key, required this.store});

  final VisitStore store;

  @override
  State<LogVisitScreen> createState() => _LogVisitScreenState();
}

class _LogVisitScreenState extends State<LogVisitScreen> {
  final _form = GlobalKey<FormState>();
  final _shop = TextEditingController();
  final _note = TextEditingController();
  VisitOutcome? _outcome;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.store.add(
        shop: _shop.text,
        outcome: _outcome!,
        note: _note.text,
        visitedAt: DateTime.now(),
      );
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the visit. Try again.';
      });
      return;
    }

    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  void dispose() {
    _shop.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Log a visit')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            TextFormField(
              controller: _shop,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Shop name'),
              maxLength: 100,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter the shop name.'
                  : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<VisitOutcome>(
              decoration: const InputDecoration(labelText: 'Outcome'),
              items: [
                for (final outcome in VisitOutcome.values)
                  DropdownMenuItem(value: outcome, child: Text(outcome.label)),
              ],
              onChanged: _saving ? null : (value) => _outcome = value,
              validator: (value) => value == null ? 'Choose an outcome.' : null,
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _note,
              enabled: !_saving,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                alignLabelWithHint: true,
              ),
              minLines: 3,
              maxLines: 6,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              keyboardType: TextInputType.multiline,
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check_rounded),
              label: Text(_saving ? 'Saving…' : 'Save visit'),
            ),
          ],
        ),
      ),
    ),
  );
}
