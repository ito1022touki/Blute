class_name UiIcons
extends RefCounted
## The picture set: small engraved-and-inked emblems, drawn as SVG on a 64-unit grid,
## rasterised once per size and colour. One look for every icon: a coloured body,
## a dark ink outline with round joins, and one lighter highlight stroke.
##
## {c} = body colour, {d} = ink, {h} = highlight. Each category has its own colour
## (see UiTheme.CAT), so gold always reads yellow, research always blue, and so on.

const INK := "#1a1510"

const SVG := {
	# --- resources -------------------------------------------------------------
	"gold": """<circle cx="26" cy="38" r="17" fill="{c}" stroke="{d}" stroke-width="3"/>
<circle cx="26" cy="38" r="10" fill="none" stroke="{d}" stroke-width="2" opacity=".55"/>
<circle cx="40" cy="25" r="17" fill="{c}" stroke="{d}" stroke-width="3"/>
<circle cx="40" cy="25" r="10" fill="none" stroke="{d}" stroke-width="2" opacity=".55"/>
<path d="M31 15 q6 -4 13 -1" fill="none" stroke="{h}" stroke-width="3" stroke-linecap="round"/>""",
	"production": """<path d="M10 22 h40 q6 0 8 6 l-14 4 l-3 6 h-6 v10 h-14 v-10 h-6 q-9 -3 -11 -12 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="17" y="49" width="28" height="7" rx="2" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M14 26 h30" stroke="{h}" stroke-width="3" stroke-linecap="round"/>""",
	"manpower": """<circle cx="22" cy="20" r="8" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M8 52 q1 -20 14 -20 q13 0 14 20 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<circle cx="42" cy="17" r="9" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M27 56 q1 -23 15 -23 q15 0 16 23 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M37 13 q4 -3 8 0" fill="none" stroke="{h}" stroke-width="2.5" stroke-linecap="round"/>""",
	"research": """<path d="M6 16 q13 -5 25 4 v34 q-12 -8 -25 -4 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M58 16 q-13 -5 -25 4 v34 q12 -8 25 -4 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M12 26 q7 -2 13 2 M12 34 q7 -2 13 2 M39 28 q7 -4 13 -2 M39 36 q7 -4 13 -2" fill="none" stroke="{d}" stroke-width="2" stroke-linecap="round" opacity=".6"/>""",
	"stability": """<path d="M10 12 h44 l-4 7 h-36 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="17" y="21" width="7" height="27" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<rect x="29" y="21" width="7" height="27" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<rect x="41" y="21" width="7" height="27" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<path d="M8 50 h48 v7 h-48 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M15 15 h26" stroke="{h}" stroke-width="2.5" stroke-linecap="round"/>""",
	"food": """<path d="M32 60 v-40" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M32 60 v-40" stroke="{c}" stroke-width="2" stroke-linecap="round"/>
<ellipse cx="32" cy="12" rx="5" ry="8" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<ellipse cx="24" cy="24" rx="5" ry="8" transform="rotate(-35 24 24)" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<ellipse cx="40" cy="24" rx="5" ry="8" transform="rotate(35 40 24)" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<ellipse cx="24" cy="38" rx="5" ry="8" transform="rotate(-35 24 38)" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<ellipse cx="40" cy="38" rx="5" ry="8" transform="rotate(35 40 38)" fill="{c}" stroke="{d}" stroke-width="2.5"/>""",
	"trade": """<path d="M8 40 h48 l-7 12 h-34 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 40 v-32" stroke="{d}" stroke-width="3"/>
<path d="M33 10 q16 10 16 26 h-16 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M31 14 q-12 10 -13 22 h13 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round" opacity=".85"/>
<path d="M14 45 h36" stroke="{h}" stroke-width="2.5" stroke-linecap="round"/>""",
	"population": """<circle cx="32" cy="16" r="9" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M16 56 q0 -26 16 -26 q16 0 16 26 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"city": """<path d="M6 56 v-22 l8 -6 l8 6 v-16 l10 -8 l10 8 v10 h6 v-4 h4 v4 h6 v28 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="28" y="24" width="7" height="9" fill="{d}" opacity=".6"/><rect x="12" y="40" width="5" height="7" fill="{d}" opacity=".6"/>
<rect x="44" y="38" width="5" height="7" fill="{d}" opacity=".6"/><rect x="28" y="44" width="7" height="12" fill="{d}" opacity=".7"/>""",
	# --- war ---------------------------------------------------------------------
	"army": """<path d="M12 10 l34 38 M52 10 l-34 38" stroke="{d}" stroke-width="8" stroke-linecap="round"/>
<path d="M12 10 l34 38 M52 10 l-34 38" stroke="{c}" stroke-width="4" stroke-linecap="round"/>
<path d="M38 50 l12 -12 M26 50 l-12 -12" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M44 52 l8 8 M20 52 l-8 8" stroke="{d}" stroke-width="5" stroke-linecap="round"/>""",
	"division": """<path d="M10 30 l22 -14 l22 14 v8 l-22 -14 l-22 14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M10 46 l22 -14 l22 14 v8 l-22 -14 l-22 14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"war": """<path d="M32 6 l6 14 l15 -4 l-6 14 l12 8 l-14 5 l3 15 l-14 -8 l-10 12 l-3 -15 l-15 2 l9 -12 l-11 -10 l15 -3 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 22 l4 8 l-8 4 z" fill="{h}"/>""",
	"exhaustion": """<path d="M14 54 l16 -18" stroke="{d}" stroke-width="7" stroke-linecap="round"/>
<path d="M14 54 l16 -18" stroke="{c}" stroke-width="3" stroke-linecap="round"/>
<path d="M36 30 l16 -18" stroke="{d}" stroke-width="7" stroke-linecap="round"/>
<path d="M36 30 l16 -18" stroke="{c}" stroke-width="3" stroke-linecap="round"/>
<path d="M28 30 l8 0 l-3 6 l6 2" fill="none" stroke="{d}" stroke-width="2.5" stroke-linejoin="round"/>""",
	"helmet": """<path d="M10 40 q0 -30 22 -30 q22 0 22 30 v8 h-14 v-12 h-16 v12 h-14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 10 v-6 q10 0 14 6" fill="none" stroke="{d}" stroke-width="3" stroke-linecap="round"/>
<path d="M17 22 q4 -7 12 -8" fill="none" stroke="{h}" stroke-width="3" stroke-linecap="round"/>""",
	"siege": """<path d="M8 52 h48" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<circle cx="18" cy="50" r="6" fill="{c}" stroke="{d}" stroke-width="3"/><circle cx="44" cy="50" r="6" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M14 44 l34 -30" stroke="{d}" stroke-width="7" stroke-linecap="round"/><path d="M14 44 l34 -30" stroke="{c}" stroke-width="3" stroke-linecap="round"/>
<circle cx="50" cy="12" r="6" fill="{c}" stroke="{d}" stroke-width="3"/>""",
	"horse": """<path d="M12 56 l4 -18 q-4 -14 10 -20 l6 -10 l4 6 q14 4 18 18 l-6 4 l-8 -6 l-2 8 l6 18 h-7 l-6 -14 h-8 l-4 14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<circle cx="38" cy="18" r="2" fill="{d}"/>""",
	"bow": """<path d="M18 6 q30 26 0 52" fill="none" stroke="{d}" stroke-width="7" stroke-linecap="round"/>
<path d="M18 6 q30 26 0 52" fill="none" stroke="{c}" stroke-width="3" stroke-linecap="round"/>
<path d="M18 6 v52" stroke="{d}" stroke-width="1.5"/>
<path d="M10 32 h44 l-7 -5 m7 5 l-7 5" fill="none" stroke="{d}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>""",
	"spear": """<path d="M14 58 l30 -40" stroke="{d}" stroke-width="6" stroke-linecap="round"/>
<path d="M14 58 l30 -40" stroke="{c}" stroke-width="2.5" stroke-linecap="round"/>
<path d="M54 6 l-4 18 l-10 -6 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M10 30 q12 -6 22 6 q-4 14 -14 20 q-10 -10 -8 -26 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round" opacity=".9"/>""",
	"chariot": """<circle cx="22" cy="44" r="12" fill="none" stroke="{d}" stroke-width="6"/><circle cx="22" cy="44" r="12" fill="none" stroke="{c}" stroke-width="2.5"/>
<path d="M22 32 v24 M10 44 h24" stroke="{d}" stroke-width="2"/>
<path d="M20 22 h26 l6 12 h-22 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M46 30 l12 -2" stroke="{d}" stroke-width="3" stroke-linecap="round"/>""",
	# --- crises and politics -------------------------------------------------------
	"revolution": """<path d="M14 58 v-50" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M16 10 q12 -5 20 2 q10 6 22 0 v22 q-12 6 -22 0 q-8 -7 -20 -2 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M20 14 q8 -2 14 2" fill="none" stroke="{h}" stroke-width="2.5" stroke-linecap="round"/>""",
	"coup": """<path d="M8 46 l6 -26 l12 14 l6 -20 l6 20 l12 -14 l6 26 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="8" y="46" width="48" height="8" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M10 4 l44 56" stroke="{d}" stroke-width="5" stroke-linecap="round"/>""",
	"civil_war": """<path d="M32 6 a26 26 0 0 0 0 52 z" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M32 6 a26 26 0 0 1 0 52" fill="none" stroke="{d}" stroke-width="3"/>
<path d="M35 8 l-6 12 l8 8 l-8 10 l6 10 l-4 10" fill="none" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"unrest": """<path d="M32 58 q-20 -2 -20 -20 q0 -12 10 -22 q0 10 6 12 q-2 -14 10 -24 q2 12 10 18 q8 8 8 18 q0 18 -24 18 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 56 q-8 -2 -8 -10 q0 -6 6 -10 q0 6 4 6 q2 -6 6 -8 q4 6 4 12 q0 10 -12 10 z" fill="{h}" opacity=".7"/>""",
	"discontent": """<path d="M10 40 q0 -30 22 -30 q22 0 22 30 v8 h-14 v-12 h-16 v12 h-14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 18 v12" stroke="{d}" stroke-width="5" stroke-linecap="round"/><circle cx="32" cy="38" r="3" fill="{d}"/>""",
	"repress": """<path d="M10 12 q22 -8 44 0 q0 30 -22 46 q-22 -16 -22 -46 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M20 26 h24 M20 34 h24" stroke="{d}" stroke-width="3" stroke-linecap="round"/>""",
	"reform": """<path d="M14 8 h30 q6 0 6 6 v36 q0 6 6 6 h-32 q-6 0 -6 -6 v-36 q0 -6 -4 -6" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M22 20 h20 M22 28 h20 M22 36 h14" stroke="{d}" stroke-width="2.5" stroke-linecap="round" opacity=".7"/>
<path d="M40 42 l12 -12 l4 4 l-12 12 l-6 2 z" fill="{h}" stroke="{d}" stroke-width="2.5" stroke-linejoin="round"/>""",
	"concede": """<path d="M6 34 l12 -10 l12 4 l8 -4 l20 10 l-14 14 q-6 4 -12 -2 l-8 6 q-6 2 -8 -4 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M30 28 l-8 10 q4 4 10 0 l6 -6" fill="none" stroke="{d}" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/>""",
	"propaganda": """<path d="M8 26 h10 l26 -14 v40 l-26 -14 h-10 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M14 38 l4 16 h8 l-4 -16" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M50 22 q6 10 0 20 M54 16 q10 16 0 32" fill="none" stroke="{d}" stroke-width="3" stroke-linecap="round"/>""",
	"pay_army": """<circle cx="22" cy="40" r="15" fill="{c}" stroke="{d}" stroke-width="3"/>
<circle cx="22" cy="40" r="8" fill="none" stroke="{d}" stroke-width="2" opacity=".55"/>
<path d="M36 50 l20 -40" stroke="{d}" stroke-width="7" stroke-linecap="round"/><path d="M36 50 l20 -40" stroke="{h}" stroke-width="3" stroke-linecap="round"/>
<path d="M34 40 l12 6" stroke="{d}" stroke-width="5" stroke-linecap="round"/>""",
	"foreign_aid": """<circle cx="32" cy="32" r="24" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M8 32 h48 M32 8 q-14 24 0 48 M32 8 q14 24 0 48" fill="none" stroke="{d}" stroke-width="2.5"/>
<path d="M14 18 q18 6 36 0 M14 46 q18 -6 36 0" fill="none" stroke="{d}" stroke-width="2" opacity=".6"/>""",
	# --- diplomacy -------------------------------------------------------------------
	"diplomacy": """<path d="M4 30 l12 -10 l12 4 l8 -4 l24 12 l-16 14 q-6 4 -12 -2 l-8 6 q-6 2 -8 -4 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M28 24 l-8 10 q4 4 10 0 l6 -6" fill="none" stroke="{d}" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/>""",
	"alliance": """<circle cx="24" cy="32" r="14" fill="none" stroke="{d}" stroke-width="9"/><circle cx="24" cy="32" r="14" fill="none" stroke="{c}" stroke-width="4"/>
<circle cx="40" cy="32" r="14" fill="none" stroke="{d}" stroke-width="9"/><circle cx="40" cy="32" r="14" fill="none" stroke="{c}" stroke-width="4"/>""",
	"gift": """<rect x="10" y="26" width="44" height="30" rx="2" fill="{c}" stroke="{d}" stroke-width="3"/>
<rect x="6" y="18" width="52" height="10" rx="2" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M32 18 v38" stroke="{d}" stroke-width="5"/>
<path d="M32 18 q-14 -16 -18 -4 q4 6 18 4 q14 2 18 -4 q-4 -12 -18 4" fill="{h}" stroke="{d}" stroke-width="2.5"/>""",
	"peace": """<path d="M10 54 q20 -6 42 -44" fill="none" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<ellipse cx="22" cy="40" rx="5" ry="9" transform="rotate(-60 22 40)" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<ellipse cx="34" cy="38" rx="5" ry="9" transform="rotate(30 34 38)" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<ellipse cx="34" cy="26" rx="5" ry="9" transform="rotate(-50 34 26)" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<ellipse cx="46" cy="22" rx="5" ry="9" transform="rotate(35 46 22)" fill="{c}" stroke="{d}" stroke-width="2.5"/>""",
	"break": """<circle cx="20" cy="32" r="13" fill="none" stroke="{d}" stroke-width="8"/><circle cx="20" cy="32" r="13" fill="none" stroke="{c}" stroke-width="3.5"/>
<path d="M46 19 a13 13 0 0 1 4 24 M38 45 a13 13 0 0 1 -6 -10" fill="none" stroke="{d}" stroke-width="8" stroke-linecap="round"/>
<path d="M46 19 a13 13 0 0 1 4 24 M38 45 a13 13 0 0 1 -6 -10" fill="none" stroke="{c}" stroke-width="3.5" stroke-linecap="round"/>""",
	# --- buildings ---------------------------------------------------------------------
	"farm": """<path d="M6 56 q26 -20 52 0 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M14 26 l12 -12 l12 12 v14 h-24 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="22" y="30" width="8" height="10" fill="{d}" opacity=".6"/>
<path d="M44 40 v-16 M40 28 l4 -6 l4 6 M50 42 v-12 M46 34 l4 -6 l4 6" fill="none" stroke="{d}" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>""",
	"market": """<path d="M8 22 l6 -12 h36 l6 12 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M8 22 q6 8 12 0 q6 8 12 0 q6 8 12 0 q6 8 12 0" fill="{h}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="12" y="28" width="40" height="28" fill="{c}" stroke="{d}" stroke-width="3"/>
<rect x="18" y="38" width="12" height="18" fill="{d}" opacity=".6"/><rect x="36" y="36" width="10" height="8" fill="{d}" opacity=".5"/>""",
	"barracks": """<path d="M6 56 v-28 l26 -18 l26 18 v28 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M22 56 v-16 q10 -8 20 0 v16" fill="{d}" opacity=".6"/>
<path d="M32 10 v-8 h12 l-3 4 l3 4 h-12" fill="{h}" stroke="{d}" stroke-width="2.5" stroke-linejoin="round"/>""",
	"w_pharos": """<path d="M24 58 l4 -40 h8 l4 40 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="25" y="10" width="14" height="8" fill="{h}" stroke="{d}" stroke-width="2.5"/>
<path d="M32 4 v6 M18 12 l7 3 M46 12 l-7 3" stroke="{d}" stroke-width="2.5" stroke-linecap="round"/>
<path d="M27 30 h10 M26 42 h12" stroke="{d}" stroke-width="2" opacity=".6"/>
<path d="M6 60 q8 -5 16 0 q10 5 20 0 q8 -5 16 0" fill="none" stroke="{d}" stroke-width="3" stroke-linecap="round"/>""",
	"w_library": """<path d="M6 22 l26 -14 l26 14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="8" y="22" width="48" height="34" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M14 28 v22 M22 28 v22 M42 28 v22 M50 28 v22" stroke="{d}" stroke-width="2.5"/>
<rect x="27" y="30" width="10" height="20" fill="{h}" stroke="{d}" stroke-width="2"/>
<path d="M29 35 h6 M29 40 h6 M29 45 h6" stroke="{d}" stroke-width="1.5"/>""",
	"w_colosseum": """<ellipse cx="32" cy="34" rx="27" ry="20" fill="{c}" stroke="{d}" stroke-width="3"/>
<ellipse cx="32" cy="34" rx="14" ry="8" fill="{d}" opacity=".55"/>
<path d="M8 40 q24 16 48 0" fill="none" stroke="{d}" stroke-width="2"/>
<path d="M12 44 v-8 M20 48 v-8 M28 50 v-8 M36 50 v-8 M44 48 v-8 M52 44 v-8" stroke="{d}" stroke-width="2.5"/>""",
	"w_pantheon": """<path d="M10 36 a22 22 0 0 1 44 0 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<circle cx="32" cy="16" r="3" fill="{d}"/>
<rect x="6" y="36" width="52" height="5" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<path d="M12 43 v14 M22 43 v14 M32 43 v14 M42 43 v14 M52 43 v14" stroke="{d}" stroke-width="5"/>
<path d="M12 43 v14 M22 43 v14 M32 43 v14 M42 43 v14 M52 43 v14" stroke="{c}" stroke-width="2"/>""",
	"w_great_wall": """<path d="M2 50 l14 -14 l14 8 l14 -18 l18 10 v10 l-18 -10 l-14 18 l-14 -8 l-14 14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="11" y="28" width="10" height="12" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<rect x="39" y="18" width="10" height="12" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<path d="M11 28 v-3 h3 v3 M18 28 v-3 h3 v3 M39 18 v-3 h3 v3 M46 18 v-3 h3 v3" fill="none" stroke="{d}" stroke-width="2"/>""",
	"w_terracotta": """<circle cx="32" cy="13" r="7" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M25 8 q7 -6 14 0" fill="{d}"/>
<path d="M20 58 v-30 q0 -6 12 -6 q12 0 12 6 v30 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M20 34 h24 M20 40 h24 M20 46 h24" stroke="{d}" stroke-width="2" opacity=".7"/>
<path d="M50 20 v38" stroke="{d}" stroke-width="3.5" stroke-linecap="round"/>
<path d="M47 22 l3 -10 l3 10 z" fill="{d}"/>""",
	"w_stupa": """<path d="M10 50 a22 22 0 0 1 44 0 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="27" y="20" width="10" height="7" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<path d="M32 20 v-12 M26 12 h12 M28 16 h8" stroke="{d}" stroke-width="2.5" stroke-linecap="round"/>
<rect x="4" y="50" width="56" height="6" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<path d="M8 50 v-10 h6 v10 M50 50 v-10 h6 v10" fill="none" stroke="{d}" stroke-width="2.5"/>""",
	"w_royal_road": """<path d="M24 60 l6 -52 h4 l6 52 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 14 v6 M32 28 v8 M32 44 v10" stroke="{d}" stroke-width="2.5" stroke-dasharray="1 0"/>
<rect x="6" y="20" width="12" height="10" fill="{h}" stroke="{d}" stroke-width="2.5"/>
<path d="M6 20 l6 -6 l6 6" fill="{c}" stroke="{d}" stroke-width="2.5" stroke-linejoin="round"/>
<circle cx="50" cy="26" r="6" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<path d="M44 40 h12 M50 32 v8" stroke="{d}" stroke-width="2.5" stroke-linecap="round"/>""",
	"walls": """<path d="M4 56 v-30 h8 v-6 h8 v6 h6 v-6 h8 v6 h6 v-6 h8 v6 h6 v-6 h6 v36 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M24 56 v-12 q8 -8 16 0 v12" fill="{d}" opacity=".65"/>
<path d="M4 36 h56 M4 46 h20 M40 46 h20" stroke="{d}" stroke-width="1.5" opacity=".5"/>""",
	"temple": """<path d="M6 20 l26 -14 l26 14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="8" y="20" width="48" height="5" fill="{c}" stroke="{d}" stroke-width="2.5"/>
<path d="M14 27 v22 M24 27 v22 M34 27 v22 M44 27 v22 M52 27 v22" stroke="{d}" stroke-width="5"/>
<path d="M14 27 v22 M24 27 v22 M34 27 v22 M44 27 v22 M52 27 v22" stroke="{c}" stroke-width="2"/>
<rect x="5" y="49" width="54" height="8" fill="{c}" stroke="{d}" stroke-width="3"/>""",
	"library": """<rect x="8" y="12" width="9" height="44" fill="{c}" stroke="{d}" stroke-width="3"/>
<rect x="19" y="18" width="9" height="38" fill="{h}" stroke="{d}" stroke-width="3"/>
<rect x="30" y="10" width="9" height="46" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M42 16 l8 -2 l9 41 l-8 2 z" fill="{h}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"aqueduct": """<path d="M4 14 h56 v10 h-56 z" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M4 24 h56 v34 h-6 v-18 q-7 -10 -14 0 v18 h-8 v-18 q-6 -10 -12 0 v18 h-8 v-18 q-6 -10 -12 0 v18 h-0 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M8 18 h48" stroke="#7ec8f0" stroke-width="3" stroke-linecap="round"/>""",
	"harbor": """<path d="M32 8 v42" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<circle cx="32" cy="10" r="5" fill="none" stroke="{d}" stroke-width="3.5"/>
<path d="M22 20 h20" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<path d="M10 36 q2 18 22 18 q20 0 22 -18 l-6 4 m6 -4 l2 7 M10 36 l6 4 m-6 -4 l-2 7" fill="none" stroke="{d}" stroke-width="7" stroke-linecap="round"/>
<path d="M10 36 q2 18 22 18 q20 0 22 -18" fill="none" stroke="{c}" stroke-width="3" stroke-linecap="round"/>
<path d="M32 10 v40" stroke="{c}" stroke-width="2"/>""",
	"road": """<path d="M24 6 l-16 52 h48 l-16 -52 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 10 v8 M32 26 v9 M32 43 v11" stroke="{h}" stroke-width="4" stroke-linecap="round"/>""",
	"factory": """<path d="M4 56 v-26 l14 -10 v10 l14 -10 v10 l14 -10 v36 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="46" y="8" width="10" height="48" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M50 6 q6 -4 10 0" fill="none" stroke="{d}" stroke-width="2.5" stroke-linecap="round" opacity=".6"/>
<rect x="10" y="40" width="7" height="7" fill="{d}" opacity=".6"/><rect x="24" y="40" width="7" height="7" fill="{d}" opacity=".6"/>""",
	"university": """<path d="M4 22 l28 -14 l28 14 l-28 14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M14 28 v14 q18 12 36 0 v-14" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M54 25 v18" stroke="{d}" stroke-width="3"/><circle cx="54" cy="46" r="4" fill="{h}" stroke="{d}" stroke-width="2.5"/>""",
	"fortress": """<path d="M4 56 v-16 l12 -12 h32 l12 12 v16 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="14" y="16" width="36" height="12" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M22 22 h20" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M4 46 h56" stroke="{d}" stroke-width="2" opacity=".5"/>""",
	"rail": """<path d="M20 4 l-12 56 M44 4 l12 56" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<path d="M18 12 h28 M16 22 h32 M14 32 h36 M12 42 h40 M10 52 h44" stroke="{c}" stroke-width="5" stroke-linecap="round"/>
<path d="M18 12 h28 M16 22 h32 M14 32 h36 M12 42 h40 M10 52 h44" stroke="{d}" stroke-width="1.5" opacity=".5"/>""",
	# --- other ------------------------------------------------------------------------------
	"settle": """<path d="M8 56 l24 -44 l24 44 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 12 l-8 44 h16 z" fill="{d}" opacity=".55"/>
<path d="M32 12 v-8 h12 l-3 3 l3 3 h-12" fill="{h}" stroke="{d}" stroke-width="2" stroke-linejoin="round"/>""",
	"route": """<path d="M32 60 v-24 l-16 -14 M32 36 l16 -14" fill="none" stroke="{d}" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
<path d="M32 60 v-24 l-16 -14 M32 36 l16 -14" fill="none" stroke="{c}" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"/>
<circle cx="14" cy="16" r="7" fill="{c}" stroke="{d}" stroke-width="3"/><circle cx="50" cy="16" r="7" fill="{h}" stroke="{d}" stroke-width="3"/>""",
	"nation": """<path d="M10 8 h44 v22 q0 18 -22 28 q-22 -10 -22 -28 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 16 l4 9 h9 l-7 6 l3 9 l-9 -6 l-9 6 l3 -9 l-7 -6 h9 z" fill="{h}" stroke="{d}" stroke-width="2" stroke-linejoin="round"/>""",
	"politics": """<path d="M8 56 h48 M12 56 v-6 h40 v6" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M20 50 v-20 M28 50 v-20 M36 50 v-20 M44 50 v-20" stroke="{d}" stroke-width="5"/>
<path d="M20 50 v-20 M28 50 v-20 M36 50 v-20 M44 50 v-20" stroke="{c}" stroke-width="2"/>
<path d="M10 30 q22 -26 44 0 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"tech": """<circle cx="32" cy="32" r="13" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M32 6 v10 M32 48 v10 M6 32 h10 M48 32 h10 M14 14 l7 7 M43 43 l7 7 M50 14 l-7 7 M21 43 l-7 7" stroke="{d}" stroke-width="7" stroke-linecap="round"/>
<path d="M32 6 v10 M32 48 v10 M6 32 h10 M48 32 h10 M14 14 l7 7 M43 43 l7 7 M50 14 l-7 7 M21 43 l-7 7" stroke="{c}" stroke-width="3" stroke-linecap="round"/>
<circle cx="32" cy="32" r="5" fill="{d}"/>""",
	"laurel": """<path d="M29 58 Q4 50 16 7" fill="none" stroke="{d}" stroke-width="3.2" stroke-linecap="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(21.2 54.0) rotate(-104)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(21.2 54.0) rotate(-180)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(15.8 47.7) rotate(-82)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(15.8 47.7) rotate(-158)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(12.8 39.2) rotate(-63)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(12.8 39.2) rotate(-139)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(12.2 28.3) rotate(-49)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(12.2 28.3) rotate(-125)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(14.0 15.2) rotate(-40)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M35 58 Q60 50 48 7" fill="none" stroke="{d}" stroke-width="3.2" stroke-linecap="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(42.8 54.0) rotate(-76)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(42.8 54.0) rotate(0)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(48.2 47.7) rotate(-98)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(48.2 47.7) rotate(-22)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(51.2 39.2) rotate(-117)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(51.2 39.2) rotate(-41)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(51.8 28.3) rotate(-131)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q4.5 -3.8 10 0 q-5.5 3.8 -10 0 z" transform="translate(51.8 28.3) rotate(-55)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>
<path d="M0 0 q5.4 -4.6 12 0 q-6.6 4.6 -12 0 z" transform="translate(50.0 15.2) rotate(-140)" fill="{c}" stroke="{d}" stroke-width="1.8" stroke-linejoin="round"/>""",
	"chronicle": """<path d="M12 8 h34 q6 0 6 6 v42 h-34 q-6 0 -6 -6 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M20 20 h24 M20 28 h24 M20 36 h18" stroke="{d}" stroke-width="2.5" stroke-linecap="round" opacity=".6"/>""",
	"menu": """<path d="M12 18 h40 M12 32 h40 M12 46 h40" stroke="{c}" stroke-width="5" stroke-linecap="round"/>""",
	"collapse": """<path d="M24 12 l20 20 l-20 20" fill="none" stroke="{c}" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>""",
	"expand": """<path d="M40 12 l-20 20 l20 20" fill="none" stroke="{c}" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>""",
	"stance_offensive": """<path d="M8 40 h30 v12 l20 -20 l-20 -20 v12 h-30 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"stance_balanced": """<path d="M32 8 v48 M10 20 h44" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<path d="M4 40 l8 -20 l8 20 q-8 8 -16 0 z M44 40 l8 -20 l8 20 q-8 8 -16 0 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"stance_defensive": """<path d="M10 12 q22 -8 44 0 q0 30 -22 46 q-22 -16 -22 -46 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 12 v40" stroke="{d}" stroke-width="2.5" opacity=".6"/>""",
	# --- warfare ---------------------------------------------------------------
	"sling": """<path d="M12 54 q8 -30 30 -40" fill="none" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<path d="M42 14 q10 -4 12 6 q-4 8 -12 6" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<circle cx="50" cy="44" r="6" fill="{c}" stroke="{d}" stroke-width="3"/><circle cx="36" cy="54" r="4" fill="{c}" stroke="{d}" stroke-width="2.5"/>""",
	"levy": """<path d="M20 60 v-40" stroke="{d}" stroke-width="6" stroke-linecap="round"/><path d="M20 60 v-40" stroke="{c}" stroke-width="2.5" stroke-linecap="round"/>
<path d="M8 8 v12 q12 8 24 0 v-12 M20 8 v12" fill="none" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<path d="M36 56 l10 -24 l10 24 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"horse_archer": """<path d="M10 58 l4 -16 q-4 -12 8 -18 l6 -9 l4 6 q12 4 15 16 l-5 4 l-7 -5 l-2 7 l5 15 h-6 l-5 -12 h-7 l-4 12 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M44 4 q18 16 0 34" fill="none" stroke="{d}" stroke-width="4" stroke-linecap="round"/><path d="M44 4 v34" stroke="{d}" stroke-width="1.5"/>""",
	"elephant": """<path d="M8 50 v-18 q0 -18 22 -18 q18 0 22 12 q6 4 4 16 q-2 10 -4 14 h-6 l-2 -10 q-4 2 -8 0 v10 h-8 v-10 h-8 v10 h-8 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M52 26 q8 10 2 22" fill="none" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M46 34 l10 -2" stroke="#f3ead2" stroke-width="3" stroke-linecap="round"/><circle cx="42" cy="24" r="2" fill="{d}"/>""",
	"ship": """<path d="M6 40 h52 l-8 12 h-36 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M30 40 v-32" stroke="{d}" stroke-width="3"/><path d="M32 10 l18 24 h-18 z" fill="{h}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M12 52 l-4 8 M22 52 l-3 8 M32 52 l-2 8 M42 52 l-1 8" stroke="{d}" stroke-width="2.5" stroke-linecap="round"/>""",
	"fort": """<path d="M6 58 v-24 l8 -4 v-8 h8 v6 h8 v-10 h8 v10 h8 v-6 h8 v8 l8 4 v24 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M26 58 v-12 q6 -6 12 0 v12" fill="{d}"/>""",
	"supply": """<path d="M8 40 h40 v12 h-40 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<circle cx="16" cy="54" r="6" fill="{h}" stroke="{d}" stroke-width="3"/><circle cx="40" cy="54" r="6" fill="{h}" stroke="{d}" stroke-width="3"/>
<path d="M12 40 q0 -14 10 -16 q10 2 10 16 M28 40 q0 -18 12 -20 q10 4 8 20" fill="{h}" stroke="{d}" stroke-width="3"/><path d="M48 46 l12 -4" stroke="{d}" stroke-width="3" stroke-linecap="round"/>""",
	"assault": """<path d="M14 60 l14 -54 M34 60 l14 -54" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M18 46 h20 M22 32 h20 M26 18 h20" stroke="{c}" stroke-width="5" stroke-linecap="round"/>""",
	"general": """<path d="M10 40 q0 -30 22 -30 q22 0 22 30 v8 h-14 v-12 h-16 v12 h-14 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 10 q-4 -8 6 -8 q10 0 14 10" fill="none" stroke="#b02a22" stroke-width="5" stroke-linecap="round"/><circle cx="32" cy="54" r="5" fill="{h}" stroke="{d}" stroke-width="2.5"/>""",
	"fog": """<path d="M6 22 q8 -8 16 0 t16 0 t16 0 M6 34 q8 -8 16 0 t16 0 t16 0 M6 46 q8 -8 16 0 t16 0 t16 0" fill="none" stroke="{c}" stroke-width="5" stroke-linecap="round"/>""",
	"hold": """<path d="M10 12 q22 -8 44 0 q0 30 -22 46 q-22 -16 -22 -46 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M18 28 h28" stroke="{d}" stroke-width="5" stroke-linecap="round"/>""",
	"auto": """<circle cx="32" cy="32" r="22" fill="{c}" stroke="{d}" stroke-width="3"/><path d="M32 16 v16 l12 8" fill="none" stroke="{d}" stroke-width="5" stroke-linecap="round"/>""",

	# --- technologies and ideas ----------------------------------------------------
	"sword": """<path d="M46 6 l12 0 l0 12 l-30 30 l-12 -12 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M50 12 l-26 26" stroke="{h}" stroke-width="2.5" stroke-linecap="round"/>
<path d="M12 34 l18 18" stroke="{d}" stroke-width="7" stroke-linecap="round"/>
<path d="M12 34 l18 18" stroke="{c}" stroke-width="3" stroke-linecap="round"/>
<path d="M17 47 l-10 10" stroke="{d}" stroke-width="7" stroke-linecap="round"/>
<circle cx="6" cy="58" r="4" fill="{c}" stroke="{d}" stroke-width="2.5"/>""",
	"scales": """<path d="M32 8 v46 M18 56 h28" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M32 8 v46 M18 56 h28" stroke="{c}" stroke-width="2" stroke-linecap="round"/>
<path d="M10 16 h44" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M10 16 h44" stroke="{c}" stroke-width="2" stroke-linecap="round"/>
<path d="M12 16 l-8 18 h16 z M52 16 l-8 18 h16 z" fill="none" stroke="{d}" stroke-width="2"/>
<path d="M3 34 q9 9 18 0 z M43 34 q9 9 18 0 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<circle cx="32" cy="9" r="4" fill="{h}" stroke="{d}" stroke-width="2"/>""",
	"lamp": """<path d="M8 40 q2 -12 22 -12 h14 l14 -8 q-2 10 -10 14 q-4 12 -20 12 h-10 q-10 0 -10 -6 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M18 46 v6 h16 v-6" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M56 20 q-6 -8 0 -16 q6 8 0 16 z" fill="#ffd24a" stroke="{d}" stroke-width="2.5"/>
<path d="M14 36 q8 -4 16 -4" stroke="{h}" stroke-width="2.5" fill="none" stroke-linecap="round"/>""",
	"star": """<path d="M32 4 l7 18 l19 1 l-15 12 l5 19 l-16 -11 l-16 11 l5 -19 l-15 -12 l19 -1 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M32 14 l4 10" stroke="{h}" stroke-width="2.5" stroke-linecap="round"/>
<circle cx="10" cy="52" r="3" fill="{c}" stroke="{d}" stroke-width="1.5"/><circle cx="54" cy="58" r="2.5" fill="{c}" stroke="{d}" stroke-width="1.5"/>""",
	"herb": """<path d="M32 60 v-40" stroke="{d}" stroke-width="5" stroke-linecap="round"/>
<path d="M32 60 v-40" stroke="{c}" stroke-width="2" stroke-linecap="round"/>
<path d="M32 30 q-22 -2 -24 -20 q20 0 24 20 z M32 40 q20 -2 24 -20 q-20 2 -24 20 z M32 22 q-2 -12 6 -18 q4 10 -6 18 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M14 14 q8 4 14 12" stroke="{h}" stroke-width="2" fill="none"/>""",
	"seal": """<rect x="8" y="10" width="34" height="44" rx="3" fill="{h}" stroke="{d}" stroke-width="3"/>
<path d="M14 20 h22 M14 28 h22 M14 36 h14" stroke="{d}" stroke-width="2.5" stroke-linecap="round"/>
<circle cx="44" cy="44" r="13" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M38 44 l4 4 l8 -9" fill="none" stroke="{d}" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>""",
	"wagon": """<path d="M6 22 h40 l-4 20 h-32 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M10 22 q16 -16 32 0" fill="{h}" stroke="{d}" stroke-width="3"/>
<path d="M46 32 h14" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<circle cx="18" cy="48" r="8" fill="{c}" stroke="{d}" stroke-width="3"/><circle cx="38" cy="48" r="8" fill="{c}" stroke="{d}" stroke-width="3"/>
<circle cx="18" cy="48" r="2" fill="{d}"/><circle cx="38" cy="48" r="2" fill="{d}"/>""",
	"compass": """<path d="M32 10 l-18 46 M32 10 l18 46" stroke="{d}" stroke-width="6" stroke-linecap="round"/>
<path d="M32 10 l-18 46 M32 10 l18 46" stroke="{c}" stroke-width="2.5" stroke-linecap="round"/>
<circle cx="32" cy="10" r="6" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M18 40 q14 8 28 0" fill="none" stroke="{d}" stroke-width="3"/>
<path d="M6 58 h52" stroke="{h}" stroke-width="2.5" stroke-dasharray="3 3"/>""",
	"land": """<path d="M4 56 q14 -22 28 -14 q14 8 28 -6 v20 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<path d="M30 44 v-36" stroke="{d}" stroke-width="4" stroke-linecap="round"/>
<path d="M30 9 l20 6 l-20 7 z" fill="{h}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>""",
	"crown": """<path d="M6 46 l4 -30 l12 14 l10 -20 l10 20 l12 -14 l4 30 z" fill="{c}" stroke="{d}" stroke-width="3" stroke-linejoin="round"/>
<rect x="6" y="46" width="52" height="9" rx="2" fill="{c}" stroke="{d}" stroke-width="3"/>
<circle cx="32" cy="38" r="4" fill="#d9534a" stroke="{d}" stroke-width="2"/>
<path d="M12 42 h40" stroke="{h}" stroke-width="2"/>""",
	"scroll": """<path d="M14 10 h36 q6 0 6 6 v34 q0 6 -6 6 h-36 q-6 0 -6 -6 v-34 q0 -6 6 -6 z" fill="{c}" stroke="{d}" stroke-width="3"/>
<path d="M18 20 h28 M18 28 h28 M18 36 h20 M18 44 h24" stroke="{d}" stroke-width="2.5" stroke-linecap="round" opacity=".8"/>
<path d="M8 16 q-4 0 -4 -4 q0 -4 4 -4 h4 M56 50 q4 0 4 4 q0 4 -4 4 h-4" fill="{h}" stroke="{d}" stroke-width="2.5"/>""",
}

static var _cache := {}


static func has(kind: String) -> bool:
	return SVG.has(kind)


## A texture of the icon at `px` pixels square, coloured `col`.
static func tex(kind: String, px: int, col: Color) -> Texture2D:
	var painted := Art.icon(kind, px)
	if painted != null:
		return painted
	var key := "%s|%d|%s" % [kind, px, col.to_html(true)]
	if _cache.has(key):
		return _cache[key]
	var body: String = SVG.get(kind, SVG["nation"])
	var hl := col.lightened(0.45)
	body = body.replace("{c}", "#" + col.to_html(false)).replace("{d}", INK).replace("{h}", "#" + hl.to_html(false))
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"64\" height=\"64\" viewBox=\"0 0 64 64\">%s</svg>" % body
	var img := Image.new()
	var t: Texture2D = null
	if img.load_svg_from_string(svg, float(px) / 64.0) == OK:
		t = ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## A war flag for a nation, 3:2, on unit counters: the same field colour,
## metal, division and charge as its coat of arms (arms()), laid out on cloth,
## so the flag and the arms read as one realm's. w x h in pixels.
static func flag(tag: String, col: Color, w: int, h: int) -> Texture2D:
	var key := "flag|%s|%d|%d|%s" % [tag, w, h, col.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var hs := absi(tag.hash())
	var field := "#" + col.to_html(false)
	var metal := "#e9d38c" if (hs >> 3) % 2 == 0 else "#efece4"
	var div := ""
	match hs % 5:
		0: div = "<rect x=\"0\" y=\"0\" width=\"20\" height=\"40\" fill=\"%s\"/>" % metal          # hoist band
		1: div = "<rect x=\"0\" y=\"15\" width=\"60\" height=\"10\" fill=\"%s\"/>" % metal         # fess
		2: div = "<path d=\"M0 0 L60 40 L60 30 L12 0 Z\" fill=\"%s\"/>" % metal                        # bend
		3: div = "<rect x=\"0\" y=\"0\" width=\"60\" height=\"11\" fill=\"%s\"/>" % metal         # chief
		_: div = ""
	# the charge, as in arms(): drawn in the field's middle, in metal edged dark
	var charges := [
		"<path d=\"M30 9 l4 9 h9 l-7 6 l3 9 l-9 -6 l-9 6 l3 -9 l-7 -6 h9 z\"/>",
		"<circle cx=\"30\" cy=\"20\" r=\"8\"/>",
		"<path d=\"M35 9 a12 12 0 1 0 0 22 a9 9 0 1 1 0 -22 z\"/>",
		"<path d=\"M19 28 l4 -15 l7 7 l7 -7 l4 15 z\"/>",
		"<path d=\"M30 7 l11 13 l-11 13 l-11 -13 z\"/>",
		"<path d=\"M21 10 l18 20 M39 10 l-18 20\" stroke-width=\"5\"/>",
		"<path d=\"M30 7 v26 M19 17 h22\" stroke-width=\"6\"/>",
		"<path d=\"M17 20 q13 -13 26 0 q-5 4 -5 10 h-16 q0 -6 -5 -10 z\"/>",
	]
	var ch: String = charges[(hs >> 5) % charges.size()]
	# a charge on a metal band would vanish: it takes the field colour there
	var on_metal := hs % 5 == 1
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="60" height="40" viewBox="0 0 60 40">
<rect x="0" y="0" width="60" height="40" fill="%s"/>%s
<g fill="%s" stroke="%s" stroke-width="1.6" stroke-linejoin="round" stroke-linecap="round">%s</g>
<rect x="0" y="0" width="60" height="20" fill="#ffffff" opacity=".08"/>
<rect x="0.75" y="0.75" width="58.5" height="38.5" fill="none" stroke="#120d08" stroke-width="1.5"/>
</svg>""" % [field, div, field if on_metal else metal, INK, ch]
	var img := Image.new()
	var t: Texture2D = null
	if img.load_svg_from_string(svg, float(w) / 60.0) == OK:
		if img.get_height() != h:
			img.resize(w, h, Image.INTERPOLATE_LANCZOS)
		t = ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## A coat of arms for a nation: its colour as the field, a division and a charge
## picked from its tag so each nation keeps the same arms in every game.
static func arms(tag: String, col: Color, px: int) -> Texture2D:
	var key := "arms|%s|%d|%s" % [tag, px, col.to_html(false)]
	if _cache.has(key):
		return _cache[key]
	var h := absi(tag.hash())
	var field := "#" + col.to_html(false)
	var metal := "#e9d38c" if (h >> 3) % 2 == 0 else "#efece4"
	var shield := "M8 6 h48 v24 q0 20 -24 30 q-24 -10 -24 -30 z"
	var div := ""
	match h % 5:
		0: div = "<path d=\"M8 6 h24 v54 q-24 -10 -24 -30 z\" fill=\"%s\" opacity=\".9\"/>" % metal
		1: div = "<path d=\"M8 22 h48 v12 h-48 z\" fill=\"%s\"/>" % metal
		2: div = "<path d=\"M8 6 l48 40 v-16 l-30 -24 z\" fill=\"%s\" opacity=\".9\"/>" % metal
		3: div = "<path d=\"M8 6 h48 v14 h-48 z\" fill=\"%s\"/>" % metal
		_: div = ""
	var charges := [
		"<path d=\"M32 18 l4 9 h9 l-7 6 l3 9 l-9 -6 l-9 6 l3 -9 l-7 -6 h9 z\"/>",                          # star
		"<circle cx=\"32\" cy=\"31\" r=\"9\"/><path d=\"M32 16 v-4 M32 50 v-4 M17 31 h-4 M51 31 h-4 M21 20 l-3 -3 M43 42 l3 3 M43 20 l3 -3 M21 42 l-3 3\" stroke-width=\"3\"/>",  # sun
		"<path d=\"M38 18 a13 13 0 1 0 0 26 a10 10 0 1 1 0 -26 z\"/>",                                      # crescent
		"<path d=\"M20 40 l4 -16 l8 8 l8 -8 l4 16 z\"/>",                                                     # crown
		"<path d=\"M32 16 l12 14 l-12 16 l-12 -16 z\"/>",                                                    # lozenge
		"<path d=\"M22 20 l20 22 M42 20 l-20 22\" stroke-width=\"5\"/>",                                     # saltire
		"<path d=\"M32 16 v30 M20 28 h24\" stroke-width=\"6\"/>",                                            # cross
		"<path d=\"M18 28 q14 -14 28 0 q-6 4 -6 12 h-16 q0 -8 -6 -12 z\"/>",                                  # helmet
	]
	var ch: String = charges[(h >> 5) % charges.size()]
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<defs><clipPath id="s"><path d="%s"/></clipPath></defs>
<path d="%s" fill="%s"/>
<g clip-path="url(#s)">%s</g>
<g fill="%s" stroke="%s" stroke-width="2" stroke-linejoin="round" stroke-linecap="round">%s</g>
<path d="%s" fill="none" stroke="#c8a04f" stroke-width="3"/>
<path d="%s" fill="none" stroke="#1a1510" stroke-width="1.2" transform="translate(3.5 3.5) scale(0.89)"/>
</svg>""" % [shield, shield, field, div, metal, INK, ch, shield, shield]
	var img := Image.new()
	var t: Texture2D = null
	if img.load_svg_from_string(svg, float(px) / 64.0) == OK:
		t = ImageTexture.create_from_image(img)
	_cache[key] = t
	return t
