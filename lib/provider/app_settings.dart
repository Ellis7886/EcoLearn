import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/eco_config.dart';

class AppSettings extends ChangeNotifier with WidgetsBindingObserver {

  static const MethodChannel _channel = MethodChannel('ecolearn/metrics');

  /// Set with: flutter run --profile --dart-define=ECO_CONFIG=all-darkTheme
  static const String _dartDefineConfig =
      String.fromEnvironment('ECO_CONFIG');

  /// The user's Eco Mode switch (stored in SharedPreferences).
  bool _ecoSwitch = false;

  /// Configuration forced for an experiment, or null.
  final EcoConfig? _experiment;

  AppSettings({EcoConfig? experiment}) : _experiment = experiment {
    _apply();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Reads an experiment configuration before the app starts:
  ///   1. adb intent extra:  --es eco_config "localData,darkTheme"
  ///   2. --dart-define=ECO_CONFIG=...
  /// Returns null for a normal run (the Eco Mode switch decides).
  static Future<EcoConfig?> readExperimentConfig() async {
    try {
      final fromIntent =
          await _channel.invokeMethod<String>('getExperimentConfig');
      final parsed = EcoConfig.parse(fromIntent);
      if (parsed != null) return parsed;
      if (fromIntent != null && fromIntent.trim().isNotEmpty) {
        debugPrint('Unknown eco_config "$fromIntent" - ignored.');
      }
    } catch (_) {
      // Not on Android or channel missing: fall through.
    }
    return EcoConfig.parse(_dartDefineConfig);
  }

  /// The techniques currently active.
  EcoConfig get config => EcoConfig.current;

  /// True when an experiment forced the configuration; the Eco Mode
  /// switch is then shown but cannot change anything.
  bool get experimentLocked => _experiment != null;

  /// Shown on the Eco Mode switch and the mode badges.
  /// Any configuration with at least one technique counts as "on".
  bool get ecoMode => !config.isNormal;

  /// localData technique: SQLite instead of live Firestore.
  bool get useLocalData => config.has(EcoTechnique.localData);

  /// 'Normal', 'Eco' or 'Ablation'.
  String get modeLabel => config.label;

  /// The theme shown on screen.
  ///
  ///   - darkTheme technique ON  -> always dark (dark pixels use
  ///                                less power on OLED screens)
  ///   - darkTheme technique OFF -> follows the phone's own setting,
  ///                                which is the Flutter default
  ///                                (ThemeMode.system).
  /// For measurements, set the phone to light mode so that the
  /// "off" condition is always light.
  bool get darkTheme {
    if (config.has(EcoTechnique.darkTheme)) return true;
    return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
  }

  void _apply() {
    EcoConfig.current =
        _experiment ?? (_ecoSwitch ? EcoConfig.eco : EcoConfig.normal);
  }

  Future<void> loadSettings() async {

    final prefs = await SharedPreferences.getInstance();

    _ecoSwitch = prefs.getBool('ecoMode') ?? false;

    _apply();
    notifyListeners();
  }

  Future<void> toggleEcoMode(bool value) async {

    if (experimentLocked) {
      debugPrint('Experiment configuration active - switch ignored.');
      return;
    }

    _ecoSwitch = value;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setBool(
      'ecoMode',
      value,
    );

    _apply();
    notifyListeners();
  }

  // Rebuild when the phone switches between light and dark mode.
  @override
  void didChangePlatformBrightness() {
    if (!config.has(EcoTechnique.darkTheme)) notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
