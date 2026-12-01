import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/services/app_updater.dart';
import '../../core/theme/app_theme.dart';
import 'common.dart';

/// "Tell us what you think": an idea, a problem or a thank-you, sent to
/// the developer. It can't be read back from the app.
Future<void> showFeedbackSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FeedbackSheet(),
    );

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet();

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  final _text = TextEditingController();
  String _kind = 'idea';
  bool _busy = false;
  String? _error;

  static const _kinds = [
    ('idea', '💡 Idea'),
    ('problem', '🐞 Problem'),
    ('praise', '💛 Love it'),
  ];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.length < 3) {
      setState(() => _error = 'Write a few words first');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = Services.read(context);
    try {
      await s.repo.sendFeedback(
        kind: _kind,
        text: text,
        build: await AppUpdater.currentBuild() ?? 0,
      );
      if (!mounted) return;
      Navigator.pop(context);
      scaffoldMessengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Thank you! Your message was sent.')),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not send. Check your internet and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.xl,
        0,
        Space.xl,
        MediaQuery.of(context).viewInsets.bottom + Space.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Send feedback', style: context.text.titleLarge),
            const SizedBox(height: Space.xs),
            Text(
              'Goes straight to the developer. Please don\'t include '
              'anything private.',
              style: TextStyle(color: c.muted),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                for (final (value, label) in _kinds)
                  ChoiceChip(
                    label: Text(label),
                    selected: _kind == value,
                    onSelected: withClickValue(
                      context,
                      (_) => setState(() => _kind = value),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _text,
              maxLength: 500,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'What should we add, fix or keep?',
                errorText: _error,
              ),
            ),
            const SizedBox(height: Space.md),
            BigButton(
              label: 'Send',
              icon: Icons.send_rounded,
              busy: _busy,
              onPressed: _busy ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}
