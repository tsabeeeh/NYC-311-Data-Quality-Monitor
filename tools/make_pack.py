#!/usr/bin/env python3
"""Render the DQ monitor previews from output/*.csv (written by tools/run_sql.py)."""
import os
import pandas as pd
import numpy as np
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle
import render as R

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT, PRE = os.path.join(HERE, 'output'), os.path.join(HERE, 'previews')
os.makedirs(PRE, exist_ok=True)
R.setup()
SRC = 'Source: NYC Open Data, 311 Service Requests (erm2-nwe9), 2025 extract pulled 24 Dec 2026. 22 checks x 12 months. Portfolio project on public data.'

mat = pd.read_csv(f'{OUT}/dq_matrix.csv')
summ = pd.read_csv(f'{OUT}/dq_monthly_summary.csv')
sc = pd.read_csv(f'{OUT}/dq_scorecard.csv')
months = sorted(mat.month_key.unique())
checks = list(sc.check_id)

# ------------------------------------------------------------ 1 scorecard
grid = np.zeros((len(checks), len(months)))
for i, c in enumerate(checks):
    for j, m in enumerate(months):
        v = mat[(mat.check_id == c) & (mat.month_key == m)].status
        grid[i, j] = 2 if (len(v) and v.iloc[0] == 'FAIL') else 1 if (len(v) and v.iloc[0] == 'WARN') else 0
fig, ax = plt.subplots(figsize=(13.2, 7.4))
cmap = {0: R.GREEN, 1: R.AMBER, 2: R.RED}
for i in range(grid.shape[0]):
    for j in range(grid.shape[1]):
        ax.add_patch(Rectangle((j, i), 0.94, 0.86, facecolor=cmap[int(grid[i, j])], linewidth=0))
ax.set_xlim(-0.2, len(months)); ax.set_ylim(len(checks) - 0.2, -0.8)
ax.set_xticks(np.arange(len(months)) + 0.4)
ax.set_xticklabels([str(m)[4:] for m in months], fontsize=9)
ax.set_yticks(np.arange(len(checks)) + 0.4)
ax.set_yticklabels([f'{r.check_id}  {r.check_name[:58]}' for r in sc.itertuples()], fontsize=8.2)
ax.tick_params(length=0)
for s in ax.spines.values(): s.set_visible(False)
ax.set_xlabel('Month of 2025', fontsize=9.5)
handles = [Rectangle((0, 0), 1, 1, facecolor=cmap[k]) for k in (0, 1, 2)]
ax.legend(handles, ['Pass', 'Warn (within 1.5x threshold)', 'Fail'], loc='lower center',
          bbox_to_anchor=(0.5, -0.13), ncol=3, fontsize=9)
R.titles(fig, 'Data-quality scorecard: 22 checks, 12 months',
         'One FAIL repeats every month (soft duplicates); the two consistency checks fail in February-April and then hold.', SRC)
R.save(fig, f'{PRE}/01_dq_scorecard.png')

# --------------------------------------------------------------- 2 trend
fig, ax = plt.subplots(figsize=(12.4, 5.9))
ax.plot([str(m)[4:] for m in summ.month_key], summ.pass_rate, color=R.NAVY, marker='o', linewidth=2.2)
ax.set_ylim(80, 100); ax.set_ylabel('Checks passing (%)')
for x, v in zip([str(m)[4:] for m in summ.month_key], summ.pass_rate):
    ax.annotate(f'{v:.0f}%', (x, v), textcoords='offset points', xytext=(0, 9), ha='center', fontsize=8.6, color=R.NAVY)
ax2 = ax.twinx()
ax2.bar([str(m)[4:] for m in summ.month_key], summ.failed, color=R.RED, alpha=0.25, width=0.45)
ax2.set_ylabel('Checks failing', color=R.RED); ax2.set_ylim(0, 6); ax2.tick_params(axis='y', colors=R.RED)
ax2.spines['right'].set_visible(True); ax2.spines['right'].set_color(R.RED); ax2.spines['top'].set_visible(False)
R.frame(ax)
R.titles(fig, 'Quality improved after March and then held',
         'Pass rate moved from 86% in February-March to 95% from May, with one chronic failure carried all year.', SRC)
R.save(fig, f'{PRE}/02_pass_rate_trend.png')

# ------------------------------------------------------- 3 top defects (Dec)
d = pd.read_csv(f'{OUT}/dq_top_defects.csv').sort_values('defect_rate', ascending=True).tail(10)
fig, ax = plt.subplots(figsize=(12.2, 6.0))
cols = [R.RED if s == 'FAIL' else R.AMBER if s == 'WARN' else R.GREY for s in d.status]
ax.barh([f'{r.check_id}  {r.check_name[:52]}' for r in d.itertuples()], d.defect_rate, color=cols, height=0.6)
ax.set_xscale('symlog', linthresh=0.01)
ax.set_xlabel('Defect rate, December 2025 (% of records, log scale)')
for y, (v, t) in enumerate(zip(d.defect_rate, d.threshold)):
    ax.text(v * 1.25, y, f'{v:.3f}%  (limit {t:g}%)', va='center', fontsize=8.4, color='#4A5A66')
R.frame(ax, ygrid=False); ax.xaxis.grid(True, color=R.LIGHT); ax.set_axisbelow(True)
R.titles(fig, 'Where the December defects are',
         'Soft duplicates dominate; everything else is under a hundredth of a percent.', SRC)
R.save(fig, f'{PRE}/03_top_defects.png')
print('rendered 3 previews')
