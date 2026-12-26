import 'dart:io';
import 'package:flutter/material.dart';
import '../../services/update_service.dart';
import '../theme.dart';

/// Offers [update], then downloads and installs it without leaving the dialog.
Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateService service,
  required AppUpdate update,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(service: service, update: update),
  );
  // Still running, so it wasn't installed.
  await service.putOff(update);
}

enum _Step { offer, downloading, install, failed }

class _Stopped implements Exception {}

class _UpdateDialog extends StatefulWidget {
  final UpdateService service;
  final AppUpdate update;

  const _UpdateDialog({required this.service, required this.update});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  _Step _step = _Step.offer;
  int _received = 0;
  File? _apk;

  Future<void> _download() async {
    setState(() {
      _step = _Step.downloading;
      _received = 0;
    });
    try {
      final apk = await widget.service.download(
        widget.update,
        onProgress: (received) {
          if (!mounted) throw _Stopped();
          // Once per percent is plenty.
          if ((received - _received) * 100 >= widget.update.size || received == widget.update.size) {
            setState(() => _received = received);
          }
        },
      );
      if (!mounted) return;
      _apk = apk;
      await _install();
    } catch (_) {
      if (mounted) setState(() => _step = _Step.failed);
    }
  }

  Future<void> _install() async {
    setState(() => _step = _Step.install);
    try {
      await widget.service.install(_apk!);
    } catch (_) {
      if (mounted) setState(() => _step = _Step.failed);
    }
  }

  static String _megabytes(int bytes) => (bytes / 1000000).toStringAsFixed(0);

  /// GitHub notes are Markdown. Keep the words and drop the marks.
  static String _plainText(String markdown) => markdown
      .replaceAll('\r', '')
      .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
      .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
      .replaceAll(RegExp(r'\*\*|`'), '')
      .trim();

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    final size = _megabytes(update.size);
    final notes = _plainText(update.notes);

    return AlertDialog(
      backgroundColor: AppTheme.surface,
      scrollable: true,
      title: Text(switch (_step) {
        _Step.offer => 'Update available',
        _Step.downloading => 'Downloading update',
        _Step.install => 'Ready to install',
        _Step.failed => 'Update failed',
      }),
      content: SizedBox(
        width: 360,
        child: switch (_step) {
          _Step.offer => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Streamkier ${update.version} is out ($size MB).'),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    notes,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          _Step.downloading => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: _received == 0 ? null : _received / update.size,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
                const SizedBox(height: 12),
                Text('${_megabytes(_received)} of $size MB'),
              ],
            ),
          _Step.install => const Text(
              'Confirm the update when Android asks. If it says Streamkier is not allowed to '
              'install apps, allow it, come back here and tap Install.\n\n'
              'Your watch history and settings stay.',
            ),
          _Step.failed => const Text(
              'The update could not be downloaded or opened. Check your connection and free '
              'space, then try again.',
            ),
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_step == _Step.downloading ? 'Cancel' : 'Later'),
        ),
        if (_step != _Step.downloading)
          ElevatedButton(
            onPressed: _step == _Step.install ? _install : _download,
            child: Text(switch (_step) {
              _Step.install => 'Install',
              _Step.failed => 'Try again',
              _ => 'Update',
            }),
          ),
      ],
    );
  }
}
