// tools/validate_packs.dart
//
// Read-only Validator fuer die Kurs-Packs der learn_a_language-App (Ticket #130).
//
// Prueft alle Sprach-Repos `../packs_<lang>` (de, en, fr, es, el, ru, it, pt):
// JSON-Struktur, sprachuebergreifende ID-Konsistenz, Audio-Referenzen,
// Kursstruktur und Manifest. Der Validator aendert KEINE Sprachdaten - die
// einzige Schreiboperation ist `--update-baseline`.
//
// Verwendung (aus learn_A_language_packs/):
//   dart run tools/validate_packs.dart
//   dart run tools/validate_packs.dart --lang de --lang fr
//   dart run tools/validate_packs.dart --repos-root /pfad/zu/den/repos
//   dart run tools/validate_packs.dart --update-baseline
//
// Exit-Codes: 0 = keine Fehler, 1 = Fehler gefunden, 2 = Nutzungsfehler.
//
// Regeln (Ist-Stand der Daten, zentral in diesem Kopf konfiguriert):
//  - Pflicht-/Optionalfelder je Kategorie
//  - Array-Laengen: 6 Personen (Verben), 3 Unterbeispiele, 2 Sammel-Beispiele
//  - Stimm-Policy je Sprache+Kategorie (Default: `male` + `female`; seit
//    Ticket #140 hat auch `fr` wieder beide Stimmen - maennlich ist Piper
//    `fr_FR-upmc` "pierre", CC BY-SA 4.0)
//  - Leerer Audio-String "" = bewusst kein Audio (kein Fehler)
//  - IDs muessen ueber alle Sprachen identisch sein und duerfen sich ohne
//    `--update-baseline` nicht aendern (tools/id_baseline.json)
//  - Manifest (Ticket #168): Pack-ID `<lang>_<level>` = Text-Pack
//    (Woerterbuecher + Grammatik) oder `<lang>_<level>_audio` = Audio-Pack
//    (genau ["audio"], `min_app_version` >= 1.48.0); sobald Audio-Packs
//    existieren, darf kein Text-Pack mehr `audio` enthalten und jedes
//    Audio-Pack braucht sein Text-Pack
//  - Reihenfolge und Gruppenzuordnung (`group`) muessen je Kategorie/Level
//    ueber alle Sprachen identisch sein (Ticket #155); massgeblich ist die
//    Mehrheit der Sprachen. Verben haben kein `group`-Feld, ihre Reihenfolge
//    ist die (sortierte) Dateinamenfolge
//  - `ipa` ist Pflicht in allen vier Kategorien (Sammel-Eintraege und Verben;
//    Daten aus Ticket #149), `ipa_plural` (nur Nomen) ist optional; `tags`
//    (Datenvertrag Ticket #148, Daten und Pflicht seit Ticket #153) ist in
//    allen vier Kategorien Pflicht und ein Objekt mit genau `topic`, `freq`,
//    `sublevel` und festen Wertelisten; die Tags muessen je ID ueber alle
//    Sprachen identisch sein
//  - Listenfelder aus Ticket #152 sind optional: `collocations` (Nomen, Verben;
//    genau 2 Eintraege), `word_family` (Verben; 2-3), `synonyms` (Adjektive,
//    Verben; 1-2), `antonyms` (Verben; 1-2) - je nicht-leere Strings in der
//    Zielsprache, ohne Duplikate und ohne das Lemma selbst
//  - Unbekannte Felder in Eintraegen sind ein Fehler (Tippfehler-Schutz)
//  - Satzmuster (Ticket #150, `language_dict/<lang>_sentence_patterns/`):
//    Wurzel wie Lesetexte (`pack`, `language`, `level`, `type`
//    `sentence_patterns`, `version`, `groups[]`); je Muster `id`, `pattern`,
//    `example`, `variations` (genau 3 Strings, gleiche Positionen ueber alle
//    Sprachen) und optional `note`; unbekannte Felder im Muster = Fehler

import 'dart:convert';
import 'dart:io';

const List<String> languageCodes = ['de', 'en', 'fr', 'es', 'el', 'ru', 'it', 'pt'];
const List<String> levelTokens = ['a1', 'a2', 'b1', 'b2', 'c1', 'c2'];
const String infinitiveKey = 'infinitive';
const List<String> tenseNames = ['past', 'present', 'future'];
const List<String> defaultVoices = ['male', 'female'];

/// Pflichtfelder je Eintrag (Sammel-Kategorien). `ipa` ist seit Ticket #149
/// Pflicht (Datenvertrag aus Ticket #148), `tags` seit Ticket #153.
const Map<String, List<String>> requiredEntryFields = {
  'nouns': ['id', 'group', 'word', 'ipa', 'tags', 'examples', 'audio', 'examples_audio'],
  'functions': ['id', 'group', 'word', 'ipa', 'tags', 'examples', 'audio', 'examples_audio'],
  'adjectives': ['id', 'group', 'word', 'ipa', 'tags', 'examples', 'audio', 'examples_audio'],
};

/// Optional zulaessige Felder (fehlend = in Ordnung). `gender` und
/// `plural_type` sind faktisch Pflicht (Ticket #151), stehen aber hier, weil
/// `gender` in Sprachen ohne Genus fehlt (siehe [languagesWithoutGender]).
const Map<String, List<String>> optionalEntryFields = {
  'nouns': [
    'plural',
    'plural_audio',
    'note',
    'ipa_plural',
    'gender',
    'plural_type',
    'collocations',
  ],
  'functions': ['note'],
  'adjectives': [
    'opposite',
    'comparative',
    'superlative',
    'note',
    'synonyms',
  ],
};

/// Optionale Listenfelder aus Ticket #152 (Kollokationen, Wortfamilien,
/// Synonyme, Antonyme): erlaubte Anzahl Eintraege je Feld (min, max).
const Map<String, List<int>> optionalTextListBounds = {
  'collocations': [2, 2],
  'word_family': [2, 3],
  'synonyms': [1, 2],
  'antonyms': [1, 2],
};

/// Erlaubte Werte der Tag-Felder (Ticket #148); sprachuebergreifend, klein.
const List<String> tagFields = ['topic', 'freq', 'sublevel'];
const List<String> allowedTopics = [
  'family',
  'people',
  'home',
  'food',
  'health',
  'work',
  'time',
  'nature',
  'weather',
  'leisure',
  'transport',
  'numbers',
  'colours',
  'grammar',
  'description',
  'feelings',
];
const List<String> allowedFreqs = ['high', 'medium', 'low'];
const List<String> allowedSublevels = ['a1_1', 'a1_2'];

/// Morphologie-Felder der Nomen (Ticket #151): `gender` und `plural_type`.
/// `pl` = Pluralwort ohne Singular (z. B. ru `часы`); `none` = kein Plural.
const List<String> allowedGenders = ['m', 'f', 'n', 'pl'];
const List<String> allowedPluralTypes = ['regular', 'irregular', 'none'];

/// Sprachen ohne grammatisches Genus: `gender` ist dort nicht zulaessig
/// (Ticket #151).
const List<String> languagesWithoutGender = ['en'];

/// Morphologie-Felder der Verben (Ticket #151): `conjugation_type` und
/// `separation`. `separation` gibt es nur in Sprachen mit trennbaren
/// Praefixen ([languagesWithSeparation]); `none` = Simplex ohne Praefix.
const List<String> allowedConjugationTypes = ['regular', 'irregular', 'mixed'];
const List<String> allowedSeparations = ['separable', 'inseparable', 'none'];
const List<String> languagesWithSeparation = ['de'];

/// Pflicht-Wurzel-Feld bei Verben (Einzeldatei-Format); neben `infinitive`
/// und den Zeitformen. `ipa` ist seit Ticket #149 Pflicht, `tags` seit #153.
const List<String> requiredVerbFields = ['ipa', 'tags'];

/// Optionale Wurzel-Felder bei Verben (Einzeldatei-Format, Ticket #148).
/// `ipa` ist seit Ticket #149 Pflicht (siehe `requiredVerbFields`), `tags`
/// seit Ticket #153. `conjugation_type` und `separation` sind faktisch
/// Pflicht (Ticket #151), stehen aber hier, weil `separation` nur in
/// [languagesWithSeparation] vorkommt.
const List<String> optionalVerbFields = [
  'conjugation_type',
  'separation',
  'collocations',
  'word_family',
  'synonyms',
  'antonyms',
];

/// Pflichtfelder je Satzmuster (Ticket #150). Die Satzmuster sind eine eigene
/// Kategorie (`language_dict/<lang>_sentence_patterns/`), kein Wortschatz.
const List<String> requiredPatternFields = [
  'id',
  'pattern',
  'example',
  'variations',
];

/// Optionale Felder je Satzmuster (Ticket #150).
const List<String> optionalPatternFields = ['note'];

/// Anzahl Variationen je Satzmuster (Ticket #150); identische Positionen ueber
/// alle acht Sprachen.
const int expectedPatternVariations = 3;

/// Pflichtstimmen je Sprache+Kategorie; alles andere: [defaultVoices].
///
/// Seit Ticket #140 hat auch Franzoesisch beide Stimmen (maennlich = Piper
/// `fr_FR-upmc`, Sprecher "pierre", CC BY-SA 4.0). Die Map bleibt als
/// Erweiterungspunkt fuer Sprachen mit abweichender Policy bestehen.
const Map<String, Map<String, List<String>>> voicePolicy = {};

const int expectedPersons = 6;
const int expectedExampleSubItems = 3;
const int expectedCollectionExamples = 2;
const int baselineSchemaVersion = 1;
const String baselineFileName = 'id_baseline.json';

/// Sammelt Fehler und Warnungen mit Datei und JSON-Pfad.
class Report {
  final List<String> errors = <String>[];
  final List<String> warnings = <String>[];
  int checks = 0;

  void check() => checks++;

  void error(String file, String where, String message) =>
      errors.add(where.isEmpty ? '$file: $message' : '$file: $where: $message');

  void warning(String file, String where, String message) =>
      warnings.add(where.isEmpty ? '$file: $message' : '$file: $where: $message');

  bool get ok => errors.isEmpty;
}

bool _isNonEmptyString(Object? v) => v is String && v.trim().isNotEmpty;
bool _isStringList(Object? v) => v is List && v.every((e) => e is String);

String _typeOf(Object? v) {
  if (v == null) return 'null';
  if (v is String) return 'string';
  if (v is List) return 'array';
  if (v is Map) return 'object';
  if (v is num) return 'number';
  if (v is bool) return 'bool';
  return v.runtimeType.toString();
}

/// Liest eine JSON-Datei; meldet Syntaxfehler und liefert null.
Object? _readJson(Report r, String relPath, File file) {
  r.check();
  try {
    final text = file.readAsStringSync();
    if (text.trim().isEmpty) {
      r.error(relPath, '', 'Datei ist leer');
      return null;
    }
    return jsonDecode(text);
  } on FormatException catch (e) {
    r.error(relPath, '', 'ungueltiges JSON (${e.message}, offset ${e.offset})');
    return null;
  } on FileSystemException catch (e) {
    r.error(relPath, '', 'Datei nicht lesbar (${e.message})');
    return null;
  }
}

List<String> _mandatoryVoices(String lang, String category) =>
    voicePolicy[lang]?[category] ?? defaultVoices;

void _usage(String message) {
  stderr.writeln('ERROR: $message');
  stderr.writeln('Nutze --help fuer die Verwendung.');
  exit(2);
}

void _printUsage() {
  stdout.writeln('dart run tools/validate_packs.dart [Optionen]');
  stdout.writeln('  --repos-root <pfad>   Elternordner mit packs_<lang> (Default: ..)');
  stdout.writeln('  --lang <code>         nur diese Sprache pruefen (mehrfach moeglich)');
  stdout.writeln('  --update-baseline     tools/id_baseline.json neu schreiben');
  stdout.writeln('  --baseline <pfad>     andere Baseline-Datei verwenden');
  stdout.writeln('  --help                diese Hilfe');
}

Future<void> main(List<String> args) async {
  var reposRoot = '..';
  var baselineOverride = '';
  final selected = <String>[];
  var updateBaseline = false;

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--repos-root':
        if (i + 1 >= args.length) _usage('--repos-root ohne Wert');
        reposRoot = args[++i];
      case '--lang':
        if (i + 1 >= args.length) _usage('--lang ohne Wert');
        final lang = args[++i];
        if (!languageCodes.contains(lang)) _usage('unbekannte Sprache "$lang"');
        selected.add(lang);
      case '--update-baseline':
        updateBaseline = true;
      case '--baseline':
        if (i + 1 >= args.length) _usage('--baseline ohne Wert');
        baselineOverride = args[++i];
      case '--help':
      case '-h':
        _printUsage();
        exit(0);
      default:
        _usage('unbekannte Option "${args[i]}"');
    }
  }

  final root = Directory(reposRoot).absolute;
  if (!root.existsSync()) _usage('repos-root existiert nicht: ${root.path}');
  final langs = selected.isEmpty ? languageCodes : selected;

  final report = Report();
  final ids = <String, Map<String, Set<String>>>{};
  final tagSigs = <String, Map<String, String>>{};
  final orders = <String, Map<String, List<String>>>{};
  final groupSigs = <String, Map<String, String>>{};

  for (final lang in langs) {
    await _validateRepo(root, lang, report, ids, tagSigs, orders, groupSigs);
  }
  _checkCrossLanguage(langs, ids, report);
  _checkCrossLanguageOrder(langs, orders, report);
  _checkCrossLanguageGroups(langs, groupSigs, report);
  _checkCrossLanguageTags(langs, tagSigs, report);

  final baselineFile = baselineOverride.isNotEmpty
      ? File(baselineOverride)
      : File('${File.fromUri(Platform.script).parent.parent.path}'
          '/tools/$baselineFileName');
  final union = _unionIds(ids);

  if (updateBaseline) {
    _writeBaseline(baselineFile, union);
    stdout.writeln('Baseline geschrieben: ${baselineFile.path} '
        '(${union.length} Kategorie-/Level-Schluessel)');
  } else {
    _checkBaseline(baselineFile, union, report);
  }

  _printReport(report, langs);
  exit(updateBaseline || report.ok ? 0 : 1);
}

Map<String, Set<String>> _unionIds(Map<String, Map<String, Set<String>>> ids) {
  final union = <String, Set<String>>{};
  for (final entry in ids.entries) {
    final set = union.putIfAbsent(entry.key, () => <String>{});
    for (final perLang in entry.value.values) {
      set.addAll(perLang);
    }
  }
  return union;
}

void _writeBaseline(File file, Map<String, Set<String>> union) {
  final keys = union.keys.toList()..sort();
  final data = <String, dynamic>{
    'schema_version': baselineSchemaVersion,
    'ids': <String, dynamic>{
      for (final key in keys) key: (union[key]!.toList()..sort()),
    },
  };
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(data)}\n');
}

void _checkBaseline(
    File file, Map<String, Set<String>> union, Report report) {
  if (!file.existsSync()) {
    report.warning('tools/$baselineFileName', '',
        'Baseline fehlt - mit --update-baseline anlegen (ID-Stabilitaet ungeprueft)');
    return;
  }
  report.check();
  Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    report.error('tools/$baselineFileName', '', 'ungueltiges JSON (${e.message})');
    return;
  }
  if (decoded is! Map<String, dynamic>) {
    report.error('tools/$baselineFileName', '', 'kein JSON-Objekt');
    return;
  }
  final schema = decoded['schema_version'];
  if (schema != baselineSchemaVersion) {
    report.error('tools/$baselineFileName', 'schema_version',
        'erwartet $baselineSchemaVersion, gefunden $schema');
    return;
  }
  final rawIds = decoded['ids'];
  if (rawIds is! Map<String, dynamic>) {
    report.error('tools/$baselineFileName', 'ids', 'fehlt oder ist kein Objekt');
    return;
  }

  final baseline = <String, Set<String>>{
    for (final e in rawIds.entries)
      e.key: {
        if (e.value is List)
          for (final id in e.value as List)
            if (id is String) id,
      },
  };

  for (final key in union.keys) {
    final known = baseline[key] ?? <String>{};
    final added = union[key]!.difference(known).toList()..sort();
    final removed = known.difference(union[key]!).toList()..sort();
    if (added.isNotEmpty) {
      report.error('tools/$baselineFileName', key,
          '${added.length} neue ID(s), z. B. ${_first(added)} - '
          'bewusst freigeben mit --update-baseline');
    }
    if (removed.isNotEmpty) {
      report.error('tools/$baselineFileName', key,
          '${removed.length} entfernte ID(s), z. B. ${_first(removed)} - '
          'bewusst freigeben mit --update-baseline');
    }
  }
  for (final key in baseline.keys) {
    if (!union.containsKey(key)) {
      report.error('tools/$baselineFileName', key,
          'Kategorie/Level existiert nicht mehr in den Daten');
    }
  }
}

String _first(List<String> values, {int max = 5}) =>
    values.take(max).join(', ') + (values.length > max ? ', ...' : '');

void _printReport(Report report, List<String> langs) {
  for (final e in report.errors) {
    stdout.writeln('ERROR $e');
  }
  const warningLimit = 50;
  for (final w in report.warnings.take(warningLimit)) {
    stdout.writeln('WARN  $w');
  }
  if (report.warnings.length > warningLimit) {
    stdout.writeln('WARN  ... ${report.warnings.length - warningLimit} '
        'weitere Warnung(en) unterdrueckt');
  }
  stdout.writeln('');
  stdout.writeln('Sprachen: ${langs.join(', ')} | '
      '${report.checks} Pruefungen | '
      '${report.errors.length} Fehler | ${report.warnings.length} Warnungen');
  stdout.writeln(report.ok
      ? 'OK - keine Fehler gefunden.'
      : 'FEHLER gefunden - siehe Ausgabe oben.');
}

String _baseName(String p) => p.replaceAll('\\', '/').split('/').last;

Future<void> _validateRepo(Directory root, String lang, Report report,
    Map<String, Map<String, Set<String>>> ids,
    Map<String, Map<String, String>> tagSigs,
    Map<String, Map<String, List<String>>> orders,
    Map<String, Map<String, String>> groupSigs) async {
  final repo = Directory('${root.path}/packs_$lang');
  if (!repo.existsSync()) {
    report.error('packs_$lang', '', 'Sprach-Repo fehlt');
    return;
  }
  _validateLayout(repo.path, lang, report);
  for (final category in ['nouns', 'functions']) {
    _validateCollection(repo.path, lang, category, report, ids, tagSigs,
        orders, groupSigs);
  }
  _validateAdjectives(repo.path, lang, report, ids, tagSigs, orders, groupSigs);
  _validateDialogues(repo.path, lang, report, ids, orders, groupSigs);
  _validateReadingTexts(repo.path, lang, report, ids, orders, groupSigs);
  _validateSentencePatterns(repo.path, lang, report, ids, orders, groupSigs);
  _validateVerbs(repo.path, lang, report, ids, tagSigs, orders);
  _validateManifest(repo.path, lang, report);
  _checkVoiceCoverage(repo.path, lang, report);
}

void _validateLayout(String repoPath, String lang, Report report) {
  report.check();
  final dict = Directory('$repoPath/language_dict');
  if (!dict.existsSync()) {
    report.error('packs_$lang/language_dict', '', 'Ordner fehlt');
    return;
  }
  final legacyPath = '$repoPath/language_dict/$lang';
  if (Directory(legacyPath).existsSync()) {
    report.error('packs_$lang/language_dict/$lang', '',
        'Legacy-Doppelordner (flaches Layout erwartet, Ticket #125)');
  }
  final entries = dict.listSync()..sort((a, b) => a.path.compareTo(b.path));
  for (final entry in entries) {
    final name = _baseName(entry.path);
    if (entry is! Directory) {
      report.error('packs_$lang/language_dict/$name', '',
          'unerwarteter Eintrag (Ordner erwartet)');
      continue;
    }
    if (!name.startsWith('${lang}_')) {
      report.error('packs_$lang/language_dict/$name', '',
          'Ordner muss mit "${lang}_" beginnen');
    }
  }
}

void _validateMeta(Report report, String rel, Map<String, dynamic> doc,
    String lang, String category, String level) {
  report.check();
  if (doc['language'] != lang) {
    report.error(rel, 'language',
        'erwartet "$lang", gefunden "${doc['language']}"');
  }
  if (doc['category'] != category) {
    report.error(rel, 'category',
        'erwartet "$category", gefunden "${doc['category']}"');
  }
  if (doc['level'] != level) {
    report.error(rel, 'level',
        'erwartet "$level", gefunden "${doc['level']}"');
  }
}

void _validateRequiredFields(Report report, String rel, String where,
    Map<String, dynamic> entry, String category) {
  for (final field in requiredEntryFields[category] ?? const <String>[]) {
    report.check();
    if (!entry.containsKey(field)) {
      report.error(rel, '$where.$field', 'Pflichtfeld fehlt');
    }
  }
  _requireNonEmptyString(report, rel, where, entry, 'id');
  _requireNonEmptyString(report, rel, where, entry, 'group');
  _requireNonEmptyString(report, rel, where, entry, 'word');
  _requireNonEmptyString(report, rel, where, entry, 'ipa');
  if (entry.containsKey('tags')) {
    _validateTags(report, rel, '$where.tags', entry['tags']);
  }
  final examples = entry['examples'];
  if (examples != null && examples is! List) {
    report.error(rel, '$where.examples',
        'Liste erwartet, ist ${_typeOf(examples)}');
  }
  for (final field in ['audio', 'examples_audio']) {
    final value = entry[field];
    if (value != null && value is! Map) {
      report.error(rel, '$where.$field',
          'Objekt erwartet, ist ${_typeOf(value)}');
    }
  }
  for (final field in optionalEntryFields[category] ?? const <String>[]) {
    final value = entry[field];
    if (value == null) continue;
    report.check();
    if (field == 'note' && value is! String) {
      report.error(rel, '$where.$field',
          'String erwartet, ist ${_typeOf(value)}');
    } else if (field == 'plural_audio' && value is! Map) {
      report.error(rel, '$where.$field',
          'Objekt erwartet, ist ${_typeOf(value)}');
    } else if ((field == 'plural' ||
            field == 'opposite' ||
            field == 'comparative' ||
            field == 'superlative') &&
        !_isNonEmptyString(value)) {
      report.error(rel, '$where.$field', 'nicht-leerer String erwartet');
    } else if (field == 'ipa_plural') {
      report.check();
      if (!_isNonEmptyString(value)) {
        report.error(rel, '$where.$field',
            'nicht-leerer String erwartet (Lautschrift, Ticket #148)');
      }
    }
  }
  final word = entry['word'];
  _validateTextListFields(report, rel, where, entry,
      _isNonEmptyString(word) ? word as String : '',
      optionalEntryFields[category] ?? const <String>[]);
  _checkUnknownEntryFields(report, rel, where, entry, category);
}

/// Prueft `tags` (Ticket #148): Objekt mit genau `topic`, `freq`, `sublevel`
/// und Werte aus den festen Listen. Alle drei Schluessel sind Pflicht; `tags`
/// selbst ist seit Ticket #153 Pflichtfeld in allen vier Kategorien.
void _validateTags(Report report, String rel, String where, Object? value) {
  report.check();
  if (value is! Map) {
    report.error(rel, where, 'Objekt erwartet, ist ${_typeOf(value)}');
    return;
  }
  for (final key in value.keys) {
    report.check();
    if (!tagFields.contains(key)) {
      report.error(rel, '$where.$key',
          'unbekannter Tag-Schluessel (erlaubt: ${tagFields.join(', ')})');
    }
  }
  for (final key in tagFields) {
    report.check();
    if (!value.containsKey(key)) {
      report.error(rel, '$where.$key',
          'Pflichtfeld fehlt (tags braucht ${tagFields.join(', ')})');
    }
  }
  _checkTagValue(report, rel, '$where.topic', value['topic'], allowedTopics);
  _checkTagValue(report, rel, '$where.freq', value['freq'], allowedFreqs);
  _checkTagValue(
      report, rel, '$where.sublevel', value['sublevel'], allowedSublevels);
}

void _checkTagValue(Report report, String rel, String where, Object? value,
    List<String> allowed) {
  if (value == null) return; // fehlt bereits oben gemeldet
  report.check();
  if (value is! String) {
    report.error(rel, where, 'String erwartet, ist ${_typeOf(value)}');
    return;
  }
  if (!allowed.contains(value)) {
    report.error(rel, where,
        'unbekannter Wert "$value" (erlaubt: ${allowed.join(', ')})');
  }
}

/// Prueft die Morphologie-Felder der Nomen (Ticket #151): `gender` (Pflicht
/// ausser in [languagesWithoutGender], dort nicht erlaubt) und `plural_type`
/// (Pflicht; `none` genau dann, wenn `plural` leer ist).
void _validateNounMorphology(Report report, String rel, String where,
    Map<String, dynamic> entry, String lang) {
  final genderAllowed = !languagesWithoutGender.contains(lang);
  if (genderAllowed) {
    report.check();
    if (!entry.containsKey('gender')) {
      report.error(rel, '$where.gender',
          'Pflichtfeld fehlt (Genus, Ticket #151)');
    }
  } else if (entry.containsKey('gender')) {
    report.check();
    report.error(rel, '$where.gender',
        'Sprache ohne grammatisches Genus - Feld nicht erlaubt (Ticket #151)');
  }
  _checkTagValue(report, rel, '$where.gender', entry['gender'], allowedGenders);

  report.check();
  if (!entry.containsKey('plural_type')) {
    report.error(rel, '$where.plural_type',
        'Pflichtfeld fehlt (Pluraltyp, Ticket #151)');
  }
  _checkTagValue(report, rel, '$where.plural_type', entry['plural_type'],
      allowedPluralTypes);
  final pluralType = entry['plural_type'];
  if (pluralType is String && allowedPluralTypes.contains(pluralType)) {
    final plural = entry['plural'];
    final hasPlural = _isNonEmptyString(plural);
    report.check();
    if (pluralType == 'none' && hasPlural) {
      report.error(rel, '$where.plural_type',
          'none, aber plural ist gesetzt ("$plural")');
    }
    if (pluralType != 'none' && !hasPlural) {
      report.error(rel, '$where.plural_type',
          '$pluralType, aber plural fehlt (erwartet none, Ticket #151)');
    }
  }
}

/// Prueft die Morphologie-Felder der Verben (Ticket #151): `conjugation_type`
/// (Pflicht) und `separation` (Pflicht nur in [languagesWithSeparation]).
void _validateVerbMorphology(Report report, String rel,
    Map<String, dynamic> doc, String lang) {
  report.check();
  if (!doc.containsKey('conjugation_type')) {
    report.error(rel, 'conjugation_type',
        'Pflichtfeld fehlt (Konjugationstyp, Ticket #151)');
  }
  _checkTagValue(report, rel, 'conjugation_type', doc['conjugation_type'],
      allowedConjugationTypes);
  if (languagesWithSeparation.contains(lang)) {
    report.check();
    if (!doc.containsKey('separation')) {
      report.error(rel, 'separation',
          'Pflichtfeld fehlt (trennbar/untrennbar, Ticket #151)');
    }
  } else if (doc.containsKey('separation')) {
    report.check();
    report.error(rel, 'separation', 'nur fuer '
        '${languagesWithSeparation.join(', ')} zulaessig (Ticket #151)');
  }
  _checkTagValue(
      report, rel, 'separation', doc['separation'], allowedSeparations);
}

/// Meldet jedes Feld, das weder Pflicht- noch Optionalfeld der Kategorie ist
/// (Tippfehler-Schutz, Ticket #148).
/// Prueft die optionalen Listenfelder aus Ticket #152 (`collocations`,
/// `word_family`, `synonyms`, `antonyms`): Liste nicht-leerer Strings in der
/// Zielsprache, Anzahl laut [optionalTextListBounds], keine Duplikate und das
/// Lemma nicht in der eigenen Liste. Fehlendes Feld = in Ordnung.
void _validateTextListFields(Report report, String rel, String where,
    Map<String, dynamic> entry, String lemma, List<String> fields) {
  for (final field in fields) {
    final bounds = optionalTextListBounds[field];
    if (bounds == null) continue;
    final value = entry[field];
    if (value == null) continue;
    report.check();
    final whereField = where.isEmpty ? field : '$where.$field';
    if (value is! List) {
      report.error(rel, whereField, 'Liste erwartet, ist ${_typeOf(value)}');
      continue;
    }
    if (value.length < bounds[0] || value.length > bounds[1]) {
      final expected = bounds[0] == bounds[1]
          ? '${bounds[0]} Eintraege'
          : '${bounds[0]}-${bounds[1]} Eintraege';
      report.error(
          rel, whereField, '$expected erwartet, gefunden ${value.length}');
    }
    final seen = <String>{};
    for (final item in value) {
      report.check();
      if (!_isNonEmptyString(item)) {
        report.error(rel, whereField,
            'nicht-leerer String erwartet, ist ${_typeOf(item)}');
        continue;
      }
      final text = item as String;
      if (!seen.add(text)) {
        report.error(rel, whereField, 'doppelter Eintrag "$text"');
      }
      if (_isNonEmptyString(lemma) && text.trim() == (lemma as String).trim()) {
        report.error(rel, whereField,
            'Lemma "${(lemma as String).trim()}" darf nicht in der eigenen '
            'Liste stehen');
      }
    }
  }
}

void _checkUnknownEntryFields(Report report, String rel, String where,
    Map<String, dynamic> entry, String category) {
  final allowed = <String>[
    ...?requiredEntryFields[category],
    ...?optionalEntryFields[category],
  ];
  for (final key in entry.keys) {
    report.check();
    if (!allowed.contains(key)) {
      report.error(rel, '$where.$key',
          'unbekanntes Feld (erlaubt: ${allowed.join(', ')})');
    }
  }
}

void _requireNonEmptyString(Report report, String rel, String where,
    Map<String, dynamic> entry, String field) {
  report.check();
  if (!entry.containsKey(field)) return;
  if (!_isNonEmptyString(entry[field])) {
    report.error(rel, '$where.$field',
        'nicht-leerer String erwartet, ist "${entry[field]}"');
  }
}

void _validateExamples(
    Report report, String rel, String where, Object? examples, int expected) {
  report.check();
  if (examples is! List) {
    report.error(rel, '$where.examples',
        'Liste erwartet, ist ${_typeOf(examples)}');
    return;
  }
  if (examples.length != expected) {
    report.error(rel, '$where.examples',
        '${expected} Eintraege erwartet, gefunden ${examples.length}');
  }
  for (var i = 0; i < examples.length; i++) {
    if (!_isNonEmptyString(examples[i])) {
      report.error(rel, '$where.examples[$i]', 'nicht-leerer String erwartet');
    }
  }
}

void _checkAudioRef(Report report, String repoPath, String rel, String where,
    Object? value, {required String lang, required bool mandatory}) {
  report.check();
  if (value is! String) {
    report.error(rel, where, 'Pfad als String erwartet, ist ${_typeOf(value)}');
    return;
  }
  if (value.isEmpty) {
    if (mandatory) {
      report.error(rel, where, 'Pflicht-Audio fehlt (leerer Pfad)');
    }
    return;
  }
  var valid = true;
  if (!value.startsWith('audio/$lang/')) {
    report.error(rel, where, 'Pfad zeigt nicht auf audio/$lang/ ("$value")');
    valid = false;
  }
  if (!value.endsWith('.mp3')) {
    report.error(rel, where, 'Datei endet nicht auf .mp3 ("$value")');
    valid = false;
  }
  if (!valid) return;
  report.check();
  if (!File('$repoPath/$value').existsSync()) {
    if (mandatory) {
      report.error(rel, where, 'Audiodatei fehlt ("$value")');
    } else {
      report.warning(rel, where, 'optionale Audiodatei fehlt ("$value")');
    }
  }
}

void _validateAudioMap(Report report, String repoPath, String rel, String where,
    Object? value, String lang, String category,
    {required bool mandatory}) {
  report.check();
  if (value is! Map<String, dynamic>) {
    report.error(rel, where,
        'Objekt (Stimme -> Pfad) erwartet, ist ${_typeOf(value)}');
    return;
  }
  final requiredVoices = _mandatoryVoices(lang, category);
  for (final voice in requiredVoices) {
    if (!value.containsKey(voice)) {
      report.error(rel, '$where.$voice', 'Pflichtstimme fehlt');
    }
  }
  for (final entry in value.entries) {
    if (!defaultVoices.contains(entry.key)) {
      report.warning(rel, '$where.${entry.key}',
          'unbekannte Stimme "${entry.key}" '
          '(bekannt: ${defaultVoices.join(', ')})');
      continue;
    }
    _checkAudioRef(report, repoPath, rel, '$where.${entry.key}', entry.value,
        lang: lang, mandatory: mandatory && requiredVoices.contains(entry.key));
  }
}

void _validateCollection(String repoPath, String lang, String category,
    Report report, Map<String, Map<String, Set<String>>> ids,
    Map<String, Map<String, String>> tagSigs,
    Map<String, Map<String, List<String>>> orders,
    Map<String, Map<String, String>> groupSigs) {
  final relDir = 'packs_$lang/language_dict/${lang}_$category';
  final dir = Directory('$repoPath/language_dict/${lang}_$category');
  report.check();
  if (!dir.existsSync()) {
    report.warning(relDir, '', 'Kategorie-Ordner fehlt');
    return;
  }
  final prefix = '${lang}_${category}_';
  final files = dir.listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = _baseName(file.path);
    final rel = '$relDir/$name';
    if (!name.endsWith('.json')) {
      report.error(rel, '', 'unerwartete Datei (JSON erwartet)');
      continue;
    }
    final stem = name.substring(0, name.length - 5);
    if (!stem.startsWith(prefix)) {
      report.error(rel, '', 'Dateiname muss mit "$prefix" beginnen');
      continue;
    }
    final level = stem.substring(prefix.length);
    if (!levelTokens.contains(level)) {
      report.error(rel, '', 'ungueltiges CEFR-Level "$level"');
      continue;
    }
    final doc = _readJson(report, rel, file);
    if (doc is! Map<String, dynamic>) {
      if (doc != null) report.error(rel, '', 'JSON-Objekt erwartet');
      continue;
    }
    _validateMeta(report, rel, doc, lang, category, level);

    final entries = doc['entries'];
    if (entries is! List || entries.isEmpty) {
      report.error(rel, 'entries', 'nicht-leere Liste erwartet');
      continue;
    }
    final byLang = ids.putIfAbsent('$category/$level',
        () => <String, Set<String>>{});
    final idSet = byLang.putIfAbsent(lang, () => <String>{});
    final order = _collectOrder(orders, '$category/$level', lang);
    final seen = <String, String>{};

    for (var i = 0; i < entries.length; i++) {
      final where = 'entries[$i]';
      final entry = entries[i];
      if (entry is! Map<String, dynamic>) {
        report.error(rel, where, 'Objekt erwartet, ist ${_typeOf(entry)}');
        continue;
      }
      _validateRequiredFields(report, rel, where, entry, category);
      if (category == 'nouns') {
        _validateNounMorphology(report, rel, where, entry, lang);
      }
      _validateExamples(report, rel, where, entry['examples'],
          expectedCollectionExamples);
      _validateAudioMap(report, repoPath, rel, '$where.audio', entry['audio'],
          lang, category, mandatory: true);
      _validateExamplesAudio(report, repoPath, rel, '$where.examples_audio',
          entry['examples_audio'], lang, category,
          exampleCount: expectedCollectionExamples);
      if (entry.containsKey('plural_audio')) {
        _validateAudioMap(report, repoPath, rel, '$where.plural_audio',
            entry['plural_audio'], lang, category,
            mandatory: false);
      }
      final id = entry['id'];
      if (_isNonEmptyString(id)) {
        final text = id as String;
        if (seen.containsKey(text)) {
          report.error(rel, '$where.id',
              'doppelte ID "$text" (bereits in ${seen[text]})');
        } else {
          seen[text] = where;
          idSet.add(text);
          order.add(text);
        }
        _collectTagSignature(
            tagSigs, '$category/$level/$text', lang, entry['tags']);
        _collectGroupSignature(
            groupSigs, '$category/$level/$text', lang, entry['group']);
      }
    }
  }
}

void _validateAdjectives(String repoPath, String lang, Report report,
    Map<String, Map<String, Set<String>>> ids,
    Map<String, Map<String, String>> tagSigs,
    Map<String, Map<String, List<String>>> orders,
    Map<String, Map<String, String>> groupSigs) {
  final relDir = 'packs_$lang/language_dict/${lang}_adjectives';
  final dir = Directory('$repoPath/language_dict/${lang}_adjectives');
  report.check();
  if (!dir.existsSync()) {
    report.warning(relDir, '', 'Kategorie-Ordner fehlt');
    return;
  }
  final prefix = '${lang}_adjectives_';
  final files = dir.listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = _baseName(file.path);
    final rel = '$relDir/$name';
    if (!name.endsWith('.json')) {
      report.error(rel, '', 'unerwartete Datei (JSON erwartet)');
      continue;
    }
    final stem = name.substring(0, name.length - 5);
    if (!stem.startsWith(prefix)) {
      report.error(rel, '', 'Dateiname muss mit "$prefix" beginnen');
      continue;
    }
    final level = stem.substring(prefix.length);
    if (!levelTokens.contains(level)) {
      report.error(rel, '', 'ungueltiges CEFR-Level "$level"');
      continue;
    }
    final doc = _readJson(report, rel, file);
    if (doc is! Map<String, dynamic>) {
      if (doc != null) report.error(rel, '', 'JSON-Objekt erwartet');
      continue;
    }
    if (doc.isEmpty) {
      report.error(rel, '', 'leeres Objekt (Lemma -> Eintrag erwartet)');
      continue;
    }
    final byLang = ids.putIfAbsent('adjectives/$level',
        () => <String, Set<String>>{});
    final idSet = byLang.putIfAbsent(lang, () => <String>{});
    final order = _collectOrder(orders, 'adjectives/$level', lang);
    final seen = <String, String>{};

    for (final entry in doc.entries) {
      final where = '["${entry.key}"]';
      if (entry.key.trim().isEmpty) {
        report.error(rel, where, 'leeres Lemma');
      }
      final value = entry.value;
      if (value is! Map<String, dynamic>) {
        report.error(rel, where, 'Objekt erwartet, ist ${_typeOf(value)}');
        continue;
      }
      _validateRequiredFields(report, rel, where, value, 'adjectives');
      _validateExamples(report, rel, where, value['examples'],
          expectedCollectionExamples);
      _validateAudioMap(report, repoPath, rel, '$where.audio', value['audio'],
          lang, 'adjectives', mandatory: true);
      _validateExamplesAudio(report, repoPath, rel, '$where.examples_audio',
          value['examples_audio'], lang, 'adjectives',
          exampleCount: expectedCollectionExamples);
      final id = value['id'];
      if (_isNonEmptyString(id)) {
        final text = id as String;
        if (seen.containsKey(text)) {
          report.error(rel, '$where.id',
              'doppelte ID "$text" (bereits in ${seen[text]})');
        } else {
          seen[text] = where;
          idSet.add(text);
          order.add(text);
        }
        _collectTagSignature(
            tagSigs, 'adjectives/$level/$text', lang, value['tags']);
        _collectGroupSignature(
            groupSigs, 'adjectives/$level/$text', lang, value['group']);
      }
    }
  }
}

void _validateExamplesAudio(Report report, String repoPath, String rel,
    String where, Object? value, String lang, String category,
    {required int exampleCount}) {
  report.check();
  if (value is! Map<String, dynamic>) {
    report.error(rel, where,
        'Objekt (Stimme -> Liste) erwartet, ist ${_typeOf(value)}');
    return;
  }
  final requiredVoices = _mandatoryVoices(lang, category);
  for (final voice in requiredVoices) {
    if (!value.containsKey(voice)) {
      report.error(rel, '$where.$voice', 'Pflichtstimme fehlt');
    }
  }
  for (final entry in value.entries) {
    final list = entry.value;
    report.check();
    if (list is! List) {
      report.error(rel, '$where.${entry.key}',
          'Liste erwartet, ist ${_typeOf(list)}');
      continue;
    }
    if (list.length != exampleCount) {
      report.error(rel, '$where.${entry.key}',
          '${exampleCount} Eintraege erwartet, gefunden ${list.length}');
    }
    final mandatory = requiredVoices.contains(entry.key);
    for (var i = 0; i < list.length; i++) {
      _checkAudioRef(report, repoPath, rel, '$where.${entry.key}[$i]', list[i],
          lang: lang, mandatory: mandatory);
    }
  }
}

void _validateDialogues(String repoPath, String lang, Report report,
    Map<String, Map<String, Set<String>>> ids,
    Map<String, Map<String, List<String>>> orders,
    Map<String, Map<String, String>> groupSigs) {
  final relDir = 'packs_$lang/language_dict/${lang}_dialogues';
  final dir = Directory('$repoPath/language_dict/${lang}_dialogues');
  report.check();
  if (!dir.existsSync()) {
    report.warning(relDir, '', 'Kategorie-Ordner fehlt');
    return;
  }
  final prefix = '${lang}_dialogues_';
  final files = dir.listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = _baseName(file.path);
    final rel = '$relDir/$name';
    if (!name.endsWith('.json')) {
      report.error(rel, '', 'unerwartete Datei (JSON erwartet)');
      continue;
    }
    final stem = name.substring(0, name.length - 5);
    if (!stem.startsWith(prefix)) {
      report.error(rel, '', 'Dateiname muss mit "$prefix" beginnen');
      continue;
    }
    final level = stem.substring(prefix.length);
    if (!levelTokens.contains(level)) {
      report.error(rel, '', 'ungueltiges CEFR-Level "$level"');
      continue;
    }
    final doc = _readJson(report, rel, file);
    if (doc is! Map<String, dynamic>) {
      if (doc != null) report.error(rel, '', 'JSON-Objekt erwartet');
      continue;
    }
    _validateMeta(report, rel, doc, lang, 'dialogues', level);

    final entries = doc['entries'];
    if (entries is! List || entries.isEmpty) {
      report.error(rel, 'entries', 'nicht-leere Liste erwartet');
      continue;
    }
    final byLang = ids.putIfAbsent('dialogues/$level',
        () => <String, Set<String>>{});
    final idSet = byLang.putIfAbsent(lang, () => <String>{});
    final order = _collectOrder(orders, 'dialogues/$level', lang);
    final seen = <String, String>{};

    for (var i = 0; i < entries.length; i++) {
      final where = 'entries[$i]';
      final entry = entries[i];
      if (entry is! Map<String, dynamic>) {
        report.error(rel, where, 'Objekt erwartet, ist ${_typeOf(entry)}');
        continue;
      }
      _requireNonEmptyString(report, rel, where, entry, 'id');
      _requireNonEmptyString(report, rel, where, entry, 'group');
      _requireNonEmptyString(report, rel, where, entry, 'title');
      final turns = entry['turns'];
      report.check();
      if (turns is! List || turns.isEmpty) {
        report.error(rel, '$where.turns', 'nicht-leere Liste erwartet');
      } else {
        for (var t = 0; t < turns.length; t++) {
          final turnWhere = '$where.turns[$t]';
          final turn = turns[t];
          if (turn is! Map<String, dynamic>) {
            report.error(rel, turnWhere, 'Objekt erwartet');
            continue;
          }
          _requireNonEmptyString(report, rel, turnWhere, turn, 'speaker');
          _requireNonEmptyString(report, rel, turnWhere, turn, 'text');
          report.check();
          if (!turn.containsKey('audio')) {
            report.error(rel, '$turnWhere.audio', 'Pflichtfeld fehlt');
          } else {
            _checkAudioRef(report, repoPath, rel, '$turnWhere.audio',
                turn['audio'], lang: lang, mandatory: true);
          }
        }
      }
      final id = entry['id'];
      if (_isNonEmptyString(id)) {
        final text = id as String;
        if (seen.containsKey(text)) {
          report.error(rel, '$where.id',
              'doppelte ID "$text" (bereits in ${seen[text]})');
        } else {
          seen[text] = where;
          idSet.add(text);
          order.add(text);
        }
        _collectGroupSignature(
            groupSigs, 'dialogues/$level/$text', lang, entry['group']);
      }
    }
  }
}







void _validateReadingTexts(String repoPath, String lang, Report report,
    Map<String, Map<String, Set<String>>> ids,
    Map<String, Map<String, List<String>>> orders,
    Map<String, Map<String, String>> groupSigs) {
  final relDir = 'packs_$lang/language_dict/${lang}_reading_texts';
  final dir = Directory('$repoPath/language_dict/${lang}_reading_texts');
  report.check();
  if (!dir.existsSync()) {
    report.warning(relDir, '', 'Kategorie-Ordner fehlt');
    return;
  }
  final prefix = '${lang}_reading_texts_';
  final files = dir.listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = _baseName(file.path);
    final rel = '$relDir/$name';
    if (!name.endsWith('.json')) {
      report.error(rel, '', 'unerwartete Datei (JSON erwartet)');
      continue;
    }
    final stem = name.substring(0, name.length - 5);
    if (!stem.startsWith(prefix)) {
      report.error(rel, '', 'Dateiname muss mit "$prefix" beginnen');
      continue;
    }
    final level = stem.substring(prefix.length);
    if (!levelTokens.contains(level)) {
      report.error(rel, '', 'ungueltiges CEFR-Level "$level"');
      continue;
    }
    final doc = _readJson(report, rel, file);
    if (doc is! Map<String, dynamic>) {
      if (doc != null) report.error(rel, '', 'JSON-Objekt erwartet');
      continue;
    }
    report.check();
    if (!_isNonEmptyString(doc['pack'])) {
      report.error(rel, 'pack', 'nicht-leerer String erwartet');
    }
    if (doc['language'] != lang) {
      report.error(rel, 'language',
          'erwartet "$lang", gefunden "${doc['language']}"');
    }
    if (doc['level'] != level.toUpperCase()) {
      report.error(rel, 'level', 'erwartet "${level.toUpperCase()}", '
          'gefunden "${doc['level']}"');
    }
    if (doc['type'] != 'reading_texts') {
      report.error(rel, 'type',
          'erwartet "reading_texts", gefunden "${doc['type']}"');
    }
    if (!_isNonEmptyString(doc['version'])) {
      report.error(rel, 'version', 'nicht-leerer String erwartet');
    }
    final groups = doc['groups'];
    report.check();
    if (groups is! List || groups.isEmpty) {
      report.error(rel, 'groups', 'nicht-leere Liste erwartet');
      continue;
    }
    final byLang = ids.putIfAbsent(
        'reading_texts/$level', () => <String, Set<String>>{});
    final idSet = byLang.putIfAbsent(lang, () => <String>{});
    final order = _collectOrder(orders, 'reading_texts/$level', lang);
    final seen = <String, String>{};

    for (var g = 0; g < groups.length; g++) {
      final groupWhere = 'groups[$g]';
      final group = groups[g];
      if (group is! Map<String, dynamic>) {
        report.error(rel, groupWhere, 'Objekt erwartet');
        continue;
      }
      _requireNonEmptyString(report, rel, groupWhere, group, 'id');
      _requireNonEmptyString(report, rel, groupWhere, group, 'title');
      report.check();
      if (group['level'] != level.toUpperCase()) {
        report.error(rel, '$groupWhere.level',
            'erwartet "${level.toUpperCase()}", gefunden "${group['level']}"');
      }
      final texts = group['texts'];
      report.check();
      if (texts is! List || texts.isEmpty) {
        report.error(rel, '$groupWhere.texts', 'nicht-leere Liste erwartet');
        continue;
      }
      for (var t = 0; t < texts.length; t++) {
        final textWhere = '$groupWhere.texts[$t]';
        final text = texts[t];
        if (text is! Map<String, dynamic>) {
          report.error(rel, textWhere, 'Objekt erwartet');
          continue;
        }
        _requireNonEmptyString(report, rel, textWhere, text, 'id');
        _requireNonEmptyString(report, rel, textWhere, text, 'text');
        final questions = text['questions'];
        report.check();
        if (questions is! List || questions.isEmpty) {
          report.error(
              rel, '$textWhere.questions', 'nicht-leere Liste erwartet');
        } else {
          for (var q = 0; q < questions.length; q++) {
            final qWhere = '$textWhere.questions[$q]';
            final question = questions[q];
            if (question is! Map<String, dynamic>) {
              report.error(rel, qWhere, 'Objekt erwartet');
              continue;
            }
            _requireNonEmptyString(report, rel, qWhere, question, 'q');
            final options = question['options'];
            report.check();
            if (options is! List || options.length < 2) {
              report.error(
                  rel, '$qWhere.options', 'mindestens 2 Optionen erwartet');
            } else {
              for (var o = 0; o < options.length; o++) {
                if (!_isNonEmptyString(options[o])) {
                  report.error(rel, '$qWhere.options[$o]',
                      'nicht-leerer String erwartet');
                }
              }
            }
            final answer = question['answer'];
            report.check();
            if (answer is! int) {
              report.error(rel, '$qWhere.answer', 'Integer erwartet');
            } else if (options is List &&
                (answer < 0 || answer >= options.length)) {
              report.error(rel, '$qWhere.answer',
                  'Index $answer ausserhalb der Optionen (${options.length})');
            }
          }
        }
        final id = text['id'];
        if (_isNonEmptyString(id)) {
          final asText = id as String;
          if (seen.containsKey(asText)) {
            report.error(rel, '$textWhere.id',
                'doppelte ID "$asText" (bereits in ${seen[asText]})');
          } else {
            seen[asText] = textWhere;
            idSet.add(asText);
            order.add(asText);
          }
          _collectGroupSignature(
              groupSigs, 'reading_texts/$level/$asText', lang, group['id']);
        }
      }
    }
  }
}


/// Prueft die Satzmuster einer Sprache (Ticket #150):
/// `language_dict/<lang>_sentence_patterns/<lang>_sentence_patterns_<level>.json`.
///
/// Wurzel wie bei den Lesetexten: `pack`, `language`, `level`, `type`
/// (`sentence_patterns`), `version` und `groups[]`. Je Gruppe `id`, `title`,
/// `level` und `patterns[]`; je Muster `id`, `pattern` (Schablone mit `{X}`),
/// `example`, `variations` (genau [expectedPatternVariations] Strings, gleiche
/// Positionen ueber alle Sprachen) und optional `note`. Unbekannte Felder im
/// Muster sind ein Fehler (Tippfehler-Schutz, wie Ticket #148).
void _validateSentencePatterns(String repoPath, String lang, Report report,
    Map<String, Map<String, Set<String>>> ids,
    Map<String, Map<String, List<String>>> orders,
    Map<String, Map<String, String>> groupSigs) {
  final relDir = 'packs_$lang/language_dict/${lang}_sentence_patterns';
  final dir = Directory('$repoPath/language_dict/${lang}_sentence_patterns');
  report.check();
  if (!dir.existsSync()) {
    report.warning(relDir, '', 'Kategorie-Ordner fehlt');
    return;
  }
  final prefix = '${lang}_sentence_patterns_';
  final files = dir.listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = _baseName(file.path);
    final rel = '$relDir/$name';
    if (!name.endsWith('.json')) {
      report.error(rel, '', 'unerwartete Datei (JSON erwartet)');
      continue;
    }
    final stem = name.substring(0, name.length - 5);
    if (!stem.startsWith(prefix)) {
      report.error(rel, '', 'Dateiname muss mit "$prefix" beginnen');
      continue;
    }
    final level = stem.substring(prefix.length);
    if (!levelTokens.contains(level)) {
      report.error(rel, '', 'ungueltiges CEFR-Level "$level"');
      continue;
    }
    final doc = _readJson(report, rel, file);
    if (doc is! Map<String, dynamic>) {
      if (doc != null) report.error(rel, '', 'JSON-Objekt erwartet');
      continue;
    }
    report.check();
    if (!_isNonEmptyString(doc['pack'])) {
      report.error(rel, 'pack', 'nicht-leerer String erwartet');
    }
    if (doc['language'] != lang) {
      report.error(rel, 'language',
          'erwartet "$lang", gefunden "${doc['language']}"');
    }
    if (doc['level'] != level.toUpperCase()) {
      report.error(rel, 'level', 'erwartet "${level.toUpperCase()}", '
          'gefunden "${doc['level']}"');
    }
    if (doc['type'] != 'sentence_patterns') {
      report.error(rel, 'type',
          'erwartet "sentence_patterns", gefunden "${doc['type']}"');
    }
    if (!_isNonEmptyString(doc['version'])) {
      report.error(rel, 'version', 'nicht-leerer String erwartet');
    }
    final groups = doc['groups'];
    report.check();
    if (groups is! List || groups.isEmpty) {
      report.error(rel, 'groups', 'nicht-leere Liste erwartet');
      continue;
    }
    final byLang = ids.putIfAbsent('sentence_patterns/$level',
        () => <String, Set<String>>{});
    final idSet = byLang.putIfAbsent(lang, () => <String>{});
    final order = _collectOrder(orders, 'sentence_patterns/$level', lang);
    final seen = <String, String>{};
    for (var g = 0; g < groups.length; g++) {
      final groupWhere = 'groups[$g]';
      final group = groups[g];
      if (group is! Map<String, dynamic>) {
        report.error(rel, groupWhere, 'Objekt erwartet');
        continue;
      }
      _requireNonEmptyString(report, rel, groupWhere, group, 'id');
      _requireNonEmptyString(report, rel, groupWhere, group, 'title');
      report.check();
      if (group['level'] != level.toUpperCase()) {
        report.error(rel, '$groupWhere.level',
            'erwartet "${level.toUpperCase()}", gefunden "${group['level']}"');
      }
      final patterns = group['patterns'];
      report.check();
      if (patterns is! List || patterns.isEmpty) {
        report.error(rel, '$groupWhere.patterns', 'nicht-leere Liste erwartet');
        continue;
      }
      for (var p = 0; p < patterns.length; p++) {
        final patternWhere = '$groupWhere.patterns[$p]';
        final entry = patterns[p];
        if (entry is! Map<String, dynamic>) {
          report.error(rel, patternWhere, 'Objekt erwartet');
          continue;
        }
        for (final field in requiredPatternFields) {
          report.check();
          if (!entry.containsKey(field)) {
            report.error(rel, '$patternWhere.$field', 'Pflichtfeld fehlt');
          }
        }
        _requireNonEmptyString(report, rel, patternWhere, entry, 'id');
        _requireNonEmptyString(report, rel, patternWhere, entry, 'pattern');
        _requireNonEmptyString(report, rel, patternWhere, entry, 'example');
        final variations = entry['variations'];
        report.check();
        if (variations is! List) {
          report.error(rel, '$patternWhere.variations',
              'Liste erwartet, ist ${_typeOf(variations)}');
        } else if (variations.length != expectedPatternVariations) {
          report.error(rel, '$patternWhere.variations',
              '$expectedPatternVariations Eintraege erwartet, '
              'gefunden ${variations.length}');
        } else {
          for (var v = 0; v < variations.length; v++) {
            report.check();
            if (!_isNonEmptyString(variations[v])) {
              report.error(rel, '$patternWhere.variations[$v]',
                  'nicht-leerer String erwartet');
            }
          }
        }
        final note = entry['note'];
        if (note != null) {
          report.check();
          if (!_isNonEmptyString(note)) {
            report.error(
                rel, '$patternWhere.note', 'nicht-leerer String erwartet');
          }
        }
        final allowed = <String>[
          ...requiredPatternFields,
          ...optionalPatternFields,
        ];
        for (final key in entry.keys) {
          report.check();
          if (!allowed.contains(key)) {
            report.error(rel, '$patternWhere.$key',
                'unbekanntes Feld (erlaubt: ${allowed.join(', ')})');
          }
        }
        final id = entry['id'];
        if (_isNonEmptyString(id)) {
          final asId = id as String;
          if (seen.containsKey(asId)) {
            report.error(rel, '$patternWhere.id',
                'doppelte ID "$asId" (bereits in ${seen[asId]})');
          } else {
            seen[asId] = patternWhere;
            idSet.add(asId);
            order.add(asId);
          }
          _collectGroupSignature(
              groupSigs, 'sentence_patterns/$level/$asId', lang, group['id']);
        }
      }
    }
  }
}

void _validateVerbs(String repoPath, String lang, Report report,
    Map<String, Map<String, Set<String>>> ids,
    Map<String, Map<String, String>> tagSigs,
    Map<String, Map<String, List<String>>> orders) {
  final relDir = 'packs_$lang/language_dict/${lang}_verbs';
  final dir = Directory('$repoPath/language_dict/${lang}_verbs');
  report.check();
  if (!dir.existsSync()) {
    report.warning(relDir, '', 'Kategorie-Ordner fehlt');
    return;
  }
  final levelPrefix = '${lang}_verbs_';
  final levelDirs = dir.listSync().whereType<Directory>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final levelDir in levelDirs) {
    final levelName = _baseName(levelDir.path);
    if (!levelName.startsWith(levelPrefix)) {
      report.error('$relDir/$levelName', '',
          'Level-Ordner muss mit "$levelPrefix" beginnen');
      continue;
    }
    final level = levelName.substring(levelPrefix.length);
    if (!levelTokens.contains(level)) {
      report.error('$relDir/$levelName', '',
          'ungueltiges CEFR-Level "$level"');
      continue;
    }
    final filePrefix = '${lang}_';
    final files = levelDir.listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final name = _baseName(file.path);
      final rel = '$relDir/$levelName/$name';
      if (!name.endsWith('.json')) {
        report.error(rel, '', 'unerwartete Datei (JSON erwartet)');
        continue;
      }
      final stem = name.substring(0, name.length - 5);
      if (!stem.startsWith(filePrefix) || stem.length == filePrefix.length) {
        report.error(rel, '', 'Dateiname muss mit "$filePrefix" beginnen');
        continue;
      }
      final doc = _readJson(report, rel, file);
      if (doc is! Map<String, dynamic>) {
        if (doc != null) report.error(rel, '', 'JSON-Objekt erwartet');
        continue;
      }
      report.check();
      if (!_isNonEmptyString(doc[infinitiveKey])) {
        report.error(
            rel, infinitiveKey, 'nicht-leerer String (Infinitiv) erwartet');
      }
      report.check();
      if (!doc.containsKey('ipa')) {
        report.error(rel, 'ipa', 'Pflichtfeld fehlt (Lautschrift, Ticket #149)');
      } else if (!_isNonEmptyString(doc['ipa'])) {
        report.error(rel, 'ipa',
            'nicht-leerer String erwartet (Lautschrift, Ticket #149)');
      }
      report.check();
      if (!doc.containsKey('tags')) {
        report.error(rel, 'tags', 'Pflichtfeld fehlt (Tags, Ticket #153)');
      }
      _validateVerbMorphology(report, rel, doc, lang);
      for (final tense in tenseNames) {
        report.check();
        if (!doc.containsKey(tense)) {
          report.error(rel, tense, 'Zeitform fehlt');
        }
      }
      for (final key in doc.keys) {
        report.check();
        if (key != infinitiveKey &&
            !tenseNames.contains(key) &&
            !requiredVerbFields.contains(key) &&
            !optionalVerbFields.contains(key)) {
          report.error(rel, key,
              'unerwarteter Schluessel (erwartet: $infinitiveKey, '
              '${requiredVerbFields.join(', ')}, '
              '${tenseNames.join(', ')}, '
              '${optionalVerbFields.join(', ')})');
        }
      }
      if (doc.containsKey('tags')) {
        _validateTags(report, rel, 'tags', doc['tags']);
      }
      final infinitive = doc[infinitiveKey];
      _validateTextListFields(report, rel, '', doc,
          _isNonEmptyString(infinitive) ? infinitive as String : '',
          optionalVerbFields);
      for (final tense in tenseNames) {
        final value = doc[tense];
        if (value == null) continue;
        if (value is! Map<String, dynamic>) {
          report.error(rel, tense, 'Objekt erwartet, ist ${_typeOf(value)}');
          continue;
        }
        _validatePersonList(
            report, rel, '$tense.translations', value['translations']);
        _validateVerbExamples(report, rel, tense, value['examples']);
        _validateVerbAudio(report, repoPath, rel, tense, value['audio'], lang);
        _validateExamplesAudio(
            report, repoPath, rel, '$tense.examples_audio',
            value['examples_audio'], lang, 'verbs',
            exampleCount: expectedPersons);
      }
      final id = stem.substring(filePrefix.length);
      final byLang =
          ids.putIfAbsent('verbs/$level', () => <String, Set<String>>{});
      byLang.putIfAbsent(lang, () => <String>{}).add(id);
      _collectOrder(orders, 'verbs/$level', lang).add(id);
      _collectTagSignature(tagSigs, 'verbs/$level/$id', lang, doc['tags']);
    }
  }
}


void _validatePersonList(
    Report report, String rel, String where, Object? value) {
  report.check();
  if (value is! List) {
    report.error(rel, where, 'Liste erwartet, ist ${_typeOf(value)}');
    return;
  }
  if (value.length != expectedPersons) {
    report.error(rel, where,
        '$expectedPersons Eintraege erwartet, gefunden ${value.length}');
  }
  for (var i = 0; i < value.length; i++) {
    if (!_isNonEmptyString(value[i])) {
      report.error(rel, '$where[$i]', 'nicht-leerer String erwartet');
    }
  }
}

void _validateVerbExamples(
    Report report, String rel, String tenseWhere, Object? value) {
  report.check();
  final where = '$tenseWhere.examples';
  if (value is! List) {
    report.error(rel, where, 'Liste erwartet, ist ${_typeOf(value)}');
    return;
  }
  if (value.length != expectedPersons) {
    report.error(rel, where,
        '$expectedPersons Eintraege erwartet, gefunden ${value.length}');
  }
  for (var i = 0; i < value.length; i++) {
    final row = value[i];
    report.check();
    if (row is! List) {
      report.error(rel, '$where[$i]', 'Liste erwartet, ist ${_typeOf(row)}');
      continue;
    }
    if (row.length != expectedExampleSubItems) {
      report.error(rel, '$where[$i]',
          '$expectedExampleSubItems Eintraege erwartet, gefunden ${row.length}');
    }
    for (var j = 0; j < row.length; j++) {
      report.check();
      if (row[j] is! String) {
        report.error(rel, '$where[$i][$j]',
            'String erwartet, ist ${_typeOf(row[j])}');
      }
    }
    if (row.isNotEmpty && !_isNonEmptyString(row[0])) {
      report.error(rel, '$where[$i][0]', 'Beispielsatz fehlt');
    }
  }
}

void _validateVerbAudio(Report report, String repoPath, String rel,
    String tenseWhere, Object? value, String lang) {
  report.check();
  final where = '$tenseWhere.audio';
  if (value is! List) {
    report.error(rel, where, 'Liste erwartet, ist ${_typeOf(value)}');
    return;
  }
  final requiredVoices = _mandatoryVoices(lang, 'verbs');
  if (value.length != defaultVoices.length) {
    report.error(rel, where,
        '${defaultVoices.length} Stimmen erwartet, gefunden ${value.length}');
  }
  for (var voiceIndex = 0; voiceIndex < value.length; voiceIndex++) {
    final voice = voiceIndex < defaultVoices.length
        ? defaultVoices[voiceIndex]
        : 'voice$voiceIndex';
    final list = value[voiceIndex];
    final listWhere = '$where[$voiceIndex]';
    report.check();
    if (list is! List) {
      report.error(rel, listWhere, 'Liste erwartet, ist ${_typeOf(list)}');
      continue;
    }
    if (list.length != expectedPersons) {
      report.error(rel, listWhere,
          '$expectedPersons Eintraege erwartet, gefunden ${list.length}');
    }
    final mandatory = requiredVoices.contains(voice);
    for (var i = 0; i < list.length; i++) {
      _checkAudioRef(report, repoPath, rel, '$listWhere[$i]', list[i],
          lang: lang, mandatory: mandatory);
    }
  }
}


void _validateManifest(String repoPath, String lang, Report report) {
  final rel = 'packs_$lang/manifest/manifest.json';
  final file = File('$repoPath/manifest/manifest.json');
  report.check();
  if (!file.existsSync()) {
    report.error(rel, '', 'Manifest fehlt');
    return;
  }
  final doc = _readJson(report, rel, file);
  if (doc is! Map<String, dynamic>) {
    if (doc != null) report.error(rel, '', 'JSON-Objekt erwartet');
    return;
  }
  report.check();
  if (doc['schema_version'] != 2) {
    report.error(rel, 'schema_version',
        'erwartet 2, gefunden ${doc['schema_version']}');
  }
  final version = doc['version'];
  if (!_isNonEmptyString(version)) {
    report.error(rel, 'version', 'nicht-leerer String erwartet');
  }
  final packs = doc['packs'];
  if (packs is! List || packs.isEmpty) {
    report.error(rel, 'packs', 'nicht-leere Liste erwartet');
    return;
  }
  final shaPattern = RegExp(r'^[0-9a-f]{64}$');
  final semverPattern = RegExp(r'^\d+\.\d+\.\d+$');
  const allowedContents = {'language_dict', 'audio', 'grammar'};
  final seen = <String, int>{};

  for (var i = 0; i < packs.length; i++) {
    final where = 'packs[$i]';
    final pack = packs[i];
    if (pack is! Map<String, dynamic>) {
      report.error(rel, where, 'Objekt erwartet');
      continue;
    }
    final id = pack['id'];
    report.check();
    if (!_isNonEmptyString(id)) {
      report.error(rel, '$where.id', 'nicht-leerer String erwartet');
      continue;
    }
    final parts = (id as String).split('_');
    // Ticket #168: Text-Pack `<lang>_<level>` und Audio-Pack
    // `<lang>_<level>_audio`.
    final isAudioPack = parts.length == 3 && parts[2] == 'audio';
    if ((parts.length != 2 && !isAudioPack) || parts[0] != lang ||
        !levelTokens.contains(parts[1])) {
      report.error(rel, '$where.id',
          'Pack-ID "$id" muss "<lang>_<level>" oder "<lang>_<level>_audio" sein');
      continue;
    }
    final level = parts[1];
    if (seen.containsKey(id)) {
      report.error(rel, '$where.id', 'doppelte Pack-ID "$id"');
    }
    seen[id] = i;
    if (pack['lang'] != lang) {
      report.error(rel, '$where.lang', 'erwartet "$lang"');
    }
    if (pack['level'] != level) {
      report.error(rel, '$where.level', 'erwartet "$level"');
    }
    if (pack['version'] != version) {
      report.error(rel, '$where.version', 'erwartet "$version"');
    }
    final expectedSuffix = isAudioPack
        ? '/$level-v$version/pack_${lang}_$level-audio.zip'
        : '/$level-v$version/pack_${lang}_$level.zip';
    final url = pack['url'];
    report.check();
    if (!_isNonEmptyString(url) ||
        !(url as String).endsWith(expectedSuffix)) {
      report.error(rel, '$where.url', 'URL muss auf "$expectedSuffix" enden');
    }
    final sha = pack['sha256'];
    report.check();
    if (!_isNonEmptyString(sha) || !shaPattern.hasMatch(sha as String)) {
      report.error(rel, '$where.sha256', '64 Hex-Zeichen erwartet');
    }
    final size = pack['size_bytes'];
    report.check();
    if (size is! int || size <= 0) {
      report.error(rel, '$where.size_bytes', 'positive Ganzzahl erwartet');
    }
    final minApp = pack['min_app_version'];
    report.check();
    if (!_isNonEmptyString(minApp) ||
        !semverPattern.hasMatch(minApp as String)) {
      report.error(rel, '$where.min_app_version', 'Version x.y.z erwartet');
    } else if (isAudioPack && _semVerLessThan(minApp, '1.48.0')) {
      // Ticket #168: Das Audio-Pack kennen nur App-Versionen ab 1.48.0.
      report.error(rel, '$where.min_app_version',
          'Audio-Pack braucht mindestens 1.48.0');
    }
    final contents = pack['contents'];
    report.check();
    if (contents is! List || contents.isEmpty) {
      report.error(rel, '$where.contents', 'nicht-leere Liste erwartet');
    } else {
      for (final content in contents) {
        if (!allowedContents.contains(content)) {
          report.error(
              rel, '$where.contents', 'unbekannter Eintrag "$content"');
        }
      }
      // Ticket #168: Audio-Pack = nur Audio; Text-Pack braucht Woerterbuecher.
      final set = contents.whereType<String>().toSet();
      if (isAudioPack) {
        if (set.length != 1 || !set.contains('audio')) {
          report.error(rel, '$where.contents',
              'Audio-Pack: genau ["audio"] erwartet');
        }
      } else if (!set.contains('language_dict')) {
        report.error(
            rel, '$where.contents', 'Text-Pack braucht "language_dict"');
      }
    }
  }

  // Ticket #168: Sobald Audio-Packs ausgeliefert werden, darf kein Text-Pack
  // mehr Audio enthalten (sonst waere eine Sprache halb migriert) und jedes
  // Audio-Pack braucht sein Text-Pack.
  final audioIds = <String>[];
  for (final pack in packs) {
    if (pack is! Map<String, dynamic>) continue;
    final id = pack['id'];
    if (_isNonEmptyString(id) && (id as String).endsWith('_audio')) {
      audioIds.add(id);
    }
  }
  if (audioIds.isEmpty) return; // kombinierte Pakete (Stand 1.10.0)
  for (final audioId in audioIds) {
    final base = audioId.substring(0, audioId.length - '_audio'.length);
    report.check();
    if (!seen.containsKey(base)) {
      report.error(rel, audioId, 'Audio-Pack ohne Text-Pack "$base"');
    }
  }
  for (final pack in packs) {
    if (pack is! Map<String, dynamic>) continue;
    final id = pack['id'];
    if (!_isNonEmptyString(id) || (id as String).endsWith('_audio')) continue;
    final contents = pack['contents'];
    report.check();
    if (contents is List && contents.contains('audio')) {
      report.error(
          rel, '$id.contents',
          'Text-Pack darf kein "audio" enthalten, sobald Audio-Packs '
          'existieren');
    }
  }
}

/// true, wenn [a] kleiner als [b] ist (Format `x.y.z`, numerisch verglichen).
bool _semVerLessThan(String a, String b) {
  final pa = a.split('.').map(int.parse).toList();
  final pb = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i] < pb[i];
  }
  return false;
}

void _checkCrossLanguage(List<String> langs,
    Map<String, Map<String, Set<String>>> ids, Report report) {
  final keys = ids.keys.toList()..sort();
  for (final key in keys) {
    final byLang = ids[key]!;
    final union = <String>{};
    for (final set in byLang.values) {
      union.addAll(set);
    }
    for (final lang in langs) {
      final present = byLang[lang] ?? <String>{};
      final missing = union.difference(present).toList()..sort();
      report.check();
      if (missing.isNotEmpty) {
        report.error('packs_$lang', key,
            '${missing.length} ID(s) fehlen gegenueber den anderen Sprachen, '
            'z. B. ${_first(missing)}');
      }
    }
  }
}

/// Liefert die geordnete ID-Liste einer Sprache fuer `<kategorie>/<level>`
/// und legt sie bei Bedarf an (Ticket #155).
List<String> _collectOrder(
    Map<String, Map<String, List<String>>> orders, String key, String lang) {
  return orders
      .putIfAbsent(key, () => <String, List<String>>{})
      .putIfAbsent(lang, () => <String>[]);
}

/// Sammelt die Gruppenzuordnung (`group`) je `<kategorie>/<level>/<id>` und
/// Sprache (Ticket #155); `_checkCrossLanguageGroups` vergleicht sie danach.
/// Leerer String, wenn `group` fehlt oder kein String ist (Fehler meldet die
/// Pflichtfeld-Pruefung).
void _collectGroupSignature(Map<String, Map<String, String>> groupSigs,
    String key, String lang, Object? group) {
  groupSigs.putIfAbsent(key, () => <String, String>{})[lang] =
      group is String ? group : '';
}

/// Haeufigste Signatur ueber die geprueften Sprachen; bei Gleichstand gewinnt
/// die erste Sprache in [langs] (dieselbe Regel wie bei den Tags, Ticket #153).
String? _majorityValue(List<String> langs, Map<String, String> byLang) {
  final counts = <String, int>{};
  for (final lang in langs) {
    final sig = byLang[lang];
    if (sig == null) continue;
    counts[sig] = (counts[sig] ?? 0) + 1;
  }
  var expected = '';
  var best = -1;
  for (final lang in langs) {
    final sig = byLang[lang];
    if (sig == null) continue;
    final count = counts[sig] ?? 0;
    if (count > best) {
      best = count;
      expected = sig;
    }
  }
  return best < 0 ? null : expected;
}

/// Trennzeichen fuer die Reihenfolge-Signatur (kommt in IDs nicht vor).
const String _orderSeparator = '\u0000';

/// Prueft, dass die Eintraege je `<kategorie>/<level>` in allen Sprachen in
/// derselben Reihenfolge stehen (Ticket #155). Massgeblich ist die Mehrheit
/// der Sprachen; abweichende Sprachen werden als Fehler gemeldet.
void _checkCrossLanguageOrder(List<String> langs,
    Map<String, Map<String, List<String>>> orders, Report report) {
  final keys = orders.keys.toList()..sort();
  for (final key in keys) {
    final byLang = orders[key]!;
    final sigs = <String, String>{};
    for (final lang in langs) {
      final order = byLang[lang];
      if (order == null) continue;
      sigs[lang] = order.join(_orderSeparator);
    }
    final expected = _majorityValue(langs, sigs);
    if (expected == null) continue;
    final expectedIds = expected.split(_orderSeparator);
    for (final lang in langs) {
      final sig = sigs[lang];
      if (sig == null || sig == expected) continue;
      report.check();
      final actualIds = sig.split(_orderSeparator);
      var position = 0;
      while (position < expectedIds.length &&
          position < actualIds.length &&
          expectedIds[position] == actualIds[position]) {
        position++;
      }
      final expectedId =
          position < expectedIds.length ? expectedIds[position] : '(Ende)';
      final actualId =
          position < actualIds.length ? actualIds[position] : '(Ende)';
      report.error('packs_$lang', key,
          'Reihenfolge weicht von den anderen Sprachen ab: Position '
          '${position + 1} erwartet "$expectedId", gefunden "$actualId"');
    }
  }
}

/// Prueft, dass dieselbe ID in allen Sprachen in derselben Gruppe (`group`)
/// liegt (Ticket #155). Massgeblich ist die Mehrheit der Sprachen;
/// abweichende Sprachen werden als Fehler gemeldet.
void _checkCrossLanguageGroups(List<String> langs,
    Map<String, Map<String, String>> groupSigs, Report report) {
  final keys = groupSigs.keys.toList()..sort();
  for (final key in keys) {
    final byLang = groupSigs[key]!;
    final expected = _majorityValue(langs, byLang);
    if (expected == null) continue;
    for (final lang in langs) {
      final sig = byLang[lang];
      if (sig == null || sig == expected) continue;
      report.check();
      report.error('packs_$lang', key,
          'Gruppe weicht von den anderen Sprachen ab: erwartet "$expected", '
          'gefunden "$sig"');
    }
  }
}

/// Signatur der Tags eines Eintrags (Ticket #153): `topic|freq|sublevel`.
/// Leerer String, wenn `tags` fehlt oder kein Objekt ist (Fehler meldet
/// `_validateTags`).
String _tagSignature(Object? tags) {
  if (tags is! Map) return '';
  return '${tags['topic']}|${tags['freq']}|${tags['sublevel']}';
}

/// Sammelt die Tag-Signatur je `<kategorie>/<level>/<id>` und Sprache
/// (Ticket #153); `_checkCrossLanguageTags` vergleicht sie danach.
void _collectTagSignature(Map<String, Map<String, String>> tagSigs,
    String key, String lang, Object? tags) {
  tagSigs.putIfAbsent(key, () => <String, String>{})[lang] = _tagSignature(tags);
}

/// Prueft, dass dieselbe ID in allen Sprachen dieselben Tags traegt
/// (Ticket #153). Massgeblich ist die Signatur der Mehrheit der Sprachen;
/// abweichende Sprachen werden als Fehler gemeldet.
void _checkCrossLanguageTags(List<String> langs,
    Map<String, Map<String, String>> tagSigs, Report report) {
  final keys = tagSigs.keys.toList()..sort();
  for (final key in keys) {
    final byLang = tagSigs[key]!;
    final counts = <String, int>{};
    for (final lang in langs) {
      final sig = byLang[lang];
      if (sig == null) continue;
      counts[sig] = (counts[sig] ?? 0) + 1;
    }
    var expected = '';
    var best = -1;
    for (final lang in langs) {
      final sig = byLang[lang];
      if (sig == null) continue;
      final count = counts[sig] ?? 0;
      if (count > best) {
        best = count;
        expected = sig;
      }
    }
    if (best < 0) continue;
    for (final lang in langs) {
      final sig = byLang[lang];
      if (sig == null || sig == expected) continue;
      report.check();
      report.error('packs_$lang', key,
          'Tags weichen von den anderen Sprachen ab: erwartet "$expected", '
          'gefunden "$sig"');
    }
  }
}

void _checkVoiceCoverage(String repoPath, String lang, Report report) {
  final dir = Directory('$repoPath/language_dict');
  if (!dir.existsSync()) return;
  var male = 0;
  var female = 0;
  final refs = RegExp(r'audio/[^"\\]+\.mp3');
  for (final file in dir.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.json')) continue;
    final text = file.readAsStringSync();
    for (final match in refs.allMatches(text)) {
      final path = match.group(0)!;
      if (path.endsWith('_m.mp3')) {
        male++;
      } else if (path.endsWith('_f.mp3')) {
        female++;
      }
    }
  }
  report.check();
  if (male == 0) {
    report.warning('packs_$lang/language_dict', '',
        'keine maennliche Stimme in den Audio-Referenzen');
  }
  if (female == 0) {
    report.warning('packs_$lang/language_dict', '',
        'keine weibliche Stimme in den Audio-Referenzen');
  }
}

