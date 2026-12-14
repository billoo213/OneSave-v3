import 'package:flutter/material.dart';
import 'media.dart';

/// Analyse, choix de la qualité puis téléchargement. Renvoie true si un fichier est enregistré.
Future<bool> downloadVideo(BuildContext context, String url) async {
  final info = await native.invokeMapMethod<String, dynamic>('info', {'url': url});
  if (!context.mounted || info == null) return false;
  final heights = List<int>.from(info['heights']);
  final choice = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(info['title'], maxLines: 3), children: [
            for (final h in [if (heights.isEmpty) 0, ...heights, -1])
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, h),
                  child: Text(h < 0 ? 'MP3' : h == 0 ? 'MP4' : 'MP4 ${h}p')),
          ]));
  if (choice == null || !context.mounted) return false;

  final progress = ValueNotifier<double>(0);
  native.setMethodCallHandler((c) async {
    progress.value = (c.arguments as double).clamp(0, 100) / 100;
  });
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
              content: ValueListenableBuilder(
                  valueListenable: progress,
                  builder: (_, v, __) => LinearProgressIndicator(value: v > 0 ? v : null)),
              actions: [IconButton(icon: const Icon(Icons.close), onPressed: () => native.invokeMethod('cancel'))])));
  try {
    final file = await native.invokeMapMethod<String, String>('download', {'url': url, 'height': choice});
    if (file == null) return false;
    await addToHistory(file['name']!, file['uri']!);
    return true;
  } finally {
    navigator.pop();
  }
}
