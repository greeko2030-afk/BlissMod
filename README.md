# LumenLite 0.1 (Fabric 1.21.1)

Shader pack / Iris chara atmosphere, water ar LabPBR.

## Ki ache
- Biome fog (swamp e green), height fog, sun glow, rain/thunder tone
- Gradient sky, procedural cloud, din-raat color
- Water: wave normal, sky + cloud reflection, sun glint
- LabPBR: `_n.png` (normal, AO, height -> POM), `_s.png` (specular, metal, emission)

## Ki nei
- Shadow map, god ray, bloom
- Water e gach/terrain er reflection (shudhu sky)
- Porosity/SSS

## Obostha
GLSL shader gulo compile + link test pass koreche. **Java code Minecraft er sathe build kora hoyni, game e o test hoyni.** Prothom build e error asle puro log pathao.

## Build
1. JDK 21 install koro
2. Folder e terminal khule: `gradlew build` (Linux/Mac: `./gradlew build`). Prothom bar internet lagbe.
3. `build/libs/lumenlite-0.1.0.jar` ta `mods` folder e rakho, sathe Fabric API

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
