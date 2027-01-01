"""
Analyse an EcoLearn ablation run (output of ecolearn_ablation.ps1).

Usage:
    python analyse_ablation.py automated_results/Ablation_Summary_....csv
    python analyse_ablation.py <summary.csv> --applog <Ablation_AppLog_....csv>

Needs: pandas, scipy (pip install pandas scipy). matplotlib is optional
(for the chart).

What it reports, per metric (CPU %, memory PSS, estimated energy):
  1. Mean, SD and n per configuration, and % change vs the baseline.
  2. Kruskal-Wallis test across all configurations (does anything differ?).
  3. One-on effects: each technique alone vs the baseline
     ("what does this technique save on its own?").
  4. Leave-one-out effects: full Eco vs Eco without this technique
     ("what does this technique add inside Eco Mode?").
     Both use Mann-Whitney U with Holm correction, and Cliff's delta
     as effect size (|d| < 0.147 negligible, < 0.33 small,
     < 0.474 medium, otherwise large; Romano et al., 2006).
  5. Interaction check: the sum of the one-on savings vs the
     measured saving of full Eco Mode. A big gap means techniques
     overlap (or reinforce each other), so their savings do not add up.

Non-parametric tests are used because 10 runs per configuration are
too few to rely on normality. Report the test you used in the thesis.
"""

import argparse
import sys
from pathlib import Path

import pandas as pd
from scipy import stats

METRICS = {
    "CPU_Avg_Percent": "App CPU (%)",
    "Device_CPU_Avg_Percent": "Device CPU (%, includes video decoding)",
    "PSS_Avg_KB": "Memory PSS (KB)",
    "Est_Energy_mAh": "Estimated energy (mAh)",
    "Nav_CPU_Avg_Percent": "Navigation: app CPU (%)",
    "Nav_Device_CPU_Avg_Percent": "Navigation: device CPU (%)",
    "Nav_PSS_Avg_KB": "Navigation: memory PSS (KB)",
    "Nav_Est_Energy_mAh": "Navigation: estimated energy (mAh)",
}


def md(table, index=True):
    """Markdown table; plain text if 'tabulate' is not installed."""
    try:
        return table.to_markdown(index=index)
    except ImportError:
        return "```\n" + table.to_string(index=index) + "\n```"


def cliffs_delta(a, b):
    """Cliff's delta: P(a > b) - P(a < b). Negative = a is lower."""
    a, b = list(a), list(b)
    if not a or not b:
        return float("nan")
    gt = sum(1 for x in a for y in b if x > y)
    lt = sum(1 for x in a for y in b if x < y)
    return (gt - lt) / (len(a) * len(b))


def magnitude(d):
    d = abs(d)
    if d != d:  # NaN
        return ""
    if d < 0.147:
        return "negligible"
    if d < 0.33:
        return "small"
    if d < 0.474:
        return "medium"
    return "large"


def holm(pvalues):
    """Holm-Bonferroni adjusted p-values (same order as input)."""
    m = len(pvalues)
    order = sorted(range(m), key=lambda i: pvalues[i])
    adjusted = [0.0] * m
    running = 0.0
    for rank, i in enumerate(order):
        value = min(1.0, (m - rank) * pvalues[i])
        running = max(running, value)
        adjusted[i] = running
    return adjusted


def compare(df, metric, pairs):
    """pairs: list of (label, config_a, config_b). Tests a vs b."""
    rows = []
    for label, ca, cb in pairs:
        a = df.loc[df.Config == ca, metric].dropna()
        b = df.loc[df.Config == cb, metric].dropna()
        if len(a) < 2 or len(b) < 2:
            continue
        p = stats.mannwhitneyu(a, b, alternative="two-sided").pvalue
        d = cliffs_delta(a, b)
        mean_b = b.mean()
        rows.append({
            "technique": label,
            "compared": f"{ca} vs {cb}",
            "mean_a": a.mean(),
            "mean_b": mean_b,
            "change_%": (a.mean() - mean_b) / mean_b * 100 if mean_b else float("nan"),
            "p": p,
            "cliffs_delta": d,
            "effect": magnitude(d),
        })
    out = pd.DataFrame(rows)
    if not out.empty:
        out["p_holm"] = holm(out["p"].tolist())
    return out


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("summary", help="Ablation_Summary_*.csv")
    parser.add_argument("--applog", help="Ablation_AppLog_*.csv (optional)")
    parser.add_argument("--out", default=None, help="output folder")
    args = parser.parse_args()

    df = pd.read_csv(args.summary)
    out_dir = Path(args.out) if args.out else Path(args.summary).with_suffix("")
    out_dir.mkdir(parents=True, exist_ok=True)

    configs = list(dict.fromkeys(df.Config))
    if "none" not in configs or "all" not in configs:
        sys.exit("The summary needs both 'none' and 'all' configurations.")

    one_on = [c for c in configs if c not in ("none", "all") and not c.startswith("all-")]
    loo = [c for c in configs if c.startswith("all-")]

    report = ["# EcoLearn ablation results", ""]
    report.append(f"Runs: {len(df)}  |  configurations: {len(configs)}  |  "
                  f"repeats: {df.Repeat.max()}")
    report.append("")

    for metric, name in METRICS.items():
        if metric not in df or df[metric].dropna().empty:
            report += [f"## {name}", "", "No data.", ""]
            continue

        report += [f"## {name}", ""]

        # 1. Descriptives
        desc = (df.groupby("Config")[metric]
                  .agg(["count", "mean", "std"])
                  .reindex(configs))
        base = desc.loc["none", "mean"]
        desc["change_vs_baseline_%"] = (desc["mean"] - base) / base * 100
        desc.to_csv(out_dir / f"{metric}_descriptives.csv")
        report += ["### Per configuration", "", md(desc.round(3)), ""]

        # 2. Omnibus
        groups = [g[metric].dropna() for _, g in df.groupby("Config")]
        groups = [g for g in groups if len(g) > 1]
        if len(groups) > 1:
            h, p = stats.kruskal(*groups)
            report += [f"Kruskal-Wallis: H = {h:.2f}, p = {p:.4g}", ""]

        # 3. One-on
        if one_on:
            res = compare(df, metric, [(c, c, "none") for c in one_on])
            res.to_csv(out_dir / f"{metric}_one_on.csv", index=False)
            report += ["### Each technique alone vs baseline (none)", "",
                       md(res.round(4), index=False), ""]

        # 4. Leave-one-out
        if loo:
            res = compare(df, metric,
                          [(c[4:], "all", c) for c in loo])
            res.to_csv(out_dir / f"{metric}_leave_one_out.csv", index=False)
            report += ["### Full Eco vs Eco without the technique", "",
                       "(negative change = the technique lowers the metric "
                       "inside Eco Mode)", "",
                       md(res.round(4), index=False), ""]

        # 5. Interaction check
        if one_on:
            singles = sum(desc.loc[c, "mean"] - base for c in one_on)
            total = desc.loc["all", "mean"] - base
            report += [
                "### Do the savings add up?", "",
                f"- Sum of one-on changes: {singles:.3f}",
                f"- Measured change of full Eco: {total:.3f}",
                f"- Difference: {total - singles:.3f} "
                "(near 0 = techniques act independently; otherwise "
                "they overlap or interact, so report the leave-one-out "
                "results as each technique's contribution inside Eco Mode)",
                "",
            ]

        # Chart (optional)
        try:
            import matplotlib
            matplotlib.use("Agg")
            import matplotlib.pyplot as plt

            if one_on:
                changes = desc.loc[one_on + ["all"], "change_vs_baseline_%"]
                fig, ax = plt.subplots(figsize=(7, 3.5))
                ax.barh(changes.index[::-1], changes.values[::-1], color="#3a7d44")
                ax.axvline(0, color="black", linewidth=0.8)
                ax.set_xlabel(f"{name}: change vs baseline (%)")
                ax.set_title("Each technique alone, and full Eco Mode")
                fig.tight_layout()
                fig.savefig(out_dir / f"{metric}_one_on.png", dpi=200)
                plt.close(fig)
        except ImportError:
            pass

    # App log (network bytes, execution time per operation)
    if args.applog:
        log = pd.read_csv(args.applog)
        for col in ("rx_bytes", "tx_bytes"):
            log.loc[log[col] < 0, col] = pd.NA
        app = (log.groupby(["config", "operation"])
                  [["load_time_ms", "rx_bytes", "tx_bytes", "memory_rss_kb"]]
                  .agg(["count", "mean", "std"]))
        app.to_csv(out_dir / "applog_by_config.csv")
        report += ["## App log (per operation)", "",
                   "See applog_by_config.csv. Note: these rows are per "
                   "operation, not per run.", ""]

    (out_dir / "report.md").write_text("\n".join(report), encoding="utf-8")
    print("\n".join(report))
    print(f"\nFiles written to: {out_dir}")


if __name__ == "__main__":
    main()
