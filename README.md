# learn_A_language_packs

Central **standards and tooling** repository for the language packs of the
**learn_a_language** Flutter app
(see [learn_a_language](https://github.com/fl-tech-design/learn_a_language)).

The **sources** of every language and its build pipeline live in the
per-language repositories `learn_A_language_packs_<lang>` (Ticket #108). This
repository holds the data standards, the merge tooling and the central release
overview – it stores **no language data** (Ticket #126).

## Why separate packs?

- The app bundle stays small – no language data ships with the app.
- Languages can be **installed and uninstalled** on demand by the user.
- Every pack download is **verified** against a SHA-256 checksum published in
  the central manifest before it is extracted.

## Repository layout

```
learn_A_language_packs/
├── tools/build_manifest.dart  Merge/validation tool: reads the per-language
│                              manifests and writes manifest/v2/manifest.json
├── tools/validate_packs.dart  Read-only course-pack validator (Ticket #130)
├── tools/id_baseline.json     Pinned IDs; updated only with --update-baseline
├── tools/validate_packs_test.dart  Fixture self test for the validator
├── .github/workflows/validate-cross.yml  Reusable workflow for pack-repo
│                              pushes (Ticket #155), called via workflow_call
├── manifest/v2/manifest.json  Central release overview: one entry per course
│                              pack (version + SHA-256 + release URL)
└── README.md                  Data standards, formats and release process

learn_A_language_packs_<lang>/
├── language_dict/<lang>_<category>/…  Dictionary sources (flat layout, #125)
├── audio/<lang>/…                     Audio sources
├── grammar/grammar_<lang>/…           Grammar sources (if present)
├── tools/build_packs.dart             Build pipeline: course ZIPs + the
│                                      per-language manifest/manifest.json
└── build/dist/                        Local build output (not committed;
                                       build/ is gitignored)
```

Language codes: `de`, `en`, `fr`, `es`, `el`, `ru`, `it`, `pt`.

## Validate course packs before a build (Ticket #130)

`tools/validate_packs.dart` checks the eight sibling language repositories
(`../packs_<lang>`) **without modifying them**: JSON structure (required fields,
types, array lengths), cross-language ID consistency, audio references and voice
policy, course layout (flat `language_dict/<lang>_<category>/`, CEFR levels,
pack IDs) and the per-language manifest. Run it before every pack build:

```bash
dart run tools/validate_packs.dart                 # all eight languages
dart run tools/validate_packs.dart --lang de       # single language
dart run tools/validate_packs.dart --repos-root /path/to/repos
dart run tools/validate_packs.dart --update-baseline
```

- Exit code `0` = no errors, `1` = errors found, `2` = usage error.
- Output: `ERROR <packs_lang>/<file>:<json-path>: <message>` and `WARN …`.
- IDs are pinned in `tools/id_baseline.json`. New or removed IDs fail until they
  are released on purpose with `--update-baseline`.
- Empty audio string `""` means "no audio on purpose"; a referenced path must
  exist and use `audio/<lang>/…mp3`.
- Voice policy: all languages provide `male` + `female` (since Ticket #140 `fr`
  too; its male voice is Piper `fr_FR-upmc` "pierre", CC BY-SA 4.0).
- No dependencies beyond the Dart SDK; it does not write any language data.

Self test (one fixture per check area, no `package:test` needed):

```bash
dart run tools/validate_packs_test.dart
```

### Dictionary structure (Ticket #87, flat layout since Ticket #125)

Every language has its category folders directly below `language_dict/` (prefix
`<lang>_`). Inside each category folder there is one folder per **CEFR level**
(`<lang>_verbs_a1/`, …) or one collection file per level
(`<lang>_adjectives_a1.json`, …):

```
language_dict/de_verbs/de_verbs_a1/de_to_be.json
language_dict/de_adjectives/de_adjectives_a1.json
```

The build pipeline assigns every category file/folder to its CEFR level by the
`<level>` suffix, so new category folders are packed automatically – no change
to `tools/build_packs.dart` needed when a category is added.

The former redundant language folder (`language_dict/<lang>/…`) is a hard error
in the build and is ignored by app versions ≥ 1.28.0 (Ticket #125): such a pack
would install "successfully" but stay empty.

### Adjectives (Ticket #88)

Adjectives are not conjugated, so one file per lemma would be pure overhead:
every language and CEFR level gets **one collection file** inside its category
folder. There is no level sub-folder here – that rule applies to verbs only.

```
language_dict/de_adjectives/de_adjectives_a1.json
```

The file is a top-level map: key = lemma in the target language (`"groß"`,
`"big"`), value = entry object. All eight languages (`de`, `en`, `es`, `fr`,
`it`, `pt`, `ru`, `el`) carry the same 75 A1 entries.

#### Entry fields

| Field | Required | Content |
| --- | --- | --- |
| `word` | yes | Lemma (base form) in the target language – `groß`, not `große` or `größer`. Identical to the map key. |
| `id` | yes | Language-independent ID `<group>_<nn>` (e.g. `size_01`), see “ID convention” below. |
| `group` | yes | One of the five groups: `size`, `quality`, `state`, `senses`, `feelings`. |
| `examples` | yes | List of complete sentences in the target language, not tokenised (two per entry). |
| `opposite` | optional | Antonym as lemma in the target language. Omitted for the three lemmas per language that have no clean counterpart. |
| `comparative` | optional | Comparative form in the target language. Omitted for lemmas without a gradable form (about 9–17 per language, e.g. `fertig`, `offen`). |
| `superlative` | optional | Superlative form in the target language. Same omission rule as `comparative`. |
| `audio` | optional | `{"male": ..., "female": ...}` – paths relative to the pack root: `audio/<lang>/adjectives/<lang>_audio_<slug>_m.mp3` and `_f.mp3`. `<slug>` is the ASCII-transliterated lemma (`groß` → `gross`, `schön` → `schoen`). |
| `examples_audio` | optional | `{"male": [path, …], "female": [path, …]}` – one path per `examples[]` index: `audio/<lang>/adjectives/<lang>_audio_<slug>_ex1_m.mp3`, `…_ex2_m.mp3` (female analogously). Missing voices are omitted, not empty (see voice policy). |
| `note` | optional | Free-text remark for language specifics, e.g. `"Brasilien meist 'longo'"` (pt) or a regional variant hint. |

#### Groups

| `group` | IDs | Content |
| --- | --- | --- |
| `size` | `01`–`15` | size and dimension |
| `quality` | `01`–`15` | evaluation |
| `state` | `01`–`15` | age and condition |
| `senses` | `01`–`15` | weather, senses and body |
| `feelings` | `01`–`15` | time, feeling and taste |

#### ID convention

`id` is `<group>_<two-digit number>`, numbered contiguously per group
(`size_01` … `size_15`, `quality_01` … `quality_15`, …).

- **Language-independent:** `size_01` is `groß` (de), `big` (en), `grande`
  (es), `grand` (fr) and so on. All eight A1 files therefore share the same
  set of 75 IDs.
- **Stable:** never renumber or reuse an ID. Append new entries with the next
  free number of their group, and add the same ID to every language file.
- **Used by the app:** the vocabulary key is `adj_<id>` → `adj_size_01`
  (Ticket #91). Course file and native-language file are joined on that key,
  which is how a translation reaches a learned word. The older lemma-based
  key `adj_groß` (Ticket #90) is migrated automatically.
- The map key stays a lemma per language and is **not** usable for
  cross-language matching – `id` is the only join key.

#### Example entry

```json
{
  "schön": {
    "word": "schön",
    "id": "quality_10",
    "group": "quality",
    "examples": [
      "Die Blume ist schön.",
      "Das Wetter ist schön."
    ],
    "opposite": "hässlich",
    "comparative": "schöner",
    "superlative": "am schönsten",
    "audio": {
      "male": "audio/de/adjectives/de_audio_schoen_m.mp3",
      "female": "audio/de/adjectives/de_audio_schoen_f.mp3"
    },
    "examples_audio": {
      "male": [
        "audio/de/adjectives/de_audio_schoen_ex1_m.mp3",
        "audio/de/adjectives/de_audio_schoen_ex2_m.mp3"
      ],
      "female": [
        "audio/de/adjectives/de_audio_schoen_ex1_f.mp3",
        "audio/de/adjectives/de_audio_schoen_ex2_f.mp3"
      ]
    }
  }
}
```

The app side implements exactly this contract:
`VocabManager.extractAllWordsFromLanguageDict` (loader),
`lib/models/vocab_key.dart` (`adj_<id>` keys) and
`lib/models/app_models.dart` (the five groups).

### Nouns and function words (Ticket #98 / #106)

Nouns and function words use one collection file per language and level with
an `entries[]` list (not a `{lemma: entry}` map):

```
language_dict/de_nouns/de_nouns_a1.json
language_dict/de_functions/de_functions_a1.json
```

Every entry carries a language-independent `id` (`people_01`, `num_01`, …);
the app key is `noun_<id>` / `func_<id>`. `<slug>` in the audio paths below is
the ASCII-transliterated word/plural in lower case, non-alphanumeric
characters become `_` (`Männer` → `maenner`, `l'homme` → `l_homme`,
`мужчина` → `muzhchina`).

Audio fields (Ticket #106) – all paths are relative to the pack root:

| Field | Content |
| --- | --- |
| `audio` | `{"male": ..., "female": ...}` – lemma audio: nouns `audio/<lang>/nouns/<lang>_noun_<slug>_m.mp3` / `_f.mp3`, functions `audio/<lang>/functions/<lang>_func_<slug>_m.mp3` / `_f.mp3`. |
| `plural_audio` | Nouns only: same shape as `audio`, paths use the plural slug (`…_noun_die_maenner_m.mp3`). |
| `examples_audio` | `{"male": [path, …], "female": [path, …]}` – one path per `examples[]` index (`…_ex1_m.mp3`, `…_ex2_m.mp3`). |

Missing files are allowed: the app only shows an audio button when the
referenced file exists.

```json
{
  "id": "people_01",
  "group": "people",
  "word": "der Mann",
  "plural": "die Männer",
  "examples": ["Der Mann ist groß.", "Ich kenne den Mann."],
  "audio": {
    "male": "audio/de/nouns/de_noun_der_mann_m.mp3",
    "female": "audio/de/nouns/de_noun_der_mann_f.mp3"
  },
  "plural_audio": {
    "male": "audio/de/nouns/de_noun_die_maenner_m.mp3",
    "female": "audio/de/nouns/de_noun_die_maenner_f.mp3"
  },
  "examples_audio": {
    "male": ["audio/de/nouns/de_noun_der_mann_ex1_m.mp3", "audio/de/nouns/de_noun_der_mann_ex2_m.mp3"],
    "female": ["audio/de/nouns/de_noun_der_mann_ex1_f.mp3", "audio/de/nouns/de_noun_der_mann_ex2_f.mp3"]
  }
}
```

### Verbs

One file per verb and level, named `<lang>_<verbId>.json`
(`language_dict/de_verbs/de_verbs_a1/de_to_be.json`). The root holds the
`infinitive` plus one block per tense (`past`, `present`, `future`):

| Field (per tense) | Content |
| --- | --- |
| `translations` | Six conjugated forms (person order 1–6) |
| `examples` | Six person slots; each slot is a list whose first entry is the sentence (unused slots stay `""`) |
| `audio` | `[[male ×6], [female ×6]]` – one path per person and voice |
| `examples_audio` | `{"male": [path, …], "female": [path, …]}` – one path per person slot |

Audio paths: `audio/<lang>/verbs/<lang>_audio_<verbId>/audio_<form>_m.mp3` /
`_f.mp3` for the conjugation, `ex_<sentence-slug>_m.mp3` for examples. The app
key is `<verbId>_<tense>_<person>` (e.g. `to_be_present_0`);
`lib/models/vocab_key.dart` parses it.

```json
{
  "infinitive": "sein",
  "present": {
    "translations": ["ich bin", "du bist", "…"],
    "examples": [["Ich bin müde.", "", ""], "…"],
    "audio": [
      ["audio/de/verbs/de_audio_to_be/audio_ich_bin_m.mp3", "…"],
      ["audio/de/verbs/de_audio_to_be/audio_ich_bin_f.mp3", "…"]
    ],
    "examples_audio": {
      "male": ["audio/de/verbs/de_audio_to_be/ex_ich_bin_muede_m.mp3", "…"],
      "female": ["audio/de/verbs/de_audio_to_be/ex_ich_bin_muede_f.mp3", "…"]
    }
  },
  "past": { "…": "…" },
  "future": { "…": "…" }
}
```

### IPA and tags (Ticket #148; IPA data since Ticket #149, tags since Ticket #153)

Three fields extend every vocabulary entry – all four categories (`nouns`,
`functions`, `adjectives`, `verbs`):

| Field | Categories | Required | Content |
| --- | --- | --- | --- |
| `ipa` | all four | yes (Ticket #149) | Phonetic transcription (IPA) of the lemma (verb: infinitive), e.g. `"ˈman"`. |
| `ipa_plural` | nouns only | no | IPA of the plural form, flat like `plural` / `plural_audio`, e.g. `"ˈmɛnɐ"`. |
| `tags` | all four | yes (Ticket #153) | Object with exactly the three keys `topic`, `freq`, `sublevel` (see below). |

`ipa` is **mandatory** since Ticket #149, `tags` is **mandatory** since Ticket
#153: every one of the 311 lemmas per language carries a non-empty IPA string
and a complete tag object. `ipa_plural` stays **optional** and is currently
empty everywhere. If `tags` is present, **all three** keys are mandatory –
half-filled tags are a validation error.

`tags.topic` – exactly one of these 16 language-independent values:

| Value | Meaning | Typical words |
| --- | --- | --- |
| `family` | family | Familie, Vater, Mutter, Bruder, Schwester |
| `people` | persons | Mann, Frau, Kind, Freund, Nachbar |
| `home` | living | Wohnung, Haus, Zimmer, Küche, Möbel, Miete |
| `food` | food and drink | Brot, Käse, Apfel, Wasser, Kaffee |
| `health` | health and body | krank, müde |
| `work` | work and profession | Arbeit, Beruf, Büro, Termin |
| `time` | time | Tag, Woche, Monat, Jahr, Uhr, Montag |
| `nature` | nature and places | See, Berg, Stadt, Land, Straße |
| `weather` | weather | Wetter, kalt, warm |
| `leisure` | leisure | Sport, Kino, Musik, Buch, Film |
| `transport` | transport | Fahrrad, Straße |
| `numbers` | numbers and quantities | eins … tausend, viel |
| `colours` | colours | rot, blau, grün |
| `grammar` | function words | in, auf, und, wer, mein |
| `description` | appearance and quality | groß, klein, schön, neu |
| `feelings` | feelings | glücklich, traurig |

`tags.freq` (frequency): `high`, `medium`, `low`.
`tags.sublevel` (difficulty inside A1): `a1_1`, `a1_2`.

All field names and values are English and lower case, like `group`. The
values are language-independent – every language file uses the same tags for
the same `id`. The assignment per `id` was made once for all eight languages
in ticket #153 (see "Tags (Ticket #153)" below); the validator enforces the
equality across languages.

#### Example entries

Noun (`language_dict/de_nouns/de_nouns_a1.json`):

```json
{
  "id": "people_01",
  "group": "people",
  "word": "der Mann",
  "plural": "die Männer",
  "ipa": "ˈman",
  "ipa_plural": "ˈmɛnɐ",
  "tags": { "topic": "people", "freq": "high", "sublevel": "a1_1" },
  "examples": ["Der Mann ist groß.", "Ich kenne den Mann."],
  "audio": { "male": "…", "female": "…" }
}
```

Function word (`de_functions_a1.json`): `"ipa": "haˈloː"`, `"tags":
{ "topic": "grammar", "freq": "high", "sublevel": "a1_1" }`.

Adjective (`de_adjectives_a1.json`, entry under the key `"groß"`):
`"ipa": "ɡʁoːs"`, `"tags": { "topic": "description", "freq": "high",
"sublevel": "a1_1" }`.

Verb (`de_verbs/de_verbs_a1/de_to_be.json`, next to `infinitive` and the tense
blocks): `"ipa": "zaɪn"`, `"tags": { "topic": "grammar", "freq": "high",
"sublevel": "a1_1" }`.

#### IPA conventions (Ticket #149)

- Stress: primary stress marked with `ˈ` before the stressed syllable (no
  stress marks on monosyllabic single words; French has none at all – stress
  is phrase-final and predictable there).
- Lemma: `ipa` transcribes the lemma **without** the article (`der Mann` →
  `man`); parenthetical hints (`ihr (Plural)`, `the friend (female)`) and
  punctuation (`?`, `¿ … ?`) are not transcribed.
- Alternatives: entries with ` / ` in `word` carry both alternatives separated
  by ` / ` (`to / after` → `tuː / ˈɑːftə`).
- English verbs include the infinitive marker as written in `infinitive`
  (`to be` → `tə biː`; `must` → `mʌst`).
- Variant per language: `en` British English (RP), `es` Castilian (θ),
  `pt` Brazilian Portuguese (matches the pt audio, Kokoro language code `p`),
  `de` Standard German (r as ʁ / vocalised ɐ̯), `fr` modern Standard French,
  `it` Standard Italian (gemination marked), `ru` Standard Russian with
  unstressed-vowel reduction, `el` Standard Modern Greek.
- Source: espeak-ng 1.51 (`--ipa`) as a raw proposal, then curated and
  corrected per language by hand (offline, no additional packages). The raw
  espeak-ng output alone was not usable (e.g. Greek, Russian word-final
  vowels, German `kurz`).

#### Validation (tools/validate_packs.dart)

- `ipa`: required in all four categories and a non-empty string; `ipa_plural`
  (nouns only): non-empty string when present.
- `tags`: required in all four categories (Ticket #153) and an object with
  exactly `topic`, `freq`, `sublevel`; each value must be in the lists above;
  missing key and unknown key are errors.
- Same tags per `id` across all languages: `_checkCrossLanguageTags` compares
  the signature `topic|freq|sublevel` per `<category>/<level>/<id>` and
  reports a language whose tags differ from the majority.
- Unknown fields in an entry are an error (typo protection) – the allowed
  fields are `requiredEntryFields` plus `optionalEntryFields` per category.
- Verbs: `ipa` and `tags` are required root keys next to `infinitive` and the
  tense blocks; any other root key is still an error.
- `tools/id_baseline.json` stays unchanged (no ID changes).

### Tags (Ticket #153)

Data part of the ticket #148 contract: every lemma of the four categories
carries `tags` (`topic`, `freq`, `sublevel`) right after `ipa`. The assignment
is made once per `id` for all eight languages – 311 entries per language,
2.488 tag objects in total, no ID changed, no version bump.

Rules used for the assignment:

- `topic` follows the meaning of the lemma, not the coarse `group`: `work_09`
  … `work_15` (`der Tag` … `der Abend`) are `time`, `leisure_05` (`das Wetter`)
  is `weather`, `leisure_10` / `leisure_15` (`das Fahrrad`, `die Straße`) are
  `transport`, `leisure_11` … `leisure_14` (`der See`, `der Berg`, `die Stadt`,
  `das Land`) are `nature`; family words (`people_04`, `people_07` …
  `people_12`) are `family`.
- Adjectives: size / quality / state / senses keep `description`, except the
  weather words (`warm`, `kalt`, `heiß`, `kühl`, `nass`, `trocken` → `weather`),
  health (`gesund`, `krank`, `müde` → `health`), food taste (`hungrig`,
  `durstig`, `lecker`, `süß`, `salzig`, `sauer` → `food`) and the two marital
  status words (`verheiratet`, `ledig` → `people`); `früh` / `spät` are `time`,
  `freundlich` / `nett` are `people`.
- Verbs: auxiliaries and modals (`to_be`, `to_have`, `to_can`, `to_must`,
  `to_should`, `to_want`, `to_be_allowed_to`, `to_need`) are `grammar`;
  full verbs take the topic of their main context (`to_eat` → `food`,
  `to_live` → `home`, `to_work` → `work`, `to_read` → `leisure`,
  `to_go` / `to_come` → `transport`, `to_help` / `to_speak` /
  `to_understand` → `people`, `to_begin` / `to_end` → `time`, `to_like` →
  `feelings`, `to_find` / `to_see` → `description`).
- `freq`: `high` for the core A1 inventory (numbers up to ten, weekdays,
  seasons, colours, core verbs, family), `medium` for the extended A1
  inventory (months, derived time phrases, colours beyond the basic six),
  `low` only for rare items (`home_16` `der Balkon`, `time_10` `Mitternacht`,
  `weekday_09` `der Werktag`, `quality_11` `hässlich`, `quality_13`
  `langweilig`, `size_09` `schmal`, `state_09` `besetzt`).
- `sublevel`: `a1_1` for the early A1 inventory (221 entries), `a1_2` for what
  follows (90 entries) – months, the `im <season>` phrases, abstract and
  derived vocabulary.

Result per language: `topic` – time 60, description 52, grammar 52, food 26,
home 21, numbers 20, people 15, work 14, colours 12, leisure 9, family 7,
weather 7, feelings 5, nature 4, transport 4, health 3; `freq` – high 168,
medium 136, low 7; `sublevel` – `a1_1` 221, `a1_2` 90.

#### Validation (tools/validate_packs.dart)

- `tags`: mandatory in all four categories (entry field and verb root key),
  values from the fixed lists; missing or unknown key is an error.
- Cross-language equality: `_tagSignature` (`topic|freq|sublevel`),
  `_collectTagSignature` and `_checkCrossLanguageTags` compare each
  `<category>/<level>/<id>` across all validated languages; a language that
  deviates from the majority is an error.
- No ID changes: `tools/id_baseline.json` stays unchanged.

### Morphology (Ticket #151)

Morphology fields extend nouns and verbs; the adjective fields (`opposite`,
`comparative`, `superlative`) are untouched.

| Field | Category | Required | Content |
| --- | --- | --- | --- |
| `gender` | nouns | yes, except `en` | Genus: `m`, `f`, `n` or `pl` (plural word without singular, e.g. ru `часы`). |
| `plural_type` | nouns | yes | `regular`, `irregular` or `none` (no plural, `plural` is `null`). |
| `conjugation_type` | verbs | yes | `regular`, `irregular` or `mixed`. |
| `separation` | verbs | yes for `de` only | `separable`, `inseparable` or `none` (simplex, no prefix). |

`gender` is **not allowed** in English (no grammatical gender: the field is
missing in all 81 `en` nouns). `separation` exists only in German; every other
language must not carry the field. `plural_type: "none"` and `plural: null` must
match in both directions – `none` with a plural form, or a plural form with
`none`, is a validation error.

`gender: "pl"` marks entries whose word is a plural form without singular – one
uniform rule across languages: `fr` `les fruits`, `les légumes`; `pt` `os
legumes`; `el` `τα φρούτα`, `τα λαχανικά`; `ru` `фрукты`, `овощи`, `часы`.

Rule for `regular` / `irregular`: `regular` is the standard formation without a
vowel or stem change; `irregular` covers vowel/stem change, irregular endings,
suppletion and invariable plurals. Examples: `de` Umlaut (`der Mann` → `die
Männer`), `en` `man → men`, `fr` `gâteau → gâteaux`, `it` `uomo → uomini`,
`pt` `pão → pães`, `ru` `друг → друзья`, `el` `ρολόι → ρολόγια`. The `es` A1 set
has no irregular plural. Verb `mixed` is used once (`ru` `хотеть`: `хочу`,
`хочешь` … `хотят`); German modals count as `irregular`. In German 3 of 30 A1
verbs are `inseparable` (`beginnen`, `verstehen`, `verkaufen`), none is
`separable`.

#### Example entries

Noun: `"gender": "m"`, `"plural_type": "irregular"` (`der Mann` → `die Männer`);
`"gender": "f"`, `"plural_type": "none"` plus `"plural": null` (`die Milch`).

Verb (`de_verbs/de_verbs_a1/de_to_be.json`): `"conjugation_type": "irregular"`,
`"separation": "none"`; `de_begin.json`: `"conjugation_type": "irregular"`,
`"separation": "inseparable"`.

#### Validation (tools/validate_packs.dart)

- `gender`: mandatory except for `en`, not allowed for `en`; value must be in
  the list above (`languagesWithoutGender`, `allowedGenders`).
- `plural_type`: mandatory; value in `allowedPluralTypes`; must match `plural`.
- `conjugation_type`: mandatory root key for every verb file.
- `separation`: mandatory root key for `de`, forbidden for all other languages
  (`languagesWithSeparation`).
- Unknown fields are still an error – `gender` / `plural_type` are allowed
  entry fields, `conjugation_type` / `separation` allowed verb root keys.
- No ID changes: `tools/id_baseline.json` stays unchanged.

### Collocations, word families, synonyms, antonyms (Ticket #152)

Four optional list fields extend the vocabulary entries. Every value is a JSON
array of non-empty strings in the target language; the number of items is fixed
per field (`optionalTextListBounds` in `tools/validate_packs.dart`).

| Field | Category | Items | Content |
| --- | --- | --- | --- |
| `collocations` | nouns, verbs | exactly 2 | typical word pairings as a phrase, e.g. `["Kaffee trinken", "einen Kaffee bestellen"]` |
| `word_family` | verbs | 2–3 | related words (lemma form, nouns with article), **without** the lemma itself, e.g. `["das Ende", "beenden"]` |
| `synonyms` | adjectives, verbs | 1–2 | words with the same meaning in lemma form (English verbs with `to`), e.g. `["anfangen"]` |
| `antonyms` | verbs | 1–2 | opposites in lemma form, e.g. `["schließen"]` |

Adjectives keep `opposite` (single string) as their antonym; `antonyms` is
**not allowed** on adjectives. Function words carry none of the four fields.
A missing field is fine – the fields are optional – but as soon as a field is
present it must be a list of non-empty, duplicate-free strings, and the lemma
itself must not appear in its own list. An unknown field is still an error.

A1 selection (identical IDs in all eight languages, `id_baseline.json`
unchanged): `collocations` on 10 verbs (`to_begin`, `to_end`, `to_open`,
`to_close`, `to_come`, `to_go`, `to_buy`, `to_sell`, `to_speak`, `to_work`) and
10 nouns (`food_06`, `work_01`, `work_04`, `work_05`, `work_08`, `leisure_01`,
`leisure_02`, `leisure_03`, `home_01`, `home_03`); `word_family` on 7 of those
verbs (`to_end`, `to_open`, `to_close`, `to_buy`, `to_sell`, `to_speak`,
`to_work`); `synonyms` on `to_begin`, `to_end`, `to_come`, `to_go`, `to_speak`
and on 19 of the 20 selected adjectives; `antonyms` on the four opposite pairs
`to_begin`/`to_end`, `to_open`/`to_close`, `to_come`/`to_go`,
`to_buy`/`to_sell`. Where no clean counterpart exists in the A1 context the
field is omitted **in all eight languages at the same time** (e.g. `word_family`
for `to_begin`, `to_come`, `to_go`; `synonyms` for `state_06` `offen`/`open`).

#### Example entries

Verb (`de_verbs/de_verbs_a1/de_to_open.json`): `"collocations": ["die Tür
öffnen", "das Fenster öffnen"]`, `"word_family": ["offen", "die Öffnung"]`,
`"antonyms": ["schließen"]`.

Noun (`de_nouns/de_nouns_a1.json`, `food_06`): `"collocations": ["Kaffee
trinken", "Kaffee kochen"]`.

Adjective (`de_adjectives/de_adjectives_a1.json`, `quality_10`):
`"synonyms": ["hübsch"]` (antonym stays in `"opposite": "hässlich"`).

#### Validation (tools/validate_packs.dart)

- allowed entry fields: `collocations` (nouns), `synonyms` (adjectives);
  allowed verb root keys: `collocations`, `word_family`, `synonyms`,
  `antonyms` (`optionalEntryFields` / `optionalVerbFields`).
- `_validateTextListFields`: list type, item count per
  `optionalTextListBounds`, non-empty strings, no duplicates, no self reference.
- Other categories and other fields keep rejecting these keys as unknown fields.

### Dialogues (Ticket #134)

One collection file per language and level
(`language_dict/<lang>_dialogues/<lang>_dialogues_<level>.json`). The root holds
`language`, `category`, `level` and `entries[]`; an entry has `id`, `group`,
`title`, `turns[]` and an optional `note`. Each turn is
`{"speaker": "A"|"B", "text": …, "audio": …}` with one audio file per turn:
`audio/<lang>/dialogues/<lang>_dialogue_<id>_turn<N>_m.mp3` / `_f.mp3`.
IDs are pinned under `dialogues/<level>` in `tools/id_baseline.json` (currently
100 dialogues with 313 turns per language).

### Reading texts (Ticket #134)

One collection file per language and level
(`language_dict/<lang>_reading_texts/<lang>_reading_texts_<level>.json`). Root:
`pack`, `language`, `level`, `type` (`reading_texts`), `version` and `groups[]`.
A group has `id`, `title`, `level` and `texts[]`; a text has `id`, `text`,
`questions[]` and an optional `notes`. Each question is
`{"q": …, "options": […], "answer": <index into options>}`. This schema carries
no audio; the app evaluates answers without storing progress. IDs are pinned
under `reading_texts/<level>` (currently 10 groups with 100 texts and 296
questions per language).

### Sentence patterns (Ticket #150)

One collection file per language and level
(`language_dict/<lang>_sentence_patterns/<lang>_sentence_patterns_<level>.json`).
Root: `pack`, `language`, `level`, `type` (`sentence_patterns`), `version` and
`groups[]` (same shape as the reading texts). A group has `id`, `title`,
`level` and `patterns[]`; a pattern has `id`, `pattern` (template with a `{X}`
placeholder), `example`, `variations[]` (exactly 3 strings per pattern with
identical positions across all eight languages) and an optional `note`.
`title` and `note` are written in the target language. Unknown fields inside a
pattern entry are an error (typo protection). The schema carries no audio. IDs
are pinned under `sentence_patterns/<level>` (currently 3 groups with 7 patterns
per language: `want_01`, `have_01`, `where_01`, `cost_01`, `from_01`, `live_01`,
`work_01`).

### Cross-language order and groups (Ticket #155)

Beyond the ID sets (Ticket #130), `tools/validate_packs.dart` checks two more
cross-language properties per `<category>/<level>`:

- **Order**: the entries of every language must appear in the same order as in
  the other languages (nouns, functions, adjectives, dialogues, reading texts,
  sentence patterns; verbs by their sorted file names). A deviation is an error
  (exit code 1) naming the first differing position.
- **Groups**: an ID must belong to the same `group` in every language; for
  reading texts and sentence patterns the group is the enclosing group's `id`.
  Verbs carry no `group` field and are skipped.

For both checks the majority of the eight languages is authoritative (same rule
as the tags in Ticket #153); a language that deviates is reported as an error.
Status 19.12.2026: all eight packs are identical in order and groups (0
deviations), the validator run reports 0 errors and 0 warnings.

Trigger: `.github/workflows/validate-cross.yml` in this repo is a reusable
workflow (`on: workflow_call`). Each language repo calls it from
`.github/workflows/cross-language-validation.yml` on every push that touches
`language_dict/**`, `audio/**` or `manifest/**`, so data changes in a pack repo
run the check without touching this repo. No secret or token is needed (public
repos are cloned via HTTPS); a local `dart run tools/validate_packs.dart`
behaves identically.

## Course pack format (Ticket #108)

The build pipeline creates **two ZIPs per course** (language + CEFR level,
Ticket #168) – a **text pack** and an **audio pack**:

```
pack_<lang>_<level>.zip        e.g. pack_de_a1.zip     TEXT pack
├── pack.json                  Course metadata (see below)
├── language_dict/<lang>_<category>/...  Dictionary files of this course (if present)
└── grammar/grammar_<lang>/... Grammar of this level (if present)

pack_<lang>_<level>-audio.zip  e.g. pack_de_a1-audio.zip  AUDIO pack
├── pack.json                  id = <lang>_<level>_audio, contents = ["audio"]
└── audio/<lang>/...           Audio files referenced by this level
```

The paths inside the ZIPs are identical to the app's data directory, so
extracted packs work without path rewrites. `pack.json.contents` lists exactly
the directories a pack contains in practice: the text pack of `de_a1` ships
dictionaries and grammar, `de_a2`–`de_c2` ship grammar only, the audio pack
ships `audio` only.

**Why two packs:** the app reads the mother-tongue pack only for translations and
grammar (never its audio), so the automatic mother-tongue download must not pull
100+ MB. The text pack is installed for every role; the audio pack only for
courses the learner actually listens to.

- Dictionary content is assigned to a level by the `<level>` suffix
  (`<lang>_verbs_a1/`, `<lang>_adjectives_a1.json`, `<lang>_dialogues_a1.json`, …).
- Audio files referenced by the level's dictionary JSONs are included. Audio
  files that are **not referenced** by any dictionary file of the language are
  assigned to the lowest level, so no data is lost.
- Grammar files carry their level in the name (`grammar_a1_de_en.json`); the
  level-spanning catalogue (`grammar_de_en.json`) goes to the lowest level.
- Referenced audio files that are missing on disk do **not** block the build;
  they are listed in `build/missing-audio.txt` (the app plays nothing for them).

### pack.json

```json
{
  "id": "de_a1",
  "lang": "de",
  "level": "a1",
  "version": "1.8.0",
  "schema_version": 2,
  "contents": ["language_dict", "grammar"],
  "license": "See repository / app license"
}
```

The audio pack uses the same shape with `"id": "de_a1_audio"` and
`"contents": ["audio"]`.

- `id` – pack ID; `<lang>_<level>` for the text pack, `<lang>_<level>_audio`
  for the audio pack (Ticket #168). Used as marker name and validation key.
- `lang` / `level` – ISO 639-1 language code and lower-case CEFR level.
- `version` – pack version (matches the release tag).
- `schema_version` – format version of this pack.json (currently 2).
- `contents` – list of directories included in this pack.
- `license` – license/usage note for the contained data.

## Manifest (`manifest/v2/manifest.json`)

Generated by `tools/build_manifest.dart`, which reads the per-language manifests
(`learn_A_language_packs_<lang>/main/manifest/manifest.json`), validates them and
merges one entry per course pack:

```json
{
  "schema_version": 2,
  "version": "1.8.0",
  "packs": [
    {
      "id": "de_a1",
      "lang": "de",
      "level": "a1",
      "version": "1.8.0",
      "url": "https://github.com/fl-tech-design/learn_A_language_packs_de/releases/download/a1-v1.8.0/pack_de_a1.zip",
      "size_bytes": 120673554,
      "sha256": "…",
      "min_app_version": "1.28.0",
      "contents": ["language_dict", "audio", "grammar"]
    }
  ]
}
```

Download URLs are **immutable**: every course has its own GitHub Release tag
`<level>-v<version>` (e.g. `a1-v1.8.0`) in its language repository. Since
Ticket #168 a course has **two entries**: the text pack (`pack_<lang>_<level>.zip`)
and the audio pack (`pack_<lang>_<level>-audio.zip`, ID `<lang>_<level>_audio`,
`min_app_version` ≥ `1.48.0`).

The app does **not** read this central file: it loads one manifest per language
repository, so a failing repository only hides its own courses. The central file
is the authoritative release overview (Ticket #126).

The former schema-1 `manifest/manifest.json` and the former
`tools/build_packs.dart` of this repository were removed – they described the
superseded one-ZIP-per-language model and could overwrite the current manifest.

## Hosting

Course packs are published as **GitHub Release assets** in their language
repository; the per-language manifests are served via GitHub's raw content CDN:

- Manifest per language:
  `https://raw.githubusercontent.com/fl-tech-design/learn_A_language_packs_<lang>/main/manifest/manifest.json`
- Course packs:
  `https://github.com/fl-tech-design/learn_A_language_packs_<lang>/releases/download/<level>-v<version>/pack_<lang>_<level>.zip`
  (text) and `…/pack_<lang>_<level>-audio.zip` (audio, Ticket #168)

Every version lives in its own immutable release tag – published ZIPs are never
overwritten, so the manifest checksums always match the asset.

## Building

Course ZIPs are built in the language repositories (Dart SDK plus `zip` and
`sha256sum`):

```bash
# in learn_A_language_packs_<lang>/
dart run tools/build_packs.dart
```

The script writes **two ZIPs per course** (text + audio, Ticket #168) to
`build/dist/<level>/` and regenerates `manifest/manifest.json` with one entry per
ZIP. It aborts when a source file cannot be assigned to a course (never silently
drops data), when a legacy `language_dict/<lang>/…` path would enter a pack, when
the audio pack would contain anything but `audio/`, and lists missing referenced
audio files in `build/missing-audio.txt`.

The central overview is merged here once the language releases exist:

```bash
# in learn_A_language_packs/
dart run tools/build_manifest.dart
```

## Versioning / Releasing

Every language pack has **its own version** (`packVersion` in the language repo)
and its own `min_app_version`. The app compares the manifest version with the
installed marker **per course pack**
(`PackManager.packsWithUpdates`), and the merged top-level manifest version is
only a summary (`multi` when the language repos differ) - mixed versions across
language packs are therefore supported. Until 16.12.2026 all language repos
shared one version number; since 17.12.2026 (Ticket #140 / #145) only the
languages with content changes are bumped and released (`de_a1` and `fr_a1` to
1.9.0, all other packs stay at 1.8.0).

**Since 19.12.2026 (Ticket #154):** all eight A1 packs contain the A1 grammar for
every mother tongue (`grammar/grammar_<l1>/grammar_<l1>_a1/`, 7 files each,
56 files total, all `content_status: draft`). All eight packs were therefore
released together as **1.10.0** (releases `a1-v1.10.0`, manifest `contents` now
includes `grammar`); `min_app_version` stays `1.28.0` (older apps install the
packs without using the new grammar files). The app loads them from 1.41.0+84
(Ticket #161).

1. In every **affected** `learn_A_language_packs_<lang>`: bump `packVersion` (and
   `minAppVersion` when the app-side requirements change) in
   `tools/build_packs.dart`, re-run the build and commit the sources plus the
   regenerated `manifest/manifest.json`. Since Ticket #168 each course produces a
   text pack **and** an audio pack; `minAppVersion` is `1.48.0` because older app
   versions neither know the `<lang>_<level>_audio` ID nor survive a text pack
   without audio.
2. Create one GitHub Release per course in the language repo with **both** assets
   (`gh release create <level>-v<version> … build/dist/<level>/pack_<lang>_<level>.zip build/dist/<level>/pack_<lang>_<level>-audio.zip`)
   so the manifest URLs resolve.
3. Push the language repos to `main` – the app only sees a manifest version once
   the release assets exist.
4. In this repository run `dart run tools/build_manifest.dart` and commit
   `manifest/v2/manifest.json`.

Never rebuild a published version – the manifest checksums must match the
uploaded assets.

## App integration (Ticket #108, flat layout Ticket #125)

- Every course (language + level) has its **own Install / Update / Uninstall
  button**; the app compares the manifest version with the installed marker
  version per course. Since Ticket #168 the audio pack has its own row and its
  own marker (`.pack_marker/<lang>_<level>_audio.json`); the mother-tongue role
  installs the text pack only.
- Install = download ZIP → verify size and SHA-256 against the manifest →
  extract into the app documents directory → write a marker
  (`.pack_marker/<lang>_<level>.json`) including the installed file list.
- A pack must place dictionaries in the flat layout
  (`language_dict/<lang>_<category>/…`). App versions < 1.28.0 only understand
  the former double folder, so the manifest declares
  `min_app_version: 1.28.0` and older apps refuse the download.
- Shared audio files can be part of several course packs; uninstall/update only
  removes files that no other installed course uses.
- Markers of the former double layout are invalidated on first start (Ticket
  #125); the affected course is then re-installed from a flat-layout pack.
- User data is never touched by install/uninstall operations.

## License

The code in this repository (build and validator tools) is licensed under the
GNU General Public License v3.0 or later - see `LICENSE`.

The data content (dictionaries, grammar, dialogues, reading texts) is licensed
under CC BY-SA 4.0. Audio licences and attributions: see `NOTICE` in the app
repository (learn_A_language). Open licence questions are documented in
`LICENSES.md` there (Ticket #132).

