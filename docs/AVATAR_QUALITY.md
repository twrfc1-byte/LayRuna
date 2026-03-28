# Tutor avatar quality (Ready Player Me / SceneKit)

## Café & lessons (bundled `.glb`)

The **Practice Café** and **SceneKit** tutors load **`sofia_tutor.glb`** (and siblings) from the app **bundle**, not the live Ready Player Me download URL. Texture resolution is **whatever was in the file when you exported** it from [Ready Player Me Studio](https://studio.readyplayer.me/).

To **increase texture detail** for bundled tutors:

1. Open each avatar in **RPM Studio** → export **GLB** with **highest texture quality** your pipeline allows (often 2K atlases).
2. Replace the files in **`LayRuna/`** (or your `Resources` folder) that back `LayRunaTutorAvatar.modelFileName`.
3. Clean build — SceneKit will show the new maps.

Runtime upgrades already in code (no re-export needed):

- **4× MSAA** (iOS SceneKit max) + jitter, **60 fps** render budget, **retina `contentScaleFactor`**
- **Physically based** materials on loaded meshes (SceneKit’s `SCNMaterial` doesn’t expose anisotropy uniformly on iOS)
- **Three-point lighting** (key / fill / rim) + soft ambient
- **Subtle depth of field** on the tutor camera (`fStop` / `focusDistance` in `LayRunaSceneKitAvatar.swift`)
- **Smooth idle** via `SCNAction` breathing (not a 30 Hz timer)
- **Lip sync** interpolated on a **display link** (up to 60 Hz)

Tune DOF: edit `fStop` (lower = stronger blur) and `focusDistance` on the `SCNCamera` in `makeUIView`.

## Downloaded avatars (`ReadyPlayerMeManager`)

`glbURL` uses **`textureAtlas=2048`** and **`lod=0`** for maximum packaged quality when you **download** avatars at runtime (not used for bundled café tutors unless you switch loading to that path).

## 2D PNG avatars (`ReadyPlayerMeAvatarView`)

Render `size` query is scaled with **`UIScreen.main.scale`** (capped at 1024 px) for sharper chips and lists.
