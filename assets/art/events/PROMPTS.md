# 사건 그림 프롬프트 (제미나이용)

그림 하나를 만들 때마다 아래 **공통 문장**을 앞에 붙이고, 장면 문장을 뒤에 붙입니다.
받은 그림을 이 폴더에 장면 이름 그대로 저장하면 (예: `court.png`) 게임이 잉크 그림 대신 그 그림을 씁니다.
가로로 긴 그림(16:9)으로 받으면 됩니다. 게임이 위아래를 조금 잘라 띠 모양으로 맞춥니다.
그림 한가운데 띠(위아래 60%)에 중요한 것이 오게 해 달라고 공통 문장에 넣어 두었습니다.

## 공통 문장

> Oil painting in the style of 19th-century academic history painting (think Gérôme, Alma-Tadema, David), warm muted palette of umber, ochre, olive and deep red, soft directional light, visible brushwork, canvas texture. Ancient Mediterranean and Asian world around 200 BC to 500 AD. Wide 16:9 composition with the important figures kept in the middle band (top and bottom 20% will be cropped). No text, no letters, no signature, no frame, no modern objects, no recognisable real person, no franchise art style.

## 장면 25개

| 파일 이름 | 쓰이는 사건 | 장면 문장 |
|---|---|---|
| drought | 가뭄, 메뚜기, 늦은 장마 | Cracked dry fields under a white-hot sky, farmers looking at withered wheat, a dry riverbed and a lean ox. |
| harvest | 풍년 | Golden wheat harvest at sunset, families binding sheaves, baskets of grain and figs, a village granary behind. |
| plague | 역병 | A quiet city street at dusk, covered bodies carried on litters, a priest with incense, shuttered houses, grief rather than gore. |
| scholar | 현자, 철학자 | Scholars debating in a colonnaded courtyard with scrolls and a bronze armillary sphere, students listening on steps. |
| army | 군대, 길 닦기 | A disciplined column of spearmen and shield bearers marching on a new paved road through hills, standards raised. |
| market | 상인 조합 | A crowded agora market with merchants weighing silver, amphorae, cloth stalls and a scribe recording a deal. |
| riders | 기마 민족, 파르티아의 등장 | Horse archers galloping across a wide steppe under storm clouds, dust rising, a distant walled frontier town. |
| comet | 불길한 징조 | A bright comet over a hilltop temple at night, townsfolk pointing up in awe and fear, torches below. |
| temple | 예언, 숲의 제사 | Priests at a stone altar in a sacred grove, smoke rising, a robed seer with raised hands, worshippers kneeling. |
| court | 왕위 계승, 새 왕, 후계 다툼 | A throne room with a young ruler being crowned, courtiers bowing, generals watching with guarded faces, purple and gold. |
| senate | 원로원 다툼, 로마의 위기 | Toga-clad senators arguing fiercely in a marble assembly hall, one standing with an outstretched arm, scrolls on the floor. |
| camp | 장교 음모 | Officers whispering around a map table in a dim army tent by lamplight, a sentry silhouetted at the entrance. |
| army_tired | 탈영병 | Weary soldiers trudging through mud and rain, broken spears, some slipping away into the trees. |
| triumph | 승전 | A triumphal procession through a city gate, a general on a chariot, captured standards, crowds throwing petals. |
| crowd | 선동가, 시인 | An orator standing on a fountain rim addressing an excited city crowd, raised fists and banners. |
| sickbed | 군주의 병 | An aged ruler lying ill on a draped bed, a physician taking his pulse, worried heirs at the doorway. |
| night | 자객, 첩자 체포 | A moonlit palace corridor, a cloaked figure with a dagger hiding behind a column, a guard with a lamp turning the corner. |
| arena | 경기 | A packed stone arena during chariot races, dust and banners, spectators on their feet. |
| caravan | 대상 | A camel caravan crossing golden dunes toward a distant oasis city, merchants with silk bundles. |
| flood | 홍수 | A river bursting its banks around a town, people on rooftops, boats rescuing families, brown water and grey sky. |
| ship | 식민 이주, 바다 | Triremes and merchant ships leaving a harbour at dawn, colonists with amphorae and livestock on deck. |
| ruins | 폐허 | The overgrown ruins of a fallen city at golden hour, toppled columns, a shepherd and his flock passing. |
| procession | 행렬 | A religious procession carrying a statue through a torch-lit street, musicians and dancers. |
| aqueduct | 큰 공사 | Workers raising the arches of a great aqueduct with wooden cranes and ropes, an engineer pointing at a plan. |
| city | 도시 | A thriving walled city seen from a hill at evening, roofs, temples and a harbour, smoke from hearths. |

## 넣기 전에

- 사람 손가락이나 얼굴이 뭉개진 그림은 다시 뽑습니다.
- 글자처럼 보이는 낙서가 들어 있으면 다시 뽑습니다.
- 넣은 뒤 게임을 한 번 켜면 Godot가 그림을 가져옵니다. 판매할 때는 LICENSES.txt에 "사건 그림: 제작자 본인(생성형 AI 보조)"처럼 적어 두세요. Steam은 AI 생성 콘텐츠를 쓰면 상점 페이지에서 밝히라고 요구합니다.
