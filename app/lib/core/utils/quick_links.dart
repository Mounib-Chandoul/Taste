import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shared behaviour for the Home/Settings quick links.
///
/// URLs open externally; a handle such as a Discord username is copied to the
/// clipboard instead, since there is no reliable public user URL for it.
Future<void> openQuickLink(
  BuildContext context, {
  required String label,
  required String value,
  bool copyOnly = false,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (copyOnly) {
    await Clipboard.setData(ClipboardData(text: value));
    messenger?.showSnackBar(
      SnackBar(content: Text('$label: $value copied')),
    );
    return;
  }

  final uri = Uri.tryParse(value);
  if (uri == null) {
    messenger?.showSnackBar(SnackBar(content: Text('Invalid link: $value')));
    return;
  }
  try {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      messenger?.showSnackBar(
        SnackBar(content: Text('Could not open $label')),
      );
    }
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text('Could not open $label')));
  }
}
