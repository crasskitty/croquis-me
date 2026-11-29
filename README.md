# Croquis Me

An iPad app (SwiftUI, iPadOS 17+) that makes **your own fashion croquis**: take a full-length
photo, type your measurements, or do both, and get a front **and** back figure that match your
body. Then draw your designs on it with a real brush engine (Procreate brushes welcome) and export
them. Built for planning rave apparel and accessories, but works for any sewing project.

Everything runs on the iPad. There are no accounts and no servers.

> **Build status (v1):** this Mac has no Xcode (macOS 14.6 tops out at Xcode 16.2), so the iPad app
> has **not been compiled or run in a simulator yet**. The non-UI code (figure maths, photo
> estimate, brush engine, Procreate brush import, ZIP, layer document, AI request building) **was
> compiled and tested on this Mac** with the Command Line Tools: `Scripts/check-logic.sh` passes
> 66 of 66 checks, including compiling `Shaders.metal` and drawing real strokes on the Mac's GPU.
> The SwiftUI screens, Vision and camera code need Xcode to check. Expect a few small compile
> fixes the first time you build.

## Open and run

1. Install **Xcode 16.2** from <https://developer.apple.com/download/all/> (the App Store
   version needs a newer macOS than Sonoma 14.6). Open it once so it installs its parts.
2. Open `CroquisMe.xcodeproj`.
3. Pick the **CroquisMe** scheme and an **iPad** simulator (for example "iPad Pro 13-inch (M4)"),
   then press **Run** (Cmd-R). Press **Cmd-U** to run the tests.
4. To put it on your own iPad: Signing & Capabilities → choose your Team (a free Apple ID works
   for your own devices).

Without Xcode you can still check the core code:

```sh
./Scripts/check-logic.sh                 # 66 checks; compiles the Metal shaders on your GPU
CROQUIS_PREVIEW_DIR=~/Desktop ./Scripts/check-logic.sh   # also writes preview PNGs of the figures and brushes
```

(The script works around a broken Command Line Tools install, "redefinition of module
SwiftBridging", by hiding the duplicate module map with a file overlay. It changes no system files.)

## How it works

- **Photo** – pick or take a full-length photo (fitted clothes, arms a little away from the body).
  Apple's Vision finds 19 body joints and a person outline. From those it estimates where your
  bust, waist, high hip, hip and crotch sit and how wide they are.
- **Measurements** – height, bust, underbust, waist, high hip, full hip, shoulder width, inseam,
  plus optional neck, nape-to-waist, arm, upper arm, thigh and calf. Inches by default with a cm
  switch. Fractions like `34 1/2` work. **Typed measurements always win over the photo**; the
  photo fills the gaps; an average figure fills anything left. The Body screen shows where each
  number came from.
- **Croquis** – a vector figure drawn from your proportions:
  - **Fashion (9 heads)**: your widths and levels kept, legs lengthened the classic way.
  - **True to body**: your real proportions.
  - **Front and back always match** (same widths and levels; the back view drops the face and adds
    shoulder blades, seat and knee creases). Switch with the Front/Back toggle; export them side by side.
  - **Standing** or **hip-shift walking** pose.
  - Line weight, skin tone or outline only, and guide lines (centre front, bust/waist/hip levels,
    princess lines, apex points).
- **Studio** – a Metal drawing canvas with the croquis as a locked reference at the bottom.
- **Export** – PNG, PDF (front + back), side-by-side PNG/PDF, a figure-only template for printing,
  and the native `.croquisme` layered file. All through the share sheet.

## Drawing studio

- **Brush engine (Metal)**: stamp-based, using Apple Pencil pressure, tilt, azimuth and speed,
  with coalesced and predicted touches for low lag. Brush settings: tip shape and grain texture,
  spacing, size and opacity pressure curves, tilt and speed response, jitter, scatter, flow,
  streamline, start/end taper, rotation (fixed, follow stroke, pencil azimuth, random).
- **Built-in brushes**: Hard Round, Sketch Pencil, Technical Pen, Fineliner, Chisel Marker, Gouache, Soft
  Airbrush, Chalk, Knit Texture Stamp, Eraser. Open Brushes in the studio toolbar and tap one.
  The left sliders still set size and opacity.
- **Mirror**: the toolbar mirror menu turns on vertical, horizontal, or both. A dashed line shows
  the axis (a handle sits at its end). Drag the line or the handle to move it. Lock the line from
  that menu so a stroke on it draws instead of moving it. The handle becomes a lock, and the
  toolbar icon shows a lock. Unlock it in the same menu to drag the line again. Strokes, the eraser,
  fill, and smudge repeat across it on the active layer.
- **Fill**: the drop tool floods the connected area you tap with the current color. Opacity is the
  fill's strength. Undo puts the layer back.
- **Smudge**: the hand tool drags color already on the layer. Size is the finger, opacity is how
  hard it pulls. It follows the mirror when mirror is on.
- **Brush import** (Brushes → Import, or drag files onto the canvas):
  - Procreate `.brush` and `.brushset` – reads the shape, grain and the main settings (size,
    opacity, spacing, streamline, jitter, pressure/tilt dynamics, azimuth, taper). Procreate has
    far more settings than Croquis Me; the rest are ignored. Brushes look close, not identical.
  - PNG/JPG – white = paint, used as a brush tip.
  - `.croquisbrush` – Croquis Me's own JSON brush file (export any brush and share it).
  - Photoshop `.abr` – **not supported yet** (shows a clear message).
- **Layers**: add, delete, duplicate, reorder (drag), hide, lock, opacity, blend modes (normal,
  multiply, screen, overlay, darken, lighten, add), alpha lock, merge down, clear. Front and back
  each have their own layer stack. Starter layers: Color (multiply), Sketch, Line art.
- **Color**: HSB wheel plus sliders, hex entry, eyedropper, recent colors, palettes (Studio basics,
  Rave neons), Procreate `.swatches` import.
- **Gestures**: two-finger tap = undo, three-finger tap = redo, pinch/rotate/pan the canvas,
  "Fit" to reset. Finger drawing is off by default (Pencil draws, fingers move the canvas).
- Undo/redo per view (40 steps), autosave every couple of seconds.

## AI rendering (optional, off by default)

Croquis Me can turn your croquis into a rendered fashion illustration using **open-source image
models you choose**. It is **off** until you switch it on in Settings, and the app shows exactly
where your data will go before you generate. The vector croquis works fully without it. A
generated image can be used as the croquis underlay in the Studio.

What gets sent: a **pose map** (coloured stick figure) and the prompt. Your **photo is never
sent** unless you switch on "Include my photo" for that generation.

Backends (`CroquisImageGenerator` protocol in `CroquisMe/Generation`):

| Backend | Where it runs | Notes |
| --- | --- | --- |
| **ComfyUI** | Your own computer | Uses `Examples/comfyui_croquis_workflow_api.json` (SDXL + OpenPose ControlNet) or your own workflow with `{{POSITIVE}}`, `{{NEGATIVE}}`, `{{POSE_IMAGE}}`, `{{SEED}}`, `{{WIDTH}}`, `{{HEIGHT}}`, `{{STEPS}}`, `{{CFG}}` placeholders. Start ComfyUI with `--listen` so the iPad can reach it. |
| **Automatic1111 / Forge** | Your own computer | `/sdapi/v1/img2img` with the ControlNet extension (OpenPose). Start with `--api --listen`. |
| **Fal** | Fal's cloud | `fal-ai/sdxl-controlnet-union`, safety checker off. Paste your Fal key in Settings. |
| **Replicate** | Replicate's cloud | Any SDXL ControlNet model version you choose; safety checker off where the model allows it. |
| **Core ML (on device)** | — | Stub only; planned. |

API keys are stored in the iPad **Keychain**, never in the project or in backups in plain text.
Local servers use your network only (`NSAllowsLocalNetworking`); the first time, iPadOS asks for
local-network permission.

Settings → **Test connection** checks ComfyUI or A1111 before you generate. Prompts always describe
an adult; you can choose bodysuit, underwear or unclothed coverage for figure drawing.

## Privacy

- Photos, measurements and drawings stay on the iPad (SwiftData, Application Support).
- No accounts, analytics, ads or tracking. `PrivacyInfo.xcprivacy` declares only UserDefaults use.
- Nothing leaves the iPad unless you turn on AI rendering **and** press Generate; then only the
  pose map and prompt (and your photo only if you tick that box) go to the server you set up.

## What's stubbed in v1

- **Wet mix** (a brush picking up the colour under each stamp): the setting is stored, but not painted yet. The smudge tool is separate and does work.
- **Photoshop `.abr` brushes**: shows "not supported yet".
- **PSD export**: menu item shown as "coming later".
- **Core ML on-device AI**: stub with notes.
- Known rough edges: undoing a layer delete after switching between front and back brings the layer
  back blank; end taper is applied when you lift the pencil (the end of the line redraws); an AI
  image can sit slightly off the vector figure if the model changes the framing; the walking pose
  has a small corner at one hip.

## Project layout

```
CroquisMe/
  Logic/       measurements, units, proportions, photo estimate, croquis geometry
  Rendering/   drawing the croquis, pose maps, PNG export helpers
  Vision/      body pose + person outline from a photo
  Generation/  AI backends, prompt builder, Keychain
  Engine/      Metal brush engine, shaders, brushes, Procreate import, layers, colors, ZIP, undo
  Studio/      drawing screen, canvas view, brush/color/layer panels
  Views/       croquis list, body input, settings, AI sheet
  Support/     image tools, PDF/PNG export, share sheet
CroquisMeTests/  XCTest (same checks as the script, plus a Metal test)
Scripts/         check-logic.sh – compile and test the core code without Xcode
Examples/        ComfyUI workflow
```

See `ROADMAP.md` for what's next and `APP_STORE_LISTING.md` for a draft listing.
