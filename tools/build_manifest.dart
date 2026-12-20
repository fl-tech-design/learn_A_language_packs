// tools/build_manifest.dart
//
// Merges the per-language manifests of `learn_A_language_packs_<lang>` into the
// central manifest `manifest/v2/manifest.json` (Ticket #108).
//
// Each language repository publishes one GitHub Release per course
// (tag `<level>-v<version>`) with **two** assets since Ticket #168 -
// `pack_<lang>_<level>.zip` (text) and `pack_<lang>_<level>-audio.zip` (audio) -
// and a manifest with URL, size and SHA-256 per pack. This script only
// validates and merges them - no language data is stored in this repository
// anymore.
//
// Usage (from the repository root):
//   dart run tools/build_manifest.dart

import 'dart:convert';
import 'dart:io';

const List<String> languageCodes = [
  'de', 'en', 'fr', 'es', 'el', 'ru', 'it', 'pt',
];

const List<String> levelTokens = ['a1', 'a2', 'b1', 'b2', 'c1', 'c2'];

const int schemaVersion = 2;

const String rawBase =
    'https://raw.githubusercontent.com/fl-tech-design/learn_A_language_packs_';const String manifestPath = 'manifest/manifest.json'; // relative to the repo

Future<void> main() async {
  final root = Directory.current;
  if (!await Directory('${root.path}/tools').exists()) {
    _fail('run this script from the repository root (missing tools/)');
  }

  final packs = <Map<String, dynamic>>[];
  final versions = <String>{};
  final ids = <String>{};

  for (final lang in languageCodes) {
    stdout.writeln('-- $lang');
    final url = '$rawBase$lang/main/$manifestPath';
    final body = await _get(url);

    final Object? decoded;
    try {
      decoded = json.decode(body);
    } catch (e) {
      _fail('$lang: manifest is not valid JSON ($e)');
    }
    if (decoded is! Map<String, dynamic>) {
      _fail('$lang: manifest is not a JSON object');
    }
    final schema = (decoded['schema_version'] as num?)?.toInt();
    if (schema != schemaVersion) {
      _fail('$lang: expected schema_version $schemaVersion, found $schema');
    }
    final version = decoded['version']?.toString() ?? '';
    if (version.isEmpty) _fail('$lang: manifest has no version');
    versions.add(version);

    final rawPacks = decoded['packs'];
    if (rawPacks is! List || rawPacks.isEmpty) {
      _fail('$lang: manifest has no packs list');
    }
    for (final raw in rawPacks) {
      final pack = Map<String, dynamic>.from(raw as Map);
      final id = pack['id'] as String;
      final parsed = _parseCoursePackId(id);
      if (parsed == null || parsed.lang != lang) {
        _fail('$lang: invalid pack id "$id"');
      }
      if (!ids.add(id)) _fail('duplicate pack id "$id"');
      if (pack['url'] is! String ||
          pack['sha256'] is! String ||
          pack['size_bytes'] is! num ||
          pack['version'] != version) {
        _fail('$lang: pack "$id" is missing url/sha256/size/version');
      }
      packs.add(pack);
    }
    stdout.writeln('   ${rawPacks.length} pack(s), version $version');
  }

  // Seit 17.12.2026 (Ticket #140/#145) hat jedes Sprachpaket seine eigene
  // Version; die App vergleicht pro Kurs-Pack (PackManager.packsWithUpdates).
  // Die Top-Level-Version ist daher nur eine Zusammenfassung: eine gemeinsame
  // Version, sonst 'multi' (analog PackManager.loadManifest).
  packs.sort(_comparePacks);

  final manifest = <String, dynamic>{
    'schema_version': schemaVersion,
    'version': versions.length == 1 ? versions.first : 'multi',
    'packs': packs,
  };
  final target = File('${root.path}/manifest/v2/manifest.json');
  await target.parent.create(recursive: true);
  await target.writeAsString(
      const JsonEncoder.withIndent('  ').convert(manifest));

  final total = packs.fold<int>(0, (sum, p) => sum + (p['size_bytes'] as int));
  stdout.writeln('\nManifest written: ${target.path} '
      '(${packs.length} packs, ${_human(total)})');
}

({String lang, String level, bool audio})? _parseCoursePackId(String id) {
  // Ticket #168: Text-Pack `<lang>_<level>` und Audio-Pack
  // `<lang>_<level>_audio`.
  final parts = id.split('_');
  final audio = parts.length == 3 && parts[2] == 'audio';
  if (parts.length != 2 && !audio) return null;
  if (!levelTokens.contains(parts[1])) return null;
  return (lang: parts[0], level: parts[1], audio: audio);
}

int _comparePacks(Map<String, dynamic> a, Map<String, dynamic> b) {
  final idA = _parseCoursePackId(a['id'] as String)!;
  final idB = _parseCoursePackId(b['id'] as String)!;
  final lang = languageCodes.indexOf(idA.lang)
      .compareTo(languageCodes.indexOf(idB.lang));
  if (lang != 0) return lang;
  final level = levelTokens.indexOf(idA.level)
      .compareTo(levelTokens.indexOf(idB.level));
  if (level != 0) return level;
  // Text-Pack vor Audio-Pack desselben Kurses.
  return (idA.audio ? 1 : 0).compareTo(idB.audio ? 1 : 0);
}

Future<String> _get(String url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != 200) {
      _fail('HTTP ${response.statusCode} for $url');
    }
    return await response.transform(utf8.decoder).join();
  } on SocketException catch (e) {
    _fail('network error for $url ($e)');
  } finally {
    client.close(force: true);
  }
}

String _human(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '$bytes B';
}

Never _fail(String message) {
  stderr.writeln('ERROR: $message');
  exit(1);
}
