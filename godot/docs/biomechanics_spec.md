# Suruga Bay (駿河湾) Deep-Sea V2 — Marine Biology & Biomechanics Specification

**Scope**: Quantitative locomotion kinematics, behavioral state machines, schooling dynamics, anatomical proportions, and optical/PBR realism cues for all 11 featured Suruga Bay deep-sea species.  
**Coordinate Convention**: Godot 4.8 Forward+ (`1 unit = 1 m`, Forward = `-Z`, Up = `+Y`, Right = `+X`).  
**Companion Contracts**: `godot/docs/architecture_spec.md` (terrain `SurugaHeightQuery`, zones, Forward+ PBR/HDR budget) and `@creature-modeler`'s `CreatureModelsV2` bone/joint hierarchy.

> **Note on Quantitative Calibration**: Values marked **[Empirical]** come directly from peer-reviewed telemetry, ROV kinematics, or museum morphometrics (e.g., Benfield et al. 2013; Sleigh / Barlow & Sleigh; Villanueva et al.; *Beryx* micro-data-logger studies; *Libinia*/*Palaemon* gait studies). Values marked **[Calibrated Target]** are physically scaled from closely related taxa and ROV/aquarium footage (Suruga Bay, MBARI, Numazu Deep Sea Aquarium) for deep-sea species lacking direct wild telemetry.

---

## Global Physical & Hydrodynamic Principles

1. **Deep-Sea Metabolic Economy (Low Reynolds / Slow Deliberate Tempo)**: At 4.2–11.8 °C and 200–850 m depth, deep-sea animals conserve ATP ruthlessly. Baseline speeds are **0.15–0.55 BL/s** (never frantic shallow-reef loops). High-speed motion occurs only in brief, energy-expensive bursts (predation lunges, caridoid tail-flips, startle dashes).
2. **Real Spectral & Bioluminescent Optics**:
   - **Red-as-camouflage**: Crimson/red species (*Beryx splendens*, *Regalecus* crests, *Lucensosergia lucens* antennae) appear near-black under ambient blue-only deep water (`k_r = 0.14`) and blaze vivid red ONLY when struck by the ROV's broad-spectrum white LED `SpotLight3D`. Never fake red glow with `EMISSION`!
   - **True Bioluminescence**: Narrowband blue-green (`465–495 nm`, linear RGB approx `(0.12, 0.72, 1.0)` to `(0.18, 0.95, 0.88)`), HDR `EMISSION` `1.6–4.2` strictly confined to genuine photophores/esca/meridional canals.
   - **Structural Iridescence ≠ Bioluminescence**: Ctenophore rainbow waves are optical diffraction from ambient/ROV light—they must **vanish in pitch darkness** unless illuminated, whereas their true bioluminescence is a separate blue-green flash.
3. **Motion Coupling (Zero "Sliding" or "Toy Pendulum")**:
   - Tail/fin beat frequency `f` MUST drive forward thrust (or vice versa via Strouhal coupling `St = f * A / U ≈ 0.25–0.35` for BCF swimmers), never a fixed constant sine wave detached from velocity.
   - Benthic feet (`spider_crab`, `giant_isopod`) MUST remain world-locked during stance phase (zero foot skate) and conform to `SurugaHeightQuery.get_height/get_normal`.
   - Soft tissues (`mendako` umbrella skirt, `oarfish` crest/pelvic filaments, `sakura_shrimp` antennae) MUST exhibit second-order hydrodynamic drag lag behind root acceleration.

---

## Master Reference Summary Table

| Species ID | Japanese / Scientific Name | Real Adult Size | Scene Scale | Zone | Primary Locomotion Mode | Cruise Speed | Primary Driver Frequency |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `oarfish` | リュウグウノツカイ *Regalecus russelii* | 3.0–8.0 m TL | 4.8 m | `twilight` | **Vertical/oblique amiiform** dorsal-fin ribbon wave | 0.14–0.20 m/s | Dorsal wave `1.8–3.8 Hz` |
| `frilled_shark` | ラブカ *Chlamydoselachus anguineus* | 1.3–2.0 m TL | 1.8 m | `canyon` | **Anguilliform** full-body S-wave | 0.35–0.65 m/s | Body wave `0.55–0.95 Hz` |
| `kinmedai` | キンメダイ *Beryx splendens* | 0.25–0.55 m TL | 0.48 m | `canyon` | **Pectoral + carangiform burst-and-coast** w/ body tilt | 0.35–0.75 m/s | Pec `2.4–4.2 Hz`, Tail `1.4–2.5 Hz` |
| `lanternfish` | ハダカイワシ *Myctophidae* (*Diaphus* sp.) | 0.06–0.14 m TL | 0.18 m | `twilight` | **Subcarangiform burst-and-coast** + DVM school | 0.15–0.35 m/s | Burst tail `5.0–8.0 Hz` |
| `sakuradai` | サクラダイ *Sacura margaritacea* | 0.10–0.15 m TL | 0.24 m | `canyon` | **Labriform** pectoral rowing hover + caudal dart | 0.0–0.28 m/s | Pec row `2.5–4.5 Hz`, Dart `8–12 Hz` |
| `anglerfish` | チョウチンアンコウ *Himantolophus sagamius* | 0.25–0.60 m TL | 0.46 m | `seep` | **Buoyant hover** + subtle pectoral scull + esca lure | 0.02–0.10 m/s | Pec scull `0.5–1.2 Hz`, Esca twitch |
| `spider_crab` | タカアシガニ *Macrocheira kaempferi* | 0.35 m CW / 3.7 m span | 2.2 m span | `canyon` | **Forward/oblique metachronal** 8-leg benthic walk | 0.08–0.22 m/s | Step cycle `0.25–0.55 Hz` |
| `mendako` | メンダコ *Opisthoteuthis depressa* | 0.13–0.20 m dia | 0.32 m | `seep` | **Ear-fin scull** + **medusoid pulse** + **parachute glide** | 0.04–0.18 m/s | Ear fins `0.8–1.8 Hz`, Pulse `0.35 Hz` |
| `giant_isopod` | オオグソクムシ *Bathynomus doederleini* | 0.09–0.15 m TL | 0.45 m* | `seep` | **14-leg metachronal crawl** + **inverted pleopod swim** | Crawl `0.06–0.14 m/s` | Crawl `1.2–2.2 Hz`, Pleopod `4–7 Hz` |
| `sakura_shrimp` | サクラエビ *Lucensosergia lucens* | 0.04–0.05 m TL | 0.14 m* | `twilight` | **Metachronal pleopod hover** + **caridoid tail-flip** | 0.05–0.16 m/s | Pleopods `6–11 Hz`, Flip `40–100 ms` |
| `comb_jelly` | 発光クシクラゲ *Ctenophora* (*Bolinopsis*/*Beroe*) | 0.08–0.25 m TL | 0.28 m | `twilight`/`seep` | **8-row antiplectic metachronal** ciliary propulsion | 0.015–0.05 m/s | Ctene beat `5–15 Hz` |

*\*Hero readability scale (2.5–3× real length) so close-up ROV inspection clearly shows legs, antennae, and photophores; kinematic speeds scale proportionally in BL/s.*

---

## 1. リュウグウノツカイ — Oarfish (`oarfish`, *Regalecus russelii*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth**: 200–1,000 m mesopelagic (`twilight` zone, `y ∈ [10.5, 19.0]`).
- **Proportions [Empirical]**: Ribbon-like, scaleless, extremely laterally compressed (body depth ~`4.5–6%` TL, thickness only ~`1.2–1.8%` TL; tapers posteriorly, often blunt/autotomized tail tip).
- **Diagnostic Anatomy**:
  - **1st Head Crest**: **3–6 elongated crimson rays** united by thin translucent scarlet membrane, rising from cranial cristophore above large silvery eyes (`Crest_0..2`).
  - **2nd Crest**: 1–2 free elongated crimson filament rays behind 1st crest.
  - **Main Dorsal Ribbon Fin**: Continuous scarlet-pink membrane running the full dorsal length (333–371 soft rays; rigged as `Dorsal_0..23`), height ~`35–55%` of local body depth.
  - **Pelvic Fins**: Single pair of extremely long oar-shaped crimson rays (`PelvicL/R`, ~`15–22%` TL) with 3+ dark membranous leaf-like flaps along shaft/tip.
  - **Skin / PBR**: Mirror-like guanine silver flank (`metallic = 0.82`, `roughness = 0.16`, `clearcoat = 0.95`) with faint dusky vertical/oblique bluish-grey streaks and subtle dermal tubercles along the ventral keel. **No bioluminescence.**

### Locomotion & Kinematics (`@locomotion-dev`)
- **Posture [Empirical — Benfield et al. 2013]**: **Head-up vertical to steep oblique** (`pitch = +68° to +88°` nose-up, hovering like a living silver spear in the twilight water column). Never horizontal except during brief startle escape!
- **Body Rigidity (`Spine_0..15`)**: Spine stays **remarkably straight and stiff** during normal amiiform hovering/drifting. Apply only ultra-slow, low-amplitude passive drift sway:
  - Lateral yaw per bone `i`: `θ_spine(i) = 1.2° * (i / 15.0) * sin(2π * 0.18 * t - 0.35 * i)` (subtle ~5–8 cm total tail sway over 4.8 m!).
- **Amiiform Dorsal Fin Wave (`Dorsal_0..23`) [Empirical + Calibrated Target]**:
  - Each dorsal fin ray rotates independently on a ball-and-socket pterygiophore, propagating **continuous sinusoidal traveling waves** along the fin margin:
    $$\alpha_k(t) = A_{\text{fin}} \cdot e_k \cdot \sin\left(2\pi f_{\text{fin}} t - \text{dir} \cdot \frac{2\pi k}{\lambda_{\text{bones}}}\right)$$
  - `A_fin = 28°..42°` lateral deflection around local dorsal spine axis; envelope `e_k` ramps `0.4 -> 1.0` over `k=0..3` and stays `0.9..1.0` along trunk.
  - **Wavelength**: `λ_bones = 6.5..8.5` bones → **2.8 to 3.7 simultaneous wave crests** visible along the 24-bone ribbon!
  - **Wave Frequency**: `f_fin = 1.8–2.6 Hz` (slow hover), `2.8–3.8 Hz` (vertical ascent/descent at `0.14–0.18 m/s` [Empirical: `14.2–16.35 cm/s`]).
  - **Bidirectional Thrust (`dir`)**: `dir = +1` (head-to-tail wave) pushes fish upward/forward along body axis; `dir = -1` (tail-to-head wave) pushes fish gently downward while staying head-up; **counter-propagating opposing waves** (anterior `dir=+1`, posterior `dir=-1`) hold exact zero-velocity station-keeping!
- **Pelvic Fins & Crest (`PelvicL/R`, `Crest_0..2`) [Empirical]**: Pelvic fins do **NOT** row! They stay splayed outward/downward at `35°–55°` from body with only `±4°` slow hydrodynamic drift lag. Head crest gently trails upward/backward (`10°–22°`) with fluid drag.

### Behavioral State Machine
1. `VERTICAL_HOVER` (`14–28 s`): Pitch `78°–88°`, speed `0.00–0.04 m/s`, dorsal wave `1.8–2.2 Hz` (slowly alternating `dir` or counter-propagating to hold depth), yaw drifts `±3°/s`.
2. `OBLIQUE_ASCENT_DRIFT` (`10–18 s`): Pitch tilts slightly to `62°–74°`, `dir = +1`, `f_fin = 2.8–3.5 Hz`, glides diagonally upward/laterally at `0.14–0.18 m/s`.
3. `VERTICAL_DESCENT` (`8–14 s`): Pitch `75°–85°`, reverses dorsal wave `dir = -1` at `2.2–2.8 Hz`, sinks smoothly tail-first at `0.10–0.15 m/s`.
4. `STARTLE_ANGUILLIFORM` (rare, triggered only if ROV snaps < 2.2 m rapidly; `3–5 s`): Pitch pitches down to `15°–35°`, switches to whole-body lateral undulation (`0.8–1.2 Hz`, `±14°` tail), accelerates to `0.6–0.9 m/s`, then smoothly re-erects to `VERTICAL_HOVER`.

- **Anti-Artificiality Warning**: NEVER animate the oarfish as a horizontal undulating sea-serpent! Its eerie, unmistakable real-world signature is a **nearly rigid, vertically suspended silver blade** propelled solely by a hypnotic rippling scarlet dorsal ribbon.
- **HUD `behavior_note`**: 「頭を上にしたほぼ垂直姿勢を保ち、細長い体をほとんど曲げずに背びれへ連続波を送る『アミア型推進』で静かにホバリングする。」

---

## 2. ラブカ — Frilled Shark (`frilled_shark`, *Chlamydoselachus anguineus*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth**: 500–1,200 m outer continental slope / canyon scarp (`canyon` zone, `1.5–4.5 m` above floor).
- **Proportions [Empirical]**: Adult TL `1.3–2.0 m` (scene `1.8 m`). Extremely elongated cylindrical eel-like trunk (`body depth ≈ 7.5–9%` TL).
- **Diagnostic Anatomy**:
  - **6 pairs of long frilled gill slits** (NOT 5!); the **1st pair meets continuously under the throat** as a crimson-edged fleshy collar (`GillL/R`).
  - **Head & Jaw**: Broad, flattened snake-like head, short rounded snout, huge **terminal mouth** extending far behind the eyes (`Jaw`), housing ~300 pale needle-sharp tricuspid teeth in spaced rows; eyes lateral, oval, dark emerald-grey with subtle reflective tapetum.
  - **Posterior-Shifted Fins**: Single small dorsal fin, pelvic fins, and large anal fin all clustered far posteriorly (`65–82%` TL) right ahead of a long lanceolate asymmetrical caudal fin (elongated upper lobe, near-absent lower lobe). Small paddle-shaped pectorals.
  - **Skin / PBR**: Uniform dark chocolate-grey to slate-brown shagreen (`albedo ~ (0.14, 0.13, 0.12)`, `roughness = 0.34`, `clearcoat = 0.65`, fine dermal denticle micro-normal), pale grey-pink gill fringe interior.

### Locomotion & Kinematics (`@locomotion-dev`)
- **Mode [Empirical]**: True **anguilliform** swimming (continuous full-body S-wave traveling head-to-tail).
- **Spine Kinematics (`Spine_0..15`) [Calibrated Target from anguilliform sharks/eels]**:
  - Traveling wave along normalized body coordinate $s \in [0, 1]$:
    $$\theta_{\text{yaw}}(s, t) = A(s) \cdot \sin\left(2\pi f_{\text{tail}} t - \frac{2\pi s}{\lambda_{\text{BL}}}\right)$$
  - **Wavelength**: `λ_BL = 0.68–0.82` BL (**1.2–1.5 complete S-waves** simultaneously visible along the body!).
  - **Amplitude Envelope $A(s)$**: Exponentially weighted toward tail so head stays steadier for prey tracking: `A(s) = A_head + (A_tail - A_head) * pow(s, 1.65)` where `A_head = 3.5°` (subtle head recoil) and `A_tail = 24°–32°` per distal joint (yielding peak tail lateral excursion `~0.16–0.22 BL`).
  - **Frequency & Speed**: Cruise `f_tail = 0.55–0.85 Hz` → speed `0.35–0.58 m/s` (`0.20–0.32 BL/s`). Strike lunge burst: `f_tail = 1.6–2.2 Hz` for `0.6–1.2 s` → `1.1–1.5 m/s`.
  - **Posture**: Slight negative buoyancy compensated by modest nose-up trim (`pitch = +3°..+8°`) and steady dihedral pectorals (`PecL/R` angled `-8°` down, micro-trimming roll). Roll stays near `0°` (`±8°` gentle banking on wide canyon turns).
  - **Respiration**: Slow rhythmic gill-frill flare (`GillL/R`, `0.25–0.38 Hz`, `4°–9°` outward flare) paired with slight lower-jaw gape (`Jaw` `2°–6°`, `90°` phase behind gill expansion—buccal pumping).

### Behavioral State Machine
1. `CANYON_PROWL` (`20–45 s`): Slow sinuous terrain-following patrol `1.5–4.0 m` above canyon slope, `0.40–0.55 m/s`, `f_tail = 0.65 Hz`, smoothly tracking seabed contour with wide turning radius (`R ≥ 4.5 m`).
2. `SLOPE_GLIDE` (`4–8 s`): Reduces `f_tail` to `0.30 Hz` and amplitude by `60%`, gently descending along canyon drop-off with pectorals extended.
3. `COIL_AMBUSH_LUNGE` (periodic every `40–70 s` or when passing near school; `2.5 s` total): Briefly tightens posterior S-curve (`1.0 s`), then executes a fast forward lunge (`0.8 s`, `f_tail = 1.8 Hz`, `Jaw` snaps open `38°–48°` for `0.35 s` and closes), then decelerates back into `CANYON_PROWL`.

- **Anti-Artificiality Warning**: Do NOT give it rigid shark torso + wagging tailtip (carangiform). The entire elongated trunk must flow in a **slow, continuous 1.3-wave serpentine S-curve** with minimal head thrashing and visibly breathing frilled gills.
- **HUD `behavior_note`**: 「6対のひだ状の鰓孔と細長い体幹を持ち、全身に1波長以上のS字波をゆったり流す『ウナギ型遊泳』で大陸棚斜面を巡航する。」

---

## 3. キンメダイ & ハダカイワシ — Splendid Alfonsino (`kinmedai`) & Lanternfish (`lanternfish`)

### 3A. キンメダイ — Splendid Alfonsino (`kinmedai`, *Beryx splendens*)
- **Depth & Size [Empirical]**: 200–800 m rocky canyon terraces (`canyon` zone, `y ∈ [1.5, 7.5]`). Real TL `0.25–0.55 m` (scene `0.48 m`).
- **Proportions & Visual Cues (`@creature-modeler`)**:
  - Deep, laterally compressed ovate body (body depth `~36–40%` SL), deeply forked caudal fin, long anal fin.
  - **Enormous golden reflective eyes** (`eye diameter ≈ 38–42%` head length!) with dark glossy cornea and metallic gold-amber tapetum lucidum ring (catches ROV light dramatically).
  - **Color / PBR**: Vivid scarlet-crimson dorsum and fins transitioning to silvery pink-gold ventral flanks (`metallic = 0.65`, `roughness = 0.18`, `clearcoat = 0.90`). Zero bioluminescence.
- **Locomotion & Kinematics (`@locomotion-dev`) [Empirical — micro-data-logger telemetry]**:
  - **Dual Pectoral + Caudal Gait**: Unlike pure tail-swimmers, *B. splendens* combines steady pectoral fin beats (`PecL/R`) with intermittent carangiform caudal bursts (`Spine_0..6`). **Pectoral Beat Frequency (PBF) is `1.4–2.0×` higher than Caudal Beat Frequency (CBF)**:
    - Cruise: `PBF = 2.6–3.8 Hz` (rowing/feathering `±22°`), `CBF = 1.4–2.2 Hz` during burst phases.
  - **Characteristic Body Tilt [Empirical]**: Frequently cruises with a subtle **pitch/roll tilt of `10°–32°`** (up to `40°` during slow hover/lift management) rather than rigidly horizontal!
  - **Burst-and-Coast**: Active tail burst `0.35–0.65 s` (`CBF = 2.0–2.8 Hz`, posterior-weighted `Spine_3..6` amplitude `4° -> 18°`) → passive coast `0.65–1.35 s` (spine straightened `< 2°`, pectorals subtly sculling/trimming).
- **Schooling (3D Hydrodynamic Boids)**:
  - School size: `14–24` fish cruising in loose-to-moderate ribbon shoals above canyon ridges.
  - Nearest-Neighbor Distance (NND): `1.1–2.0 BL` (`0.55–0.95 m`).
  - Radii: Separation `0.65 m` (`w=2.4`), Alignment `2.8 m` (`w=1.5`), Cohesion `4.5 m` (`w=0.9`), Terrain clearance `≥ 1.2 m`.
  - Target Polarization: `0.68–0.85`. Turn-rate banking: roll `clamp(yaw_rate * 0.45, -28°, +28°)` + C-curve spine bias proportional to angular velocity.
- **HUD `behavior_note`**: 「金色の巨大な目と赤い体色を持つ深海魚。胸びれを尾びれの1.5〜2倍の頻度で動かし、体を傾けながら『バースト＆コースト』で群泳する。」

### 3B. ハダカイワシ — Lanternfish (`lanternfish`, *Myctophidae* / *Diaphus* sp.)
- **Depth & Size [Empirical]**: 200–700 m mesopelagic Deep Scattering Layer (`twilight` zone, `y ∈ [6.0, 14.5]`). Real TL `0.06–0.14 m` (scene `0.18 m`).
- **Proportions & Visual Cues (`@creature-modeler`)**:
  - Slender, fusiform compressed body (depth `~22%` SL), large circular dark eyes, small adipose fin ahead of forked tail, silver-gunmetal deciduous scales (`metallic = 0.85`, `roughness = 0.20`, `clearcoat = 0.90`).
  - **Photophore Layout [Empirical]**: Strictly ordered ventral/ventrolateral rows of bead-like light organs (`PO` 5 thoracic, `VO` 4–5 ventral, `AOa` 5–7 + `AOp` 4–6 anal, `Prc` 2–4 precaudal) plus small luminous gland on caudal peduncle.
  - **Emission Spectrum [Empirical]**: Peak **`465–485 nm`** cyan-blue (`Color(0.14, 0.72, 1.0)`), HDR `EMISSION = 1.8–3.6` strictly on photophore dots.
- **Locomotion & Kinematics (`@locomotion-dev`) [Calibrated Target]**:
  - **Crisp Burst-and-Coast**: Short energetic subcarangiform tail bursts (`0.20–0.38 s`, `f_tail = 5.0–8.0 Hz`, `Spine_2..5` sweep `±16–22°`) → rigid streamlined glide (`0.55–1.15 s`, speed decaying `0.38 -> 0.14 m/s`, pectoral fins folded tightly against flank).
  - **Diel Vertical Migration (DVM) Drift**: Subtle upward/downward helical drift bias (`±0.03–0.06 m/s` vertical oscillation over `45–90 s` cycles) while maintaining horizontal school cohesion.
  - **Counter-Illumination & Startle Flash (`materials["biolum"]`)**:
    - Ventral photophore intensity dynamically scales with `depth_twilight_factor(world_y)` (strongest steady glow `energy = 2.4–3.2` in upper twilight to erase ventral silhouette from below; dimmer `1.2–1.8` in deep shadow).
    - When school executes a rapid cohesive turn or ROV approaches `< 2.5 m`, propagate a traveling **communication/startle pulse** (`energy -> 4.0` for `0.18 s`, decaying over `0.45 s`) rippling across neighbors with `40–80 ms` stagger.
- **Schooling (3D Hydrodynamic Boids)**:
  - School size: `35–60` fish forming dense, shimmering polarized clouds.
  - NND [Empirical]: `0.8–1.5 BL` (`0.15–0.28 m`).
  - Radii: Separation `0.26 m` (`w=2.6`), Alignment `1.4 m` (`w=2.0`), Cohesion `2.8 m` (`w=1.2`).
  - Target Polarization: `0.78–0.94` (much tighter and more synchronized than *Beryx*).
- **HUD `behavior_note`**: 「腹部に整列する青白い発光器で上方からの微光に紛れる『カウンターイルミネーション』を行い、瞬間的な尾びれ加速と滑空を繰り返して群れを保つ。」

---

## 4. サクラダイ — Cherry Anthias (`sakuradai`, *Sacura margaritacea*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth & Size [Empirical]**: 30–250 m rocky reef & upper Suruga shelf drop-offs (`canyon` upper rocky outcrops `x ∈ [-16, -4], y ∈ [2.5, 6.5]`). Real TL `0.10–0.15 m` (scene `0.24 m`).
- **Sexual Dimorphism [Empirical]**: Spawn mixed harems (~`1 male : 3–4 females`, via `variant_seed`):
  - **Male**: Vivid cherry-blossom pink-crimson body with a crisp **pearlescent white oval blotch** (resembling a fallen sakura petal) mid-flank; **elongated filamentous 3rd dorsal spine** (`DorsalFilament`) and deeply lunate caudal fin with long trailing upper/lower filaments (`TailUpper`, `TailLower`).
  - **Female**: Warm tangerine-orange to pale coral body with a distinct **black oval spot** on the rear spinous dorsal fin; shorter tail lobes.
  - **PBR**: Iridescent wet scale sheen (`roughness = 0.20`, `clearcoat = 0.85`, subtle SSS `0.3` on thin fin membranes). No bioluminescence.

### Locomotion & Kinematics (`@locomotion-dev`)
- **Primary Mode [Empirical]**: **Labriform (pectoral-fin rowing)** station-keeping and low-speed cruising!
- **Hovering & Current-Facing Kinematics (`PecL/R`, `Spine_0..5`) [Calibrated Target]**:
  - While hovering over rocky overhangs facing into subtle canyon current, **the body and caudal peduncle remain almost completely stationary** (`Spine_0..5` oscillation `< 2.5°`!).
  - **Pectoral Rowing + Feathering (`PecL/R`)**:
    - Frequency: `2.5–4.2 Hz` (synchronous or softly out-of-phase `0°–40°` for fine yaw stability).
    - Asymmetric stroke profile: **Power stroke** (first `42%` of cycle) sweeps fin backward `yaw: +20° -> -42°` with broad blade face (`roll = 0°`); **Feathered recovery stroke** (`58%` of cycle) rotates blade edge-on (`roll = +55°..+70°`) while sweeping forward `-42° -> +20°` to minimize drag!
    - Vertical micro-bob: `±1.5 cm` coupled to pectoral stroke phase.
  - **Filament Secondary Motion (`DorsalFilament`, `TailUpper`, `TailLower`)**: Follow body velocity with spring-damped lag (`15–30°` graceful trailing ripple).
- **Caudal Dart Transition**: Only when darting at drifting plankton or ducking toward rock ledges (`0.25–0.50 s`): pectorals clamp tight to flanks, `Spine_1..5` fires rapid carangiform whip (`8–12 Hz`, `±24°`), peaking at `0.75–1.1 m/s`, then immediately flares pectorals forward (`+35°`) to air-brake back into crisp labriform hover!

### Behavioral State Machine & Harem Grouping
1. `SLOPE_HOVER` (`5–14 s`): Station-keeping `0.4–1.6 m` above upper shelf boulders, facing gentle upslope current, pitch `+5°..+18°` scanning upward for zooplankton, pure labriform rowing `2.8–3.8 Hz`.
2. `PLANKTON_PICK_DART` (`0.4–0.9 s`): Short oblique upward dart (`0.3–0.6 m` excursion) via 2–3 caudal strokes (`9 Hz`) + pectoral brake back to hover.
3. `COURTSHIP_FLARE` (males only, every `15–25 s` for `2.5–4.0 s`): Slow lateral display pass near females with `DorsalFilament` erected high (`+25°`) and exaggerated undulating pectoral sweeps.
- **Grouping**: Loose reef-tethered harem (`6–12` fish, NND `1.5–3.0 BL`, weaker alignment `w=0.6`, strong home-boulder anchor attraction).

- **Anti-Artificiality Warning**: NEVER animate *Sacura* with continuous tail-wagging while stationary! True anthiines look crisp and poised because their bodies stay rock-steady in the current while translucent pectoral fins feather and row briskly.
- **HUD `behavior_note`**: 「岩礁斜面で流れに向き合い、尾びれをほとんど動かさず胸びれの繊細な羽ばたき（ベラ型推進）で静止ホバリングし、動物プランクトンへ鋭く突進する。」

---

## 5. チョウチンアンコウ — Pacific Footballfish (`anglerfish`, *Himantolophus sagamius*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth & Size [Empirical]**: 300–1,200 m bathypelagic/benthopelagic near Suruga/Sagami troughs (`seep` periphery, `1.8–4.8 m` above floor). Adult female TL `0.25–0.60 m` (scene `0.46 m`).
- **Proportions & Anatomy [Empirical]**:
  - **Globular/football-shaped body** (body depth `~55–65%` SL, width `~45%` SL), massive upturned cavernous mouth (`Jaw` angled `+35°..+50°` upward) lined with long inward-curving translucent fang teeth.
  - **Stout Illicium (`Illicium_0..2`)**: Length **`33.6–36.0%` SL** [Empirical], emerging from snout ridge and arching forward directly above the jaw.
  - **Complex Esca (`Esca`)**: Bulbous distal luminous organ crowned with short fleshy filamentous/lobed appendages (`3–35%` SL).
  - **Skin / PBR**: Matte-to-velvety abyssal charcoal-brown/black skin (`albedo ~ (0.04, 0.04, 0.05)`, `roughness = 0.42`, `clearcoat = 0.55`) studded with sparse bony dermal bucklers/spines; tiny deep-set eyes; thin translucent fan-like pectoral fins (`subsurf_scatter_strength = 0.5`).
  - **Bioluminescence [Empirical]**: Symbiotic *Vibrionaceae* bacteria inside `Esca` emit steady-to-gently-modulated **`470–475 nm`** cyan-blue (`Color(0.10, 0.78, 1.0)`, HDR `EMISSION = 2.6–4.0`, plus small local `OmniLight3D` illuminating its own fangs and snout!) + subtle green biofluorescent highlights (`515 nm`) on distal escal tips when ROV spotlight hits them.

### Locomotion & Kinematics (`@locomotion-dev`)
- **Primary Mode [Empirical — MBARI ROV observations]**: **Near-neutral buoyancy passive ambush drifting**. Spends `85–90%` of time virtually motionless in pitch-dark midwater!
- **Body Posture**: Horizontal to slightly tilted (`pitch = -12°..+15°`, `roll = ±10°` slow buoyant sway at `0.06–0.10 Hz`). Drift speed `0.01–0.05 m/s`.
- **Pectoral Sculling (`PecL/R`) [Calibrated Target]**:
  - Subtle, lazy, often **asynchronous** fan-like sculling (`0.5–1.1 Hz`, amplitude `12°–22°`) used purely to hold attitude and slowly yaw toward drifting prey without generating hydrodynamic wake noise.
  - `Spine_0..2`: Essentially immobile during hover (`< 2°` breathing sway); caudal fin trails softly (`±5°`).
- **Esca & Illicium Lure Mechanics (`Illicium_0..2`, `Esca`)**:
  - Mimics a darting deep-sea copepod/mysid shrimp—NOT a smooth metronome!
  - **Pattern**: `1.2–3.5 s` slow drifting stillness (micro-bob `±3°` at `0.4 Hz`) → **sudden sharp twitch cluster** (1–3 crisp flicks lasting `0.18–0.32 s` each, `Illicium_0` pitching `12°–22°` and yawing `±18°`, tip `Illicium_2`/`Esca` whipping with `60 ms` elastic lag) → instant freeze.
  - **Luminescence Modulation**: Smooth vascular dimming/brightening (`EMISSION` oscillating `2.4 ↔ 3.8` over `3–6 s`, spiking briefly to `4.2` during lure twitches).
- **Respiration**: Very slow, heavy gill/mouth pumping (`Jaw` opens `3°–7°` at `0.18–0.28 Hz`).

### Behavioral State Machine
1. `AMBUSH_HOVER` (`25–50 s`): Stationary buoyant suspension, lazy asymmetric `PecL/R` micro-sculling (`0.7 Hz`), active copepod-twitch esca cycles, `Illicium` pitched forward over mouth.
2. `SLOW_REPOSITION` (`8–15 s`): `Illicium` folds partially back (`-25°` toward dorsal groove to cut drag), `PecL/R` increases to `1.2–1.5 Hz` + gentle `Spine_1..2` sweep (`0.7 Hz`, `±12°`), drifting `0.08–0.14 m/s` to a new ambush pocket.
3. `CLUMSY_ESCAPE_BURST` (only if ROV lights/proximity `< 1.8 m` persist; `3–5 s`): Heavy caudal thrashing (`2.0–2.6 Hz`, `±24°`) with awkward body roll (`±18°`), reaches `0.35–0.50 m/s`, then immediately collapses back into motionless `AMBUSH_HOVER`.

- **Anti-Artificiality Warning**: NEVER make the anglerfish cruise continuously like a goldfish or swing its lure like a clock pendulum! Its spine-chilling realism comes from **heavy, suspended stillness**, irregular biological lure twitches, and the eerie cyan esca illuminating only its own fangs in the dark.
- **HUD `behavior_note`**: 「ほぼ中性浮力で暗黒の中層に静止漂流し、胸びれの微細な煽りだけで姿勢を保ちつつ、発光バクテリアを宿す擬餌状体（エスカ）を小エビのように不規則に震わせて獲物を誘う。」

---

## 6. タカアシガニ — Japanese Spider Crab (`spider_crab`, *Macrocheira kaempferi*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth & Size [Empirical]**: 150–600 m muddy/rocky Suruga Bay continental slopes (`canyon` terrace `x ∈ [-9, +4], z ∈ [-7, +7]`).
  - Carapace width (CW): `0.30–0.40 m`; maximum cheliped span up to `3.7–4.2 m` (**span-to-CW ratio `9:1` to `10:1`**); scene hero span `~2.2 m` (compact adult/subadult fitting rocky terraces cleanly).
- **Proportions & Anatomy [Empirical]**:
  - **Pyriform (pear-shaped) spiny carapace** narrower anteriorly with two diverging rostral spines and short stalked eyes.
  - **Walking Legs (4 pairs, `Leg_{L,R}{0..3}`, anatomical P2–P5)**: Exceptionally long, stilt-like cylindrical segments. Relative segment length ratios (proximal → distal):
    - `Coxa`: `0.06`, **`Merus`: `0.42`** (longest stilt!), `Carpus`: `0.15`, **`Propodus`: `0.26`**, `Dactylus (Tip)`: `0.11` (inward-curving sharp claw hook for gripping rock/sediment).
    - Leg 0 (P2) is longest (`1.00×`), decreasing slightly posteriorly: `P2 = 1.00`, `P3 = 0.94`, `P4 = 0.85`, `P5 = 0.74`.
  - **Chelipeds (`Claw_{L,R}`, P1)**: Sexually dimorphic—adult males have hugely elongated slender chelipeds (`1.15–1.35×` P2 length) with curved pincer fingers; females have shorter chelipeds (`~0.70×` P2).
  - **Color / PBR**: Mottled vermilion-orange and ivory-cream blotched calcified chitin (`roughness = 0.32`, `clearcoat = 0.70`, knobby tubercle normal map), pale white joint membranes.

### Locomotion & Kinematics (`@locomotion-dev`)
- **CRITICAL DIRECTIONALITY [Empirical — Majoid spider crab biomechanics]**: Unlike shallow shore crabs that strictly scuttle sideways, **spider crabs preferentially walk FORWARD and OBLIQUELY (`±45°`)**, with sideways stepping used mainly for tight ledge maneuvers! Their radial coxa sockets support wide multi-directional sweeps.
- **Metachronal Wave Gait [Empirical — *Libinia*/*Macrocheira* gait]**:
  - **Posterior-to-Anterior Metachronal Wave** on each side: `Leg_3 (P5) → Leg_2 (P4) → Leg_1 (P3) → Leg_0 (P2)`.
  - **High Duty Factor**: `β = 0.68–0.78` (at least **5 to 6 of 8 walking legs firmly planted** on the substrate at all times—zero aerial phase!).
  - **Step Cycle Frequency**: Slow, deliberate **`0.25–0.50 Hz`** (full cycle period `T = 2.0–4.0 s`; swing phase lasts `0.55–1.0 s`, stance lasts `1.45–3.0 s`).
  - **Inter-Leg Phase Offsets** (normalized `[0, 1)`):
    - Left side: `L3 = 0.00`, `L2 = 0.25`, `L1 = 0.50`, `L0 = 0.75` (metachronal lag `Δφ = 0.25` cycle).
    - Right side: offset by `0.50` (`R3 = 0.50`, `R2 = 0.75`, `R1 = 0.00`, `R0 = 0.25`) for balanced bilateral tripod/tetrapod support polygon.
  - **Cruising Speed**: `0.08–0.20 m/s` (`0.25–0.55 CW/s`).
- **Joint Kinematics & IK Targets (`Coxa/Merus/Carpus/Propodus/Tip`)**:
  - **Ground Clearance (Body Height)**: Carapace hovers `0.28–0.42 m` above local seabed (`SurugaHeightQuery.get_height(x, z)`), smoothly pitching/rolling to match average normal of planted feet (`lerp` `3.0 * dt`, max tilt `±24°`).
  - **Step Arc Clearance**: Foot tip lifts smoothly along a parabolic/sine arch peaking `0.10–0.18 m` above local ground (`SurugaHeightQuery` + `sample_surface_with_rocks` on boulders), with **slight proprioceptive micro-hesitation** (`±1.5 cm` probing just before touchdown, characteristic of spider crabs feeling unseen deep-sea terrain!).
  - **Joint Angle Posture**:
    - `Coxa` yaw sweeps `±18°–26°` radially; `Merus` pitches upward `+28°..+48°` from horizontal (high "spider knee" arch); `Carpus/Propodus` bends sharply downward `-85°..-115°` relative to merus so `Propodus + Dactylus` descends nearly vertically (`65°–82°` from horizontal) into the sediment.
    - **Anterior vs Posterior Asymmetry [Empirical]**: Anterior legs (`Leg_0, Leg_1`) reach forward and **pull** (flexing merus-carpus during stance); posterior legs (`Leg_2, Leg_3`) plant behind and **push** (extending during stance).
- **Cheliped Foraging (`Claw_{L,R}`)**: Held raised slightly off the mud (`0.08–0.15 m` clearance) during walking; during foraging stops, one cheliped reaches slowly forward to sweep/probe sediment (`0.15–0.25 Hz`), opens/closes `Finger` (`0°..28°`), and brings food bits slowly back toward mouthparts.

### Behavioral State Machine
1. `DELIBERATE_WALK` (`12–28 s`): Forward or oblique (`±35°`) metachronal progression across canyon terrace at `0.10–0.18 m/s`, zero foot sliding.
2. `FORAGING_STOP` (`8–18 s`): All 8 walking legs planted stably; body gently lowers `4–6 cm` and sways slowly (`0.12 Hz`), while `Claw_L` and `Claw_R` alternate slow tactile sweeping of mud/detritus and bringing tips toward mouth.
3. `POSTURAL_PIVOT` (`4–8 s`): Slow in-place yaw turn (`12°–20°/s`) stepping legs radially around carapace to face a new slope direction or avoid cliff drops (`slope > 38°`).

- **Anti-Artificiality Warning**: NEVER make *Macrocheira* scuttle quickly sideways like a cartoon beach crab, and NEVER let feet slide across rocks! Its majestic realism comes from **stilt-legged slow forward/oblique metachronal stepping** with high arched merus "knees" and tentative tactile foot placement.
- **HUD `behavior_note`**: 「一般的なカニと異なり、長い歩脚を後脚から前脚へ波状に送る『メタクロナル歩容』で前方や斜め方向へゆっくり進み、常に5〜6本を接地させて起伏のある海底を安定歩行する。」

---

## 7. メンダコ — Flapjack Octopus (`mendako`, *Opisthoteuthis depressa*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth & Size [Empirical]**: 130–1,100 m soft-mud bathyal floor of Suruga Bay (`seep` basin & rim, `0.0–3.5 m` above floor). Real disc diameter `0.13–0.20 m` (scene `0.32 m`).
- **Proportions & Anatomy [Empirical]**:
  - **Gelatinous, strongly depressed saucer/dome mantle** (`Mantle` + `Head`), extremely soft with zero hard beak prominence externally.
  - **Ear-like Lateral Fins (`EarL/R_0..1`)**: Small fleshy paddle-shaped fins flanking the upper mantle right behind the large, glossy, slightly protruding dark eyes (eyes have horizontal slit pupils and translucent gelatinous lids).
  - **8 Radial Webbed Arms (`Arm_0..7_0..2`)**: Connected almost to their tips (`75–85%` arm length) by a continuous elastic **umbrella web membrane**, with delicate curled tips, single row of pale suckers, and tiny sensory cirri along the underside.
  - **Color / PBR**: Translucent peach-apricot to coral-orange gelatinous flesh (`albedo ~ (0.85, 0.36, 0.24)`, `roughness = 0.14`, `clearcoat = 0.95`, **`subsurf_scatter_enabled = true`, `subsurf_scatter_strength = 0.78`**, subtle `backlight` transmission so ROV headlights make the thin web glow warmly translucent!). Pale underside. No bioluminescence.

### Locomotion & Kinematics (`@locomotion-dev`)
- **CRITICAL FACT [Empirical — Villanueva et al. / Collins & Villanueva 2006]**: Cirrate octopuses do **NOT** use high-speed squid-like mantle jet propulsion! Mantle contractions are gentle and primarily respiratory (`0.25–0.40 Hz`, `±4%` scale). Real movement uses **three distinct hydro-mechanical modes**:
  1. **Ear-Fin Sculling (`EarL/R_0..1`)**: Primary steady swimming & steering propulsion.
     - Frequency: **`0.8–1.6 Hz`** (synchronous for forward/upward lift; differential amplitude/phase `45°–90°` between `EarL` and `EarR` for graceful yaw turning!).
     - Kinematics: Proximal `Ear*_0` flaps vertically `±32°–45°` while distal `Ear*_1` lags by **`65°–85°`** phase (`±28°`), creating a supple figure-8 feathering wave.
  2. **Medusoid Umbrella-Pulse (`Arm_0..7_0..2`)**: Used primarily for **lift-off from the seafloor** and slow upward climbs.
     - Cycle duration: **`2.2–3.2 s` per pulse** (`0.31–0.45 Hz`).
     - **Expansion phase (`55%` of cycle)**: Umbrella flares slowly wide (`Arm_*_0` abducts to `+25°` horizontal, `Arm_*_1..2` lags gently trailing downward) to scoop water inside the bell.
     - **Power contraction (`30%` of cycle)**: All 8 arms sweep smoothly inward/downward (`Arm_*_0` closes to `-55°..-68°` bell cone, `Arm_*_1..2` curls inward with `120 ms` distal wave lag), expelling trapped water downward for buoyant upward impulse (`Δv_y ≈ +0.12–0.20 m/s`).
     - **Recovery coast (`15%` of cycle)**: Arms relax while momentum carries body upward.
  3. **Passive Parachute Glide**: Signature deep-sea documentary posture!
     - `Arm_0..7` flares wide into a **shallow inverted dome/parachute** (`Arm_*_0` at `-8°..+12°`, `Arm_*_1` drooping `-18°`, `Arm_*_2` softly curled tips undulating from fluid drag `±10°` at `0.5 Hz`).
     - Sink velocity damped heavily by broad web drag to **`0.03–0.06 m/s`**, gently drifting laterally with currents while `EarL/R` make occasional `0.5 Hz` balancing trims.
  4. **Pancake Benthic Resting**:
     - Upon contacting `SurugaHeightQuery.get_height(x, z)`, body smoothly aligns to seabed normal, `Mantle` settles low (`scale.y = 0.72`, `scale.xz = 1.15` volume-preserving squish), and `Arm_0..7` flatten flush onto the mud (`Arm_*_0..2` conforming to local terrain slope with arm tips slightly curled inward). `EarL/R` rest folded gently backward with rare idle twitches.

### Behavioral State Machine
1. `PANCAKE_REST` (`12–28 s`): Flattened flush on cold-seep mud, gentle respiratory mantle pulse (`0.30 Hz`), occasional `EarL/R` micro-flick.
2. `MEDUSOID_TAKEOFF` (`4–8 s`, 2–3 umbrella pulses): Lifts `1.2–2.6 m` off the seabed via rhythmic bell contractions + active ear-fin sculling (`1.5 Hz`).
3. `EAR_FIN_CRUISE` (`8–16 s`): Gently angled forward (`pitch = -15°..-28°` mantle-first), `EarL/R` sculling smoothly (`1.1–1.5 Hz`) at `0.08–0.16 m/s`, webbed arms streaming softly behind in a semi-closed bell (`-35°`) with secondary fluid ripple.
4. `PARACHUTE_GLIDE` (`10–20 s`): Pitches upright (`pitch = 0° ± 8°`), flares all 8 webbed arms into full open parachute, drifts down slowly (`0.04 m/s`) back onto the benthic slope → transitions softly into `PANCAKE_REST`.

- **Anti-Artificiality Warning**: NEVER make the mendako swim like a rigid spinning umbrella or jet-dart like a shallow squid! Authentic mendako footage has **luxurious gelatinous inertia**—every arm-tip lags behind the root, ear-fins wave with a soft distal phase delay, and the creature spends substantial time pancaked softly on the mud or floating effortlessly like a peach parachute.
- **HUD `behavior_note`**: 「海底では傘を広げて平たく休息し、離底時は8本腕の膜をクラゲのようにゆっくり拍動。水中では耳状のヒレで優雅に漕ぎ、膜を傘状に広げてパラシュートのように緩やかに降下する。」

---

## 8. オオグソクムシ — Giant Isopod (`giant_isopod`, *Bathynomus doederleini*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth & Size [Empirical]**: 150–800 m muddy benthic bottoms of Suruga & Sagami Bays (`seep` basin mud & clam beds). Real adult TL of *B. doederleini* is **`0.09–0.15 m`** (smaller than Atlantic *B. giganteus* at 0.30–0.50 m; scene hero scale `0.45 m` improves ROV readability while keeping authentic *B. doederleini* proportions).
- **Proportions & Anatomy [Empirical]**:
  - **Segmented Convex Armor**: `Cephalon` (broad head shield with two large triangular sessile compound eyes composed of ~3,500 ommatidia + two pairs of forward/swept antennae `AntL/R`), **7 articulated free pereonites** (`Tergite_0..6`, pereonite 1 longest, convex overlapping dorsal plates with free lateral coxal plates on 2–7), and a broad **scalloped `Pleotelson`** (7–9 triangular posterior marginal teeth).
  - **7 Pairs of Pereiopods (`Leg_{L,R}{0..6}`)**: Anterior pairs (`0–2`) slightly shorter and angled forward/inward for grasping detritus/carcasses; posterior pairs (`3–6`) progressively longer and oriented laterally/posteriorly for benthic propulsion.
  - **Abdominal Pleopods (`Pleopod_0..2` representing 5 anatomical pairs)**: Broad flattened ventral paddles beneath the pleon serving dual swimming + gill respiration roles.
  - **Color / PBR**: Pale chalky lilac-beige to dusty pinkish-grey calcified carapace (`albedo ~ (0.62, 0.56, 0.54)`, `roughness = 0.34`, `clearcoat = 0.68`), dark glossy compound eyes (`roughness = 0.06`, `clearcoat = 1.0`). No bioluminescence.

### Locomotion & Kinematics (`@locomotion-dev`)
- **Mode 1: 14-Leg Metachronal Benthic Crawl [Calibrated Target]**:
  - **Speed**: Slow, tank-like deliberate scavenger crawl `0.06–0.14 m/s` (`0.15–0.32 BL/s`).
  - **Gait**: Posterior-to-anterior **metachronal wave** along each side (`Leg_6 → 5 → 4 → 3 → 2 → 1 → 0`), step cycle frequency **`1.2–2.2 Hz`**, high duty factor **`0.68–0.75`**, phase lag `Δφ ≈ 0.16–0.20` cycle between adjacent legs (so ~1.2 wave crests travel smoothly along the 7 legs!). Right side offset `0.50` cycle from left.
  - **Articulated Terrain Conforming (`Tergite_0..6`)**: Sample `SurugaHeightQuery.get_height` at each tergite's world `(x, z)` so the 7 armored segments **pitch individually (`±12°` per joint)** to drape naturally over mud ridges, clam beds, and small rocks! Keep rigid weights per plate (zero rubbery bending inside a plate).
  - **Antennae (`AntL/R`)**: Swept forward-outward (`±35°–55°`), continuously probing ahead with low-amplitude sensory sweeps (`0.6–1.1 Hz`, `±12°`).
  - **Respiratory Pleopod Beat**: Even while resting or crawling, `Pleopod_0..2` beat gently beneath the tail (`1.2–2.0 Hz`, small `12°` arc) to circulate oxygenated water over branchial gills!
- **Mode 2: Periodic Inverted Pleopod Swimming Burst [Empirical — Deep-Sea Lander Footage]**:
  - **SURPRISING REAL-WORLD SIGNATURE**: When *Bathynomus* launches off the seafloor to swim, it rolls **upside-down (ventral-side-up, `roll = 180°`)** (often pitching nose-up `20°–35°` or gliding backwards-and-inverted on descent) with pereiopods tucked close to the thorax and antennae splayed!
  - **Pleopod Propulsion (`Pleopod_0..2`)**: Vigorous **posterior-to-anterior metachronal wave** at **`4.0–6.5 Hz`**, phase lag `Δφ = 0.22` cycle per pair, wide stroke (`-40°` power stroke / `+30°` feathered recovery), propelling the isopod at `0.25–0.45 m/s` (`0.6–1.0 BL/s`) in a brief arc `0.5–1.6 m` above the mud.
  - **Landing & Righting**: Stops pleopod burst, sinks inverted/tilted (`0.12 m/s`) with legs splayed to brace, contacts mud, and executes a smooth `1.2–1.8 s` roll back to upright (`0°`) before resuming crawl.

### Behavioral State Machine
1. `BENTHIC_CRAWL` (`14–30 s`): Terrain-conforming 7-tergite metachronal walk (`0.08–0.13 m/s`) meandering between clam beds and mud mounds.
2. `SCAVENGE_IDLE` (`10–25 s`): Stationary on seabed; antennae twitching slowly, anterior pereiopods (`Leg_0..1`) subtly probing mud, ventral `Pleopod_0..2` pumping gently for respiration (`1.5 Hz`).
3. `INVERTED_SWIM_BURST` (every `45–80 s` or when startled by nearby crab/ROV; `5–9 s`): Lifts off (`0.8 s`), rolls smoothly `0° -> 180°` upside down (`1.0 s`), pleopod-swims in a curved arc (`3–5 s`, `5.5 Hz`), descends and rights itself (`1.5 s`) back onto mud.

- **Anti-Artificiality Warning**: NEVER make a giant isopod glide stiffly like a toy car or swim right-side-up like a fish! Articulating all **7 rigid tergites over terrain bumps** plus performing **ventral-side-up (180° inverted) pleopod swimming bursts** makes it look astonishingly real.
- **HUD `behavior_note`**: 「7節の硬い背板を地形に沿って屈曲させながら14本の歩脚で波状に這い、泳ぐときは腹を上にして仰向けになり、腹肢（遊泳脚）を波打たせて力強く遊泳する。」

---

## 9. サクラエビ — Sakura Shrimp (`sakura_shrimp`, *Lucensosergia lucens*)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth & Size [Empirical]**: Suruga Bay's signature pelagic sergestid (`200–350 m` by day, ascending to `20–80 m` at night; `twilight` zone `x ∈ [-8, +1], y ∈ [11.0, 17.5]`). Real adult TL **`40–48 mm`** (scene hero scale `0.14 m` body so antennae/pleopods read cleanly in ROV shots).
- **Proportions & Anatomy [Empirical]**:
  - **Glassy Translucent Caridoid Body**: Slender carapace (`~30%` BL) with short serrated rostrum, long stalked black compound eyes, glowing internal rosy-amber hepatopancreas/ovary visible through glass-clear thorax, 6 articulated abdominal segments (`Abd_0..5`) + fan-like telson/uropods (`TailFan`).
  - **Extraordinarily Long Crimson Antennae (`Ant{L,R}_0..2`) [Empirical]**: Second antennae are **`1.6–2.4×` total body length**! Characteristically swept backward with a **sharp mid-length bend/kink** (at `Ant*_1`), forming a graceful trailing V-arc.
  - **5 Pairs of Pleopods (`Pleopod_0..4`)**: Delicate feathery abdominal swimming legs beneath `Abd_0..4`.
  - **Photophores [Empirical]**: Hundreds of tiny lens-bearing dermal photophores arrayed along ventral carapace, abdomen, and appendages; coelenterazine-dependent **`470–480 nm`** blue-cyan glow (`materials["biolum"]`, HDR `EMISSION = 1.6–3.4`).
  - **PBR**: Ultra-translucent glassy rosy-pink cuticle (`albedo ~ (0.95, 0.52, 0.58)`, `roughness = 0.10`, `clearcoat = 0.98`, `subsurf_scatter_strength = 0.85`, delicate red chromatophore speckles).

### Locomotion & Kinematics (`@locomotion-dev`)
- **Routine Mode: Metachronal Pleopod Hover & Cruise [Empirical — malacostracan pleopod kinematics]**:
  - **Posture**: Characteristic **nose-up oblique hover pitch (`+12°..+28°`)** with slightly arched abdomen (`Abd_0..5` gentle downward curve `4°` per segment).
  - **Pleopod Wave (`Pleopod_0..4`)**: Posterior-to-anterior metachronal wave (`Pleopod_4 → 3 → 2 → 1 → 0`):
    - **Beat Frequency**: `6.0–9.0 Hz` (hover/slow drift `0.04–0.10 m/s`), up to `11–14 Hz` (cruising/DVM ascent `0.14–0.22 m/s`).
    - **Phase Lag [Empirical]**: **`Δφ = 0.18–0.24` cycle** (`65°–86°`) between consecutive pairs → ~1 full wave across the 5 pairs!
    - **Stroke Arc**: Power stroke sweeps backward `-45°` (extended), recovery sweeps forward `+25°` (feathered/folded).
  - **Long Antennae Fluid Sweep (`Ant{L,R}_0..2`)**: Basal `Ant*_0` sweeps wide (`±35°`), mid-joint `Ant*_1` holds characteristic backward hydrodynamic bend, distal `Ant*_2` trails smoothly behind body velocity with spring-damped drag (`stiffness = 6.0, damping = 3.5`).
- **Escape Mode: Caridoid Tail-Flip Reflex [Empirical]**:
  - Triggered stochastically (`every 8–22 s` per individual or when predator/ROV approaches `< 1.8 m`).
  - **Ultra-Fast Backward Dart**:
    1. **Flexion (`45–90 ms`!)**: `Abd_0..5` snaps violently ventrally into a tight C-curl (total bend `110°–135°` across segments) with `TailFan` flared wide → shoots shrimp **BACKWARD (`+Z` local)** at instantaneous impulse **`1.6–2.6 m/s` (`12–20 BL/s`)**!
    2. **Startle Photophore Flash**: Simultaneous `120 ms` cyan-blue `biolum` flash (`energy -> 3.8`) along ventral photophores.
    3. **Extension & Re-Righting (`250–400 ms`)**: Abdomen snaps straight, velocity decays sharply under water drag, antennae whip forward then trail back, resuming smooth nose-up pleopod hover.
- **Swarming Dynamics (3D Vortex / Cloud Boids)**:
  - Swarm size: `60–110` shrimp forming a shimmering translucent rose-and-cyan cloud.
  - NND: `1.4–2.8 BL` (`0.20–0.40 m`). Lower alignment (`w=0.9`, polarization `0.45–0.70`) than lanternfish, with gentle toroidal/helical current drift (`0.06–0.12 m/s`) so individual stochastic tail-flips sparkle organically throughout the swarm!

- **Anti-Artificiality Warning**: NEVER animate sakura shrimp like miniature fish swimming horizontally with tail wags! Real *L. lucens* **hover nose-up** via rapid cascading abdominal pleopods with dramatically trailing crimson antennae, punctuated by instantaneous **backward C-curl tail-flip darts**.
- **HUD `behavior_note`**: 「頭を上向きに保ち、5対の腹肢を後ろから前へ波状に高速で漕いで中層を漂う。長い触角を水流になびかせ、驚くと腹部を一瞬で折り曲げて後方へ高速退避（テイルフリップ）する。」

---

## 10. 発光クシクラゲ — Bioluminescent Comb Jelly (`comb_jelly`, *Ctenophora* — *Bolinopsis* / *Beroe* type)

### Real-World Ecology & Visual Cues (`@creature-modeler`)
- **Depth & Size [Empirical]**: Midwater twilight down to upper cold-seep (`twilight`/`seep`, `y ∈ [4.0, 18.0]`). Real length `0.08–0.25 m` (scene `0.28 m`).
- **Proportions & Anatomy [Empirical]**:
  - **Biradially symmetric gelatinous bell/lobate body** (`BodyPulse` + delicate flapping `OralLobeL/R`), ~95% water—virtually invisible glass-jelly interior except for faint stomodeum/gastrovascular canals and the **8 meridional comb (ctene) rows** running longitudinally from aboral pole (statocyst) toward oral pole.
  - **PBR & Shader Requirements (`materials["ctene"]` + body glass shader)**:
    - Body mesh: Ultra-translucent refractive/Fresnel-rimmed jelly (`alpha` low `0.08–0.22` at center, Fresnel rim `0.45–0.70`, `clearcoat = 1.0`, `roughness = 0.05`, `cast_shadow = OFF`).
    - **8 Meridional Ctene Rows — TWO STRICTLY SEPARATE OPTICAL CHANNELS [Empirical]**:
      1. **Structural Diffraction Iridescence ("Neon Rainbow")**: Micro-packed cilia plates act as a diffraction grating. **Depends on incident light** (ambient twilight or ROV spotlight intensity & view angle!). As the metachronal wave passes each comb plate, its tilt angle changes, sweeping a shimmering rainbow spectrum (violet → blue → green → gold → crimson) along each row. **MUST fade to zero where unlit!**
      2. **True Bioluminescence (`biolum_pulse`)**: Calcium-activated photoprotein (coelenterazine) in photocytes lining the **meridional canals beneath the 8 comb rows**. Emits pure **blue-green (`485–495 nm`, `Color(0.08, 0.92, 0.85)`, HDR `EMISSION = 2.2–4.0`)** traveling wave pulses when mechanically stimulated or periodically pulsing in dark water!

### Locomotion & Kinematics (`@locomotion-dev`)
- **Mode [Empirical — Sleigh; Barlow & Sleigh]**: Largest animals using ciliary propulsion—**8 rows of fused macrocilia plates (`ctenes`)** beating in **antiplectic metachronal waves** (wave visually travels **aboral → oral** opposite to the effective power stroke, pushing the jelly smoothly oral-end-first!).
- **Metachronal Wave Parameters (`set_ctene_wave(inst, phase, biolum_pulse)`) [Empirical]**:
  - **Beat Frequency ($f$)**:
    - Slow drift / hover: **`5.0–7.5 Hz`**
    - Steady cruise: **`10.0–14.5 Hz`**
    - Mild evasion / turn burst: **`18.0–22.0 Hz`**
  - **Wave Propagation Speed ($c$)**: **`20–80 mm/s`** (`0.02–0.08 m/s`, scaling sub-linearly with `f`).
  - **Spatial Wavelength ($\lambda$)**: Shortens as beat frequency rises (**~25 ctenes/wave at 5 Hz → ~10–12 ctenes/wave at 14 Hz**, i.e., `1.8` visible wave bands per row at slow drift rising to `3.0–3.8` tighter bands during cruise!).
  - **Differential Row Steering [Empirical]**: Ctenophores steer omnidirectionally by speeding up/slowing down paired ctene rows (pass slight per-row speed/phase offset or gentle omnidirectional heading rotation `±8°–15°/s` with zero rigid "fish pitch" constraint—comb jellies gracefully drift vertically, obliquely, or slowly tumbling!).
- **Body Velocity & Secondary Lobe Motion**:
  - **Swimming Speed [Empirical]**: Ultra-serene **`0.015–0.045 m/s`** (`0.06–0.18 BL/s`), gently buoyed by deep ambient current.
  - **Soft Body / Oral Lobes (`BodyPulse`, `OralLobeL/R`)**: Unlike medusa jellyfish (which pump rhythmically!), ctenophores do **NOT** rhythmically contract their bell to swim! `BodyPulse` holds a near-constant gelatinous volume with only ultra-gentle elastic breathing (`±2%` at `0.2 Hz`), while `OralLobeL/R` flare wide during slow feeding drift (`+25°..+40°`) and gently curl/cup inward (`-20°`) during occasional feeding/startle retraction (`2.5–4.0 s`).

### Behavioral State Machine
1. `SERENE_DRIFT` (`18–35 s`): Omnidirectional slow glide (`0.02–0.035 m/s`), ctene wave `6–10 Hz`, oral lobes gently spread, structural rainbow diffraction shimmers crisply wherever ROV/twilight light strikes the 8 rows; `biolum_pulse = 0.0` (quiet dark transparency).
2. `OMNIDIRECTIONAL_TURN` (`6–12 s`): Smooth heading reorientation (`10°–18°/s`) at almost zero translational speed, ctene wave accelerates to `12–15 Hz` (wavelength tightens), gentle body roll drift.
3. `BIOLUM_DEFENSE_WAVE` (triggered every `25–45 s` or if ROV approaches `< 2.2 m`; `2.5–4.0 s`): Oral lobes curl protectively inward (`-25°`), ctene frequency spikes briefly to `18–20 Hz`, and a brilliant **blue-green (`490 nm`) bioluminescent flash wave** sweeps along all 8 meridional canals (`biolum_pulse: 0 -> 1 -> 0` traveling aboral→oral over `1.4 s`), then fades softly back to stealth drift.

- **Anti-Artificiality Warning**: Two fatal mistakes ruin comb jellies in CG: (1) animating them pulsing like a moon jellyfish (ctenophores glide smoothly via **cilia**, NOT bell pumping!), and (2) making the rainbow comb shimmer self-luminous neon in total darkness. Keep the **rainbow diffraction light-reactive** and reserve true **HDR emission exclusively for blue-green (`490 nm`) bioluminescent flashes**!
- **HUD `behavior_note`**: 「傘を拍動させず、体表の8列の櫛板（繊毛の束）が『メタクロナル波』を連続発生させて滑らかに移動する。虹色の輝きは光の回折による構造色で、刺激時にのみ本来の青緑色生物発光が走る。」

---

## Quick Engineering Integration Checklist

### For `@creature-modeler`
- **Oarfish**: Ensure `Crest_0..2` (3–6 scarlet rays) + continuous `Dorsal_0..23` ribbon + long `PelvicL/R` with leaf flaps; silver guanine flank (`metallic ~ 0.82`).
- **Frilled Shark**: Model **6 gill slits** with the 1st pair wrapping continuously under the throat + terminal wide snake-jaw + far-posterior dorsal/pelvic/anal fins.
- **Kinmedai**: Huge golden tapetum eyes (`~40%` head length); scarlet albedo that stays dark in ambient blue and ignites under ROV `SpotLight3D`.
- **Sakuradai**: Include `variant_seed` sexual dimorphism (male: sakura-pink + white flank petal blotch + long `DorsalFilament` + lunate `TailUpper/Lower`; female: orange-coral + black rear dorsal spot).
- **Anglerfish**: Stout illicium (`~35%` SL) arching right over upturned fanged jaw; `Esca` cyan HDR emission (`470 nm`) + subtle green distal biofluorescence.
- **Spider Crab**: High-ratio stilt legs (`Merus` longest `~42%`, `Propodus` `~26%`, inward-hooked `Dactylus`), pear-shaped spiny carapace, male long slender chelipeds.
- **Mendako**: Soft peach-apricot dome with high SSS (`0.78`), ear-like `EarL/R` fins behind bulbous eyes, full 8-arm umbrella web (`75–85%` arm length).
- **Giant Isopod**: 7 rigidly weighted overlapping convex `Tergite_0..6` plates + scalloped `Pleotelson` + 14 hooked pereiopods (anterior 3 forward-angled, posterior 4 thrust-angled) + ventral `Pleopod_0..2`.
- **Sakura Shrimp**: Glassy translucent pink body with visible warm internal hepatopancreas, `1.6–2.4×` BL crimson sweeping antennae with mid-kink (`Ant*_1`), ventral photophore dots (`475 nm`).
- **Comb Jelly**: Clear glass-Fresnel gelatinous body (`cast_shadow = OFF`) with 8 meridional ctene strips separating **light-driven rainbow diffraction** from **HDR blue-green (`490 nm`) `biolum_pulse`**.

### For `@locomotion-dev`
- Implement exact bone-driven kinematic parameters above mapped to `CreatureModelsV2` rigs:
  - `amiiform_ribbon_v2.gd`: Vertical/oblique rigid oarfish (`pitch 68°–88°`, bidirectional `Dorsal_0..23` waves `2.8–3.7` crests, passive pelvic oars) + full-body `1.3`-wave anguilliform frilled shark (`λ = 0.75 BL`, gill buccal-pumping).
  - `boids_school_v2.gd`: Distinct parameter presets per species—`kinmedai` (PBF `1.5–2×` CBF + `10°–32°` body tilt + burst-and-coast), `lanternfish` (tight NND `0.8–1.5 BL`, sharp burst-and-coast + depth-reactive ventral counter-illumination + turn startle ripple), `sakuradai` (reef-tethered labriform feathered pectoral hover with motionless spine + sudden caudal dart & brake).
  - `crab_ik_gait_v2.gd`: Forward/oblique posterior-to-anterior metachronal wave (`β = 0.72`, `0.25–0.50 Hz`, `Δφ = 0.25`, world-locked stance feet via `SurugaHeightQuery`, high merus arch, anterior-pull / posterior-push, foraging cheliped sweep).
  - `softbody_cephalopod_v2.gd`: 4-state Mendako (`PANCAKE_REST` terrain-squish → `MEDUSOID_TAKEOFF` 2.5 s bell pulses → `EAR_FIN_CRUISE` `1.2 Hz` phase-lagged ear sculling → `PARACHUTE_GLIDE` wide flared drag descent).
  - `arthropod_swimmer_v2.gd`: Giant isopod (7-tergite per-segment terrain pitch + 14-leg metachronal crawl + **180° inverted ventral-side-up pleopod swimming burst**) & Sakura shrimp (nose-up `+18°` 5-pair pleopod metachronal hover `Δφ=0.20` + velocity-lagged kinked antennae + stochastic `45–90 ms` backward caridoid tail-flip + cyan flash).
  - `gelatinous_drifter_v2.gd`: Comb jelly (smooth ciliary drift, zero bell pumping, `5–15 Hz` antiplectic ctene wave + occasional `490 nm` defense flash) & Anglerfish (85–90% motionless buoyant suspension, lazy asymmetric pectoral trim, irregular copepod-mimicking esca twitch-and-pause).
