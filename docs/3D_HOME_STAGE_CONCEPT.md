# OneBridge Home Screen — 3D Visual & Motion Design Concept (Mobile + Desktop)

**Product**: OneBridge — Private, Local-First Cross-Device Continuity & AI Assistant  
**Surface**: Central Home Screen Voice Stage (`onebridge_mobile` & `onebridge_desktop`)  
**Palette**: Espresso / Caramel / Sand (`BeruTheme` & `desktop-app.css`)

---

## 1. 3D Home Screen Environment Concepts (3 Variations)

### Variation A — Warm Ceramic Acoustic Dish ("Travertine & Bronze Plinth") ★ Recommended
- **Concept**: A shallow, architectural tabletop acoustic dish positioned directly beneath the floating caramel-to-espresso voice orb, seen from an elevated **32° studio camera angle**. Concentric stepped bevels form a quiet, matte porcelain/travertine crater in Light mode and honed smoked-walnut ceramic in Dark mode.
- **Visual Character**: Inspired by Braun / Dieter Rams industrial design and Bang & Olufsen fabric-and-aluminum speakers. Looks like a tangible acoustic instrument resting on warm stone rather than a sci-fi hologram.
- **Center Clarity**: The recessed center floor beneath the orb stays completely smooth and unobstructed; visual detail lives only along the foreshortened outer rims and gentle contact shadow.

### Variation B — Atelier Brass Gimbal & Espresso Aperture ("Suspended Horizon Ring")
- **Concept**: Two ultra-thin, brushed champagne-bronze elliptical rings tilt gently in 3D space (`±12°` pitch, `±4°` roll) around a darker circular recessed well flush with the screen canvas.
- **Visual Character**: Jewelry-like architectural precision, minimal vertical footprint.
- **Limitation**: Without a sculpted floor plinth, the orb can still feel slightly ungrounded in Light mode, and intersecting ellipses risk competing visually with `BeruOrb`'s organic inner listening rings.

### Variation C — Sand Terrace Horizon ("Soft Sculpted Dunes")
- **Concept**: Layered translucent parallax dunes spanning edge-to-edge across the lower third of the home screen, catching warm top-left amber rim light.
- **Visual Character**: Serene, landscape-like, ultra-soft depth.
- **Limitation**: Translates poorly into Desktop's compact split-grid assistant card (`0.9fr` column width) and risks cluttering behind recent-activity cards and live transcript cards below the orb.

---

## 2. Recommended Final Direction & Reasoning

**Recommended Direction: Variation A — Warm Ceramic Acoustic Dish ("Travertine & Bronze Plinth")**

1. **Grounds the Floating Orb Without Clutter**: An elliptical studio contact shadow directly under `BeruOrb` gives genuine spatial levitation (`~10–14 dp` apparent height above the dish) while leaving a quiet circular clearing around the sphere.
2. **Unified Cross-Device Language**: Works identically at **Mobile hero scale** (`316 × 220 dp` CustomPainter stage) and **Desktop split-card scale** (`260 × 174 px` CSS/perspective 3D stage), making Phone and PC feel like two halves of one physical hardware family.
3. **Calm at Glance, Alive in Motion**: Matte ceramic terraces have near-zero high-frequency contrast when idle, waking up only through warm ambient bounce light and perspective acoustic ripples during active voice turns.
4. **Native 60 FPS Without Heavy Assets**: Renders deterministically in Flutter `CustomPainter` + CSS hardware-composited `perspective(760px) rotateX(64deg)` transforms (and cleanly supports Rive/Lottie drop-ins later if custom shader/mesh fidelity is desired).

---

## 3. Materials, Lighting, Depth & Atmosphere

### Material Palette
| Element | Light Mode ("Sunlit Travertine Desk") | Dark Mode ("Smoked Espresso Studio") | Finish / Specular |
|---|---|---|---|
| **Studio Backdrop Wash** | `#FBF8F2` paper -> soft `#B8733E` (9% alpha) top wash | `#181411` canvas -> soft `#B8733E` (14% alpha) zenith wash | Diffuse volumetric falloff |
| **Outer Plinth Terrace** | `#FFFDF9` (Alabaster Porcelain) with `#FFFFFF` (85% alpha) top-left edge highlight | `#27201B` (Roasted Walnut Ceramic) with `#F6EFE7` (8% alpha) top rim | Honed matte ceramic (`roughness ~0.72`) |
| **Inner Recessed Well** | `#F5EFE6` -> `#EAE0D2` soft radial recess | `#201A16` -> `#14100D` soft concave depth shadow | Satin stone (`roughness ~0.65`) |
| **Bevel / Rim Catchlight** | `#FFFFFF` (80% alpha) top-left -> `#B8733E` (22% alpha) lower-right bounce | `#B8733E` (32% alpha) top-left -> `#5A341C` (12% alpha) shadow edge | Brushed satin bronze (`1.0–1.25 px` hairline) |
| **Contact AO Shadow** | Warm taupe `#442C1C` (`0.16` -> `0.10` alpha breathing) | Deep umber `#080503` (`0.62` -> `0.42` alpha breathing) | Soft feathered Gaussian ellipse (`y-scale 0.34`) |

### Lighting Model (3-Point Soft Studio Setup)
1. **Key Light (Top-Left, 38° elevation)**: Casts a bright ivory/caramel crescent specular along the upper-left bevel of the dish and aligns directly with `BeruOrb`'s existing `-0.35, -0.5` specular highlight so the orb and stage clearly share one light source.
2. **Ambient Fill (Overhead Zenith)**: Soft caramel radial haze behind the orb (`radius ~0.48`), keeping transitions completely band-free.
3. **Ground Contact Occlusion**: Soft elliptical shadow centered on the recessed dish floor; shrinks slightly in radius and opacity as the orb levitates upward, anchoring 3D height perception.

---

## 4. State Behavior & Motion Choreography

| Assistant State | Orb Levitation & Shadow | Dish & Lighting Atmosphere | Perspective Acoustic Geometry |
|---|---|---|---|
| **`idle`** | Slow `6.0s` sine levitation (`±2.5 px`); contact shadow breathes inversely (`scale 0.96–1.04`) | Gentle warm caramel zenith wash (`10%` light / `14%` dark) | Single ultra-fine static champagne/bronze rim ring; calm inner well |
| **`listening`** | Subtle upward lift (`-3 px`) + micro response to audio amplitude | Key-light wash warms and blooms (`18%–24%` alpha); dish rim warms to Caramel `#B8733E` | Two foreshortened 3D perspective contour waves glide calmly outward along the horizontal dish surface (`2.2s` stagger) |
| **`transcribing` / `thinking`** | Slightly recessed settle (`+1 px`); steady focus | Ambient light tightens around center (`primary` highlight rim at `22%` alpha) | Inclined brushed-bronze orbital hairline precesses smoothly around the dish perimeter with a quiet specular catchlight |
| **`speaking`** | Buoyant `2.4s` rhythmic float (`±2.0 px`) | Warm amber-caramel glow softly modulates on the recessed ceramic wall | Soft triple-layered perspective acoustic ripples pulse outward from center AO to outer rim |
| **`confirming`** | Steady focal hover | Amber `#DE8F3A` / `#B8733E` rim highlight draws eye cleanly to confirmation card | Subtle steady outer bezel glow; ripples pause so confirmation UI stays readable |
| **`executing`** | Crisp settle back to home plane | Sage `#547060` (light) / `#78A36E` (dark) soft rim confirmation wash | Single quiet expanding completion contour fades out cleanly |
| **`error`** | Subtle horizontal settle; matches orb shake | Muted Terracotta `#9A4B3F` / `#DE725B` rim tint (never harsh red flash) | Ripples halt immediately; calm diagnostic tone |
| **`disabled`** | Rests flat on dish floor (`0 px` float) | Wash dimmed (`55%` opacity), desaturated matte surface | Animations halted; quiet resting outline |

**Accessibility (`Reduced Motion`)**: When `MediaQuery.disableAnimationsOf(context)` (Flutter) or `@media (prefers-reduced-motion: reduce)` (Desktop CSS) is active, continuous levitation, ring precession, and expanding waves pause gracefully while preserving all state colors, depth shading, and bevel lighting.

---

## 5. Light & Dark Mode Guidance

- **Dark Mode ("Smoked Espresso Studio")**:
  - Depth comes primarily from **warm rim light vs. deep umber occlusion**. Keep surface fills muted (`#201A16` / `#27201B`) so the brushed caramel rim bevel (`#B8733E @ 28–36%`) defines the 3D step without washing out `#F6EFE7` typography.
  - Never use cold `#000000` drop shadows or blue-grey grays; shift shadows toward `#080503` (roasted umber).
- **Light Mode ("Sunlit Travertine Desk")**:
  - Light mode surfaces fail if shadowed with muddy gray (`#888`). Instead, define the 3D steps using **bright top-edge specular highlights** (`#FFFFFF @ 85%`) paired with **warm limestone/taupe recess gradients** (`#FFFDF9` -> `#F2EAE0` -> `#E6DACB`).
  - Keep contact shadow warm cocoa (`#442C1C @ 16%`) so the white-to-sand dish feels sculpted out of sunlit travertine.

---

## 6. Clean Center Zone & Cross-Platform Implementation

- **Clean Central Clearance**: The orb (`152 dp` Mobile / `98 px` Desktop) occupies the geometric focal point above a quiet, low-detail `180 dp` / `140 px` recessed inner well. Text headers, status pills, live transcript cards, and command inputs sit cleanly above/below the stage footprint with zero overlapping lines.
- **Mobile Integration (`onebridge_mobile`)**:
  - `lib/widgets/acoustic_stage.dart` (`AcousticStage`) wraps `BeruOrb` inside `_buildHomeTab` in `lib/main.dart`.
  - Pure `CustomPainter` (`_AcousticStagePainter`) paints the 32° foreshortened stepped ceramic plinth, dynamic ambient-occlusion contact shadow, tilted gimbal rim catchlight, and horizontal perspective acoustic waves synchronized with `BeruOrbState` and `amplitude`.
- **Desktop Integration (`onebridge_desktop`)**:
  - `renderer/index.html` (`#voiceStageScene`) and `renderer/desktop-app.css` (`.ob-stage-scene`, `.ob-stage-plinth`, `.ob-stage-well`, `.ob-stage-ring`, `.ob-stage-wave`, `.ob-stage-contact-shadow`) wrap `#voiceOrbBtn` inside `.desktop-assistant` using hardware-accelerated CSS 3D `perspective(760px) rotateX(64deg)` planes with synchronized state classes and light/dark CSS custom tokens.
