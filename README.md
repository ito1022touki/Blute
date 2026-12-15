# Blüte (블뤼테)

문명·호이 스타일 대전략 게임. 지금 들어 있는 것은 **고대(기원전 200년 ~ 서기 500년), 실시간 전쟁(멈춤과 빠르기)** 입니다.

- 엔진: **Godot 4.8** (표준판, .NET 판 아님)
- 지도: Natural Earth 10m (퍼블릭 도메인), 육지 지역 2,999개, 역사 인구 기준으로 나눔
- 글꼴: 나눔명조 (SIL Open Font License, `assets/fonts/OFL.txt`)
- 설계 결정과 이유는 `DECISIONS.md`에 있습니다.

## 실행하기

1. Godot 4.8을 실행하고 **가져오기(Import)** 로 이 폴더의 `project.godot`을 엽니다.
2. 처음 열 때 `province_ids.png` 가져오기에 몇 초 걸립니다.
3. **F5**(프로젝트 실행)를 누릅니다.
4. 처음 화면에서 새 게임을 고르고, 지도에서 나라를 눌러 시작합니다. "나라 없이 지켜보기"를 고르면 자동 진행으로 세계가 흘러가는 것을 볼 수 있습니다.

### 조작 (실시간)

| 입력 | 동작 |
| --- | --- |
| 스페이스 | 시간 멈추기 / 흐르기 |
| + / - | 빠르기 (1초에 2·7·20·60·150일) |
| 좌클릭 | 땅 또는 내 부대 고르기 (부대 표시를 누르면 그 부대, Shift 더하기, 두 번 누르면 군 전체) |
| 좌클릭 끌기 | 빈 곳: 상자 안 사단 고르기. 군 사단을 적 땅에 놓기: 공세 화살표. '전선 긋기'·'후퇴선' 뒤: 그 구간만 |
| 우클릭 | 고른 부대를 그곳으로 보내기 (적 땅이면 공격) |
| 우클릭 끌기, 휠 끌기 / 마우스 휠 | 지도 옮기기 / 확대·축소 |
| Ctrl+1~9 | 고른 부대로 군 만들기, 그 군 고르기 |
| Delete / Ctrl+Z | 고른 군의 명령 지우기 / 바로 전 명령 되돌리기 |
| Esc | 취소. 취소할 것이 없으면 게임 메뉴 |
| Tab | 장부. 연구·노선은 장부의 '기술'·'노선'에서 큰 그림 쪽으로 열림 |
| 1~6 | 정치 / 이념 / 외교 / 인구 / 지형 / 군사 지도 |
| U | 병종 도감 |
| F2 / M / F5 / F9 / F11 | FPS / 소리 / 빠른 저장 / 불러오기 / 전체 화면 |
| F3 | 20초 성능 측정 |

### 한 판의 흐름

- 고대(기원전 200년)에서 서기 500년까지, 시간은 저절로 흐르고 스페이스로 멈춥니다.
- 땅을 눌러 건물을 짓고 부대를 모집합니다. 장부의 '기술'·'노선'에서 다음 연구와 나라의 길을 고릅니다.
- 외교 쪽에서 선전포고하고, 군을 만들어 전선을 긋고 공세 화살표를 찍은 뒤 '공격 개시'로 밀고 들어갑니다.
- 목표와 명성 쪽의 야망을 이루면 명성이 오르고, 서기 500년의 명성 순위로 판이 끝납니다.

## 시험

```
godot --headless --path . -s res://tests/test_map.gd    # 지도 데이터
godot --headless --path . -s res://tests/test_sim.gd    # 시뮬레이션, 저장·불러오기, 시대 전환
godot --headless --path . -s res://tests/test_ui.gd     # 실제 화면을 창 없이 돌려 봄
godot --headless --path . -s res://tests/spectate.gd -- --scen=ancient --turns=70   # 균형 관찰
```

화면 캡처(창이 있는 환경):

```
godot --path . -- --screenshot=out.png --screen=game --scen=ancient --nation=ROM --turns=5
```

## 구조

```
scenes/main.tscn            메인 씬 (MapView, UnitLayer, MapCamera, GameUI)
scripts/main.gd             게임 흐름, 입력, 저장, 화면 캡처, 성능 측정
scripts/sim/                시뮬레이션 (화면과 분리)
  simulation.gd             턴 진행, 저장, 공용 도구
  economy.gd                세금·생산·인력·연구·건설·개척·인구
  military.gd               고대 부대 이동·전투·포위, 현대 전선
  diplomacy.gd              관계·동맹·전쟁·전쟁 점수·강화
  politics.gd               이념 지지·선거·위기·내전·망명·노선·사건·시대 전환
  ai.gd                     컴퓨터 나라의 판단
  rules.gd                  data/rules/*.json 읽기
scripts/ui/                 화면 (테마, 문구, 노선 그래프, 게임 화면 전체)
scripts/map/                지도 그리기, 카메라, 부대 깃발
shaders/                    지도 유화 셰이더, 사건 그림 자리표시
data/rules/                 규칙 숫자 (시대, 이념, 지형, 건물, 부대, 기술, 노선, 사건, 대응책)
data/scenarios/             고대(65개국), 현대(200개국) 시작 상태
tools/                      지도·시나리오 생성기 (Python)
```

## 지도 다시 만들기

Python 3.10 이상이 필요합니다.

```
pip install -r tools/mapgen/requirements.txt
python tools/mapgen/make_historical.py      # 역사 인구 비율표(historical_population.csv)를 다시 만들 때만
python tools/mapgen/build_map.py            # 처음 실행 때 Natural Earth 데이터를 tools/mapgen/.cache에 내려받음
python tools/mapgen/build_map.py --preview  # tools/mapgen/out에 미리보기 PNG도 저장
```

같은 설정이면 결과가 항상 같습니다(시드 고정). 설정은 `tools/mapgen/config.json`에 있습니다.

| 항목 | 뜻 |
| --- | --- |
| `target_provinces` | 목표 프로빈스 수 |
| `map_width_px` | ID 텍스처 가로 크기. 세로는 위도 범위로 정해짐 |
| `lat_top`, `lat_bottom` | 지도 위도 범위. 지금은 북위 84도~남위 60도(남극 제외) |
| `terrain[].density` | 지형별 프로빈스 밀도. 낮을수록 프로빈스가 커짐 (사막 0.18, 빙하 0.05) |
| `population` | 도시 인구(나라별 역사 비율을 곱함)로 만든 밀도를 얼마나 반영할지. `gamma`가 클수록 차이가 커짐, `min_factor`·`max_factor`는 한계 |
| `historical` | 나라별 "역사 인구 비중 ÷ 현대 인구 비중" 표와 반영 세기(`alpha`), 비율 한계(`ratio_min`·`ratio_max`) |
| `historical_cores` | 자료로 덜 드러나는 역사 중심지에 주는 추가 밀도. 나일·레반트·메소포타미아 1.8, 중국·한국·일본 1.4, 지중해 1.3 |
| `high_lat_threshold`, `high_lat_weight` | 고위도(시베리아·캐나다 북부) 프로빈스를 크게 만드는 정도 |
| `min_merge_fraction` | 이보다 작은 행정구역은 같은 나라 이웃과 합침 |

생성 순서: 1급 행정구역(주·도)을 래스터로 그림 → 픽셀마다 "밀도"를 매김(면적 × 지형 × 인구 × 역사 중심지) → 작은 구역은 같은 나라 이웃과 합침 → 큰 구역은 밀도를 반영한 k-평균으로 나눔 → 떨어져 나간 조각 정리 → ID를 나라·위치 순으로 다시 매김 → 이름은 프로빈스 안에서 인구가 가장 많은 같은 나라 도시(없으면 행정구역 이름). 전체 개수는 목표치에 맞게 밀도 기준을 자동으로 조정합니다.

⚠️ 지도를 다시 만들면 프로빈스 ID가 바뀔 수 있습니다. 나중에 시나리오·저장 파일이 프로빈스 ID를 참조하게 되면, 그 뒤로는 지도를 함부로 다시 만들지 마세요.

## 지도의 알려진 한계

- **지형은 대략적입니다.** Natural Earth의 지리 영역 폴리곤(산맥·사막·고원 등)과 위도만으로 나눴습니다. 숲·정글 구분은 없습니다. 고도·기후 데이터는 나중 단계에서 보강할 수 있습니다.
- **해안선은 크게 확대하면 계단 모양**이 보입니다(텍스처 1픽셀 ≈ 적도 기준 4.9km).
- 섬 프로빈스 311개는 육지 이웃이 없고, `data/map/sea_links.json`의 바다 연결로만 닿습니다.
- 프로빈스 이름은 **현대 도시·행정구역 이름**(임시)입니다. 도시가 없는 곳 224개는 "○○주 북부"처럼 방향을 붙였습니다.
- 역사 인구 자료는 거칠습니다. Maddison 2020은 약 45개국만, Clio Infra는 1500년 약 70개국만 있고, 나머지 나라(한국, 서아프리카 등)는 HYDE 대륙 합계에서 남은 몫을 현대 인구 비율로 나눠 추정했습니다. 나라 안에서 어디가 조밀한지는 여전히 현대 도시 분포를 따릅니다.
- 지도는 정거원통도법이라 고위도가 가로로 늘어나 보입니다.

## 데이터 출처

역사 인구: Maddison Project Database 2020 (Bolt & van Zanden), Clio Infra (2016), HYDE 3.2 (Klein Goldewijk 외). Our World in Data의 GitHub 데이터셋(owid/owid-datasets)에서 받음.

Made with Natural Earth. Free vector and raster map data @ naturalearthdata.com (퍼블릭 도메인).

도시: Natural Earth Populated Places (퍼블릭 도메인). 고대 도시 이름과 위치 일부는 Pleiades (pleiades.stoa.org), CC BY 3.0. 고대 큰 도시 인구는 여러 역사 추정치를 참고한 대략값이며 `tools/scenario/ancient_cities.csv`에 있습니다.

