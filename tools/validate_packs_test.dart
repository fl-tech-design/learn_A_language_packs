// tools/validate_packs_test.dart
//
// Fixture-basierter Selbsttest fuer `tools/validate_packs.dart` (Ticket #130).
// Bewusst ohne package:test - reines Dart, Exit-Code 0 = alle Tests gruen:
//
//   dart run tools/validate_packs_test.dart
//
// Jeder Test baut ein minimales, gueltiges Repo-Geruest im Temp-Ordner,
// mutiert genau eine Stelle und prueft Exit-Code und Fehlertext des
// Validators. Damit ist jeder Pruefbereich (JSON, Konsistenz, Audio,
// Kursstruktur) abgedeckt.

import 'dart:convert';
import 'dart:io';

var _passed = 0;
var _failed = 0;

Future<void> _test(String name, Future<void> Function() body) async {
  try {
    await body();
    _passed++;
    stdout.writeln('ok   $name');
  } catch (e) {
    _failed++;
    stdout.writeln('FAIL $name: $e');
  }
}

void _expectExit(ProcessResult result, int expected) {
  if (result.exitCode != expected) {
    throw StateError('Exit ${result.exitCode} statt $expected. Ausgabe:\n'
        '${result.stdout}\n${result.stderr}');
  }
}

void _expectOut(ProcessResult result, String needle) {
  final combined = '${result.stdout}\n${result.stderr}';
  if (!combined.contains(needle)) {
    throw StateError('Ausgabe enthaelt "$needle" nicht:\n$combined');
  }
}

Future<ProcessResult> _runValidator(Directory root, List<String> args) {
  final effectiveArgs = <String>[
    'run',
    'tools/validate_packs.dart',
    '--repos-root',
    root.path,
    if (!args.contains('--baseline'))
      ...['--baseline', '${root.path}/baseline.json'],
    ...args,
  ];
  return Process.run(Platform.resolvedExecutable, effectiveArgs);
}

Future<Directory> _fixture(List<String> langs) async {
  final root = await Directory.systemTemp.createTemp('validate_packs_fixture_');
  for (final lang in langs) {
    _writeRepo(root, lang);
  }
  return root;
}

void _writeJson(File file, Object data) {
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(data)}\n');
}

void _touch(Directory root, String relPath) {
  final file = File('${root.path}/$relPath');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(<int>[0]);
}

/// Legt ein minimales, vollstaendig gueltiges Sprach-Repo an.
void _writeRepo(Directory root, String lang) {
  final dict = 'packs_$lang/language_dict';
  final refs = <String>[];

  Map<String, dynamic> entry(String id, String category, String word) {
    final base = 'audio/$lang/$category/${category}_${id}';
    refs.addAll([
      '${base}_m.mp3',
      '${base}_f.mp3',
      '${base}_ex1_m.mp3',
      '${base}_ex1_f.mp3',
      '${base}_ex2_m.mp3',
      '${base}_ex2_f.mp3',
    ]);
    return {
      'id': id,
      'group': '$category-group',
      'word': word,
      'examples': ['Beispiel eins', 'Beispiel zwei'],
      'audio': {'male': '${base}_m.mp3', 'female': '${base}_f.mp3'},
      'examples_audio': {
        'male': ['${base}_ex1_m.mp3', '${base}_ex2_m.mp3'],
        'female': ['${base}_ex1_f.mp3', '${base}_ex2_f.mp3'],
      },
    };
  }

  _writeJson(File('${root.path}/$dict/${lang}_nouns/${lang}_nouns_a1.json'), {
    'language': lang,
    'category': 'nouns',
    'level': 'a1',
    'entries': [entry('people_01', 'nouns', 'der Mann')],
  });

  _writeJson(
      File('${root.path}/$dict/${lang}_functions/${lang}_functions_a1.json'), {
    'language': lang,
    'category': 'functions',
    'level': 'a1',
    'entries': [entry('greet_01', 'functions', 'hallo')],
  });

  _writeJson(
      File('${root.path}/$dict/${lang}_adjectives/'
          '${lang}_adjectives_a1.json'),
      {'gross': entry('size_01', 'adjectives', 'gross')});

  final dialogueAudio = 'audio/$lang/dialogues/dialogue_greet_01_turn1_m.mp3';
  refs.add(dialogueAudio);
  _writeJson(
      File('${root.path}/$dict/${lang}_dialogues/${lang}_dialogues_a1.json'), {
    'language': lang,
    'category': 'dialogues',
    'level': 'a1',
    'entries': [
      {
        'id': 'greet_01',
        'group': 'greetings',
        'title': 'Begruessung',
        'turns': [
          {'speaker': 'A', 'text': 'Hallo!', 'audio': dialogueAudio},
        ],
      },
    ],
  });

  _writeJson(
      File('${root.path}/$dict/${lang}_reading_texts/'
          '${lang}_reading_texts_a1.json'),
      {
    'pack': 'lesetexte_${lang}_a1',
    'language': lang,
    'level': 'A1',
    'type': 'reading_texts',
    'version': '1.0',
    'groups': [
      {
        'id': 'alltag',
        'title': 'Alltag',
        'level': 'A1',
        'texts': [
          {
            'id': 'reading_01',
            'text': 'Ein kurzer Text.',
            'questions': [
              {
                'q': 'Worum geht es?',
                'options': ['Alltag', 'Beruf'],
                'answer': 0,
              },
            ],
          },
        ],
      },
    ],
  });

  final tenses = <String, dynamic>{};
  for (final tense in ['past', 'present', 'future']) {
    final audio = <List<String>>[];
    for (final suffix in ['m', 'f']) {
      final row = <String>[];
      for (var person = 0; person < 6; person++) {
        final path = 'audio/$lang/verbs/verb_${tense}_${person}_$suffix.mp3';
        refs.add(path);
        row.add(path);
      }
      audio.add(row);
    }
    final examplesAudio = <String, dynamic>{};
    for (final voice in ['male', 'female']) {
      final suffix = voice == 'male' ? 'm' : 'f';
      final list = <String>[];
      for (var person = 0; person < 6; person++) {
        final path =
            'audio/$lang/verbs/verb_${tense}_ex${person}_$suffix.mp3';
        refs.add(path);
        list.add(path);
      }
      examplesAudio[voice] = list;
    }
    tenses[tense] = {
      'translations': ['ich', 'du', 'er/sie/es', 'wir', 'ihr', 'sie'],
      'examples': [
        for (var person = 0; person < 6; person++) ['Satz $person', '', ''],
      ],
      'audio': audio,
      'examples_audio': examplesAudio,
    };
  }
  _writeJson(
      File('${root.path}/$dict/${lang}_verbs/${lang}_verbs_a1/'
          '${lang}_to_be.json'),
      {'infinitive': 'sein', ...tenses});

  _writeJson(File('${root.path}/packs_$lang/manifest/manifest.json'), {
    'schema_version': 2,
    'version': '1.0.0',
    'packs': [
      {
        'id': '${lang}_a1',
        'lang': lang,
        'level': 'a1',
        'version': '1.0.0',
        'url': 'https://example.invalid/$lang/a1-v1.0.0/'
            'pack_${lang}_a1.zip',
        'size_bytes': 123,
        'sha256': 'a' * 64,
        'min_app_version': '1.28.0',
        'contents': ['language_dict', 'audio'],
      },
    ],
  });

  for (final ref in refs) {
    _touch(root, 'packs_$lang/$ref');
  }
}


Map<String, dynamic> _readJson(File file) =>
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

Future<void> main() async {
  await _test('gueltiges Geruest hat keine Fehler', () async {
    final root = await _fixture(['de']);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 0);
    _expectOut(result, 'OK - keine Fehler gefunden');
  });

  await _test('JSON-Struktur: ungueltiges JSON wird erkannt', () async {
    final root = await _fixture(['de']);
    File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json')
        .writeAsStringSync('{ kaputt');
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'ungueltiges JSON');
  });

  await _test('JSON-Struktur: fehlendes Pflichtfeld wird erkannt', () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    (doc['entries'] as List).first.remove('group');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt');
  });

  await _test('JSON-Struktur: falsche Array-Laenge wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    (((doc['past'] as Map)['examples']) as List)[5] = ['nur ein Eintrag'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, '3 Eintraege erwartet, gefunden 1');
  });

  await _test('Audio: fehlende Pflichtdatei wird erkannt', () async {
    final root = await _fixture(['de']);
    File('${root.path}/packs_de/audio/de/nouns/nouns_people_01_m.mp3')
        .deleteSync();
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Audiodatei fehlt');
  });

  await _test('Audio: optionale Stimme ist Warnung (fr ohne male)', () async {
    final root = await _fixture(['fr']);
    final file = File('${root.path}/packs_fr/language_dict/'
        'fr_adjectives/fr_adjectives_a1.json');
    final doc = _readJson(file);
    final entry = doc['gross'] as Map<String, dynamic>;
    entry['audio'] = {
      'male': 'audio/fr/adjectives/does_not_exist_m.mp3',
      'female': (entry['audio'] as Map)['female'],
    };
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'fr']);
    _expectExit(result, 0);
    _expectOut(result, 'optionale Audiodatei fehlt');
  });

  await _test('Audio: falsche Sprachpfade und Endungen werden erkannt',
      () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    final entry =
        (doc['entries'] as List).first as Map<String, dynamic>;
    entry['audio'] = {
      'male': 'audio/en/nouns/fremd_m.mp3',
      'female': 'audio/de/nouns/falsch.ogg',
    };
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'zeigt nicht auf audio/de/');
    _expectOut(result, 'endet nicht auf .mp3');
  });


  await _test('Konsistenz: doppelte ID wird erkannt', () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    final entries = (doc['entries'] as List).cast<Map>();
    entries.add(Map<String, dynamic>.from(entries.first));
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'doppelte ID');
  });

  await _test('Konsistenz: fehlende ID gegenueber anderer Sprache', () async {
    final root = await _fixture(['de', 'fr']);
    final file =
        File('${root.path}/packs_fr/language_dict/fr_nouns/fr_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map)['id'] = 'people_99';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'fr']);
    _expectExit(result, 1);
    _expectOut(result, 'fehlen gegenueber den anderen Sprachen');
  });

  await _test('Konsistenz: neue ID gegen Baseline wird erkannt', () async {
    final root = await _fixture(['de']);
    final baseline = File('${root.path}/baseline.json');
    final first = await _runValidator(root,
        ['--lang', 'de', '--update-baseline', '--baseline', baseline.path]);
    _expectExit(first, 0);
    if (!baseline.existsSync()) {
      throw StateError('Baseline wurde nicht geschrieben');
    }
    final file = File('${root.path}/packs_de/language_dict/'
        'de_adjectives/de_adjectives_a1.json');
    final doc = _readJson(file);
    (doc['gross'] as Map<String, dynamic>)['id'] = 'size_02';
    _writeJson(file, doc);
    final result =
        await _runValidator(root, ['--lang', 'de', '--baseline', baseline.path]);
    _expectExit(result, 1);
    _expectOut(result, 'neue ID');
    _expectOut(result, 'entfernte ID');
  });

  await _test('Kursstruktur: Legacy-Ordner und falsches Level', () async {
    final root = await _fixture(['de']);
    Directory('${root.path}/packs_de/language_dict/de')
        .createSync(recursive: true);
    Directory('${root.path}/packs_de/language_dict/de_verbs/de_verbs_a1')
        .renameSync('${root.path}/packs_de/language_dict/de_verbs/de_verbs_x1');
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Legacy-Doppelordner');
    _expectOut(result, 'ungueltiges CEFR-Level "x1"');
  });

  await _test('Kursstruktur: Manifest-Duplikat und falsche SHA-256', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/manifest/manifest.json');
    final doc = _readJson(file);
    final packs = (doc['packs'] as List).cast<Map>();
    final copy = Map<String, dynamic>.from(packs.first);
    copy['sha256'] = 'zz';
    packs.add(copy);
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'doppelte Pack-ID');
    _expectOut(result, '64 Hex-Zeichen erwartet');
  });

  stdout.writeln('');
  stdout.writeln('$_passed bestanden, $_failed fehlgeschlagen');
  exit(_failed == 0 ? 0 : 1);
}

