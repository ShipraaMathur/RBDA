#!/usr/bin/env python3
"""Make the report figures from the query results in analysis/results/.

Usage (needs matplotlib: pip install matplotlib):
    python3 analysis/make_figures.py

Writes PNG files (200 dpi) to analysis/figures/. Every percentage is the
change from the matched normal-weather baseline (same borough, year, month,
day type and hour of day), as described in the project README.
"""
import csv
import os

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.colors import LinearSegmentedColormap  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(HERE, "results")
FIGURES = os.path.join(HERE, "figures")

# Colors: categorical slots 1-3 in fixed order, text inks, and a blue-gray-red
# diverging ramp for decreases and increases.
BLUE, ORANGE, AQUA = "#257de0", "#f47230", "#00b894"
BLUE_LIGHT = "#84b9f3"
TEXT, TEXT_2, GRID, ZERO = "#191919", "#666666", "#e6e6e6", "#9c9c9c"
DIVERGING = LinearSegmentedColormap.from_list(
    "blue_gray_red", ["#1757ac", "#6aabf1", "#efefef", "#f08a8b", "#b8282a"])

CATEGORIES = ["rainy", "snowy", "very_hot", "very_cold"]
CATEGORY_LABELS = {"rainy": "Rainy", "snowy": "Snowy",
                   "very_hot": "Very hot\n(30 C or above)",
                   "very_cold": "Very cold\n(-5 C or below)"}
BASELINE_NOTE = ("Change from comparable normal-weather hours "
                 "(same borough, year, month, day type and hour), NYC 2023-2024")

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 10,
    "text.color": TEXT,
    "axes.labelcolor": TEXT_2,
    "axes.edgecolor": ZERO,
    "xtick.color": TEXT_2,
    "ytick.color": TEXT_2,
    "axes.titlesize": 13,
    "axes.titleweight": "bold",
    "axes.titlelocation": "left",
    "legend.frameon": False,
    "figure.dpi": 100,
})


def read(name):
    """Rows of a result file as dictionaries."""
    with open(os.path.join(RESULTS, name), newline="") as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def num(value):
    """Float from a result cell, or None when the cell is empty."""
    value = (value or "").strip()
    return float(value) if value not in ("", "NULL", "null") else None


def style(ax, grid_axis="y"):
    """Recessive axes: no top or right spine, light grid behind the marks."""
    for side in ("top", "right"):
        ax.spines[side].set_visible(False)
    ax.grid(axis=grid_axis, color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)
    ax.tick_params(length=0)


def zero_line(ax, horizontal=True):
    if horizontal:
        ax.axhline(0, color=ZERO, linewidth=1)
    else:
        ax.axvline(0, color=ZERO, linewidth=1)


def pct_formatter(ax, axis="y"):
    fmt = matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:+.0f}%" if v else "0%")
    (ax.yaxis if axis == "y" else ax.xaxis).set_major_formatter(fmt)


def title(fig, ax, heading, subtitle=BASELINE_NOTE):
    ax.set_title(heading, pad=26)
    ax.text(0, 1.02, subtitle, transform=ax.transAxes, fontsize=9, color=TEXT_2,
            va="bottom")


def save(fig, name):
    os.makedirs(FIGURES, exist_ok=True)
    path = os.path.join(FIGURES, name)
    fig.savefig(path, dpi=200, bbox_inches="tight", facecolor="white")
    plt.close(fig)
    print("wrote", os.path.relpath(path, os.path.dirname(HERE)))


def bar_labels(ax, bars, values, color=TEXT, fontsize=8.5, decimals=1):
    """Value labels at the end of each bar, outside the bar."""
    for bar, value in zip(bars, values):
        if value is None:
            continue
        offset = 3 if value >= 0 else -3
        ax.annotate(f"{value:+.{decimals}f}%", (bar.get_x() + bar.get_width() / 2, value),
                    xytext=(0, offset), textcoords="offset points",
                    ha="center", va="bottom" if value >= 0 else "top",
                    fontsize=fontsize, color=color)


# ---------------------------------------------------------------------------
# Figure 1: effect of each weather category on Citi Bike, subway and 911
# ---------------------------------------------------------------------------
def fig_weather_effects():
    rows = {r["weather_category"]: r for r in read("q01_category_summary.tsv")}
    series = [("Citi Bike trips", "citibike_pct", BLUE),
              ("Subway entries", "subway_pct", ORANGE),
              ("Public 911 calls", "calls_public_pct", AQUA)]
    fig, ax = plt.subplots(figsize=(9, 5))
    width, gap = 0.26, 0.02
    xs = range(len(CATEGORIES))
    for i, (label, col, color) in enumerate(series):
        values = [num(rows[c][col]) for c in CATEGORIES]
        pos = [x + (i - 1) * (width + gap) for x in xs]
        bars = ax.bar(pos, values, width, color=color, label=label)
        bar_labels(ax, bars, values)
    style(ax)
    zero_line(ax)
    pct_formatter(ax)
    ax.set_xticks(list(xs))
    ax.set_xticklabels([CATEGORY_LABELS[c] for c in CATEGORIES])
    ax.set_ylim(-60, 10)
    ax.legend(loc="lower right", ncol=3, bbox_to_anchor=(1, -0.28))
    title(fig, ax, "Rain, snow and cold halve Citi Bike use; the subway and 911 change little")
    save(fig, "fig1_weather_effects.png")


# ---------------------------------------------------------------------------
# Figure 2: change in each kind of 911 call (diverging heat map)
# ---------------------------------------------------------------------------
def fig_911_mix():
    rows = {r["weather_category"]: r for r in read("q01_category_summary.tsv")}
    measures = [("All calls", "calls_total_pct"),
                ("Public (not officer-initiated)", "calls_public_pct"),
                ("Urgent (critical or serious)", "calls_urgent_pct"),
                ("Medical (ambulance cases)", "calls_medical_pct"),
                ("Vehicle accidents", "calls_vehicle_accident_pct"),
                ("Outdoor incidents", "calls_outdoor_pct")]
    data = [[num(rows[c][col]) for c in CATEGORIES] for _, col in measures]
    fig, ax = plt.subplots(figsize=(8.5, 4.6))
    image = ax.imshow(data, cmap=DIVERGING, vmin=-25, vmax=25, aspect="auto")
    for i, row in enumerate(data):
        for j, value in enumerate(row):
            ax.text(j, i, f"{value:+.1f}%", ha="center", va="center", fontsize=10,
                    color="white" if abs(value) >= 15 else TEXT)
    ax.set_xticks(range(len(CATEGORIES)))
    ax.set_xticklabels([CATEGORY_LABELS[c] for c in CATEGORIES])
    ax.set_yticks(range(len(measures)))
    ax.set_yticklabels([m for m, _ in measures])
    ax.tick_params(length=0)
    ax.set_xticks([x - 0.5 for x in range(1, len(CATEGORIES))], minor=True)
    ax.set_yticks([y - 0.5 for y in range(1, len(measures))], minor=True)
    ax.grid(which="minor", color="white", linewidth=2)
    for spine in ax.spines.values():
        spine.set_visible(False)
    bar = fig.colorbar(image, ax=ax, fraction=0.035, pad=0.02)
    bar.outline.set_visible(False)
    bar.ax.tick_params(length=0, labelsize=8.5, colors=TEXT_2)
    bar.ax.yaxis.set_major_formatter(
        matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:+.0f}%" if v else "0%"))
    title(fig, ax, "Total 911 volume barely changes, but the mix of calls does")
    save(fig, "fig2_911_call_mix.png")


# ---------------------------------------------------------------------------
# Figure 3: rain intensity (dose-response)
# ---------------------------------------------------------------------------
def fig_rain_intensity():
    rows = [r for r in read("q05_precip_intensity.tsv") if r["weather_category"] == "rainy"]
    rows.sort(key=lambda r: int(r["intensity_order"]))
    labels = {"none": "Drizzle\n(code only)", "light": "Light\n(< 2.5 mm/h)",
              "moderate": "Moderate\n(2.5-7.6 mm/h)", "heavy": "Heavy\n(>= 7.6 mm/h)"}
    xs = list(range(len(rows)))
    series = [("Citi Bike trips", "citibike_pct", BLUE),
              ("Subway entries", "subway_pct", ORANGE),
              ("Vehicle accident calls", "calls_vehicle_accident_pct", AQUA)]
    fig, ax = plt.subplots(figsize=(8.5, 5))
    for label, col, color in series:
        values = [num(r[col]) for r in rows]
        ax.plot(xs, values, color=color, linewidth=2, marker="o", markersize=7,
                markeredgecolor="white", markeredgewidth=2)
        ax.annotate(f"{label}  {values[-1]:+.0f}%", (xs[-1], values[-1]),
                    xytext=(10, 0), textcoords="offset points", va="center",
                    fontsize=9.5, color=TEXT)
    style(ax)
    zero_line(ax)
    pct_formatter(ax)
    ax.set_xticks(xs)
    ax.set_xticklabels([f"{labels[r['precip_intensity']]}\n{int(r['borough_hours']):,} h"
                        for r in rows])
    ax.set_xlim(-0.3, len(rows) - 0.4)
    ax.set_ylim(-85, 35)
    title(fig, ax, "Heavier rain removes more bike trips and brings more accident calls")
    save(fig, "fig3_rain_intensity.png")


# ---------------------------------------------------------------------------
# Figure 4: temperature bands (dry hours)
# ---------------------------------------------------------------------------
def fig_temperature():
    rows = [r for r in read("q06_temperature_bands.tsv") if int(r["borough_hours"]) >= 50]
    rows.sort(key=lambda r: int(r["temp_band_c"]))
    xs = [int(r["temp_band_c"]) + 2.5 for r in rows]
    fig, ax = plt.subplots(figsize=(9, 5))
    ax.axvspan(min(xs) - 3, -5, color="#eef4fc", zorder=0)
    ax.axvspan(30, max(xs) + 3, color="#fdf0ec", zorder=0)
    ax.text(-5 - 0.4, 22, "very cold", ha="right", fontsize=8.5, color=TEXT_2)
    ax.text(30 + 0.4, 22, "very hot", ha="left", fontsize=8.5, color=TEXT_2)
    series = [("Citi Bike trips", "citibike_pct", BLUE),
              ("Medical 911 calls", "calls_medical_pct", ORANGE)]
    for label, col, color in series:
        values = [num(r[col]) for r in rows]
        ax.plot(xs, values, color=color, linewidth=2, marker="o", markersize=7,
                markeredgecolor="white", markeredgewidth=2, label=label)
    style(ax)
    zero_line(ax)
    pct_formatter(ax)
    ax.set_xticks([int(r["temp_band_c"]) for r in rows] + [int(rows[-1]["temp_band_c"]) + 5])
    ax.xaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:.0f} C"))
    ax.set_xlabel("Temperature (5 C bands, dry hours only)")
    ax.set_xlim(min(xs) - 3, max(xs) + 3)
    ax.set_ylim(-65, 25)
    ax.legend(loc="lower right")
    title(fig, ax, "Cold cuts cycling steadily; heat above 30 C raises medical calls")
    save(fig, "fig5_temperature.png")


# ---------------------------------------------------------------------------
# Figure 5: borough differences (two heat maps)
# ---------------------------------------------------------------------------
def fig_boroughs():
    rows = read("q02_by_borough.tsv")
    names = {"MN": "Manhattan", "BK": "Brooklyn", "QN": "Queens", "BX": "Bronx",
             "SI": "Staten Island"}
    panels = [("Citi Bike trips", "citibike_pct", ["MN", "BK", "QN", "BX"], 60),
              ("Subway entries", "subway_pct", ["MN", "BK", "QN", "BX", "SI"], 12)]
    fig, axes = plt.subplots(1, 2, figsize=(12, 4.2),
                             gridspec_kw={"width_ratios": [4, 4], "wspace": 0.45})
    for ax, (label, col, boroughs, limit) in zip(axes, panels):
        lookup = {(r["borough_code"], r["weather_category"]): num(r[col]) for r in rows}
        data = [[lookup[(b, c)] for c in CATEGORIES] for b in boroughs]
        image = ax.imshow(data, cmap=DIVERGING, vmin=-limit, vmax=limit, aspect="auto")
        for i, row in enumerate(data):
            for j, value in enumerate(row):
                ax.text(j, i, f"{value:+.1f}%", ha="center", va="center", fontsize=9.5,
                        color="white" if abs(value) >= 0.6 * limit else TEXT)
        ax.set_xticks(range(len(CATEGORIES)))
        ax.set_xticklabels(["Rainy", "Snowy", "Very hot", "Very cold"], fontsize=9)
        ax.set_yticks(range(len(boroughs)))
        ax.set_yticklabels([names[b] for b in boroughs])
        ax.tick_params(length=0)
        ax.set_xticks([x - 0.5 for x in range(1, len(CATEGORIES))], minor=True)
        ax.set_yticks([y - 0.5 for y in range(1, len(boroughs))], minor=True)
        ax.grid(which="minor", color="white", linewidth=2)
        for spine in ax.spines.values():
            spine.set_visible(False)
        ax.set_title(label, fontsize=11, pad=8)
        bar = fig.colorbar(image, ax=ax, fraction=0.04, pad=0.03)
        bar.outline.set_visible(False)
        bar.ax.tick_params(length=0, labelsize=8, colors=TEXT_2)
        bar.ax.yaxis.set_major_formatter(
            matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:+.0f}%" if v else "0%"))
    fig.suptitle("Manhattan cycling reacts most to rain; Bronx and Staten Island subway to cold",
                 x=0.125, ha="left", fontsize=13, fontweight="bold", y=1.1)
    fig.text(0.125, 0.985, BASELINE_NOTE + ".\nVery hot is 30 C or above, very cold -5 C or below. "
             "The two panels use different color scales.",
             fontsize=9, color=TEXT_2, ha="left")
    save(fig, "fig7_boroughs.png")


# ---------------------------------------------------------------------------
# Figure 6: rain by time of day, weekday vs weekend (small multiples)
# ---------------------------------------------------------------------------
def fig_time_of_day():
    rows = [r for r in read("q03_by_day_part.tsv") if r["weather_category"] == "rainy"]
    parts = ["overnight", "am_peak", "midday", "pm_peak", "evening"]
    part_labels = ["Overnight\n0-5", "Morning peak\n6-9", "Midday\n10-15",
                   "Evening peak\n16-19", "Evening\n20-23"]
    lookup = {(r["day_type"], r["day_part"]): r for r in rows}
    fig, axes = plt.subplots(1, 2, figsize=(12, 4.6), sharey=False,
                             gridspec_kw={"wspace": 0.25})
    panels = [("Citi Bike trips", "citibike_pct", (-70, 0)),
              ("Subway entries", "subway_pct", (-11, 0))]
    width, gap = 0.38, 0.03
    for ax, (label, col, ylim) in zip(axes, panels):
        for k, (day_type, name, color) in enumerate(
                [("weekday", "Weekday", BLUE), ("weekend_holiday", "Weekend or holiday", ORANGE)]):
            values = [num(lookup[(day_type, p)][col]) for p in parts]
            pos = [x + (k - 0.5) * (width + gap) for x in range(len(parts))]
            bars = ax.bar(pos, values, width, color=color, label=name)
            bar_labels(ax, bars, values, fontsize=8,
                       decimals=0 if label.startswith("Citi") else 1)
        style(ax)
        zero_line(ax)
        pct_formatter(ax)
        ax.set_ylim(ylim[0], 2 if label.startswith("Subway") else 5)
        ax.set_xticks(range(len(parts)))
        ax.set_xticklabels(part_labels, fontsize=8.5)
        ax.set_title(label, fontsize=11, pad=8)
    axes[0].legend(loc="lower left", ncol=2, bbox_to_anchor=(0, -0.3))
    fig.suptitle("In rain, weekend and leisure trips drop more than weekday commutes",
                 x=0.125, ha="left", fontsize=13, fontweight="bold", y=1.04)
    fig.text(0.125, 0.965, "Rainy hours only. " + BASELINE_NOTE, fontsize=9,
             color=TEXT_2, ha="left")
    save(fig, "fig8_rain_time_of_day.png")


# ---------------------------------------------------------------------------
# Figure 7: mode shift (bike trips per 1,000 subway entries)
# ---------------------------------------------------------------------------
def fig_mode_shift():
    rows = [r for r in read("q07_mode_shift.tsv") if r["weather_category"] == "rainy"]
    order = ["ALL", "MN", "BK", "QN", "BX"]
    names = {"ALL": "All four\nboroughs", "MN": "Manhattan", "BK": "Brooklyn",
             "QN": "Queens", "BX": "Bronx"}
    lookup = {r["borough_code"]: r for r in rows}
    fig, ax = plt.subplots(figsize=(9, 4.8))
    width, gap = 0.36, 0.03
    xs = range(len(order))
    expected = [num(lookup[b]["expected_citibike_per_1000_subway"]) for b in order]
    actual = [num(lookup[b]["citibike_per_1000_subway"]) for b in order]
    b1 = ax.bar([x - (width + gap) / 2 for x in xs], expected, width, color=BLUE_LIGHT,
                label="Expected from comparable normal-weather hours")
    b2 = ax.bar([x + (width + gap) / 2 for x in xs], actual, width, color=BLUE,
                label="Actual in rainy hours")
    for bars, values in ((b1, expected), (b2, actual)):
        for bar, value in zip(bars, values):
            ax.annotate(f"{value:.0f}", (bar.get_x() + bar.get_width() / 2, value),
                        xytext=(0, 3), textcoords="offset points", ha="center",
                        fontsize=8.5, color=TEXT)
    style(ax)
    ax.set_xticks(list(xs))
    ax.set_xticklabels([names[b] for b in order])
    ax.set_ylabel("Citi Bike trips per 1,000 subway entries")
    ax.set_ylim(0, 48)
    ax.legend(loc="upper right")
    title(fig, ax, "In rain, bike trips fall far more than subway entries",
          "Ratio of Citi Bike trips to subway entries in rainy hours, NYC 2023-2024")
    save(fig, "fig6_mode_shift.png")


# ---------------------------------------------------------------------------
# Figure 8: daily rainfall against the daily Citi Bike change
# ---------------------------------------------------------------------------
def fig_daily_rain():
    rows = [r for r in read("q09_daily_city.tsv") if num(r["citibike_pct"]) is not None]
    x = [num(r["precip_mm"]) or 0 for r in rows]
    y = [num(r["citibike_pct"]) for r in rows]
    fig, ax = plt.subplots(figsize=(9, 5))
    ax.scatter(x, y, s=22, color=BLUE, alpha=0.55, edgecolors="white", linewidths=0.6)
    notes = {"2023-09-29": "29 Sep 2023 flash flood",
             "2023-04-29": "29 Apr 2023",
             "2024-03-23": "23 Mar 2024"}
    for r in rows:
        if r["local_date"] in notes:
            px, py = num(r["precip_mm"]) or 0, num(r["citibike_pct"])
            ax.annotate(notes[r["local_date"]], (px, py), xytext=(8, -2),
                        textcoords="offset points", fontsize=8.5, color=TEXT_2)
    ax.text(0.98, 0.95, "Dry days far below normal fall mostly in Thanksgiving\n"
            "and Christmas weeks, or on very cold days",
            transform=ax.transAxes, ha="right", va="top", fontsize=8.5, color=TEXT_2)
    style(ax, grid_axis="both")
    zero_line(ax)
    pct_formatter(ax)
    ax.set_xlabel("Daily precipitation at Central Park (mm)")
    title(fig, ax, "The wetter the day, the larger the drop in Citi Bike trips",
          "Each point is one day; change from the matched normal-weather baseline, NYC 2023-2024")
    save(fig, "fig4_daily_rain_citibike.png")


if __name__ == "__main__":
    fig_weather_effects()
    fig_911_mix()
    fig_rain_intensity()
    fig_daily_rain()
    fig_temperature()
    fig_mode_shift()
    fig_boroughs()
    fig_time_of_day()
