# Blüte 그림 프롬프트 (제미나이용, 중요한 순서대로)

매번 **창병 기준 그림**(`beullwite-art/units/spearman_reference.png`)을 같이 첨부해 주세요. 그림체를 맞추는 데 그게 제일 중요해요.
아래 상자 안 문장을 통째로 복사해서 넣으면 됩니다.
받은 그림은 이 채팅에 보내 주시고, 메시지에 **시트 이름**(예: `ui_kit`, `tex_forest`)만 적어 주세요.
자르기, 배경 빼기, 크기 맞추기, 게임에 넣기는 제가 합니다. 그림이 없는 자리는 지금처럼 코드 그림이 대신 나옵니다.

## 고르는 요령

- 같은 시트는 3~4번 뽑아서 가장 고른 것 하나만 보내 주세요. 칸마다 화풍이 다르면 다시 뽑습니다.
- 칸이 넘치거나 빠졌거나, 글자 같은 낙서가 있거나, 배경 초록이 그림 안으로 번져 있으면 다시 뽑습니다.
- 초록색 물건(숲, 농지)이 들어가는 시트는 배경을 마젠타(#FF00FF)로 바꿔 달라고 해도 됩니다. 제가 둘 다 처리합니다.

---

## 1. `ui_kit`: 창 테두리와 버튼 (화면 인상이 가장 크게 바뀜)

```
Using the attached image only as a style reference (same oil-painted, hand-crafted look, warm muted palette, soft top-left lighting), create ONE game UI kit sprite sheet for an ancient-world grand strategy game. Flat pure green background (#00FF00), every element separated by clear green space, nothing touching. Front-facing, no perspective, no text, no letters, no watermark.
Row 1: three empty rectangular panel frames of carved dark walnut wood with thin aged-brass corner fittings and a dark parchment interior: one large (wide), one medium, one small square. Borders even width on all sides so they can be stretched.
Row 2: one long horizontal top bar of carved wood with brass trim; one round minimap frame in brass and wood.
Row 3: one rectangular button in three states side by side: normal (dark wood, brass edge), hover (slightly brighter, warm glow), pressed (darker, inset). Then one small square icon button in the same three states.
Row 4: one tab header shape in two states (active brass, inactive dark wood); one unrolled parchment scroll, empty, with wooden rods at top and bottom; one thin horizontal divider ornament in brass.
Canvas 2048x2048.
```

## 2. `icons_res`: 자원과 수치 아이콘 25개

```
Using the attached image only as a style reference (same oil-painted look, warm muted palette, soft top-left lighting), create ONE icon sprite sheet: a 5 by 5 grid of 25 equal square cells on a flat pure green background (#00FF00). Each cell holds exactly one icon, centered, about 70% of the cell, with clear green space so nothing touches a cell border. Every icon has the same round dark-bronze medallion backing with a thin brass rim, and the object painted on it. No text, no letters, no numbers, no grid lines, no watermark.
Row 1: gold coins; wheat sheaf (food); hammer and chisel (production); scroll with quill (science); laurel wreath (prestige).
Row 2: group of people (population); spear and shield (manpower); crown (legitimacy); scales (stability); open hand with coin (trade).
Row 3: horse head (horses); iron ingot (iron); elephant head (elephants); stone block (stone); timber logs (wood).
Row 4: amphora (wine and oil); salt crystals; purple dye murex shell (luxury); bow and quiver (archery); trireme ship (navy).
Row 5: crossed swords (war); olive branch (peace); bread loaf with crack (supply); fort tower (fortification); hourglass (time).
Canvas 2000x2000.
```

## 3. `tex_*`: 지도 지형 질감 9장 (한 장에 하나씩)

마지막 줄의 지형만 바꿔 가며 9번 넣습니다. 시트 이름은 괄호 안 이름입니다.

```
Seamless tileable texture, top-down view straight from above, for the map of a painted historical strategy game. Oil-painting style with visible soft brush strokes, warm muted natural colors, even lighting with no shadows cast from one side, no objects larger than 5% of the image, no text, no border, no vignette. The left and right edges and the top and bottom edges must match so it repeats without seams. Square 1024x1024.
Terrain: grassy plains with small wildflowers
```

- `tex_plains`: grassy plains with small wildflowers
- `tex_forest`: dense temperate forest canopy
- `tex_hills`: rolling green hills with rocky patches
- `tex_mountain`: high rocky mountains with snow on peaks
- `tex_desert`: sandy desert with small dunes
- `tex_steppe`: dry steppe grassland, yellow-green
- `tex_jungle`: tropical jungle canopy
- `tex_snow`: snowfield with tundra grass
- `tex_marsh`: marshland with reeds and pools

가장자리가 딱 맞지 않아도 괜찮습니다. 이음매는 제가 지웁니다.

---

## 4. `icons_bld`: 건물 아이콘 25개

```
Using the attached image only as a style reference (same oil-painted look, warm muted palette, soft top-left lighting), create ONE icon sprite sheet: a 5 by 5 grid of 25 equal square cells on a flat pure green background (#00FF00). Each cell holds exactly one icon, centered, about 70% of the cell, with clear green space so nothing touches a cell border. Every icon has the same round dark-bronze medallion backing with a thin brass rim, and the object painted on it. No text, no letters, no numbers, no grid lines, no watermark.
Row 1: farm with a granary; market stall with awnings; barracks with crossed spears over the door; stone city wall with a gate; columned temple.
Row 2: library with scroll shelves; aqueduct arches; harbour with a lighthouse; paved road with a milestone; hilltop fortress.
Row 3: palace with a portico; mine entrance with an ore cart; potter's workshop with a kiln; stable with a horse; open-air theatre.
Row 4: lighthouse tower with fire (Pharos); great library hall (Library of Alexandria); great arena (Colosseum); domed temple (Pantheon); long wall over hills (Great Wall).
Row 5: rows of clay soldiers (Terracotta Army); dome-shaped stupa; royal road with a relay station; city granary; shipyard with a hull on stocks.
Canvas 2000x2000.
```

## 5. `icons_dip`: 외교, 사건, 알림 아이콘 25개

```
(4번과 같은 첫 문단)
Row 1: two clasped hands (alliance); olive branch (peace); spear thrown with a red ribbon (declare war); open gift chest (gift); snapped chain (break treaty).
Row 2: envoy's staff (envoy); bowl of tribute coins (tribute); kneeling figure before a throne (vassal); burning village (revolt); dagger behind a throne (coup).
Row 3: two banners clashing (civil war); dark cloud over a house (plague); empty cracked grain jar (famine); crossed swords with sparks (battle); siege ladder against a wall (siege).
Row 4: flag planted on a tower (city captured); crown on a cushion (new ruler); comet over a hill (omen); open book with a lamp (research done); hammer on an anvil (building done).
Row 5: marching boots (army trained); exclamation shield (alert); bell (notice); balance tipping (unrest); rising sun (golden age).
Canvas 2000x2000.
```

## 6. `icons_mil`: 병종, 태세, 기술 분야 아이콘 25개

```
(4번과 같은 첫 문단)
Row 1: spear and round shield (spearmen); short sword (swordsmen); farmer's pitchfork and shield (levy); composite bow (archers); sling with stones (slingers).
Row 2: light horseman (light cavalry); armoured horseman with lance (heavy cavalry); mounted archer (horse archers); two-wheeled chariot; war elephant.
Row 3: torsion catapult (siege engine); trireme (ship); crested general's helmet (general); battering ram (assault); supply wagon (supply).
Row 4: arrow pointing forward (attack stance); pair of shields (balanced stance); wooden palisade (defend stance); tent (rest); flag on a march route (march order).
Row 5: crossed sword and spear (military tech); plough and coin (economy tech); lyre and scroll (culture tech); seal and sceptre (statecraft tech); star chart (science tech).
Canvas 2000x2000.
```

## 7. `faces_*`: 군주와 장군 얼굴 (문화권 8장)

마지막 줄 문화권만 바꿔 가며 8번 넣습니다.

```
Using the attached image only as a style reference (same oil-painted look, warm muted palette, soft top-left lighting), create ONE portrait sheet: a 4 by 2 grid of 8 equal square cells. Each cell is a head-and-shoulders portrait on a flat dark umber background, same lighting and scale in every cell, faces looking slightly to the left. Cells in order: young king, old king, young queen, old queen, young general in armour, old general, priest or priestess, scholar advisor. Invented people only, no famous faces. No text, no letters, no frames, no grid lines, no watermark.
Canvas 2048x1024.
Culture: Hellenistic Greek and Roman, diadems, laurel, tunics and chitons, bronze cuirasses.
```

- `faces_med`: Hellenistic Greek and Roman, diadems, laurel, tunics and chitons, bronze cuirasses.
- `faces_mideast`: Seleucid, Parthian and Armenian, tall tiaras, embroidered robes, scale armour, curled beards.
- `faces_north`: Celtic, Thracian and Germanic, torcs, braided hair and moustaches, woollen cloaks, iron helmets.
- `faces_steppe`: Scythian, Sarmatian and Xiongnu, fur caps, felt coats, gold plaques, horsemen's armour.
- `faces_south`: Mauryan and Satavahana, turbans, pearl and gold jewellery, white cotton, lamellar armour.
- `faces_east`: Han Chinese and Korean Gojoseon, silk robes, hair buns with caps, lacquered lamellar armour.
- `faces_africa`: Ptolemaic Egyptian, Kushite and Numidian, nemes headdresses, gold collars, linen, leopard skins.
- `faces_americas`: Maya and Zapotec, feathered headdresses, jade ornaments, quilted cotton armour.

## 8. `towns_*`: 지도 위 도시 표시 (문화권 5장)

```
Using the attached image only as a style reference (same oil-painted look, warm muted palette, soft top-left lighting), create ONE sprite sheet of map markers: a 4 by 1 row of 4 equal square cells on a flat pure green background (#00FF00), each holding one small town seen from a high three-quarter angle, centered, with green space around it. Sizes from left to right: a hamlet of three houses, a walled village, a walled town with a temple, a great city with walls, towers and a temple. No text, no flags with letters, no grid lines, no watermark.
Canvas 2048x512.
Style: Mediterranean, terracotta roofs and white stone, a harbour on the great city.
```

- `towns_med`: Mediterranean, terracotta roofs and white stone, a harbour on the great city.
- `towns_east`: East Asian, rammed-earth walls, timber halls with dark tiled roofs, a gate tower.
- `towns_steppe`: Steppe nomads, felt tents, a palisade, a wooden hall, a large camp with banners.
- `towns_south`: South Asian, brick walls, stupas, thatched and tiled roofs, a moat.
- `towns_north`: Celtic and Germanic, roundhouses, timber palisade, a hillfort with earth ramparts.

## 9. 사건 그림 25장

`assets/art/events/PROMPTS.md` 그대로입니다. 시트 이름은 거기 표의 파일 이름(예: `court`)입니다.

## 10. `fx_battle`, `fx_siege`: 지도 위 전투와 포위 효과

```
Using the attached image only as a style reference (same oil-painted look, warm muted palette, soft top-left lighting), create ONE effects sheet: a 3 by 2 grid of 6 equal square cells on a flat pure green background (#00FF00), one small painted effect per cell, centered, with green space around it. No text, no grid lines, no watermark.
Cells in order: a cloud of dust with spear points (battle in progress); crossed bronze swords with sparks; a volley of arrows; a pile of fallen shields; a banner breaking and falling; a crowd of tiny soldiers fleeing.
Canvas 1536x1024.
```

`fx_siege`는 마지막 두 줄을 이렇게 바꿉니다:
`Cells in order: a smoking town wall; a siege tower; a catapult throwing a stone; a burning gate; a white surrender banner on a tower; a ring of tents around a town.`

---

## 판매할 때 적어 둘 것

Steam은 AI 생성 그림을 쓰면 상점 페이지에 밝히라고 요구합니다. 넣은 그림은 제가 LICENSES.txt에 "그림: 제작자 본인 (생성형 AI 보조)"로 적어 둡니다.

## 11. units_era (received 2026-12-15, imported)

Source: beullwite-art/units/units_era_v1.png (4x3 grid, figures face right; horse archer and dromon were flipped on import). Cut with tools/cut_units_more.py.

| Row | Col 1 | Col 2 | Col 3 | Col 4 |
|---|---|---|---|---|
| 1 | heavy_inf2 | heavy_inf3 | crossbowman | comp_archer |
| 2 | lancer | cataphract | armored_ha | ballista |
| 3 | trebuchet | quinquereme | dromon | transport |

## 12. units_culture (received 2026-12-15, imported)

Source: beullwite-art/units/units_culture_v1.png (4x3 grid). Cut with tools/cut_units_more.py.

| Row | Col 1 | Col 2 | Col 3 | Col 4 |
|---|---|---|---|---|
| 1 | legionary | phalangite | gallic_warrior | germanic_warrior |
| 2 | han_crossbow | xiongnu_ha | goguryeo_cav | gojoseon_warrior |
| 3 | parthian_ha | savaran | numidian_cav | mauryan_bowman |
