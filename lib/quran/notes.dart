part of 'quran.dart';

// Personal annotations are local and never included in a shared verse.
const _tones = {
  'gold': ('ذهبي', Color(0xffffcb47)),
  'green': ('أخضر', Color(0xff36bf8e)),
  'blue': ('أزرق', Color(0xff619afa)),
  'pink': ('وردي', Color(0xfff481ad)),
};

Json _notes(SakinahStore store) {
  final data = store.data['verseNotes'];
  return data is Json ? data : const {};
}

String _noteText(SakinahStore store, int n) {
  final data = _notes(store)['$n'];
  return data is Json && data['text'] is String ? data['text'] as String : '';
}

String? _tone(SakinahStore store, int n) {
  final data = _notes(store)['$n'];
  return data is Json && _tones.containsKey(data['tone'])
      ? data['tone'] as String
      : null;
}

Color? _verseHighlight(SakinahStore store, int n, bool night) =>
    _tones[_tone(store, n)]?.$2.withAlpha(night ? 48 : 70);

Future<void> _editNote(
  BuildContext context,
  SakinahStore store,
  Hafs book,
  int n,
) async {
  final exists = _notes(store).containsKey('$n');
  var text = _noteText(store, n);
  var tone = _tone(store, n);
  final result = await showDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (_, update) => AlertDialog(
        scrollable: true,
        title: Text('ملاحظتي • ${book.label(n)}'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const ValueKey('verse-note'),
              initialValue: text,
              minLines: 2,
              maxLines: 5,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'ملاحظة خاصة على هذا الجهاز',
                alignLabelWithHint: true,
              ),
              onChanged: (s) => update(() => text = s),
            ),
            const Text('تظليل الآية'),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('بدون لون'),
                  selected: tone == null,
                  onSelected: (_) => update(() => tone = null),
                ),
                for (final e in _tones.entries)
                  ChoiceChip(
                    label: Text(e.value.$1),
                    avatar: CircleAvatar(backgroundColor: e.value.$2),
                    selected: tone == e.key,
                    onSelected: (enabled) =>
                        update(() => tone = enabled ? e.key : null),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          if (exists)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: dialog,
                  builder: (d) => AlertDialog(
                    title: const Text('حذف الملاحظة والتظليل؟'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('تراجع'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: const Text('تأكيد الحذف'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && dialog.mounted) {
                  Navigator.pop(dialog, false);
                }
              },
              child: const Text('حذف'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: text.trim().isEmpty && tone == null
                ? null
                : () => Navigator.pop(dialog, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
  if (result == null) return;
  final updated = {..._notes(store)};
  if (result) {
    updated['$n'] = {'text': text.trim(), 'tone': tone};
  } else {
    updated.remove('$n');
  }
  await store.patch({'verseNotes': updated});
}

List<int> _matchingNotes(SakinahStore store, Hafs book, String query) {
  final numbers = <int>[];
  for (final key in _notes(store).keys) {
    final n = int.tryParse(key);
    if (n == null || n < 1 || n > 6236) continue;
    if (query.isEmpty ||
        normalize(_noteText(store, n)).toLowerCase().contains(query.toLowerCase()) ||
        normalize(book.name(n)).contains(query) ||
        book.searchable[n - 1].contains(query)) {
      numbers.add(n);
    }
  }
  return numbers..sort();
}
