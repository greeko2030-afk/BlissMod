# LumenLite 0.1 (Fabric 1.21.1)

Shader pack / Iris chara atmosphere, water ar LabPBR.

## Ki ache
- Biome fog (swamp e green), height fog, sun glow, rain/thunder tone
- Gradient sky, procedural cloud, din-raat color
- Water: wave normal, sky + cloud reflection, sun glint
- LabPBR: `_n.png` (normal, AO, height -> POM), `_s.png` (specular, metal, emission)

## 0.2 e notun (shob fake, kono simulation nai)
- Water: physics-based wave speed, refraction, depth onujayi rong, caustics, foam, waterfall streak
- Brishti: pani te ripple, matite puddle
- Grass/leaves/kelp batashe dole, payer kache ghash shore jay
- Lava flow + glow, snow sparkle
- Fake physics (shudhu dekhte): entity-r ripple/wake, splash crown, ghash nuye spring er moto fire ashe, lafiye porle dhulo. Bondho: `fake_physics=false`

## Gameplay physics (0.3)
- Bhari item (iron, stone, ingot, ore) pani te dube jay
- 4 block er beshi theke porle ashpasher mob/player/item dhakka khay
- Brishti/jhor e boat ar bhasha item dheu te note
- Server side: multiplayer e server eo mod lagbe. Bondho: `gameplay_physics=false`
- Sabdhan: item water stream, mob farm er behaviour bodlate pare

## 0.4 e notun
- **Bug fix:** `atmosphere.fsh` e `noise3` naam ta GLSL er built-in function (vec3 return kore), tai Intel driver e `overloaded functions must have the same return type` error diye "Atmosphere pass disabled" hoto. Naam `cloudNoise3` kora hoyeche
- **Clear water:** pani r bhitore vanilla fog nei. Alo distance onujayi shoshito hoy (lal age, tarpor shobuj, neel shesh), kintu dekha jay onek dure. Bondho: `clear_water=false`
- **Lava:** source = fatol, holud rag er molten (last pic), flow er moddhe komola + kalo crust (3rd pic), source theke dure thanda kalo rope lava (2nd pic). Rong ta lava surface er height (source theke koy level niche) theke ase
- **Lava flow:** vanilla overworld e 3 block, ekhon 7 block (vanilla fluid er max). Real life e 10-50+ km jay, kintu Minecraft fluid e max 8 level, tai 7 block ei sorbocho. Bondho: `lava_flow_far=false`
- **Water flow:** pixelated texture er bodole smooth rong, flowing pani te dhal er dike chola norom ripple

## Graphics backend
Mod ta OpenGL e lekha. D3D12 ba Vulkan e chalate Mesa (GLOn12 / Zink) er moto translation layer lage, mod nije switch kore na. `latest.log` e `Renderer:` line dekho. Backend gulo te ekhono test hoyni.

## Ki nei
- Shadow map, god ray, bloom
- Water e gach/terrain er reflection (shudhu sky)
- Porosity/SSS

## Obostha
GLSL shader gulo compile + link test pass koreche. **Java code Minecraft er sathe build kora hoyni, game e o test hoyni.** Prothom build e error asle puro log pathao.

## Build
1. JDK 21 install koro
2. Folder e terminal khule: `gradlew build` (Linux/Mac: `./gradlew build`). Prothom bar internet lagbe.
3. `build/libs/lumenlite-0.3.0.jar` ta `mods` folder e rakho, sathe Fabric API

PC te build na korte chaile: folder er sob file (`.github` soho) ekta GitHub repo te upload koro, Actions tab theke jar download koro.

## Game settings
- Graphics: **Fancy** (Fabulous na)
- Clouds: **OFF** (mod nijer cloud akhe)
- Iris bondho/remove koro
- **Sodium chara** test koro: Sodium nijer terrain shader use kore, tai POM ar water kaj korbe na. Tar mane ekhon Sodium er FPS boost paba na.

## Tune
| Ki | File | Value |
|---|---|---|
| POM quality / distance | `shaders/core/lumen_terrain.fsh` | `POM_STEPS`, `POM_DEPTH`, `POM_NEAR/FAR` |
| Fog rong / ghonotto | `Atmosphere.java` | biome wise `tr, tg, tb, td` |
| Cloud | `post/atmosphere.fsh` | `CLOUD_COVER`, `CLOUD_OCTAVES` |

POM dekhte hole LabPBR resource pack lagbe (height map soho). POM shudhu solid block e.
