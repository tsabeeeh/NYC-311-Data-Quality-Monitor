"""Shared chart style for the portfolio projects: one house look, no chartjunk."""
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter
import matplotlib.patheffects as pe

NAVY='#16324F'; TEAL='#2E86AB'; AMBER='#E0A526'; RED='#C44536'; GREEN='#4F8A5B'
GREY='#8C9BA5'; LIGHT='#E7EBEE'; INK='#1B1B1B'
PALETTE=[NAVY,TEAL,AMBER,RED,GREEN,GREY]

def setup():
    plt.rcParams.update({
        'font.family':'DejaVu Sans','font.size':10.5,
        'axes.edgecolor':'#C9D1D6','axes.linewidth':0.9,
        'axes.labelcolor':INK,'text.color':INK,
        'xtick.color':'#4A5A66','ytick.color':'#4A5A66',
        'axes.spines.top':False,'axes.spines.right':False,
        'figure.facecolor':'white','axes.facecolor':'white',
        'savefig.facecolor':'white','legend.frameon':False,
    })

def frame(ax, ygrid=True):
    ax.spines['left'].set_color('#C9D1D6')
    if ygrid: ax.yaxis.grid(True, color=LIGHT, linewidth=0.9); ax.set_axisbelow(True)

def titles(fig, title, subtitle=None, source=None, x=0.055):
    fig.text(x, 0.955, title, fontsize=16, fontweight='bold', color=NAVY, va='top')
    if subtitle: fig.text(x, 0.905, subtitle, fontsize=10.5, color='#4A5A66', va='top')
    if source: fig.text(x, 0.018, source, fontsize=7.6, color=GREY, va='bottom')

def save(fig, path, tight=True):
    if tight: fig.tight_layout(rect=[0.03,0.045,0.985,0.88])
    fig.savefig(path, dpi=150)
    plt.close(fig)

def thousands(x, pos=None): return f'{x:,.0f}'
def pct(x, pos=None): return f'{x:.0f}%'
