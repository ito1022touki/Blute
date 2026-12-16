# 넘겨받는 분께 (HANDOFF)

2026-12-16 08:30 KST 무렵, 작업이 Claude Code 세션 "블뤼테"로 옮겨 갑니다.
이 파일이 그때까지의 상태입니다. 요청 전체 목록은 BACKLOG.md, 설계 결정은 DECISIONS.md에 있습니다.

## 지금 판 (2026-12-16 갱신)

- **1.2.0**: scripts/sim/nation_projects.gd. 생산 한도(40 + 생산×6)를 넘는 그달 생산이 나라 사업으로 감
  (economy.gd process_month_part). 저장 키 "projects" {pick, bank}. AI는 늘 "알아서". tests/test_nation_projects.gd
- 1.3.0: 건설 화면 scripts/ui/build_picker.gd (BuildPicker; 명령 줄 "건설"·B 키; main._click이 먼저 넘김; ESC로 닫음).
  economy.site_reason / fits_land: 해안 조건을 CityWorks.can_queue도 씀; 불러올 때 clear_inland_harbors().
  fronts.DISENGAGE_ORG 0.2 (u["fbo"]는 campaign._leave_fight에서 지움). unit_layer._draw_fallback.
  NationProjects.share/set_share (sim.project_share), growth_for (sim.city_grower: 빼앗기면 잠듦). tests/test_build_picker.gd.
- 1.2.1: 후퇴선 수정 (fronts.gd set_fallback: 공격 중 사단 halt, atk 지움; _place_on_line: fb면 적 땅 위 사단도 이동;
  _order: 전선 없는 군도 그린 후퇴선 지킴). tests/test_fallback.gd. 나라 사업 "도시 키우기" (sim.project_city, sim.city_growth,
  cities.target_share "나라 사업으로 키움", 최대 +25%p).
- 1.1.1: 부대 숫자판 왼쪽에 군기 (UiIcons.flag, 문장과 같은 색·무늬).

- **1.1.0** (전선 전쟁이 다시 기본, 설정 "전쟁: 전선/묶음"). 1.1에서 새로 붙은 층:
  - scripts/sim/hoi_combat.gd: 공격·방어·돌파, 막은 공격 10%·못 막은 공격 40% 명중, 돌파 = 공격 ×0.8 + 충격 ×1.5 + 측면.
    campaign.gd `_blows`, `_drop_spent`(조직력 바닥난 사단 혼자 이탈). tests/test_hoi_combat.gd
  - scripts/sim/front_shift.gd: 그은 전선 구간이 진격을 따라감, 같은 적의 군들이 국경 분할, 채움 표시. tests/test_front_shift.gd
  - scripts/sim/city_works.gd: 생산으로 달마다 공사비, 금으로 구매, 대기열 4. tests/test_city_works.gd
  - scripts/sim/people_traits.gd + data/rules/people_traits.json (tools/gen_people_traits.py): 25개 민족 능력·건물·부대.
    새 부대 14개는 units.json 끝에 붙임 (저장의 부대 번호 유지). tests/test_people_traits.gd
  - scripts/sim/city_founding.gd: 새 도시, 이름은 땅+민족 규칙. 저장 키 "founded". tests/test_city_founding.gd
  - scripts/ui/city_screen.gd: 도시 화면. tests/test_city_screen.gd
  - 측정 (seed 7, 20년): 땅 주인 바뀐 수 348 → 447, 흉노가 한에 망함 (씨앗 하나, 더 볼 것). AI는 금이 모자라 새 도시를 2년에 1개쯤만 세움.

- **1.0.0 정식판**. 전쟁 기본값이 "묶음 부대"로 바뀌었습니다 (scripts/ui/war_stacks.gd, tests/test_war_stacks.gd,
  tests/test_tutorial_stacks.gd). 한 땅의 우리 부대가 한 묶음, 클릭으로 고르고 오른쪽 클릭으로 이동·공격,
  전투와 공성은 저절로. 전선·화살표는 설정 "전쟁: 자세히"에서만 (test_drag, test_tutorial은 자세히로 고정).
- 항복하면 진 나라 땅 전부가 넘어감 (surrender.gd `_hand_over_rest`). AI끼리 100년: 살아남는 나라 55 → 38, 조정 필요할 수 있음.
- 전사자가 수도 한 곳이 아니라 나라 전체 인구에서 고르게 빠짐 (military.gd `settle_losses`).
- 아무것도 고르지 않고 나라를 오른쪽 클릭하면 나라 정보 창 (scripts/ui/nation_card.gd).

## 예전 기록 (0.9.2 때)

- 마지막으로 내보낸 판: **0.9.2** (project.godot `config/version`). 무료 데모, 가격 없음.
- main에는 0.9.2 뒤에 아래 커밋이 더 있습니다. 아직 exe로 내보내지 않았습니다. 다음에 내보낼 판은 0.9.3입니다.
  - 공세 AI가 물러난 적을 쫓음 (scripts/sim/ai.gd `_pursuit`, tests/test_ai_pursuit.gd)
  - 길 찾기 약 1.85배 빠르게, 경로는 예전과 똑같이 (scripts/sim/military.gd `find_path`, tests/test_path_find.gd)
  - 비용 버튼이 돈이 들어오는 즉시 켜짐 (scripts/ui/game_ui.gd `_live`, `recheck_costs`, tests/test_live_costs.gd)
  - 땅이 띄엄띄엄 흩어지지 않게 (scripts/sim/tidy_borders.gd, tests/test_tidy_borders.gd)
- 학생용으로 권한 판은 여전히 0.7.2 데모입니다 (beullwite-demo-0.7.2-windows.zip).

## 개발 원칙 (토우마님 지시, 2026-12-15 23:04 KST)

- 게임의 정체성: "좋아하는 민족의 일생일대를 플레이할 수 있다". 새 게임을 만들지 말 것.
- 기존 시스템은 그대로 두고, 새 기능은 따로 떨어진 층(파일)으로 붙일 것.
- 예전 저장 파일이 계속 열려야 함 (simulation.gd `SAVE_VERSION`, 마이그레이션은 load_from).
- 작게 나눠 만들고, 하나 만들 때마다 테스트.
- 판마다: 테스트 전체 → 커밋·푸시 → exe zip + 프로젝트 zip → 짧은 한국어 보고.
- 좋음은 초록 ▲, 나쁨은 빨강 ▼.
- 그림이나 게임을 만들 때는 frontend 플러그인(디자인 스킬)을 함께 쓸 것.
- 성능 기준: 토우마님 노트북 LG 16U70R (Ryzen 5 7530U 내장 그래픽, 16 GB, 1920x1200). 0.6.3 전쟁 중 평균 38, 최저 12 FPS.

## 끝낸 것 (이번 밤)

- 0.9.0~0.9.2: 민족 6단계 전부 (민족 고르기, 관련 나라, 민족 지도 7번, 멸망 뒤 같은 민족 나라로 이어 하기, 민족 연대기, 민족의 꿈과 최종 평가). 큰 나라가 처음부터 지역별 민족 분포를 가짐. 꿈 점수는 AI 12판으로 맞춤.
- 비용 버튼 늦게 켜짐: 패널은 실시간에서 한 달에 한 번, 마우스가 올라가 있으면 아예 다시 그리지 않아서 생긴 문제였습니다. 이제 비용이 드는 버튼(건물, 불가사의, 모병, 개척, 서두르기, 장군·용병 고용, 개량, 대응책, 선물, 망명 지원)은 자기 조건을 따로 들고 있다가, 플레이어의 금·생산·인력이 바뀌면 0.15초 안에 다시 켜지거나 꺼집니다. 패널을 다시 만들지 않으므로 마우스가 올라가 있어도 됩니다. 플레이어의 월 세금이 들어오는 날에도 패널을 새로 그립니다.
- 땅 흩어짐: 원인은 전쟁이 끝날 때(강화, 항복 80%, 멸망) 땅을 "지금 점령한 나라"에게 각각 넘겨서였습니다. 동맹군이 깊이 찔러 들어간 곳, 여러 승전국이 번갈아 점령한 곳이 바둑판처럼 남았습니다. 이제 전쟁이 끝날 때 남의 땅에 막혀 자기 나라와 떨어지는 조각은 (1) 그 조각과 붙은 다른 승전국에게, 없으면 (2) 원래 주인이 옆에 땅을 갖고 있으면 원래 주인에게 남습니다. 섬이나 바다 건너 해안은 떨어진 것으로 보지 않습니다. 그리고 한 나라 땅에 사방이 막힌 3지역 이하 조각은 평화 시 해마다 25% 확률로 그 나라로 넘어갑니다 (게임 주사위를 쓰지 않아 다른 결과는 그대로).
  - 확인 도구: `tests/frag_probe.gd -- --years=100 --seed=7 --dump=/tmp/own7` 는 10/50/100년의 떨어진 조각 수와 원인별 집계를 찍고, 지도용 소유 데이터를 남깁니다. 고치기 전 seed 7: 50년에 떨어진 조각 14개(68지역), 원인은 강화 11, 항복 13, 개척 7.

## 진행 중이던 것

- 노트북 성능: 헤드리스 실시간 측정(로마, 전쟁 15개, 5배속)에서 평균 24 ms, 99% 65 ms. 큰 끊김 두 가지가 남았습니다.
  - 1년마다 자동 저장 72~88 ms (main.gd `_rt_new_month`, simulation.gd `save_to`). save_to 안에서 잰 부분(JSON 만들기 15 ms 등)은 23 ms뿐이고 약 50 ms가 측정 밖입니다. 다음 의심: `FileAccess.open(tmp, WRITE)` 와 `.bak` 지우기/이름 바꾸기, 또는 함수가 끝날 때 큰 Dictionary와 문자열을 해제하는 시간. 해결안: JSON 문자열 만들기와 쓰기를 WorkerThreadPool로 (to_dict는 깊은 복사 필요), 또는 쓴 파일을 통째로 다시 읽는 확인(readback)을 크기 확인으로 바꾸기.
  - 사건 창 하나에 12~17 ms, 처음 한 번은 150~265 ms (EventArt가 SVG를 그때 그림).
  - 측정: `godot --headless --path . --resolution 1280x800 -- --screenshot=/tmp/b.png --screen=game --scen=ancient --no-guide --nation=ROM --bench=rt --speeds=5 --secs=12 | grep RTBENCH` (`--screenshot=` 이 있어야 bench 옵션을 읽습니다). Prof (scripts/map/prof.gd) 로 구간을 잴 수 있습니다.
- 한 나라뿐인 민족도 멸망 뒤 이어 하기를 조금 넓히는 일 (작게만, 아직 시작 안 함).

## 대기 목록 (토우마님 피드백 순서)

1. **생산력으로 짓기 + 금으로 즉시 구매** (2026-12-16 08:06 KST): 건물·유닛·개척을 문명처럼 생산력으로 시간 들여 짓고(대기열), 금으로는 즉시 구매(생산 비용의 약 2~3배, 진행된 만큼 할인). AI도 같은 규칙. 실시간 1주 틱에 맞춰 버튼·카드에 진행 막대와 남은 날짜. 지금은 건물·유닛 모두 금과 생산을 한꺼번에 먼저 내고 시간이 지나면 나옵니다 (economy.gd `build`, `can_build`, military.gd `can_recruit`, campaign `rush`). 바꾼 뒤 AI만 100년 돌려 눈덩이 균형 확인, 저장 호환 유지. 비용 버튼은 이제 `_live` 로 다시 확인되니, 새 버튼도 `_live(b, why, func(): return 조건)` 으로 붙이면 됩니다.
2. **땅 흩어짐**: 위의 수정으로 1차 완료. 남은 것: AI 공세 목표를 국경 인접 지역 우선으로 (ai.gd), 나라 안에 남은 주인 없는 구멍을 AI가 먼저 개척하게 (ai.gd 개척 선택). 10/50/100년 지도 전후 비교 스크린샷.
3. **나라 우클릭 정보 창** (HOI/문명식): 부대가 선택돼 있으면 우클릭은 지금처럼 이동/공격, 아무 부대도 선택 안 됐을 때만 나라 정보 창. 내용(작게, 숫자 5개 이하): 국기·색과 이름, 지도자(이름, 초상 자리), 정치 체제(왕정/공화정/부족 연맹 등, `RULER_TITLE` 키), 민족(ethnicity.gd), 수도, 땅 수·인구·군대, 우리와의 관계(전쟁/동맹/중립), 선전포고·동맹 제안 버튼(기존 game_ui.gd 외교 버튼 재사용). 1600 폭과 1366x768에서 잘리지 않게.
4. **노선·개혁 콘텐츠 확대**: 새 시스템 없이 기존 노선 트리 데이터(data/rules/routes.json) 위주. 민족 25개 대표 나라(고조선, 한, 로마, 카르타고, 파르티아, 마우리아 등)에 고유 가지, 고유 트리가 없는 나라는 정치 체제별 공통 트리. "개혁"은 노선 가지 안에 정치 체제를 바꾸는 가지(부족 연맹→왕정, 중앙집권, 율령 반포, 군제 개혁)로. 일본(게임 안 이름에 맞춰 왜): 야요이 소국 → 야마타이국(히미코, 239년 위에 사신) → 야마토 왕권(전방후원분, 5세기 왜의 오왕 송 조공). 예: 벼농사·철기 보급, 소국 연맹, 위·한반도 교역(가야 철), 무녀왕 권위, 야마토 통합, 씨성 제도, 도래인 기술. 효과는 눈에 보이게(숫자 1~2개), 역사 고증. 몇 나라에 몇 개 넣었는지 보고.

## 알려진 문제

- test_hover.gd 는 바쁜 기계에서 가끔 실패합니다. 혼자 다시 돌리면 통과합니다.
- 꿈(민족 목표) 점수는 AI 플레이로만 맞췄습니다. 사람이 하면 황금기가 더 쉬울 수 있습니다.
- 해전 장면 그림이 없습니다.
- Windows exe를 실제 Windows에서 켜 본 것은 토우마님 노트북뿐입니다.
- 열린 질문(답 없음): Windows 배율 %, 영어 우선 데모 여부, 턴 모드 설정.

## 돌리는 법

- 엔진: Godot 4.8 stable. 이 기록을 쓴 곳에서는 `/home/user/godot_bin/Godot_v4.8-stable_linux.x86_64`.
- 스크립트 검사: `godot --headless --path . --check-only -s res://파일` (경고도 오류로 침: 타입을 분명히).
- 테스트 하나: `godot --headless --path . -s res://tests/test_x.gd`, 전체: `GODOT=... tools/run_tests.sh p1` (tests/SUITE.txt 의 51개, 약 12분, 결과 줄이 모두 bad=0 이면 통과).
- 내보내기: 판 번호 세 곳(project.godot config/version, export_presets.cfg 의 X.X.X.0 두 곳, tools/README-Windows.txt 첫 줄)을 올리고, 커밋·푸시 뒤 `godot --headless --path . --export-release "Windows Desktop" build/windows/Blute.exe`. zip에는 Blute.exe, README-Windows.txt, LICENSES.txt.
- 프로젝트 zip: `git archive --format=zip -o beullwite-proof.zip HEAD`.
