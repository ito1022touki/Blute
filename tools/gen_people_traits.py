#!/usr/bin/env python3
"""Writes data/rules/people_traits.json: each people's own ability, building
and unit (1.1), and appends the peoples' new units to the end of units.json
(at the end, so the unit numbers in old saves stay the same). Run again after
editing; units already there are replaced in place."""
import json, os
ROOT = os.path.join(os.path.dirname(__file__), "..")

# people: (ability name, desc, stats), (base building, name, desc, extra stats), [unit ids]
P = {
 "yemaek": (("천손의 기마 전사", "하늘의 자손이라 믿는 말 탄 전사층이 나라를 지킵니다.", {"combat": 0.06, "manpower": 0.1}),
            ("walls", "산성", "산 위에 쌓은 돌 성. 오래 버팁니다.", {"defense": 0.3, "siege": 1}), ["goguryeo_cav", "gojoseon_warrior"]),
 "han_people": (("철과 벼의 땅", "변한의 철과 남쪽 논이 나라를 살찌웁니다.", {"production": 0.1, "food": 0.08}),
            ("market", "철 시장", "덩이쇠가 돈처럼 오가는 시장.", {"tax": 0.2, "trade": 0.15}), ["gojoseon_warrior", "samhan_ironclad"]),
 "wa": (("섬나라의 결속", "바다가 지켜 주는 땅. 사람들이 한데 뭉칩니다.", {"stability": 3, "growth": 0.1}),
            ("temple", "신사", "조상과 자연의 신을 모시는 곳.", {"stability": 0.5, "growth": 0.1}), ["wa_bowman"]),
 "huaxia": (("천하의 관료", "글을 아는 관리들이 넓은 땅을 다스립니다.", {"tax": 0.08, "research": 0.1}),
            ("library", "태학", "경전을 가르쳐 관리를 길러내는 학교.", {"research": 0.3, "stability": 0.3}), ["han_crossbow"]),
 "baiyue": (("물과 배의 사람들", "강과 바다를 집처럼 오갑니다.", {"trade": 0.12, "food": 0.06}),
            ("harbor", "월 나루", "배가 드나드는 강가와 바닷가의 나루.", {"trade": 0.2, "tax": 0.15}), ["yue_swordsman"]),
 "southwest_yi": (("산의 청동 왕국", "험한 산과 청동 제기가 나라를 지킵니다.", {"defense": 0.1, "stability": 2}),
            ("fort", "산채", "험한 산길을 막는 요새.", {"defense": 0.25}), ["dian_warrior"]),
 "xiongnu": (("초원의 활과 말", "아이 때부터 말을 타고 활을 쏩니다.", {"combat": 0.08, "upkeep": -0.08}),
            ("barracks", "오르도", "선우의 천막 진영. 기병이 모입니다.", {"manpower": 0.4}), ["xiongnu_ha"]),
 "saka": (("유목의 기동", "말과 양 떼를 따라 멀리 움직입니다.", {"combat": 0.05, "manpower": 0.12}),
            ("barracks", "쿠르간 진영", "무덤 언덕 곁의 전사 진영.", {"manpower": 0.35}), ["saka_ha"]),
 "iranian": (("왕의 중기병", "귀족들이 무거운 갑옷을 입고 말을 탑니다.", {"combat": 0.06, "tax": 0.05}),
            ("temple", "불의 사원", "꺼지지 않는 불을 지키는 조로아스터의 사원.", {"stability": 0.6, "tax": 0.1}), ["parthian_ha", "savaran"]),
 "caucasian": (("산과 고개의 왕국", "큰 나라들 사이 산골에서 오래 버팁니다.", {"defense": 0.12, "stability": 2}),
            ("fort", "고갯길 요새", "산 고개를 막는 성.", {"defense": 0.3}), ["azat_cav"]),
 "hellene": (("폴리스와 철학", "도시마다 학교와 극장이 있습니다.", {"research": 0.12, "trade": 0.05}),
            ("library", "김나시온", "몸과 마음을 함께 단련하는 학교.", {"research": 0.3, "growth": 0.1}), ["phalangite"]),
 "latin": (("로마의 길과 법", "길과 법이 나라를 하나로 묶습니다.", {"discipline": 0.1, "tax": 0.05}),
            ("road", "로마 가도", "돌로 포장한 곧은 길.", {"trade": 0.2, "tax": 0.1}), ["legionary"]),
 "phoenician": (("바다의 상인", "지중해 끝까지 배를 띄워 장사합니다.", {"trade": 0.15, "tax": 0.06}),
            ("harbor", "코톤 군항", "둥근 인공 항구. 상선과 군선이 함께 머뭅니다.", {"trade": 0.25, "tax": 0.15}), ["sacred_band"]),
 "berber": (("사막의 기병", "말과 함께 사막과 산을 누빕니다.", {"combat": 0.05, "upkeep": -0.08}),
            ("barracks", "부족 회합지", "부족의 기병이 모이는 곳.", {"manpower": 0.35}), ["numidian_cav"]),
 "nile": (("나일의 범람", "해마다 강이 넘쳐 흙을 살찌웁니다.", {"food": 0.15, "growth": 0.08}),
            ("farm", "범람원 농지", "강물이 실어 온 검은 흙의 밭.", {"food": 0.35}), ["nubian_archer"]),
 "arab": (("향료의 길", "유향과 몰약을 실은 낙타가 오갑니다.", {"trade": 0.15, "tax": 0.05}),
            ("market", "대상 숙소", "낙타 행렬이 쉬어 가는 시장.", {"trade": 0.25, "tax": 0.1}), ["camel_rider"]),
 "celt": (("전사의 명예", "전사들이 앞다투어 적에게 뛰어듭니다.", {"combat": 0.06, "manpower": 0.08}),
            ("fort", "오피둠", "언덕 위의 큰 성곽 도시.", {"defense": 0.2, "tax": 0.1}), ["gallic_warrior"]),
 "german": (("숲의 부족", "숲에 숨어 싸우고 쉽게 무너지지 않습니다.", {"defense": 0.08, "manpower": 0.1}),
            ("barracks", "민회 터", "자유민 전사들이 모여 창을 부딪히는 곳.", {"manpower": 0.35}), ["germanic_warrior"]),
 "thraco_illyrian": (("금과 산의 전사", "산의 금광과 용맹한 전사들.", {"combat": 0.05, "tax": 0.06}),
            ("fort", "산성 마을", "산 위에 돌로 쌓은 다키아의 성채.", {"defense": 0.25}), ["falxman"]),
 "iberian_lusitanian": (("산속의 유격", "산을 타며 치고 빠집니다.", {"defense": 0.08, "combat": 0.04}),
            ("fort", "카스트로", "언덕 위 둥근 돌집 마을.", {"defense": 0.25}), ["caetratus"]),
 "indo_aryan": (("코끼리와 다르마", "왕은 코끼리 부대와 법으로 다스립니다.", {"stability": 3, "manpower": 0.1}),
            ("temple", "불탑", "부처의 사리를 모신 둥근 탑.", {"stability": 0.6, "growth": 0.1}), ["mauryan_bowman", "elephant"]),
 "dravidian": (("남쪽 바다의 무역", "후추와 진주를 로마까지 팝니다.", {"trade": 0.15, "tax": 0.05}),
            ("harbor", "향신료 항구", "로마 배가 금을 싣고 오는 항구.", {"trade": 0.25, "tax": 0.1}), ["elephant"]),
 "maya": (("별을 세는 도시들", "달력과 글자로 하늘을 기록합니다.", {"research": 0.12, "stability": 2}),
            ("temple", "피라미드 신전", "돌 계단 위의 신전.", {"stability": 0.6, "research": 0.15}), ["holkan"]),
 "zapotec": (("산꼭대기 도시", "산 위를 깎아 만든 도시에서 계곡을 다스립니다.", {"defense": 0.1, "food": 0.06}),
            ("farm", "계단밭", "산비탈을 깎아 만든 밭.", {"food": 0.3}), ["zapotec_slinger"]),
 "andean": (("고원의 계단밭", "높은 산비탈에 밭을 내고 길을 놓습니다.", {"food": 0.1, "production": 0.08}),
            ("farm", "안데네스", "돌로 쌓은 안데스의 계단밭.", {"food": 0.35}), ["andean_slinger"]),
}

NEW_UNITS = [
 {"id": "samhan_ironclad", "name": "삼한 철갑 보병", "era": "ancient", "class": "heavy_inf", "attack": 8, "defense": 7, "moves": 4, "cost_gold": 29, "cost_prod": 18, "manpower": 4, "upkeep": 1.5, "food": 0.7, "requires_tech": "iron", "replaces": "swordsman", "peoples": ["han_people"], "desc": "변한의 덩이쇠로 만든 갑옷과 칼을 든 보병입니다."},
 {"id": "wa_bowman", "name": "왜 장궁병", "era": "ancient", "class": "missile", "attack": 5, "defense": 5, "moves": 4, "cost_gold": 20, "cost_prod": 10, "manpower": 3, "upkeep": 1.0, "food": 0.5, "ranged": 6, "replaces": "archer", "peoples": ["wa"], "desc": "아래를 쥐고 쏘는 긴 활. 멀리 날아갑니다."},
 {"id": "yue_swordsman", "name": "월 검사", "era": "ancient", "class": "heavy_inf", "attack": 9, "defense": 5, "moves": 4, "cost_gold": 29, "cost_prod": 17, "manpower": 4, "upkeep": 1.5, "food": 0.7, "requires_tech": "iron", "replaces": "swordsman", "peoples": ["baiyue"], "desc": "이름난 월나라 칼을 든 날랜 보병입니다."},
 {"id": "dian_warrior", "name": "전 청동 창병", "era": "ancient", "class": "spear", "attack": 4, "defense": 7, "moves": 4, "cost_gold": 16, "cost_prod": 9, "manpower": 3, "upkeep": 0.9, "food": 0.6, "replaces": "spearman", "peoples": ["southwest_yi"], "desc": "청동 창과 방패로 산길을 지키는 전(滇)의 전사입니다."},
 {"id": "saka_ha", "name": "사카 궁기병", "era": "ancient", "class": "horse_archer", "attack": 6, "defense": 4, "moves": 8, "cost_gold": 27, "cost_prod": 12, "manpower": 2, "upkeep": 1.3, "food": 1.2, "ranged": 6, "flank": 2, "pursuit": 3, "requires_tech": "horseback", "replaces": "horse_archer", "peoples": ["saka"], "cavalry": True, "desc": "뾰족 모자를 쓴 초원의 궁기병입니다."},
 {"id": "azat_cav", "name": "아자트 귀족 기병", "era": "ancient", "class": "heavy_cav", "attack": 9, "defense": 6, "moves": 6, "cost_gold": 36, "cost_prod": 18, "manpower": 2, "upkeep": 1.8, "food": 1.3, "shock": 2, "flank": 2, "pursuit": 2, "requires_tech": "horseback", "replaces": "cavalry", "peoples": ["caucasian"], "cavalry": True, "desc": "아르메니아 귀족이 이끄는 갑옷 기병입니다."},
 {"id": "sacred_band", "name": "카르타고 신성대", "era": "ancient", "class": "heavy_inf", "attack": 8, "defense": 7, "moves": 4, "cost_gold": 31, "cost_prod": 18, "manpower": 4, "upkeep": 1.5, "food": 0.7, "requires_tech": "iron", "replaces": "swordsman", "peoples": ["phoenician"], "morale": 1.15, "desc": "카르타고 시민 가운데 뽑은 정예 보병입니다."},
 {"id": "nubian_archer", "name": "누비아 궁수", "era": "ancient", "class": "missile", "attack": 5, "defense": 4, "moves": 4, "cost_gold": 20, "cost_prod": 10, "manpower": 3, "upkeep": 1.0, "food": 0.5, "ranged": 7, "replaces": "archer", "peoples": ["nile"], "desc": "'활의 땅' 누비아의 이름난 궁수입니다."},
 {"id": "camel_rider", "name": "낙타 기병", "era": "ancient", "class": "light_cav", "attack": 6, "defense": 4, "moves": 7, "cost_gold": 23, "cost_prod": 10, "manpower": 2, "upkeep": 1.1, "food": 1.0, "flank": 2, "pursuit": 3, "requires_tech": "horseback", "replaces": "light_cav", "peoples": ["arab"], "cavalry": True, "desc": "낙타를 탄 사막의 기병. 말이 낙타 냄새를 싫어합니다."},
 {"id": "falxman", "name": "팔크스 전사", "era": "ancient", "class": "heavy_inf", "attack": 10, "defense": 4, "moves": 4, "cost_gold": 29, "cost_prod": 17, "manpower": 4, "upkeep": 1.5, "food": 0.7, "requires_tech": "iron", "replaces": "swordsman", "peoples": ["thraco_illyrian"], "shock": 1, "desc": "두 손으로 쥐는 굽은 칼로 방패째 베는 다키아 전사입니다."},
 {"id": "caetratus", "name": "카이트라투스", "era": "ancient", "class": "light_cav", "attack": 5, "defense": 4, "moves": 6, "cost_gold": 18, "cost_prod": 8, "manpower": 3, "upkeep": 0.9, "food": 0.6, "flank": 2, "pursuit": 2, "replaces": "light_cav", "peoples": ["iberian_lusitanian"], "desc": "작은 둥근 방패를 든 날랜 이베리아 산악 전사입니다."},
 {"id": "holkan", "name": "홀칸 전사", "era": "ancient", "class": "spear", "attack": 5, "defense": 6, "moves": 4, "cost_gold": 15, "cost_prod": 8, "manpower": 3, "upkeep": 0.8, "food": 0.6, "replaces": "spearman", "peoples": ["maya"], "desc": "흑요석 날을 단 창을 든 마야의 전사입니다."},
 {"id": "zapotec_slinger", "name": "사포텍 투석병", "era": "ancient", "class": "missile", "attack": 3, "defense": 3, "moves": 4, "cost_gold": 12, "cost_prod": 5, "manpower": 3, "upkeep": 0.6, "food": 0.5, "ranged": 5, "replaces": "archer", "peoples": ["zapotec"], "desc": "산 위에서 돌을 퍼붓는 사포텍의 병사입니다."},
 {"id": "andean_slinger", "name": "안데스 투석병", "era": "ancient", "class": "missile", "attack": 3, "defense": 3, "moves": 4, "cost_gold": 12, "cost_prod": 5, "manpower": 3, "upkeep": 0.6, "food": 0.5, "ranged": 5, "replaces": "archer", "peoples": ["andean"], "desc": "털실 끈으로 돌을 멀리 던지는 고원의 병사입니다."},
]

# old units that the people now opens too
OPEN = {"goguryeo_cav": ["yemaek"], "gojoseon_warrior": ["yemaek", "han_people"], "han_crossbow": ["huaxia"],
        "xiongnu_ha": ["xiongnu"], "parthian_ha": ["iranian"], "savaran": ["iranian"], "phalangite": ["hellene"],
        "legionary": ["latin"], "numidian_cav": ["berber"], "gallic_warrior": ["celt"], "germanic_warrior": ["german"],
        "mauryan_bowman": ["indo_aryan"], "elephant": ["indo_aryan", "dravidian"]}

def main():
    out = {}
    for pid, (ab, bd, units) in P.items():
        out[pid] = {"ability": {"name": ab[0], "desc": ab[1], "stats": ab[2]},
                    "building": {"base": bd[0], "name": bd[1], "desc": bd[2], "stats": bd[3]},
                    "units": units}
    with open(os.path.join(ROOT, "data/rules/people_traits.json"), "w", encoding="utf-8") as f:
        json.dump({"_comment": "Made by tools/gen_people_traits.py. Each people's own ability (national stats), building (a base building that does more for them, under their own name) and units.", "peoples": out}, f, ensure_ascii=False, indent=1)
    up = os.path.join(ROOT, "data/rules/units.json")
    d = json.load(open(up, encoding="utf-8"))
    by = {u["id"]: i for i, u in enumerate(d["list"])}
    for u in NEW_UNITS:
        if u["id"] in by:
            d["list"][by[u["id"]]] = u
        else:
            d["list"].append(u)
    for uid, ps in OPEN.items():
        d["list"][by[uid]]["peoples"] = ps
    with open(up, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
    print(len(out), "peoples,", len(NEW_UNITS), "new units")

main()
