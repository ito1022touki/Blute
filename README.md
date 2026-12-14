# Blüte (블뤼테)

문명·호이 스타일 대전략 게임. 지금 들어 있는 것은 **1단계: 세계 지도 엔진**입니다.

- 엔진: **Godot 4.8** (표준판, .NET 판 아님)
- 지도 데이터: Natural Earth 10m (퍼블릭 도메인)
- 육지 프로빈스 2,999개, 시험용 국가 249개(현대 국경)
- 프로빈스 밀도는 **역사 인구** 기준: 서기 1년·1000년·1500년의 세계 인구 비중을 평균해 씀. 지중해·나일·메소포타미아·동아시아·인도는 잘게, 미국·캐나다·호주·시베리아·사막은 크게 나눔

## 실행하기

1. Godot 4.8을 실행하고 **가져오기(Import)** 로 이 폴더의 `project.godot`을 엽니다.
2. 처음 열 때 `province_ids.png` 가져오기에 몇 초 걸립니다.
3. **F5**(프로젝트 실행)를 누릅니다.

### 조작

| 입력 | 동작 |
| --- | --- |
| 마우스 휠 | 커서 쪽으로 확대·축소 |
| 우클릭(또는 휠 클릭) 드래그, WASD, 방향키 | 지도 이동 (동서로 끝없이 이어짐) |
| 좌클릭 | 프로빈스 선택, 왼쪽 아래에 정보 표시 |
| 1 / 2 / 3 | 정치 지도 / 지형 지도 / 프로빈스 지도 |
| N | 선택한 프로빈스를 새 국가로 분리 (런타임 국가 생성 시험) |
| Esc | 선택 해제 |
| F3 | 20초 자동 성능 측정 |

## 1단계 통과 기준 확인

GTX 1660 Super에서 아래를 확인해 주세요.

1. **성능:** 게임 실행 중 F3을 누르면 카메라가 세계 일주를 하며 20초 동안 측정합니다. 끝나면 화면 아래에 `평균 FPS / 최저 1% FPS / 최장 프레임`이 나옵니다. 측정 중에는 수직동기를 꺼서 실제 여유를 봅니다. 최저 1%가 60 FPS 이상이면 통과로 봅니다.
   - 명령줄로도 됩니다: `godot --path . -- --benchmark` (측정 후 자동 종료, 결과는 콘솔에 출력)
2. **줌·이동:** 가장 멀리서 가장 가까이까지 휠을 돌려도 끊기지 않는지, 태평양(날짜변경선)을 건널 때 이음매가 보이지 않는지.
3. **선택:** 아무 프로빈스나 클릭하면 노란 테두리와 함께 이름·소유국·지형·면적·이웃 수가 나오는지.
4. **지도 모드:** 1·2·3을 눌렀을 때 바로 바뀌는지.
5. **국가 분리:** 프로빈스를 고르고 N을 누르면 새 색의 국가가 생기고 국경선이 다시 그려지는지.

데이터 검사 스크립트도 있습니다(프로빈스 수, 중심점, 이웃 대칭, 분리 로직):

```
godot --headless --path . -s res://tests/test_map.gd
```

## 구조

```
project.godot
scenes/main.tscn            메인 씬 (MapView, MapCamera, Hud)
scripts/main.gd             연결, 입력, 성능 측정
scripts/map/map_data.gd     프로빈스 데이터와 ID 이미지 (읽기 전용 지리 정보)
scripts/map/map_view.gd     지도 그리기, 지도 모드, 선택·호버
scripts/map/map_camera.gd   줌·이동·동서 순환
scripts/nations/nation_registry.gd  국가 생성·분리·프로빈스 이전 (런타임)
scripts/ui/hud.gd           임시 UI
shaders/province_map.gdshader       HOI식 프로빈스 셰이더
data/map/province_ids.png   프로빈스 ID 텍스처 (8192×3277)
data/map/provinces.json     프로빈스 정보
data/scenarios/stage1_test.json  시험용 소유 관계 (현대 국경)
tools/mapgen/               Natural Earth → 프로빈스 생성기 (Python)
tests/test_map.gd           데이터·로직 검사
```

### 그리는 방식

- 지도 전체가 사각형 하나입니다. 셰이더가 `province_ids.png`에서 픽셀마다 프로빈스 ID를 읽고(`R + G×256 + B×65536`, 0은 물), ID로 **조회 텍스처**(프로빈스당 1픽셀, 256칸 너비)에서 색을 가져옵니다.
- 지도 모드를 바꾸거나 국가가 바뀌면 조회 텍스처 몇 KB만 다시 올립니다. 프로빈스 수가 늘어도 그리는 비용은 거의 같습니다.
- 국경선은 이웃 픽셀의 소유국을 비교해서 그리고, 두께는 화면 픽셀 기준이라 확대해도 일정합니다. 멀리서 보면 프로빈스 경계는 흐려지고 국경만 남습니다.

### 국가 데이터

`NationRegistry`는 국가를 처음부터 런타임에 만들고 쪼갤 수 있게 짰습니다. `create_nation()`, `split_off()`, `transfer()`가 있고, 국가 ID는 재사용하지 않습니다. 영토를 모두 잃은 국가는 기록이 남은 채 `nation_emptied` 신호를 보냅니다(나중에 망명 정부에 쓰기 위함). 지금의 시험 시나리오는 현대 국경이고, 실제 고대 시작 국가는 2단계에서 시나리오 파일로 넣습니다.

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

## 알려진 한계 (1단계)

- **지형은 대략적입니다.** Natural Earth의 지리 영역 폴리곤(산맥·사막·고원 등)과 위도만으로 나눴습니다. 숲·정글 구분은 없습니다. 고도·기후 데이터는 나중 단계에서 보강할 수 있습니다.
- **해안선은 크게 확대하면 계단 모양**이 보입니다(텍스처 1픽셀 ≈ 적도 기준 4.9km).
- **섬 프로빈스 311개는 육지 이웃이 없습니다.** 바다 연결은 해상 이동을 만들 때 추가해야 합니다.
- 프로빈스 이름은 **현대 도시·행정구역 이름**(임시)입니다. 도시가 없는 곳 224개는 "○○주 북부"처럼 방향을 붙였습니다.
- 역사 인구 자료는 거칠습니다. Maddison 2020은 약 45개국만, Clio Infra는 1500년 약 70개국만 있고, 나머지 나라(한국, 서아프리카 등)는 HYDE 대륙 합계에서 남은 몫을 현대 인구 비율로 나눠 추정했습니다. 나라 안에서 어디가 조밀한지는 여전히 현대 도시 분포를 따릅니다.
- 정치 지도 색과 국경은 **현대 국경 시험용**입니다.
- 지도는 정거원통도법이라 고위도가 가로로 늘어나 보입니다.

## 데이터 출처

역사 인구: Maddison Project Database 2020 (Bolt & van Zanden), Clio Infra (2016), HYDE 3.2 (Klein Goldewijk 외). Our World in Data의 GitHub 데이터셋(owid/owid-datasets)에서 받음.

Made with Natural Earth. Free vector and raster map data @ naturalearthdata.com (퍼블릭 도메인).
