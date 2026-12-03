/// The individual green techniques that together make up Eco Mode.
///
/// Every technique can be switched on or off on its own, so an
/// ablation experiment can measure what each one contributes.
/// Normal Mode = none switched on, Eco Mode = all switched on.
enum EcoTechnique {
  /// Lessons, chapters, materials, quizzes and the profile are read
  /// from SQLite (synced once / on pull-to-refresh) instead of live
  /// Firestore listeners and reads.
  localData('LD'),

  /// Materials use the optimised file (eco_file_path, produced by
  /// the Cloud Function) instead of the original upload.
  optimisedMedia('OM'),

  /// Materials are downloaded once, stored on the phone and opened
  /// from there (also offline) instead of streamed on every open.
  offlineCache('OC'),

  /// Automatic quiz-result upload only runs on Wi-Fi
  /// (pull-to-refresh still uploads on any connection).
  wifiOnlySync('WS'),

  /// Videos do not start playing on their own.
  noAutoplay('NA'),

  /// Images are decoded at screen width instead of full resolution.
  imageDownscale('ID'),

  /// Dark theme is forced (instead of following the phone setting).
  darkTheme('DT'),

  /// Page and tab transitions are not animated.
  noAnimations('AN');

  const EcoTechnique(this.code);

  /// Short code used in logs and file names.
  final String code;

  static EcoTechnique? fromName(String value) {
    final v = value.trim().toLowerCase();
    for (final t in EcoTechnique.values) {
      if (t.name.toLowerCase() == v || t.code.toLowerCase() == v) {
        return t;
      }
    }
    return null;
  }
}

/// Which green techniques are active.
class EcoConfig {
  final Set<EcoTechnique> enabled;

  /// True when the configuration was forced for an experiment
  /// (adb intent extra or --dart-define), so the in-app Eco Mode
  /// switch must not change it.
  final bool fromExperiment;

  const EcoConfig._(this.enabled, {this.fromExperiment = false});

  static const EcoConfig normal = EcoConfig._(<EcoTechnique>{});

  static final EcoConfig eco = EcoConfig._(EcoTechnique.values.toSet());

  /// The configuration currently used by the whole app.
  ///
  /// Kept here (not only in AppSettings) so services without a
  /// BuildContext, e.g. SyncService, can read it.
  static EcoConfig current = normal;

  bool has(EcoTechnique t) => enabled.contains(t);

  bool get isNormal => enabled.isEmpty;

  bool get isEco => enabled.length == EcoTechnique.values.length;

  /// 'Normal', 'Eco', or 'Ablation' for any partial configuration.
  /// Written to the performance log and the quiz results.
  String get label => isNormal ? 'Normal' : (isEco ? 'Eco' : 'Ablation');

  /// Two letters per technique in a fixed order (".." when off),
  /// e.g. "LD-OM-OC-..-..-..-DT-..",
  /// so every log row says exactly which techniques were on.
  String get code => EcoTechnique.values
      .map((t) => has(t) ? t.code : '..')
      .join('-');

  /// Parses "all", "none", or a comma-separated list of technique
  /// names or codes, e.g. "localData,darkTheme" or "LD,DT".
  /// A leading "all-" removes techniques from the full set,
  /// e.g. "all-darkTheme" (leave-one-out).
  /// Returns null if the text is empty or contains an unknown name.
  static EcoConfig? parse(String? text, {bool fromExperiment = true}) {
    if (text == null) return null;
    final s = text.trim();
    if (s.isEmpty) return null;

    final lower = s.toLowerCase();
    if (lower == 'none' || lower == 'normal') {
      return EcoConfig._(<EcoTechnique>{}, fromExperiment: fromExperiment);
    }
    if (lower == 'all' || lower == 'eco') {
      return EcoConfig._(
        EcoTechnique.values.toSet(),
        fromExperiment: fromExperiment,
      );
    }

    final Set<EcoTechnique> result;
    String list;
    if (lower.startsWith('all-')) {
      result = EcoTechnique.values.toSet();
      list = s.substring(4);
    } else {
      result = <EcoTechnique>{};
      list = s;
    }

    for (final part in list.split(',')) {
      if (part.trim().isEmpty) continue;
      final t = EcoTechnique.fromName(part);
      if (t == null) return null;
      if (lower.startsWith('all-')) {
        result.remove(t);
      } else {
        result.add(t);
      }
    }

    return EcoConfig._(result, fromExperiment: fromExperiment);
  }
}
