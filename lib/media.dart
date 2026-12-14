import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pont avec le code Android (yt-dlp et fichiers).
const native = MethodChannel('onesave/ytdlp');
late SharedPreferences prefs;

/// Historique des fichiers : chaque entrée est un JSON {name, uri}.
List<String> get history => prefs.getStringList('history') ?? [];

Future<void> addToHistory(String name, String uri) =>
    prefs.setStringList('history', [jsonEncode({'name': name, 'uri': uri}), ...history]);

Future<void> removeFromHistory(String entry) =>
    prefs.setStringList('history', history..remove(entry));
