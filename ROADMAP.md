# Croquis Me roadmap

## Next (finish v1)
- Build in Xcode 16.2, fix any compile errors in the SwiftUI/Vision code, run on an iPad simulator
  and a real iPad with Apple Pencil.
- Tune the drawing feel on a real Pencil (pressure curve, streamline, predicted-touch blending).
- Fix known rough edges: blank layer after undoing a delete across a view switch; live end taper;
  AI underlay alignment (crop the AI image to the pose map's box); the small corner at the
  walking pose's hip.

## Drawing studio
- **Wet mix**: sample the colour under each stamp and blend it in (smudge and paint mixing).
- **Photoshop `.abr` import**: sampled-tip brushes from ABR v6+ (`samp` block).
- **PSD export** with layers and blend modes (and PSD import of simple files).
- More Procreate settings: dual brush, colour dynamics, wet edges, glaze/wet-mix modes.
- Selection and transform (move, scale, and rotate a region of a layer). Fill, mirror, and smudge are in the studio.
- Brush studio with a live preview pad; brush folders.
- Larger canvases and tiling for print resolution.

## Figure
- More poses: three-quarter walk, hands on hips, sitting, dance/rave poses with raised arms.
- **Side view** (profile), synced with front and back.
- Hands and feet detail options; hair and face sketch guides.
- Custom poses by dragging joints, with front/back kept in sync.
- Plus-size, petite, tall and maternity presets to start from.
- **AR / LiDAR body scan** (ARKit body tracking + LiDAR depth) for real circumferences instead
  of estimates from a flat photo.

## Sewing links
- **Pattern export tied to Knit Pattern Studio**: send measurements and ease to Knit Pattern
  Studio; export a basic bodice/legging block from the same measurements.
- Fabric swatches from FabricStash as fills and brush textures.
- Rave-specific templates: bodysuit, harness, bikini top, flared pants, arm warmers, leg wraps,
  with stretch-fabric negative ease.
- Tech-pack page: flats, notes, materials list.

## AI rendering
- **Core ML on-device** Stable Diffusion (Apple's ml-stable-diffusion, SD 1.5/SDXL with
  ControlNet) so nothing leaves the iPad.
- More ComfyUI workflows (Flux, line-art ControlNet, IP-Adapter for "dress this croquis in my sketch").
- Render your drawn design, not only the croquis.
- Batch variations and a history of generations.

## App Store ideas
- Free: croquis from measurements, standing pose, PNG export, built-in brushes.
- One-time "Studio" unlock: Procreate brush import, layers beyond three, walking/extra poses,
  PDF/template export, AI backends. (Avoid subscriptions; on-device app.)
- iCloud sync of croquis and drawings (opt in), Mac Catalyst / "Designed for iPad" on Mac.
- Shareable brush packs (`.croquisbrush`) and pose packs.
- Age rating: the AI coverage option "unclothed" and uncensored backends need a 17+ rating, or a
  build flag that removes them for the App Store version.
- Localization (cm default outside the US).
