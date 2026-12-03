# EcoLearn – experiment design (baseline + ablation)

This file covers two things:

1. **The baseline:** why Normal Mode is a fair comparison point, and what still has to be justified.
2. **The ablation:** how to measure what each green technique contributes.

---

## 1. The techniques (mode-difference table)

Eco Mode is no longer one switch in the code. It is 7 techniques, and each one can be turned on or off separately (`lib/config/eco_config.dart`). **Normal Mode = all off. Eco Mode = all on.** These are the only differences between the modes. If the code differs anywhere else, that is a bug in the experiment.

| Code | Technique | Normal (off) | Eco (on) | Where in the code | Acts in scenario |
|---|---|---|---|---|---|
| LD | `localData` | Live Firestore listeners and reads (Firestore offline cache on, the Android default) | SQLite, synced once, then on pull-to-refresh | lessons, chapters, quiz, take-quiz and profile pages | all |
| OM | `optimisedMedia` | Original upload (`file_url`) | Optimised file (`eco_file_path`, from the Cloud Function; see MEDIA.md). PDFs get an unchanged copy and audio has no optimised file, so for both the size is the same as the original | `helpers/material_opener.dart` | video, image |
| OC | `offlineCache` | Streamed on every open | Downloaded once, opened from the phone | `helpers/material_opener.dart`, `services/material_cache_service.dart` | video, image, PDF |
| WS | `wifiOnlySync` | Quiz results uploaded on any connection | Automatic upload on Wi-Fi only | `services/sync_service.dart` | quiz on mobile data |
| ID | `imageDownscale` | Image decoded at full resolution | Image decoded at screen width | `screens/image_viewer_page.dart` | image |
| DT | `darkTheme` | Follows the phone setting (Flutter default) | Always dark | `provider/app_settings.dart` | all (OLED only) |
| AN | `noAnimations` | Flutter's default page transition, for every page including the bottom tabs | No transitions | `main.dart`, `helpers/tab_route.dart` | navigation |

OM and OC used to be a single Eco branch. They are now independent, so all four combinations exist (original or optimised, streamed or cached).

**Not a technique: video autoplay.** Autoplay is off in both modes, because that is Chewie's default. An earlier version had autoplay on in Normal Mode and counted turning it off as a green technique (`noAutoplay`). That made the baseline worse than the library default, so it was removed.

---

## 2. Fix #1 – the baseline

### 2.1 What the review of the code found

| Setting in Normal Mode | Framework default? | Risk | Action |
|---|---|---|---|
| Light theme forced, even when the phone is in dark mode | No. Flutter's default is to follow the phone | Inflated the dark-theme saving | **Fixed:** Normal now follows the phone. For measurements, set the phone to light mode |
| Video **autoplay on** | No. Chewie's `autoPlay` defaults to `false` | **Strawman:** Normal switched on something wasteful that the library leaves off | **Fixed:** autoplay off in both modes; `noAutoplay` removed as a technique |
| Custom 300 ms fade + slide on every bottom-tab change | No. This is an extra animation added by the app | Mild strawman for `noAnimations` | **Fixed:** tabs use Flutter's default `MaterialPageRoute` transition, like every other page |
| Images re-downloaded with `http.get` on every open (no disk cache); PDFs streamed on every open | Yes. `http` and `Image.network` have no disk cache | Fair under a "defaults" baseline; open to challenge if real apps usually cache images | Settle it with the survey (2.3) |
| Live Firestore listeners | Yes, and common in Flutter/Firebase tutorials | Fair. Note that Firestore already caches data locally in Normal Mode, so `localData` saves less than "SQLite vs network" suggests | State this in the thesis |
| Optimised files are made by a Cloud Function that was not documented | n/a | **Not reproducible.** An examiner cannot tell how much smaller the files are or why | **Settings documented** in MEDIA.md. Still to do: run `media_report.js` and put the size table in the thesis appendix |

**Other issue (not a baseline problem, but it affects measurements):** `bottom_nav_bar.dart` calls `Navigator.push` on every tab tap, so the route stack grows for the whole session. Memory then keeps rising during long real-world use, such as the usability study. The ablation script restarts the app for every run, so the ablation results are not affected.

### 2.2 Decisions made

- **Autoplay:** option (a). Autoplay is off in both modes (the library default) and is no longer a technique. In the video scenario the script now always presses play.
- **Tab animation:** option (a). Normal Mode tabs use Flutter's default route transition, the same as the rest of the app. `noAnimations` removes only the default animation.

Both choices rest on the framework default, not on the survey. If the survey (2.3) later shows that comparable apps commonly autoplay or use custom transitions, record that, but the framework default remains the safer baseline.

### 2.3 Baseline survey (gives you a defensible "Normal")

The goal is to set every "off" value to what comparable apps actually do, so the baseline does not depend on your own choices.

1. **Sample.** On GitHub, search for terms such as `flutter firebase e-learning`, `flutter firestore quiz app` and `flutter lms`. Inclusion criteria (decide these before you search and report them):
   - uses `cloud_firestore`
   - is a learning, course or quiz app
   - updated in the last 3 years
   - has at least 1 learning-material screen
   
   Take the first 8–10 repositories that meet them. Record the search date and the query.
2. **Checklist per repository.** For each item, record what the code does, with the file and line as evidence:
   - data: live listener, one-off get, or local DB?
   - images: `Image.network`, `cached_network_image`, or something else?
   - video: autoplay? local download?
   - files: downloaded or streamed?
   - theme: fixed light, follows the system, or user choice?
   - custom page or tab animations?
   - background sync rules?
3. **Rule.** The Normal value for each technique is the most common behaviour in the sample. If there is a tie, use the framework default.
4. **Report it** as an appendix table. In the methodology, write a sentence such as: *"Normal Mode reflects the dominant implementation choices observed in N open-source Flutter/Firebase learning applications (Appendix X)."*

If the survey contradicts a current Normal value (for example, most apps use `cached_network_image`), change Normal Mode to match **before** collecting data, and record the change.

### 2.4 Freeze before measuring

1. Finish the decisions in 2.2 and 2.3.
2. Tag the code (for example `git tag v1.0-experiment`).
3. Write down your hypotheses and metrics.
4. Only then collect data. Do not change the app between configurations or repetitions.

---

## 3. Fix #2 – the ablation

### 3.1 Forcing a configuration

The app accepts a configuration at start-up. While one is forced, the in-app Eco Mode switch is ignored.

```bash
# adb (used by the script); -S restarts the app
adb shell am start -S -n com.ecolearn.ecolearn_app/.MainActivity --es eco_config "localData,offlineCache"

# or at build time
flutter run --profile --dart-define=ECO_CONFIG=all-darkTheme
```

Accepted values:

| Value | Meaning |
|---|---|
| `none` | Normal Mode |
| `all` | Eco Mode |
| a list, e.g. `localData,darkTheme` (or the codes `LD,DT`) | only these techniques on |
| `all-<t>`, e.g. `all-darkTheme` | everything except that technique (leave-one-out) |

Every row of `performance_log_v3.csv` now has a `config` column. For example, `LD-..-OC-..-..-..-..` means `localData` and `offlineCache` were on. (Logs made before `noAutoplay` was removed have 8 parts; do not mix them with new data.)

### 3.2 Only test the techniques that act in a scenario

Testing a technique in a scenario where it does nothing only adds runs.

| Scenario | Techniques to test |
|---|---|
| Video (`ecolearn_ablation.ps1`, default) | LD, OM, OC, DT, AN |
| Image (needs its own tap coordinates) | LD, OM, OC, ID, DT, AN |
| Quiz on mobile data | LD, WS, DT, AN |

### 3.3 Design

The video scenario with the `Full` design has 12 configurations:
- 1 baseline
- 5 one-on configurations
- 5 leave-one-out configurations
- full Eco

With 10 repeats of 60 s each, that is 120 runs, about 3 hours including app start-up and navigation (plus 12 warm-up runs). If that is too long, `-Design OneOn` (7 configurations) also works.

What the two kinds of configuration tell you:
- **One-on** (technique alone vs baseline): what the technique saves on its own.
- **Leave-one-out** (Eco vs Eco without it): what the technique adds inside Eco Mode.

If the two disagree, the techniques overlap. For example, once the file is cached, a smaller file matters less. This is a finding worth reporting.

### 3.4 Protocol

1. Install a **profile** build. Log in once.
2. Phone conditions:
   - **light** system theme
   - auto-brightness off, and the same brightness for every run (the script sets it)
   - other apps closed, no notifications (Do Not Disturb on)
   - the same Wi-Fi for every run
   - battery 60–90 %
3. Run `.\ecolearn_ablation.ps1 -Repeats 10 -Duration 60`. The script then:
   - does one unrecorded **warm-up** per configuration, so SQLite, the Firestore cache and both cached file versions exist before measuring; every measured run is then a "warm" run
   - shuffles the configurations within each repetition (**blocked randomisation**, fixed seed), so battery and temperature drift spread evenly
   - resets `batterystats` before each run and reads the app's **estimated** mAh afterwards
4. Check one `adb shell dumpsys batterystats` output by hand to confirm the script reads the right line. The format differs between Android versions.
5. Analyse:
   ```
   python analyse_ablation.py automated_results\Ablation_Summary_....csv --applog automated_results\Ablation_AppLog_....csv
   ```
   This gives means, SDs, Kruskal–Wallis, Mann–Whitney with Holm correction, Cliff's delta, the "do the savings add up?" check, and one chart per metric.

### 3.5 Limits to state in the thesis

- Estimated mAh comes from Android's power model, not from a meter. Treat it as a relative comparison between configurations, not as absolute energy.
- The script sets the phone to "unplugged" so batterystats keeps counting, but the phone is still powered over USB. Measure **battery %** drain separately: wireless adb or no cable, 60 minutes or more per mode, same start level.
- The results come from 1 device. Add a low-end device if you can.
- These are **warm** runs. The first download or first sync is a separate, one-off cost. Report it separately: `-NoWarmUp` in `ecolearn_measure.ps1`, or the `Download Material` rows in the app log.
- SQLite keeps one `local_path` per material, so when both file versions are cached, the sync only cleans up the last one. This does not affect measurements, but delete the app data before the usability study.
