import 'dart:convert';
import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core.dart';
import 'media.dart';
import 'video.dart';

const _tr = {
  'home': ['Accueil', 'Home', 'الرئيسية'],
  'downloads': ['Téléchargements', 'Downloads', 'التنزيلات'],
  'links': ['Liens', 'Links', 'الروابط'],
  'url': ['Collez un lien https', 'Paste an https link', 'الصق رابط https'],
  'paste': ['Coller', 'Paste', 'لصق'],
  'download': ['Télécharger', 'Download', 'تنزيل'],
  'save': ['Enregistrer', 'Save', 'حفظ'],
  'saved': ['Lien enregistré', 'Link saved', 'تم حفظ الرابط'],
  'dup': ['Lien déjà enregistré', 'Link already saved', 'الرابط محفوظ مسبقا'],
  'bad': ['Lien https non valide', 'Invalid https link', 'رابط غير صالح'],
  'fail': ['Impossible de lire ce lien. Vérifiez la connexion.', 'Could not read this link. Check your connection.', 'تعذر قراءة الرابط. تحقق من الاتصال.'],
  'wifi': ['Wi-Fi uniquement', 'Wi-Fi only', 'واي فاي فقط'],
  'file': ['Fichier introuvable ou impossible à ouvrir', 'File missing or cannot be opened', 'الملف غير موجود أو تعذر فتحه'],
  'empty': ['Rien pour le moment', 'Nothing yet', 'لا شيء بعد'],
};

final lang = ValueNotifier('fr');
String t(String k) => _tr[k]![const ['fr', 'en', 'ar'].indexOf(lang.value)];
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  lang.value = prefs.getString('lang') ?? 'fr';
  FileDownloader().configureNotification(
      running: const TaskNotification('OneSave', '{filename} {progress}'),
      complete: const TaskNotification('OneSave', '{filename} ✓'),
      error: const TaskNotification('OneSave', '{filename} ✗'),
      progressBar: true);
  await FileDownloader().start();
  runApp(ValueListenableBuilder(
      valueListenable: lang,
      builder: (_, code, __) => MaterialApp(
            title: 'OneSave',
            debugShowCheckedModeBanner: false,
            locale: Locale(code),
            supportedLocales: const [Locale('fr'), Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: ThemeData(
                colorScheme: const ColorScheme.dark(primary: Colors.white, onPrimary: Colors.black, secondaryContainer: Color(0xFF2A2A2E), surface: Colors.black),
                scaffoldBackgroundColor: Colors.black,
                cardTheme: const CardThemeData(color: Color(0xFF141416)),
                navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.black)),
            home: Shell(code),
          )));
}

class Shell extends StatefulWidget {
  const Shell(this.code, {super.key});
  final String code;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const share = MethodChannel('onesave/share');
  final input = TextEditingController();
  final progress = <String, double>{};
  var records = <TaskRecord>[];
  var tab = 0;
  var busy = false;
  final publishing = <String>{};
  List<String> get links => prefs.getStringList('links') ?? [];

  @override
  void initState() {
    super.initState();
    FileDownloader().updates.listen((u) {
      if (u is TaskProgressUpdate) setState(() => progress[u.task.taskId] = u.progress);
      if (u is TaskStatusUpdate) refresh();
    });
    share.setMethodCallHandler((c) async => receive(c.arguments as String?));
    share.invokeMethod<String>('initial').then(receive);
    refresh();
  }

  void receive(String? text) {
    final url = firstUrl(text ?? '');
    if (url != null && mounted) setState(() { input.text = url; tab = 0; });
  }

  /// Range les téléchargements directs terminés dans Téléchargements/OneSave.
  Future<void> refresh() async {
    final all = await FileDownloader().database.allRecords();
    for (final r in all.where((r) => r.status == TaskStatus.complete)) {
      if (!publishing.add(r.taskId)) continue;
      try {
        final uri = await native.invokeMethod<String>('publish', {'path': await r.task.filePath()});
        await addToHistory(r.task.filename, uri!);
        await FileDownloader().database.deleteRecordWithId(r.taskId);
      } catch (_) {
        publishing.remove(r.taskId); // nouvel essai au prochain rafraîchissement
      }
    }
    final rest = await FileDownloader().database.allRecords();
    rest.sort((a, b) => b.task.creationTime.compareTo(a.task.creationTime));
    if (mounted) setState(() => records = rest);
  }

  void say(String k) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t(k))));

  Future<void> run(bool download) async {
    final url = firstUrl(input.text);
    if (url == null) return say('bad');
    setState(() => busy = true);
    try {
      // Nécessaire avant Android 10 pour écrire dans Téléchargements
      await FileDownloader().permissions.request(PermissionType.androidSharedStorage);
      final platform = platformOf(Uri.parse(url));
      if (download) {
        Media? found;
        if (platform == null) {
          try { found = await analyze(url); } catch (_) {}
        }
        if (!mounted) return;
        final m = found;
        if (m == null || m.type == null) {
          if (await downloadVideo(context, url) && mounted) setState(() => tab = 1);
          return;
        }
        final mb = m.size == null ? '' : ' · ${(m.size! / 1048576).toStringAsFixed(1)} MB';
        final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
            title: Text(m.title), content: Text('${m.type}$mb'),
            actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('download')))]));
        if (ok != true) return;
        await FileDownloader().permissions.request(PermissionType.notifications);
        await FileDownloader().enqueue(DownloadTask(
            url: m.url, filename: fileName(m), directory: 'media',
            updates: Updates.statusAndProgress, allowPause: true, retries: 3,
            requiresWiFi: prefs.getBool('wifi') ?? false));
        await refresh();
        if (mounted) setState(() => tab = 1);
      } else {
        if (links.any((l) => jsonDecode(l)['url'] == url)) return say('dup');
        var title = url;
        try { title = (await analyze(url)).title; } catch (_) {}
        await prefs.setStringList('links', [
          jsonEncode({'url': url, 'title': title, 'site': platform ?? Uri.parse(url).host, 'date': DateTime.now().toIso8601String().substring(0, 10)}),
          ...links
        ]);
        say('saved');
      }
    } on PlatformException catch (e) {
      // Affiche la cause réelle renvoyée par yt-dlp
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(seconds: 10), content: Text(e.message ?? t('fail'), maxLines: 5)));
    } catch (_) {
      say('fail');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget home() => ListView(padding: const EdgeInsets.all(20), children: [
        TextField(controller: input, keyboardType: TextInputType.url, onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                hintText: t('url'), filled: true, fillColor: const Color(0xFF141416),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                suffixIcon: IconButton(tooltip: t('paste'), icon: const Icon(Icons.content_paste),
                    onPressed: () async => receive((await Clipboard.getData('text/plain'))?.text)))),
        if (firstUrl(input.text) case final url?)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(platformOf(Uri.parse(url)) ?? Uri.parse(url).host)),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: busy ? null : () => run(true), icon: const Icon(Icons.download), label: Text(t('download')))),
          const SizedBox(width: 12),
          Expanded(child: OutlinedButton.icon(onPressed: busy ? null : () => run(false), icon: const Icon(Icons.bookmark_add_outlined), label: Text(t('save')))),
        ]),
        SwitchListTile(title: Text(t('wifi')), value: prefs.getBool('wifi') ?? false,
            onChanged: (v) async { await prefs.setBool('wifi', v); setState(() {}); }),
      ]);

  Widget action(IconData icon, Future<Object?> Function() run) => IconButton(
      icon: Icon(icon),
      onPressed: () async {
        try {
          await run();
        } catch (_) {
          if (mounted) say('file');
        }
        await refresh();
      });

  /// Téléchargement direct en cours, en pause ou échoué.
  Widget taskTile(TaskRecord r) {
    final task = r.task as DownloadTask;
    final s = r.status;
    return Card(child: Column(children: [
      ListTile(title: Text(task.filename, maxLines: 2), subtitle: Text(s.name)),
      if (!s.isFinalState) LinearProgressIndicator(value: progress[task.taskId]),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (s == TaskStatus.running) action(Icons.pause, () => FileDownloader().pause(task)),
        if (s == TaskStatus.paused) action(Icons.play_arrow, () => FileDownloader().resume(task)),
        if (s == TaskStatus.failed || s == TaskStatus.canceled) action(Icons.refresh, () => FileDownloader().enqueue(task)),
        if (!s.isFinalState) action(Icons.close, () => FileDownloader().cancelTasksWithIds([task.taskId])),
        if (s.isFinalState && s != TaskStatus.complete)
          action(Icons.delete_outline, () => FileDownloader().database.deleteRecordWithId(task.taskId)),
      ])
    ]));
  }

  /// Fichier terminé : toucher pour ouvrir.
  Widget fileTile(String entry) {
    final file = jsonDecode(entry);
    final args = {'uri': file['uri']};
    return Card(child: ListTile(
        title: Text(file['name'], maxLines: 2),
        onTap: () async {
          try {
            await native.invokeMethod('open', args);
          } catch (_) {
            if (mounted) say('file');
          }
        },
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          action(Icons.share, () => native.invokeMethod('share', args)),
          action(Icons.delete_outline, () async {
            try {
              await native.invokeMethod('delete', args);
            } finally {
              await removeFromHistory(entry);
            }
          }),
        ])));
  }

  Widget list(List<Widget> items) => items.isEmpty
      ? Center(child: Text(t('empty')))
      : ListView(padding: const EdgeInsets.all(12), children: items);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.black, title: const Text('OneSave', style: TextStyle(fontWeight: FontWeight.w800)), actions: [
          PopupMenuButton<String>(
              icon: const Icon(Icons.language),
              initialValue: widget.code,
              onSelected: (v) { prefs.setString('lang', v); lang.value = v; },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'fr', child: Text('Français')),
                    PopupMenuItem(value: 'en', child: Text('English')),
                    PopupMenuItem(value: 'ar', child: Text('العربية')),
                  ])
        ]),
        body: [
          home,
          () => list([...records.map(taskTile), ...history.map(fileTile)]),
          () => list([
                for (final raw in links)
                  if (jsonDecode(raw) case final l)
                    Card(child: ListTile(
                        title: Text(l['title'], maxLines: 2),
                        subtitle: Text('${l['site']}  ${l['date']}'),
                        onTap: () => receive(l['url']),
                        trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
                          await prefs.setStringList('links', links..remove(raw));
                          setState(() {});
                        }))),
              ]),
        ][tab](),
        bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i), destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), label: t('home')),
          NavigationDestination(icon: const Icon(Icons.download_outlined), label: t('downloads')),
          NavigationDestination(icon: const Icon(Icons.bookmarks_outlined), label: t('links')),
        ]),
      );
}
