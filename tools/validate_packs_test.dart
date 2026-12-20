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

  Map<String, dynamic> entry(String id, String category, String word,
      {Map<String, dynamic> extra = const {}}) {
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
      'ipa': 'ˈman',
      'tags': {'topic': 'people', 'freq': 'high', 'sublevel': 'a1_1'},
      'examples': ['Beispiel eins', 'Beispiel zwei'],
      'audio': {'male': '${base}_m.mp3', 'female': '${base}_f.mp3'},
      'examples_audio': {
        'male': ['${base}_ex1_m.mp3', '${base}_ex2_m.mp3'],
        'female': ['${base}_ex1_f.mp3', '${base}_ex2_f.mp3'],
      },
      ...extra,
    };
  }

  _writeJson(File('${root.path}/$dict/${lang}_nouns/${lang}_nouns_a1.json'), {
    'language': lang,
    'category': 'nouns',
    'level': 'a1',
    'entries': [
      entry('people_01', 'nouns', 'der Mann', extra: {
        if (lang != 'en') 'gender': 'm',
        'plural': 'die Maenner',
        'plural_type': 'regular',
      }),
    ],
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

  _writeJson(
      File('${root.path}/$dict/${lang}_sentence_patterns/'
          '${lang}_sentence_patterns_a1.json'),
      {
    'pack': 'satzmuster_${lang}_a1',
    'language': lang,
    'level': 'A1',
    'type': 'sentence_patterns',
    'version': '1.0',
    'groups': [
      {
        'id': 'wunsch_besitz',
        'title': 'Wuensche & Besitz',
        'level': 'A1',
        'patterns': [
          {
            'id': 'want_01',
            'pattern': 'Ich moechte {X}.',
            'example': 'Ich moechte einen Kaffee.',
            'variations': [
              'Ich moechte ein Wasser.',
              'Ich moechte einen Tee.',
              'Ich moechte ein Sandwich.',
            ],
            'note': 'Akkusativ: maskulin einen, neutrum ein.',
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
      {
        'infinitive': 'sein',
        'ipa': 'zaɪ̯n',
        'tags': {'topic': 'grammar', 'freq': 'high', 'sublevel': 'a1_1'},
        'conjugation_type': 'irregular',
        if (lang == 'de') 'separation': 'none',
        ...tenses,
      });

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


/// Haengt einen zusaetzlichen Nomen-Eintrag samt Audio-Platzhaltern an die
/// Nomen-Datei einer Sprache an (Fixture fuer die Reihenfolge-/Gruppen-Tests,
/// Ticket #155).
void _appendNoun(Directory root, String lang, String id, {String? group}) {
  final file = File('${root.path}/packs_$lang/language_dict/'
      '${lang}_nouns/${lang}_nouns_a1.json');
  final doc = _readJson(file);
  final category = 'nouns';
  final base = 'audio/$lang/$category/${category}_$id';
  final refs = <String>[
    '${base}_m.mp3',
    '${base}_f.mp3',
    '${base}_ex1_m.mp3',
    '${base}_ex1_f.mp3',
    '${base}_ex2_m.mp3',
    '${base}_ex2_f.mp3',
  ];
  (doc['entries'] as List).add({
    'id': id,
    'group': group ?? '$category-group',
    'word': 'Wort $id',
    'ipa': 'ˈman',
    'tags': {'topic': 'people', 'freq': 'high', 'sublevel': 'a1_1'},
    'examples': ['Beispiel eins', 'Beispiel zwei'],
    'audio': {'male': '${base}_m.mp3', 'female': '${base}_f.mp3'},
    'examples_audio': {
      'male': ['${base}_ex1_m.mp3', '${base}_ex2_m.mp3'],
      'female': ['${base}_ex1_f.mp3', '${base}_ex2_f.mp3'],
    },
    if (lang != 'en') 'gender': 'm',
    'plural': 'die Woerter',
    'plural_type': 'regular',
  });
  _writeJson(file, doc);
  for (final ref in refs) {
    _touch(root, 'packs_$lang/$ref');
  }
}

Map<String, dynamic> _readJson(File file) =>
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

/// Wandelt das Fixture-Manifest einer Sprache in ein getrenntes Text-/Audio-
/// Pack um (Fixture fuer Ticket #168): Text-Pack ohne Audio, dazu ein
/// Audio-Pack mit eigener ID und `min_app_version` 1.48.0.
void _splitManifest(Directory root, String lang) {
  final file = File('${root.path}/packs_$lang/manifest/manifest.json');
  final doc = _readJson(file);
  final text =
      Map<String, dynamic>.from((doc['packs'] as List).first as Map);
  text['min_app_version'] = '1.48.0';
  text['contents'] = ['language_dict'];
  doc['packs'] = [
    text,
    {
      'id': '${lang}_a1_audio',
      'lang': lang,
      'level': 'a1',
      'version': '1.0.0',
      'url': 'https://example.invalid/$lang/a1-v1.0.0/pack_${lang}_a1-audio.zip',
      'size_bytes': 456,
      'sha256': 'b' * 64,
      'min_app_version': '1.48.0',
      'contents': ['audio'],
    },
  ];
  _writeJson(file, doc);
}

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

  await _test('Audio: Pflichtstimme male fehlt (fr hat seit #140 beide Stimmen)',
      () async {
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
    _expectExit(result, 1);
    _expectOut(result, 'Audiodatei fehlt');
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

  await _test('Ticket #148: ipa, ipa_plural und tags sind gueltig', () async {
    final root = await _fixture(['de']);

    final nounsFile = File(
        '${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final nounsDoc = _readJson(nounsFile);
    final noun = (nounsDoc['entries'] as List).first as Map<String, dynamic>;
    noun['ipa'] = 'ˈman';
    noun['ipa_plural'] = 'ˈmɛnɐ';
    noun['tags'] = {'topic': 'people', 'freq': 'high', 'sublevel': 'a1_1'};
    _writeJson(nounsFile, nounsDoc);

    final functionsFile = File('${root.path}/packs_de/language_dict/'
        'de_functions/de_functions_a1.json');
    final functionsDoc = _readJson(functionsFile);
    final function =
        (functionsDoc['entries'] as List).first as Map<String, dynamic>;
    function['ipa'] = 'haˈloː';
    function['tags'] = {'topic': 'grammar', 'freq': 'high', 'sublevel': 'a1_1'};
    _writeJson(functionsFile, functionsDoc);

    final adjectivesFile = File('${root.path}/packs_de/language_dict/'
        'de_adjectives/de_adjectives_a1.json');
    final adjectivesDoc = _readJson(adjectivesFile);
    (adjectivesDoc['gross'] as Map<String, dynamic>)['ipa'] = 'ɡʁoːs';
    _writeJson(adjectivesFile, adjectivesDoc);

    final verbFile = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final verbDoc = _readJson(verbFile);
    verbDoc['ipa'] = 'zaɪn';
    verbDoc['tags'] = {'topic': 'grammar', 'freq': 'high', 'sublevel': 'a1_1'};
    _writeJson(verbFile, verbDoc);

    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 0);
  });

  await _test('Ticket #148: unbekannter topic-Wert wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File(
        '${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['tags'] = {
      'topic': 'wohnen',
      'freq': 'high',
      'sublevel': 'a1_1',
    };
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekannter Wert "wohnen"');
  });

  await _test('Ticket #148: unvollstaendiges tags wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File(
        '${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['tags'] = {
      'topic': 'people',
      'freq': 'high',
    };
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt (tags braucht topic, freq, sublevel)');
  });

  await _test('Ticket #148: unbekannter Tag-Schluessel wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File(
        '${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['tags'] = {
      'topic': 'people',
      'freq': 'high',
      'sublevel': 'a1_1',
      'difficulty': 'easy',
    };
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekannter Tag-Schluessel');
  });

  await _test('Ticket #148: unbekanntes Feld im Eintrag wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File(
        '${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['ipa_plural'] =
        'ˈmɛnɐ';
    ((doc['entries'] as List).first as Map<String, dynamic>)['tags'] = {
      'topic': 'people',
      'freq': 'high',
      'sublevel': 'a1_1',
    };
    // Tippfehler: `tag` statt `tags` (frueher stillschweigend ignoriert).
    ((doc['entries'] as List).first as Map<String, dynamic>)['tag'] = {
      'topic': 'people',
    };
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekanntes Feld');
  });

  await _test('Ticket #149: fehlendes ipa im Eintrag wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File(
        '${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>).remove('ipa');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt');
  });

  await _test('Ticket #149: fehlendes ipa bei Verben wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc.remove('ipa');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt (Lautschrift, Ticket #149)');
  });

  await _test('Ticket #148: ipa muss ein nicht-leerer String sein', () async {
    final root = await _fixture(['de']);
    final file = File(
        '${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['ipa'] = '';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'nicht-leerer String erwartet');
  });

  await _test('Ticket #148: unbekannter Wurzel-Schluessel bei Verben',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc['ipa_plural'] = 'zaɪn';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unerwarteter Schluessel');
  });

  await _test('Ticket #150: fehlendes Pflichtfeld im Satzmuster', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_sentence_patterns/de_sentence_patterns_a1.json');
    final doc = _readJson(file);
    final group = (doc['groups'] as List).first as Map<String, dynamic>;
    ((group['patterns'] as List).first as Map<String, dynamic>)
        .remove('pattern');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt');
  });

  await _test('Ticket #150: falsche Anzahl Variationen wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_sentence_patterns/de_sentence_patterns_a1.json');
    final doc = _readJson(file);
    final group = (doc['groups'] as List).first as Map<String, dynamic>;
    final pattern =
        (group['patterns'] as List).first as Map<String, dynamic>;
    pattern['variations'] = ['nur eine Variation'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, '3 Eintraege erwartet');
  });

  await _test('Ticket #150: unbekanntes Feld im Satzmuster wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_sentence_patterns/de_sentence_patterns_a1.json');
    final doc = _readJson(file);
    final group = (doc['groups'] as List).first as Map<String, dynamic>;
    final pattern =
        (group['patterns'] as List).first as Map<String, dynamic>;
    pattern['audio'] = 'audio/de/patterns/want_01.mp3';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekanntes Feld');
  });

  await _test('Ticket #150: doppelte ID im Satzmuster wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_sentence_patterns/de_sentence_patterns_a1.json');
    final doc = _readJson(file);
    final group = (doc['groups'] as List).first as Map<String, dynamic>;
    final patterns = group['patterns'] as List;
    patterns.add(Map<String, dynamic>.from(
        patterns.first as Map<String, dynamic>));
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'doppelte ID');
  });

  await _test('Ticket #150: fehlende Satzmuster-Datei einer Sprache', () async {
    final root = await _fixture(['de', 'en']);
    File('${root.path}/packs_en/language_dict/'
            'en_sentence_patterns/en_sentence_patterns_a1.json')
        .deleteSync();
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'en']);
    _expectExit(result, 1);
    _expectOut(result, 'fehlen gegenueber den anderen Sprachen');
  });

  await _test('Ticket #151: gender, plural_type und conjugation_type gueltig',
      () async {
    final root = await _fixture(['de', 'en']);
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'en']);
    _expectExit(result, 0);
    _expectOut(result, 'OK - keine Fehler gefunden');
  });

  await _test('Ticket #151: fehlendes gender bei Nomen wird erkannt', () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>).remove('gender');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt (Genus, Ticket #151)');
  });

  await _test('Ticket #151: gender in en ist nicht erlaubt', () async {
    final root = await _fixture(['en']);
    final file =
        File('${root.path}/packs_en/language_dict/en_nouns/en_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['gender'] = 'm';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'en']);
    _expectExit(result, 1);
    _expectOut(result, 'Feld nicht erlaubt');
  });

  await _test('Ticket #151: unbekannter gender-Wert wird erkannt', () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['gender'] = 'x';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'gender');
    _expectOut(result, 'unbekannter Wert "x"');
  });

  await _test('Ticket #151: plural_type none ohne plural wird akzeptiert',
      () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    final entry = (doc['entries'] as List).first as Map<String, dynamic>;
    entry['plural'] = null;
    entry['plural_type'] = 'none';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 0);
  });

  await _test('Ticket #151: plural_type none mit plural wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['plural_type'] =
        'none';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'none, aber plural ist gesetzt');
  });

  await _test('Ticket #151: plural da, plural_type none wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    final entry = (doc['entries'] as List).first as Map<String, dynamic>;
    entry['plural'] = null;
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'erwartet none');
  });

  await _test('Ticket #151: fehlendes conjugation_type wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc.remove('conjugation_type');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt (Konjugationstyp, Ticket #151)');
  });

  await _test('Ticket #151: fehlendes separation bei de wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc.remove('separation');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt (trennbar/untrennbar, Ticket #151)');
  });

  await _test('Ticket #151: separation in en ist nicht erlaubt', () async {
    final root = await _fixture(['en']);
    final file = File('${root.path}/packs_en/language_dict/en_verbs/'
        'en_verbs_a1/en_to_be.json');
    final doc = _readJson(file);
    doc['separation'] = 'none';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'en']);
    _expectExit(result, 1);
    _expectOut(result, 'nur fuer de zulaessig');
  });

  await _test('Ticket #151: unbekannter separation-Wert wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc['separation'] = 'trennbar';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekannter Wert "trennbar"');
  });

  await _test(
      'Ticket #152: collocations, word_family, synonyms, antonyms gueltig',
      () async {
    final root = await _fixture(['de']);
    final nounFile =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final nounDoc = _readJson(nounFile);
    ((nounDoc['entries'] as List).first as Map<String, dynamic>)
        ['collocations'] = ['ein junger Mann', 'der Mann im Haus'];
    _writeJson(nounFile, nounDoc);
    final adjFile = File('${root.path}/packs_de/language_dict/'
        'de_adjectives/de_adjectives_a1.json');
    final adjDoc = _readJson(adjFile);
    (adjDoc['gross'] as Map<String, dynamic>)['synonyms'] = ['riesig'];
    _writeJson(adjFile, adjDoc);
    final verbFile = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final verbDoc = _readJson(verbFile);
    verbDoc['collocations'] = ['muede sein', 'zu Hause sein'];
    verbDoc['word_family'] = ['das Sein', 'das Wesen'];
    verbDoc['synonyms'] = ['existieren'];
    verbDoc['antonyms'] = ['fehlen'];
    _writeJson(verbFile, verbDoc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 0);
    _expectOut(result, 'OK - keine Fehler gefunden');
  });

  await _test('Ticket #152: falsche Anzahl Kollokationen wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['collocations'] =
        ['nur eine Kollokation'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, '2 Eintraege erwartet, gefunden 1');
  });

  await _test('Ticket #152: zu viele Wortfamilien-Eintraege werden erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc['word_family'] = ['das Sein', 'das Wesen', 'seiend', 'gewesen'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, '2-3 Eintraege erwartet, gefunden 4');
  });

  await _test('Ticket #152: doppelter Listeneintrag wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc['synonyms'] = ['existieren', 'existieren'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'doppelter Eintrag "existieren"');
  });

  await _test('Ticket #152: Liste mit leerem String wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_adjectives/de_adjectives_a1.json');
    final doc = _readJson(file);
    (doc['gross'] as Map<String, dynamic>)['synonyms'] = ['  '];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'nicht-leerer String erwartet');
  });

  await _test('Ticket #152: Einzelstring statt Liste wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc['antonyms'] = 'fehlen';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Liste erwartet, ist string');
  });

  await _test('Ticket #152: Lemma in der eigenen Liste wird erkannt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_adjectives/de_adjectives_a1.json');
    final doc = _readJson(file);
    (doc['gross'] as Map<String, dynamic>)['synonyms'] = ['gross'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'darf nicht in der eigenen Liste stehen');
  });

  await _test('Ticket #152: antonyms bei Adjektiven ist nicht erlaubt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_adjectives/de_adjectives_a1.json');
    final doc = _readJson(file);
    (doc['gross'] as Map<String, dynamic>)['antonyms'] = ['klein'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekanntes Feld');
  });

  await _test('Ticket #152: word_family bei Nomen ist nicht erlaubt', () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['word_family'] =
        ['die Maennlichkeit', 'maennlich'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekanntes Feld');
  });

  await _test('Ticket #152: collocations bei Funktionswoertern nicht erlaubt',
      () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/'
        'de_functions/de_functions_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['collocations'] =
        ['hallo sagen', 'hallo rufen'];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'unbekanntes Feld');
  });

  await _test('Ticket #153: fehlendes tags im Eintrag wird erkannt', () async {
    final root = await _fixture(['de']);
    final file =
        File('${root.path}/packs_de/language_dict/de_nouns/de_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>).remove('tags');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'entries[0].tags');
    _expectOut(result, 'Pflichtfeld fehlt');
  });

  await _test('Ticket #153: fehlendes tags bei Verben wird erkannt', () async {
    final root = await _fixture(['de']);
    final file = File('${root.path}/packs_de/language_dict/de_verbs/'
        'de_verbs_a1/de_to_be.json');
    final doc = _readJson(file);
    doc.remove('tags');
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Pflichtfeld fehlt (Tags, Ticket #153)');
  });

  await _test('Ticket #153: gleiche Tags in zwei Sprachen sind gueltig',
      () async {
    final root = await _fixture(['de', 'fr']);
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'fr']);
    _expectExit(result, 0);
  });

  await _test('Ticket #153: abweichende Tags zwischen Sprachen werden erkannt',
      () async {
    final root = await _fixture(['de', 'fr']);
    final file =
        File('${root.path}/packs_fr/language_dict/fr_nouns/fr_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List).first as Map<String, dynamic>)['tags'] = {
      'topic': 'family',
      'freq': 'low',
      'sublevel': 'a1_2',
    };
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'fr']);
    _expectExit(result, 1);
    _expectOut(result, 'Tags weichen von den anderen Sprachen ab');
    _expectOut(result, 'nouns/a1/people_01');
  });

  await _test('Ticket #155: gleiche Reihenfolge und Gruppen sind gueltig',
      () async {
    final root = await _fixture(['de', 'fr']);
    for (final lang in ['de', 'fr']) {
      _appendNoun(root, lang, 'people_02');
    }
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'fr']);
    _expectExit(result, 0);
  });

  await _test(
      'Ticket #155: abweichende Reihenfolge zwischen Sprachen wird erkannt',
      () async {
    final root = await _fixture(['de', 'fr']);
    for (final lang in ['de', 'fr']) {
      _appendNoun(root, lang, 'people_02');
    }
    final file =
        File('${root.path}/packs_fr/language_dict/fr_nouns/fr_nouns_a1.json');
    final doc = _readJson(file);
    final entries = doc['entries'] as List;
    entries.add(entries.removeAt(0));
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'fr']);
    _expectExit(result, 1);
    _expectOut(result, 'Reihenfolge weicht von den anderen Sprachen ab');
    _expectOut(result, 'nouns/a1');
  });

  await _test('Ticket #155: abweichende Gruppe zwischen Sprachen wird erkannt',
      () async {
    final root = await _fixture(['de', 'fr']);
    for (final lang in ['de', 'fr']) {
      _appendNoun(root, lang, 'people_02');
    }
    final file =
        File('${root.path}/packs_fr/language_dict/fr_nouns/fr_nouns_a1.json');
    final doc = _readJson(file);
    ((doc['entries'] as List)[1] as Map<String, dynamic>)['group'] =
        'andere-gruppe';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'fr']);
    _expectExit(result, 1);
    _expectOut(result, 'Gruppe weicht von den anderen Sprachen ab');
    _expectOut(result, 'nouns/a1/people_02');
  });

  await _test('Ticket #155: abweichende Lesetext-Gruppe wird erkannt', () async {
    final root = await _fixture(['de', 'fr']);
    final file = File('${root.path}/packs_fr/language_dict/fr_reading_texts/'
        'fr_reading_texts_a1.json');
    final doc = _readJson(file);
    ((doc['groups'] as List).first as Map<String, dynamic>)['id'] =
        'anderes_thema';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de', '--lang', 'fr']);
    _expectExit(result, 1);
    _expectOut(result, 'Gruppe weicht von den anderen Sprachen ab');
    _expectOut(result, 'reading_texts/a1/reading_01');
  });

  await _test('Ticket #168: getrenntes Text-/Audio-Pack ist gueltig', () async {
    final root = await _fixture(['de']);
    _splitManifest(root, 'de');
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 0);
  });

  await _test('Ticket #168: Text-Pack mit audio neben Audio-Pack wird erkannt',
      () async {
    final root = await _fixture(['de']);
    _splitManifest(root, 'de');
    final file = File('${root.path}/packs_de/manifest/manifest.json');
    final doc = _readJson(file);
    (doc['packs'] as List).cast<Map>().first['contents'] = [
      'language_dict',
      'audio',
    ];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Text-Pack darf kein');
  });

  await _test('Ticket #168: Audio-Pack unter min_app_version 1.48.0 wird erkannt',
      () async {
    final root = await _fixture(['de']);
    _splitManifest(root, 'de');
    final file = File('${root.path}/packs_de/manifest/manifest.json');
    final doc = _readJson(file);
    (doc['packs'] as List).cast<Map>().last['min_app_version'] = '1.28.0';
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Audio-Pack braucht mindestens 1.48.0');
  });

  await _test('Ticket #168: Audio-Pack ohne Text-Pack wird erkannt', () async {
    final root = await _fixture(['de']);
    _splitManifest(root, 'de');
    final file = File('${root.path}/packs_de/manifest/manifest.json');
    final doc = _readJson(file);
    doc['packs'] = [(doc['packs'] as List).last];
    _writeJson(file, doc);
    final result = await _runValidator(root, ['--lang', 'de']);
    _expectExit(result, 1);
    _expectOut(result, 'Audio-Pack ohne Text-Pack');
  });

  stdout.writeln('');
  stdout.writeln('$_passed bestanden, $_failed fehlgeschlagen');
  exit(_failed == 0 ? 0 : 1);
}

