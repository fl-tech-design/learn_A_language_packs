# learn_A_language_packs

Language pack repository for the **learn_a_language** Flutter app
(see [learn_a_language](https://github.com/fl-tech-design/learn_a_language)).

This repository holds the **sources** for all course language packs and the
**tooling** that turns them into versioned, SHA-256-signed download packages.

## Why separate packs?

- The app bundle stays small – no language data ships with the app.
- Languages can be **installed and uninstalled** on demand by the user.
- Every pack download is **verified** against a SHA-256 checksum published in
  the central manifest before it is extracted.

## Repository layout

```
learn_A_language_packs/
├── language_dict/<lang>/      ONE main folder per language. Inside: one folder
│                              per category (`<lang>_verbs/`, `<lang>_adjectives/`,
│                              …), inside that one folder per CEFR level
│                              (`<lang>_verbs_a1/`, …). See below.
├── audio/<lang>/              Audio files; relative paths are identical to the
│                              `audio` field entries inside the dictionary JSONs
├── grammar/grammar_<lang>/    Grammar documents (de, es, fr)
├── tools/build_packs.dart     Build pipeline: creates the ZIPs + manifest.json
├── dist/packs-v<version>/     Versioned, immutable pack ZIPs (committed)
├── manifest/manifest.json     Central manifest with SHA-256 sums + URLs
└── README.md
```

Language codes: `de`, `en`, `fr`, `es`, `el`, `ru`, `it`, `pt`.

### Dictionary structure (Ticket #87)

Every language has exactly ONE main folder `language_dict/<lang>/`. Inside it
there is one folder per **category** (`<lang>_verbs/`, `<lang>_adjectives/`, …)
and inside that one folder per **CEFR level** (`<lang>_verbs_a1/`, …):

```
language_dict/de/
├── de_verbs/de_verbs_a1/de_to_be.json
└── de_adjectives/de_adjectives_a1.json
```

The build pipeline copies the whole language main folder, so new category
folders are packed automatically – no change to `tools/build_packs.dart`
needed when a category is added.

### Adjectives (Ticket #88)

Adjectives are not conjugated, so one file per lemma would be pure overhead:
every language and CEFR level gets **one collection file** inside its category
folder. There is no level sub-folder here – that rule applies to verbs only.

```
language_dict/de/de_adjectives/de_adjectives_a1.json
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
language_dict/de/de_nouns/de_nouns_a1.json
language_dict/de/de_functions/de_functions_a1.json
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

## Pack format

Per language the build pipeline creates a ZIP named
`lal-pack-<lang>-<version>.zip` (e.g. `lal-pack-de-1.0.0.zip`) with the
following contents:

```
lal-pack-<lang>-<version>.zip
├── pack.json                  Pack metadata (see below)
├── language_dict/<lang>/      Language main folder (categories + levels)
├── audio/<lang>/              Audio files
└── grammar/grammar_<lang>/    Grammar (only if present for that language)
```

### pack.json

```json
{
  "id": "de",
  "version": "1.0.0",
  "schema_version": 1,
  "contents": ["language_dict", "audio", "grammar"],
  "license": "See repository / app license"
}
```

- `id` – ISO 639-1 language code, also used for all file paths.
- `version` – pack version (matches the release tag).
- `schema_version` – format version of this pack.json (currently 1).
- `contents` – list of directories included in this pack.
- `license` – license/usage note for the contained data.

## Manifest (manifest.json)

Generated by `tools/build_packs.dart`; one entry per language:

```json
{
  "schema_version": 1,
  "version": "1.0.0",
  "packs": [
    {
      "id": "de",
      "version": "1.0.0",
      "url": "https://raw.githubusercontent.com/fl-tech-design/learn_A_language_packs/main/dist/packs-v1.0.0/lal-pack-de-1.0.0.zip",
      "size_bytes": 28123456,
      "sha256": "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
      "min_app_version": "1.13.0",
      "contents": ["language_dict", "audio", "grammar"]
    }
  ]
}
```

Download URLs are **immutable**: they point to versioned paths under
`dist/packs-v<version>/` in this repository's `main` branch. Existing versions
are never overwritten – a new release lives in a new directory.

## Hosting

All artifacts are served directly from this repository **via GitHub's raw
content CDN** – there is **no GitHub Pages deployment** involved:

- Manifest:
  `https://raw.githubusercontent.com/fl-tech-design/learn_A_language_packs/main/manifest/manifest.json`
- Packs: `https://raw.githubusercontent.com/fl-tech-design/learn_A_language_packs/main/dist/packs-v<version>/lal-pack-<lang>-<version>.zip`

Because the URLs point at plain files in the `main` branch, a release only
needs to be **committed and pushed** – no separate hosting/deployment step or
service is required. Git itself acts as the immutability and distribution
layer: every pack stays readable at its versioned path forever.

## Building

Requirements: Dart SDK plus `zip` and `sha256sum` (available on Linux/macOS).

```bash
dart run tools/build_packs.dart
```

The script writes the finished ZIPs to `dist/packs-v<version>/` (committed to
this repository) and regenerates `manifest/manifest.json`. Temporary staging
files live under `build/` (git-ignored).

## Versioning / Releasing

1. Bump `packVersion` in `tools/build_packs.dart` and re-run the build.
2. Commit `dist/packs-v<version>/`, the updated `manifest/manifest.json` and
   the script changes to the `main` branch.
3. The app reads the manifest from
   `https://raw.githubusercontent.com/fl-tech-design/learn_A_language_packs/main/manifest/manifest.json`.

## App integration (planned)

- On first start the app shows a notice that language packs must be installed
  before learning can begin.
- The language picker shows an **Install** button for languages whose pack is
  not installed yet, and an uninstall option for installed packs.
- Install = download ZIP → verify SHA-256 against the manifest → extract into
  the app documents directory.
- User data is never touched by install/uninstall operations.
