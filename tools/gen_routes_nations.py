import json, sys
def M(i, name, **st): return {"id": i, "name": name, "turns": 0, "stats": st}
def N(i, name, desc, t, eff, all=None, any=None, ex=None, br=False, cond=None):
    n = {"id": i, "name": name, "desc": desc, "turns": t, "effects": eff}
    if all: n["requires_all"] = all
    if any: n["requires_any"] = any
    if ex: n["excludes"] = ex
    if br: n["branch"] = True
    if cond: n["conditions"] = cond
    return n
S = {}
S["WAA"] = ("왜의 길", [
 N("wa_rice","벼농사의 확산","바다 건너온 논농사가 섬 곳곳으로 퍼진다.",2,{"pop_growth":0.04,"modifier":M("wa_rice","논농사",food=0.1)}),
 N("wa_iron","바다 건너 쇠","변한과 가야에서 덩이쇠를 사 온다.",2,{"tech":"iron","relations_tag":{"JIN":15},"modifier":M("wa_iron","덩이쇠 교역",production=0.1)}),
 N("wa_naguni","노국의 금인","후한 황제에게 사신을 보내 금 도장을 받는다.",1,{"stability":6,"relations_tag":{"HAN":20},"modifier":M("wa_naguni","한이 내린 금인",stability=1)},all=["wa_rice"]),
 N("wa_taran","왜국대란","작은 나라들이 서로 다툰다. 힘으로 열도를 누르려 한다.",2,{"claims":"neighbors","units":2,"stability":-5,"war_exhaustion":5},all=["wa_iron"],ex=["wa_himiko"],br=True),
 N("wa_himiko","히미코를 왕으로","여러 나라가 무녀 히미코를 함께 왕으로 세워 다툼을 끝낸다.",2,{"stability":10,"support":{"theocracy":12},"modifier":M("wa_himiko","귀도의 여왕",stability=2)},all=["wa_naguni"],ex=["wa_taran"],br=True),
 N("wa_wei","대륙에 사신을","대륙의 왕조에 조공하고 '친위왜왕'의 칭호를 받는다.",1,{"gold":20,"relations_tag":{"HAN":25},"modifier":M("wa_wei","친위왜왕",tax=0.08)},any=["wa_himiko","wa_taran"]),
 N("wa_kofun","거대한 무덤","앞은 네모, 뒤는 둥근 큰 무덤을 쌓아 왕의 힘을 보인다.",3,{"stability":5,"modifier":M("wa_kofun","고분의 위세",stability=1,manpower=0.1)},all=["wa_wei"]),
 N("wa_toraijin","도래인을 받아들이다","반도에서 건너온 장인과 학자를 받아들인다.",2,{"tech":"writing","modifier":M("wa_toraijin","도래인의 솜씨",research=0.08,production=0.1)},any=["wa_iron","wa_naguni"]),
 N("wa_ships","큰 배를 짓다","바다를 건너 싸우고 장사할 배를 짓는다.",2,{"build":"harbor","modifier":M("wa_ships","바닷길",trade=0.04,tax=0.05)},all=["wa_toraijin"]),
 N("wa_overseas","바다 건너 출병","바다 건너 반도의 싸움에 끼어든다.",2,{"units":3,"claims":["JIN"],"relations_tag":{"JIN":-20,"GJS":-15}},all=["wa_ships"],ex=["wa_peace"],br=True),
 N("wa_peace","반도와의 화친","반도의 나라와 혼인을 맺고 교역을 넓힌다.",1,{"relations_tag":{"JIN":30},"ally_tag":"JIN","modifier":M("wa_peace","반도와의 화친",trade=0.04)},all=["wa_ships"],ex=["wa_overseas"],br=True),
 N("wa_yamato","야마토 왕권","기나이의 왕이 여러 나라를 하나로 묶는다. 나라는 야마토가 된다.",3,{"transform":"hist_yamato","support":{"monarchy":12},"stability":6},all=["wa_kofun"],cond={"min_provinces":24,"min_year":200}),
 N("wa_five","왜의 다섯 왕","남조에 거듭 사신을 보내 장군의 칭호를 받는다.",2,{"relations_tag":{"HAN":15},"modifier":M("wa_five","다섯 왕의 칭호",combat=0.05,tax=0.05)},all=["wa_yamato"]),
])
S["SEL"] = ("셀레우코스의 길", [
 N("sel_satrap","총독 체제 정비","넓은 땅을 총독들에게 나누어 다스린다.",2,{"stability":6,"modifier":M("sel_satrap","총독 체제",tax=0.08)}),
 N("sel_anabasis","안티오코스의 원정","동방과 서방으로 대왕의 원정에 나선다.",2,{"units":3,"claims":"neighbors"},all=["sel_satrap"],ex=["sel_apamea"],br=True),
 N("sel_apamea","아파메이아의 화약","로마와 강화하고 타우루스 너머를 내준다.",1,{"stability":8,"gold":-15,"relations_tag":{"ROM":20}},all=["sel_satrap"],ex=["sel_anabasis"],br=True),
 N("sel_poleis","그리스 도시 세우기","새 도시마다 그리스 사람들을 불러 모은다.",2,{"pop_growth":0.04,"modifier":M("sel_poleis","헬레니즘 도시",growth=0.1,research=0.05)}),
 N("sel_antioch","안티오키아 확장","도읍을 넓히고 물길을 끌어온다.",2,{"build":"aqueduct","modifier":M("sel_antioch","동방의 여왕",tax=0.1)},all=["sel_poleis"]),
 N("sel_elephants","전투 코끼리 부대","인도에서 온 코끼리로 군을 꾸린다.",2,{"units":2,"modifier":M("sel_elephants","코끼리 부대",combat=0.08)},any=["sel_anabasis","sel_satrap"]),
 N("sel_temples","성전의 재물을 거두다","신전의 보물로 군비를 메운다.",1,{"gold":25,"discontent":12,"stability":-5},all=["sel_antioch"],ex=["sel_gods"],br=True),
 N("sel_gods","여러 신을 받들다","땅마다의 신을 존중해 민심을 얻는다.",2,{"stability":8,"modifier":M("sel_gods","신들의 평화",stability=1)},all=["sel_antioch"],ex=["sel_temples"],br=True),
 N("sel_east","동방 총독령 되찾기","떨어져 나간 동방의 땅을 다시 요구한다.",2,{"claims":["PAR","BAC"],"units":2},any=["sel_elephants","sel_gods"]),
 N("sel_road","왕의 길 재건","옛 페르시아의 큰 길을 다시 닦는다.",2,{"build":"road","modifier":M("sel_road","왕의 길",trade=0.04,tax=0.05)},any=["sel_east","sel_temples"]),
])
S["MRY"] = ("마우리아의 길", [
 N("mry_arth","아르타샤스트라","재상의 책에 따라 세금과 관리를 다스린다.",2,{"modifier":M("mry_arth","아르타샤스트라",tax=0.1)}),
 N("mry_spies","첩자의 그물","나라 곳곳에 눈과 귀를 둔다.",1,{"stability":5,"modifier":M("mry_spies","첩자의 그물",defense=0.15)},all=["mry_arth"]),
 N("mry_kalinga","칼링가 원정","동쪽 바닷가의 칼링가를 친다.",2,{"units":3,"claims":["KAL"],"discontent":10},all=["mry_arth"],ex=["mry_dhamma"],br=True),
 N("mry_dhamma","다르마의 통치","전쟁을 뉘우치고 법으로 다스리겠다고 새긴다.",2,{"stability":12,"support":{"theocracy":8},"modifier":M("mry_dhamma","다르마",stability=2)},all=["mry_arth"],ex=["mry_kalinga"],br=True),
 N("mry_pillars","칙령 석주","왕의 말씀을 돌기둥에 새겨 곳곳에 세운다.",2,{"build":"temple","modifier":M("mry_pillars","칙령 석주",research=0.05)},all=["mry_dhamma"]),
 N("mry_road","북쪽 큰길","갠지스에서 서북까지 큰길을 닦는다.",2,{"build":"road","modifier":M("mry_road","북쪽 큰길",trade=0.04,tax=0.05)}),
 N("mry_elephants","코끼리 군단","수천 마리 코끼리로 군을 꾸린다.",2,{"units":2,"modifier":M("mry_elephants","코끼리 군단",combat=0.08)},any=["mry_kalinga","mry_spies"]),
 N("mry_stupa","불탑을 세우다","부처의 사리를 나누어 탑을 세운다.",2,{"stability":6,"modifier":M("mry_stupa","불탑",growth=0.1)},all=["mry_pillars"]),
 N("mry_sangha","승가를 보살피다","승려들의 공동체를 후원한다.",1,{"support":{"theocracy":10},"discontent":-10},all=["mry_stupa"]),
 N("mry_generals","장군들의 충성","군의 녹봉을 올려 장군들을 붙잡는다.",1,{"manpower":20,"modifier":M("mry_generals","장군들의 충성",discipline=0.03)},any=["mry_elephants","mry_sangha"]),
])
S["XIO"] = ("흉노의 길", [
 N("xio_modu","울리는 화살","묵특의 명적으로 군을 하나로 묶는다.",1,{"stability":5,"modifier":M("xio_modu","울리는 화살",discipline=0.03,combat=0.05)}),
 N("xio_24","스물네 장","좌우 현왕과 스물네 장으로 초원을 나눈다.",2,{"stability":8,"modifier":M("xio_24","스물네 장",manpower=0.1)},all=["xio_modu"]),
 N("xio_baideng","백등산 포위","한의 황제를 산 위에 가둔다.",2,{"units":3,"claims":["HAN"]},all=["xio_modu"],ex=["xio_heqin"],br=True),
 N("xio_heqin","화친을 받다","한의 공주와 비단, 곡식을 해마다 받는다.",1,{"gold":25,"relations_tag":{"HAN":20},"modifier":M("xio_heqin","화친의 공물",tax=0.1)},all=["xio_modu"],ex=["xio_baideng"],br=True),
 N("xio_yuezhi","월지를 몰아내다","서쪽의 월지를 쳐서 하서를 차지한다.",2,{"claims":["YUE"],"units":2},all=["xio_24"]),
 N("xio_west","서역을 거느리다","오아시스 나라들에게서 세금을 거둔다.",2,{"modifier":M("xio_west","동복도위",trade=0.04,tax=0.08)},any=["xio_yuezhi"]),
 N("xio_herds","말 떼를 늘리다","목초지를 나누어 말과 양을 불린다.",2,{"modifier":M("xio_herds","큰 말 떼",manpower=0.15,food=0.08)},any=["xio_24","xio_heqin"]),
 N("xio_south","남쪽으로 귀부","남쪽 무리가 한에 붙어 살길을 찾는다.",1,{"stability":10,"relations_tag":{"HAN":30},"support":{"monarchy":8}},any=["xio_herds","xio_west"],ex=["xio_north"],br=True,cond={"max_stability":45}),
 N("xio_north","북쪽 초원을 지키다","한에 굽히지 않고 고비 북쪽을 지킨다.",2,{"units":2,"modifier":M("xio_north","초원의 기개",combat=0.05)},any=["xio_herds","xio_west"],ex=["xio_south"],br=True),
 N("xio_chanyu","하늘의 아들 선우","탱리고도선우의 이름으로 모든 활 쏘는 백성을 다스린다.",2,{"stability":6,"support":{"tribal":10},"modifier":M("xio_chanyu","탱리고도선우",stability=1)},any=["xio_west","xio_north","xio_south"]),
])
S["PTO"] = ("프톨레마이오스의 길", [
 N("pto_pharos","등대의 항구","알렉산드리아 항구를 넓히고 등불을 밝힌다.",2,{"build":"harbor","modifier":M("pto_pharos","알렉산드리아 항구",trade=0.04)}),
 N("pto_museum","무세이온","학자들을 불러 모아 책을 모은다.",2,{"build":"library","modifier":M("pto_museum","무세이온",research=0.1)}),
 N("pto_grain","나일의 곡식","범람한 강가의 밀을 거두어 바다 건너 판다.",2,{"modifier":M("pto_grain","나일의 곡식",food=0.15,tax=0.05)}),
 N("pto_priests","이집트 사제와 손잡다","사제들의 회의에 땅과 특권을 돌려준다.",1,{"stability":8,"support":{"theocracy":8}},any=["pto_grain","pto_museum"],ex=["pto_greek"],br=True),
 N("pto_greek","그리스인의 궁정","궁정과 군을 그리스 사람만으로 채운다.",1,{"discontent":10,"modifier":M("pto_greek","그리스인의 궁정",manpower=0.1)},any=["pto_grain","pto_museum"],ex=["pto_priests"],br=True),
 N("pto_native","이집트인 병사","이집트 사람들에게도 창을 쥐어 준다.",2,{"units":2,"modifier":M("pto_native","이집트인 병사",manpower=0.2)},all=["pto_priests"]),
 N("pto_navy","큰 함대","파로스 앞바다에 큰 배들을 띄운다.",2,{"units":2,"modifier":M("pto_navy","큰 함대",defense=0.15)},all=["pto_pharos"]),
 N("pto_red","홍해 교역","홍해의 항구로 인도의 향료를 들여온다.",2,{"modifier":M("pto_red","홍해 교역",trade=0.04,tax=0.1)},all=["pto_grain"]),
 N("pto_rome","로마의 벗","원로원에 선물을 보내 로마의 벗이 된다.",1,{"stability":5,"relations_tag":{"ROM":25}},any=["pto_navy","pto_museum"]),
 N("pto_queen","여왕의 꿈","옛 왕국의 땅을 다시 요구한다.",2,{"claims":"neighbors","modifier":M("pto_queen","여왕의 꿈",combat=0.05)},all=["pto_rome","pto_red"]),
])
S["CAR"] = ("카르타고의 길", [
 N("car_barca","바르카 가문의 히스파니아","은광과 병사가 있는 히스파니아로 나아간다.",2,{"units":2,"claims":["CLT","LUS"]}),
 N("car_sufete","수페스의 개혁","한니발이 관리의 부정을 쳐내고 세금을 바로잡는다.",2,{"stability":8,"modifier":M("car_sufete","수페스의 개혁",tax=0.1)}),
 N("car_pay","배상금을 갚다","로마에 진 빚을 일찍 갚아 평화를 산다.",1,{"gold":-20,"stability":5,"relations_tag":{"ROM":25}},all=["car_sufete"],ex=["car_revenge"],br=True),
 N("car_revenge","복수를 준비하다","몰래 군을 기르고 로마를 노린다.",2,{"units":3,"claims":["ROM"],"modifier":M("car_revenge","복수의 맹세",manpower=0.1)},any=["car_sufete","car_barca"],ex=["car_pay"],br=True),
 N("car_cothon","원형 군항","둥근 군항에 배들을 숨긴다.",2,{"build":"harbor","modifier":M("car_cothon","코톤",trade=0.04)}),
 N("car_mago","마고의 농서","큰 농장의 법을 책으로 엮는다.",2,{"tech":"agriculture","modifier":M("car_mago","마고의 농서",food=0.1,tax=0.05)}),
 N("car_merc","용병을 사다","리비아와 발레아레스의 용병을 부른다.",1,{"units":3,"gold":-15},any=["car_barca","car_revenge"]),
 N("car_numidia","누미디아와 화해","이웃 누미디아와 국경을 정한다.",1,{"relations_tag":{"NUM":30}},any=["car_pay","car_mago"]),
 N("car_trade","서지중해의 상인","바다 건너 모든 항구에 상관을 둔다.",2,{"modifier":M("car_trade","서지중해의 상인",tax=0.15)},any=["car_cothon","car_mago"]),
 N("car_walls","삼중 성벽","도읍을 세 겹의 성벽으로 두른다.",3,{"build":"walls","modifier":M("car_walls","삼중 성벽",defense=0.25)},any=["car_revenge","car_numidia"]),
])
S["PAR"] = ("파르티아의 길", [
 N("par_arsaces","아르사케스 왕가","초원에서 온 왕가가 이란의 왕좌에 앉는다.",2,{"stability":8,"support":{"monarchy":10}}),
 N("par_archers","말 위의 궁수","달아나며 쏘는 기마 궁수를 기른다.",2,{"units":2,"modifier":M("par_archers","말 위의 궁수",combat=0.08)}),
 N("par_mithridates","미트리다테스의 정복","메디아와 메소포타미아로 나아간다.",2,{"units":2,"claims":["SEL","BAC"]},all=["par_archers"]),
 N("par_greek","그리스인의 벗","동전에 '그리스인의 벗'이라 새겨 도시들을 달랜다.",1,{"relations_neighbors":10,"modifier":M("par_greek","그리스인의 벗",trade=0.04)},all=["par_arsaces"]),
 N("par_ctesiphon","크테시폰","티그리스 강가에 겨울 도읍을 둔다.",2,{"build":"market","modifier":M("par_ctesiphon","크테시폰",tax=0.1)},all=["par_mithridates"]),
 N("par_silk","비단길의 길목","동서를 오가는 상인에게서 세를 거둔다.",2,{"tech":"silk_roads","modifier":M("par_silk","비단길의 길목",trade=0.04,tax=0.05)},any=["par_ctesiphon","par_greek"]),
 N("par_houses","일곱 가문과 나누다","큰 귀족 가문들에게 땅과 군을 나눈다.",1,{"stability":6,"discontent":-10,"modifier":M("par_houses","일곱 가문",manpower=0.15)},all=["par_arsaces"],ex=["par_crown"],br=True),
 N("par_crown","왕권을 세우다","귀족들을 누르고 왕이 직접 다스린다.",1,{"support":{"monarchy":12},"discontent":12,"modifier":M("par_crown","왕의 손",tax=0.1)},all=["par_arsaces"],ex=["par_houses"],br=True),
 N("par_cataphract","쇠비늘 기병","말과 사람 모두 쇠비늘을 입힌다.",2,{"modifier":M("par_cataphract","카타프락트",combat=0.1)},all=["par_archers"],any=["par_houses","par_crown"]),
 N("par_armenia","아르메니아의 왕좌","형제를 아르메니아의 왕으로 세운다.",2,{"claims":["ARM"],"relations_tag":{"ARM":20}},all=["par_cataphract"]),
])
S["MAC"] = ("마케도니아의 길", [
 N("mac_phalanx","팔랑크스 재정비","긴 창의 밀집 대형을 다시 훈련한다.",2,{"modifier":M("mac_phalanx","팔랑크스",combat=0.05,defense=0.15)}),
 N("mac_philip","필리포스의 야망","그리스와 에게해를 다시 손에 넣으려 한다.",2,{"units":2,"claims":"neighbors"},all=["mac_phalanx"],ex=["mac_quiet"],br=True),
 N("mac_quiet","로마와 거리를 두다","서쪽의 강자를 자극하지 않는다.",1,{"stability":6,"relations_tag":{"ROM":20}},all=["mac_phalanx"],ex=["mac_philip"],br=True),
 N("mac_mines","판가이온 광산","금은 광산을 다시 연다.",2,{"gold":20,"modifier":M("mac_mines","판가이온 광산",tax=0.1)}),
 N("mac_league","그리스 동맹","그리스 도시들과 동맹을 맺는다.",1,{"relations_neighbors":12},any=["mac_philip"]),
 N("mac_hellas","그리스를 거느리다","아카이아와 아이톨리아를 요구한다.",2,{"claims":["ACH","AET"]},all=["mac_league"]),
 N("mac_pella","펠라의 궁정","학자와 시인을 궁정에 부른다.",2,{"build":"library","modifier":M("mac_pella","펠라의 궁정",research=0.05)},any=["mac_quiet","mac_mines"]),
 N("mac_fleet","에게해 함대","섬들을 지킬 함대를 짓는다.",2,{"build":"harbor","units":2},all=["mac_mines"]),
 N("mac_heir","알렉산드로스의 후계","대왕의 나라라는 이름을 다시 내건다.",2,{"stability":8,"support":{"monarchy":10},"modifier":M("mac_heir","대왕의 후계",manpower=0.1)},any=["mac_hellas","mac_pella"]),
])
S["BUY"] = ("부여의 길", [
 N("buy_four","사출도","마가, 우가, 저가, 구가가 네 길을 나누어 맡는다.",2,{"stability":8,"modifier":M("buy_four","사출도",manpower=0.1)}),
 N("buy_horse","이름난 말","부여의 말은 멀리까지 이름이 났다.",2,{"tech":"horseback","modifier":M("buy_horse","이름난 말",combat=0.05)}),
 N("buy_yeonggo","영고","섣달에 하늘에 제사 지내고 죄수를 풀어 준다.",1,{"stability":6,"discontent":-10,"support":{"theocracy":6}},all=["buy_four"]),
 N("buy_han","한과 손잡다","남쪽의 한과 사신을 주고받는다.",1,{"gold":15,"relations_tag":{"HAN":25}},all=["buy_four"],ex=["buy_alone"],br=True),
 N("buy_alone","스스로 서다","누구에게도 기대지 않고 성을 굳힌다.",2,{"units":2,"modifier":M("buy_alone","홀로 선 나라",defense=0.2)},all=["buy_four"],ex=["buy_han"],br=True),
 N("buy_iron","쇠 무기","쇠로 창과 갑옷을 만든다.",2,{"tech":"iron","modifier":M("buy_iron","쇠 무기",production=0.1)}),
 N("buy_south","남쪽으로 간 무리","남쪽으로 떠난 무리와 끈을 이어 둔다.",1,{"pop_growth":0.03,"relations_tag":{"GJS":20}},any=["buy_yeonggo"]),
 N("buy_east","동쪽 바닷가로","동쪽 바닷가까지 땅을 넓힌다.",2,{"claims":"neighbors"},all=["buy_iron"]),
 N("buy_king","왕권 강화","흉년의 책임을 왕에게 묻는 옛 법을 고친다.",2,{"support":{"monarchy":12},"discontent":10,"modifier":M("buy_king","왕권",tax=0.08)},any=["buy_han","buy_alone"]),
])
S["JIN"] = ("진국의 길", [
 N("jin_rice","저수지와 벼","둑을 쌓아 물을 모으고 벼를 심는다.",2,{"pop_growth":0.03,"modifier":M("jin_rice","저수지",food=0.1)}),
 N("jin_sodo","소도","큰 나무에 방울과 북을 달아 신성한 땅을 둔다.",1,{"stability":8,"support":{"theocracy":6}}),
 N("jin_iron","변진의 쇠","쇠를 캐어 낙랑과 왜에 판다.",2,{"tech":"iron","modifier":M("jin_iron","변진의 쇠",tax=0.1)}),
 N("jin_trade","바다 건너 교역","낙랑과 왜를 잇는 바닷길을 쥔다.",2,{"relations_tag":{"WAA":20,"HAN":10},"modifier":M("jin_trade","바닷길",trade=0.04)},all=["jin_iron"]),
 N("jin_mokji","목지국의 진왕","목지국의 왕이 여러 나라를 대표한다.",2,{"stability":6,"support":{"monarchy":8}},any=["jin_sodo","jin_rice"]),
 N("jin_refugee","북쪽 유민","고조선의 왕과 유민이 남쪽으로 내려온다.",1,{"pop_growth":0.04,"manpower":20,"discontent":10},all=["jin_mokji"]),
 N("jin_unite","삼한을 묶다","작은 나라들을 힘으로 하나로 묶는다.",2,{"units":2,"claims":"neighbors"},any=["jin_refugee","jin_trade"],ex=["jin_league"],br=True),
 N("jin_league","느슨한 연맹","나라마다 제 왕을 두고 함께 지킨다.",1,{"stability":8,"relations_neighbors":10},any=["jin_refugee","jin_trade"],ex=["jin_unite"],br=True),
 N("jin_walls","흙으로 쌓은 성","나라마다 흙성을 쌓는다.",2,{"build":"walls","modifier":M("jin_walls","흙성",defense=0.15)},any=["jin_unite","jin_league"]),
])
S["NYU"] = ("남월의 길", [
 N("nyu_zhao","조타의 나라","북에서 온 장수가 남쪽 바닷가에 나라를 세운다.",2,{"stability":8,"support":{"monarchy":8}}),
 N("nyu_emperor","황제를 칭하다","스스로 무제라 부르고 이웃을 거느린다.",2,{"claims":["MYU","AUL"],"relations_tag":{"HAN":-20}},all=["nyu_zhao"],ex=["nyu_vassal"],br=True),
 N("nyu_vassal","한의 번국","한의 신하가 되어 평화를 지킨다.",1,{"stability":6,"gold":15,"relations_tag":{"HAN":30}},all=["nyu_zhao"],ex=["nyu_emperor"],br=True),
 N("nyu_panyu","번우 항구","남쪽 바다의 큰 항구를 연다.",2,{"build":"harbor","modifier":M("nyu_panyu","번우 항구",trade=0.04)}),
 N("nyu_mix","월인과 한인","월의 풍습을 따르며 두 백성을 하나로 묶는다.",2,{"discontent":-10,"pop_growth":0.03},all=["nyu_zhao"]),
 N("nyu_rice","두 번 거두는 벼","따뜻한 땅에서 한 해에 두 번 거둔다.",2,{"modifier":M("nyu_rice","두벌농사",food=0.15)}),
 N("nyu_navy","누선","다락이 있는 큰 배를 짓는다.",2,{"units":2,"modifier":M("nyu_navy","누선",defense=0.15)},all=["nyu_panyu"]),
 N("nyu_south","남쪽 바닷가로","어우락의 땅을 요구한다.",2,{"claims":["AUL"],"units":2},any=["nyu_emperor","nyu_navy"]),
 N("nyu_pearl","진주와 상아","바다와 숲의 보물을 거두어 판다.",2,{"modifier":M("nyu_pearl","진주와 상아",tax=0.1)},any=["nyu_panyu","nyu_rice"]),
])
S["SAT"] = ("사타바하나의 길", [
 N("sat_ports","서쪽 바닷가 항구","서쪽 항구로 로마 상인을 맞는다.",2,{"build":"harbor","modifier":M("sat_ports","서해안 항구",trade=0.04)}),
 N("sat_brahmins","브라만 후원","제사를 크게 지내고 브라만에게 땅을 준다.",1,{"stability":6,"support":{"theocracy":8}}),
 N("sat_caves","불교 석굴","바위를 깎아 승려들의 집과 법당을 만든다.",2,{"discontent":-10,"modifier":M("sat_caves","석굴 사원",research=0.05,stability=1)}),
 N("sat_deccan","데칸 고원","고원의 여러 부족을 거느린다.",2,{"units":2,"claims":"neighbors"}),
 N("sat_gautami","가우타미푸트라의 반격","서북에서 내려온 사카를 몰아낸다.",2,{"units":3,"modifier":M("sat_gautami","왕 중의 왕",combat=0.08)},all=["sat_deccan"]),
 N("sat_coins","왕의 동전","왕의 얼굴을 새긴 동전을 찍는다.",2,{"tech":"currency","modifier":M("sat_coins","왕의 동전",tax=0.1)}),
 N("sat_amaravati","아마라바티","강가에 큰 탑과 도시를 세운다.",2,{"build":"temple","modifier":M("sat_amaravati","아마라바티",growth=0.1)},any=["sat_caves"]),
 N("sat_queen","왕비의 섭정","어린 왕을 대신해 왕비가 나라를 다스린다.",1,{"stability":8},any=["sat_brahmins"]),
 N("sat_gold","로마의 금화","후추를 팔고 금화를 받는다.",1,{"gold":25,"modifier":M("sat_gold","로마의 금화",tax=0.05)},all=["sat_ports"]),
])
S["ARM"] = ("아르메니아의 길", [
 N("arm_artaxias","아르탁시아스 왕조","셀레우코스에서 떨어져 나와 왕국을 세운다.",2,{"stability":8,"support":{"monarchy":8}}),
 N("arm_artashat","아르타샤트","아락스 강가에 새 도읍을 쌓는다.",2,{"build":"walls","modifier":M("arm_artashat","아르타샤트",defense=0.15)}),
 N("arm_tigranes","티그라네스 대왕","바다에서 바다까지 나라를 넓힌다.",2,{"units":3,"claims":"neighbors"},all=["arm_artaxias"],ex=["arm_buffer"],br=True),
 N("arm_buffer","두 제국 사이","로마와 파르티아 사이에서 줄을 탄다.",1,{"stability":8,"relations_tag":{"ROM":15,"PAR":15}},all=["arm_artaxias"],ex=["arm_tigranes"],br=True),
 N("arm_tigranocerta","티그라노케르타","정복한 땅의 사람들을 옮겨 새 도시를 채운다.",2,{"pop_growth":0.03,"modifier":M("arm_tigranocerta","티그라노케르타",tax=0.1)},all=["arm_tigranes"]),
 N("arm_mountains","산의 요새","높은 산의 골짜기마다 요새를 둔다.",2,{"modifier":M("arm_mountains","산의 요새",defense=0.25)},all=["arm_artashat"]),
 N("arm_cavalry","아르메니아 기병","산악 귀족들의 기병을 모은다.",2,{"modifier":M("arm_cavalry","아르메니아 기병",combat=0.05,manpower=0.1)}),
 N("arm_trade","상인의 길","흑해와 메소포타미아를 잇는 길을 지킨다.",2,{"modifier":M("arm_trade","상인의 길",trade=0.04,tax=0.05)},any=["arm_buffer","arm_tigranocerta"]),
])
S["DAC"] = ("다키아의 길", [
 N("dac_burebista","부레비스타의 통일","흩어진 다키아 부족을 하나로 묶는다.",2,{"stability":8,"claims":"neighbors"}),
 N("dac_zalmoxis","잘목시스 신앙","대사제와 함께 백성의 마음을 모은다.",1,{"discontent":-10,"support":{"theocracy":8}}),
 N("dac_gold","산의 금","카르파티아 산의 금을 캔다.",2,{"gold":25,"modifier":M("dac_gold","산의 금",tax=0.08)}),
 N("dac_fortress","사르미제게투사","산꼭대기 도읍을 돌로 두른다.",2,{"build":"walls","modifier":M("dac_fortress","산의 도읍",defense=0.2)},all=["dac_burebista"]),
 N("dac_falx","굽은 칼","두 손으로 쥐는 굽은 칼을 벼린다.",2,{"modifier":M("dac_falx","팔크스",combat=0.08)}),
 N("dac_decebalus","데케발루스의 싸움","강 건너 로마에 맞선다.",2,{"units":3,"claims":["ROM"]},all=["dac_fortress"],ex=["dac_client"],br=True),
 N("dac_client","로마의 손님 왕","로마의 돈과 장인을 받고 평화를 지킨다.",1,{"gold":15,"relations_tag":{"ROM":25}},all=["dac_fortress"],ex=["dac_decebalus"],br=True),
 N("dac_bastarnae","이웃 부족과 손잡다","바스타르나이와 사르마티아와 손을 잡는다.",1,{"units":2,"relations_neighbors":10},any=["dac_zalmoxis","dac_falx"]),
])
S["BAC"] = ("박트리아의 길", [
 N("bac_cities","천 개 도시의 나라","옥수스 강가에 그리스 도시를 늘린다.",2,{"pop_growth":0.04,"modifier":M("bac_cities","천 개 도시",growth=0.1)}),
 N("bac_treaty","에우티데모스의 화약","셀레우코스 왕과 화약을 맺고 왕으로 인정받는다.",1,{"stability":6,"relations_tag":{"SEL":20}}),
 N("bac_india","인도로 내려가다","힌두쿠시를 넘어 인도로 나아간다.",2,{"units":2,"claims":["MRY"]},any=["bac_treaty","bac_cavalry"],ex=["bac_hold"],br=True),
 N("bac_hold","힌두쿠시를 지키다","산을 넘지 않고 고향을 굳힌다.",2,{"modifier":M("bac_hold","산의 방벽",defense=0.2)},any=["bac_treaty","bac_cavalry"],ex=["bac_india"],br=True),
 N("bac_coins","두 언어의 동전","그리스 글과 인도 글을 함께 새긴 동전을 찍는다.",2,{"modifier":M("bac_coins","두 언어의 동전",trade=0.04,tax=0.05)}),
 N("bac_aikhanoum","강가의 그리스 도시","극장과 학교가 있는 도시를 세운다.",2,{"build":"library","modifier":M("bac_aikhanoum","강가의 학교",research=0.05)},all=["bac_cities"]),
 N("bac_cavalry","박트리아 기병","초원과 맞선 기병을 기른다.",2,{"modifier":M("bac_cavalry","박트리아 기병",combat=0.05,manpower=0.1)}),
 N("bac_menander","왕과 승려의 문답","인도의 승려와 법을 논하고 불법을 받든다.",2,{"stability":6,"support":{"theocracy":6}},all=["bac_india"]),
])
S["NUM"] = ("누미디아의 길", [
 N("num_masinissa","마시니사의 통일","동서 누미디아를 한 왕 아래 묶는다.",2,{"stability":8,"support":{"monarchy":8}}),
 N("num_riders","누미디아 기병","안장 없이 말을 모는 기병을 기른다.",2,{"modifier":M("num_riders","누미디아 기병",combat=0.05,manpower=0.1)}),
 N("num_fields","밀밭과 정착","떠돌던 사람들을 마을에 앉혀 밀을 심게 한다.",2,{"pop_growth":0.03,"modifier":M("num_fields","밀밭",food=0.1)}),
 N("num_rome","로마의 동맹","로마와 손잡고 카르타고를 견제한다.",1,{"relations_tag":{"ROM":30}},all=["num_masinissa"],ex=["num_jugurtha"],br=True),
 N("num_jugurtha","유구르타의 길","로마에 굽히지 않고 이웃을 친다.",2,{"units":3,"claims":"neighbors"},all=["num_masinissa"],ex=["num_rome"],br=True),
 N("num_cirta","키르타","도읍 키르타를 성벽으로 두른다.",2,{"build":"walls","modifier":M("num_cirta","키르타",tax=0.05)},any=["num_fields"]),
 N("num_carthage","카르타고 땅을 넘보다","옛 국경 너머 카르타고의 땅을 요구한다.",2,{"claims":["CAR"]},any=["num_rome","num_jugurtha"]),
])
S["BRI"] = ("브리타니아의 길", [
 N("bri_hillforts","언덕 요새","언덕마다 흙벽과 도랑을 두른다.",2,{"modifier":M("bri_hillforts","언덕 요새",defense=0.2)}),
 N("bri_druids","드루이드","드루이드가 부족들 사이의 다툼을 가른다.",1,{"stability":6,"support":{"theocracy":8}}),
 N("bri_tin","주석 교역","남서쪽 바닷가의 주석을 대륙에 판다.",2,{"gold":15,"modifier":M("bri_tin","주석 교역",trade=0.04)}),
 N("bri_chariots","전차 전사","두 바퀴 전차를 모는 전사를 기른다.",2,{"modifier":M("bri_chariots","전차 전사",combat=0.05)}),
 N("bri_kings","부족의 왕","큰 부족의 우두머리가 왕이 된다.",2,{"support":{"monarchy":10}},any=["bri_druids","bri_tin"]),
 N("bri_resist","끝까지 맞서다","바다 건너 온 침략자에 맞서 싸운다.",2,{"units":3,"modifier":M("bri_resist","저항",defense=0.15)},any=["bri_kings","bri_chariots"],ex=["bri_client"],br=True),
 N("bri_client","로마의 손님 왕","로마의 벗이 되어 왕좌를 지킨다.",1,{"gold":20,"relations_tag":{"ROM":25}},any=["bri_kings","bri_chariots"],ex=["bri_resist"],br=True),
 N("bri_uprising","여왕의 봉기","모욕당한 여왕을 따라 부족들이 일어난다.",2,{"units":2,"discontent":-10},all=["bri_resist"]),
])
out = {"_comment": "Nation route sets, one per realm, merged over routes.json by Rules.load (same rules as there). Generated from tools/gen_routes_nations.py.", "sets": {}}
for tag, (name, nodes) in S.items():
    out["sets"][tag] = {"name": name, "tier": "major", "nodes": nodes}
json.dump(out, open(sys.argv[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print(len(S), sum(len(v[1]) for v in S.values()))
