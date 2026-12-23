---
name: image-generate
description: Generates images of people, characters and scenes on this machine with Krea 2 Turbo, in one of 24 tested, named art styles such as vermilion-riso, lunar-ink, gothic-relic or neon-oil. Use when Raj asks to create an image or illustration, names one of these styles, asks which styles exist, wants to match a reference image, or wants to add or refine a style.
---

# Image generation

`render.sh` in this skill's directory runs Krea 2 Turbo from `~/models/krea2` through `sd-cli`. A render takes
about two minutes and slows the desktop.

Each style is two files in `styles/`: `<style>.txt`, the text that produces it, and `<style>.jpg`, a sample.

## Create an image

1. Pick the style Raj names. When he names none, pick the two or three that suit the request from the table
   below, give him the full paths of their samples, and ask him to choose.
2. Write the subject to a file in the scratchpad, by the subject rules below.
3. Render in the background, at the style's size:

   ```sh
   cd ~/.claude/skills/image-generate
   cat styles/<style>.txt <subject file> | ./render.sh ~/downloads/<name>.png 832 1248 42
   ```

   The arguments are the output, width, height and seed. Run one render at a time, because each needs about
   17 GB of the memory the GPU shares with the desktop. The script refuses to overwrite a file, and stops when
   less than 1.5 GB of memory is left.
4. Look at the image. Check the style against its sample, the number of people, and the hands and faces. Fix the
   subject text or change the seed when one is wrong.
5. Give Raj the full path, and say what differs from his request.

## Subject rules

- Write one or two plain sentences: who, with age and build, then what they are doing, the pose, and how much
  of them is in view. For example: "A broad-shouldered old fisherman with a grey beard hauls a thick wet rope
  over his shoulder, leaning hard into the pull, seen full length from the side."
- Leave out style, lighting and background. The style text sets them.
- State skin tone or ethnicity when it matters. Several styles lighten skin that the subject does not mention.
- In a style marked **limited colour**, name no colours in the subject. "Red-haired" puts a full-colour person
  into `acid-threshold`.
- In a style marked **wide scene**, leave out framing such as "close up". It pastes a large figure over the
  scene.

## Styles

Every style is tested on four subjects: a seated cellist, a fisherman hauling a rope, a close-up chess player
and a leaping dancer. `flash-noir` is tested on four close-up portraits instead, and `toner-zine` on both sets.
All use 832 × 1248 except `red-studio`, which uses 1248 × 832. Other sizes are untested, and a wide shape can
add a second copy of the person.

| Style | Look | Notes |
|---|---|---|
| `acid-threshold` | black and white threshold print on flat acid yellow-green | limited colour |
| `black-ink-noir` | black ink wash with hard side light, film noir | limited colour |
| `burgundy-room` | film photo of a burgundy concrete room with a glowing circle and dark water | wide scene |
| `candy-circuit` | glossy neon candy cartoon with glowing circuit lines | can turn skin pink |
| `cathedral-light` | near-black painterly photo lit by stained glass | faces can be dark |
| `circuit-poster` | ink poster on cream paper, magenta facets and loose wires | |
| `crimson-silhouette` | black silhouettes and birds against a painted red sky | limited colour, wide scene. Can add a second figure |
| `faded-halftone` | 1960s magazine photo with visible print dots and creases | |
| `glitch-pixel` | black and white pixel art on a broken monitor, with a city skyline | limited colour |
| `flash-noir` | clean, glossy black and white flash portrait | for close-ups. Brightens all skin, and calms strong expressions such as a shout. Say what the person wears, or shoulders come out bare |
| `gothic-relic` | worn antique poster in black, red and teal with dried flowers | |
| `letter-window` | photo on blue, seen through giant cut-out letters on crimson | the text reads NOC / TURN. Replace both words in a copy of the style text. Other words are untested |
| `lilac-oil` | soft oil portrait on lilac with coral pink hair | always turns hair pink |
| `lunar-ink` | stark black, white and grey manga ink on the moon, with a blue planet | limited colour |
| `neon-oil` | oil painting of a cyborg in a neon bar | always adds mechanical limbs. Signs are gibberish |
| `omen-gouache` | flat red, black and white gouache, with a moth covering the eyes | always hides the eyes |
| `porcelain-baroque` | baroque oil of a gilded porcelain statue between sky and fire | the face can stay natural skin |
| `pulp-gloss` | sunlit 1950s pulp cover painting on a beige wall | adds freckles |
| `red-studio` | 35mm film still, black clothing on a red wall | 1248 × 832. Can crop feet and hands |
| `sodium-spray` | black spray stencil on glowing orange, with a lilac edge | limited colour |
| `split-crimson` | inked acrylic portrait on a half red, half black background | pale skin can turn paper white |
| `toner-zine` | harsh black and white photocopied zine print with heavy grain | limited colour. Strong for close-up portraits and expressions. Uses two LoRAs |
| `torn-paper` | studio photo cut by torn white strips on red | can turn the person black and white |
| `vermilion-riso` | orange, navy and cream risograph print with hatching | limited colour |

## Refine

Keep the seed and change one thing at a time. Each PNG stores its prompt, seed and settings:

```sh
sd-cli -M metadata --image <image>.png
```

They include the home directory's path, so make a clean copy before Raj publishes an image:

```sh
ffmpeg -n -i <image>.png -map_metadata -1 <image>-clean.png
```

## Add a style from a reference image

1. Look at the image. Find its model, prompt and LoRAs where the site gives them:
   - Civitai: `https://civitai.com/api/v1/images?imageId=<id>&withMeta=true`
   - Leonardo: the image's page, in Claude in Chrome.
2. Write the style text in your own words from what the image shows. This repository is public, so never copy
   the source's prompt into it.
   - Name the medium as a physical object, such as "a two-ink screenprint album cover".
   - Name every colour, and say what to avoid, such as "no gradients, not a photograph". A negative prompt has
     no effect at CFG 1.0.
   - Leave the person out of it. A style text that describes a face or a figure can add a second person. When it
     must, end it with "The only person in the picture:".
   - Say "skin is painted in its true, natural, realistic colour" when the palette would replace it.
3. When the reference used a LoRA with a Krea 2 version, give Raj its Civitai download link, because a download
   needs a login. Check the file's SHA-256 against `https://civitai.com/api/v1/model-versions/<version id>`, move
   it to `~/models/krea2`, and end the style text with `<lora:<file name without .safetensors>:<strength>>`, as
   `styles/toner-zine.txt` does.
4. Test it on the four subjects above. Change the text and test all four again until the style holds and each
   image shows only the person asked for. After two failed fixes, stop and tell Raj.
5. Save the text as `styles/<style>.txt`, with a short, distinct name. Save the best render as its sample:

   ```sh
   ffmpeg -n -i <render>.png -map_metadata -1 -q:v 3 styles/<style>.jpg
   ```

6. Add its row to the table, with any fault that remains.

## Known misses

- **Vampire fangs**: four prompts gave ordinary teeth, with and without the `toner-zine` LoRAs. The
  Civitai LoRA `Krea2_Vampire_Fangs` is made for this and is untested here.
- **Tiny person beside a giant animal**: the style text named the tiny person, so three versions drew the subject
  as a second, larger one. Leaving the person out of the style text is untested.

## Set up on another machine

`sd-cli` comes from the Nix package `stable-diffusion-cpp-vulkan`. The model files go in `~/models/krea2`. Download
only the ones that are missing, about 18 GB in total:

```sh
curl -fL --create-dirs --output-dir ~/models/krea2 --remote-name-all \
    https://huggingface.co/realrebelai/KREA-2_GGUFs/resolve/main/TURBO/Krea-2-Turbo-Q8_0.gguf \
    https://huggingface.co/Qwen/Qwen3-VL-4B-Instruct-GGUF/resolve/main/Qwen3VL-4B-Instruct-Q8_0.gguf \
    https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/vae/wan_2.1_vae.safetensors
```

Only `toner-zine` needs these two LoRAs. Civitai requires a login, so give Raj the links and move the files into
place when he has them:

- `Purple_Grainy_KR2_V2_D.safetensors`: https://civitai.com/api/download/models/3328996?fileId=3215019
- `Purple_Graphics_KR2.safetensors`: https://civitai.com/api/download/models/3113770?fileId=2993970

Check the files. Without the LoRAs, the last two lines fail:

```sh
cd ~/models/krea2
sha256sum -c <<'EOF'
b98b339068e1e26a9bd01f987d9dcae3f4a4913b8c0d571f5ddb068194e8e500  Krea-2-Turbo-Q8_0.gguf
054721f478bc5fa6beffb7f38eae575d45298f88cbb8d2f83ef675a727863eb1  Qwen3VL-4B-Instruct-Q8_0.gguf
2fc39d31359a4b0a64f55876d8ff7fa8d780956ae2cb13463b0223e15148976b  wan_2.1_vae.safetensors
416ad5340d3f766d67dc6b611da73440cad485d12061e4ac2f9aeda0119f11ed  Purple_Grainy_KR2_V2_D.safetensors
990d0df6418709ef73e352c22bc2398fb03c1d8af4a2bda38d41059518d878e9  Purple_Graphics_KR2.safetensors
EOF
```

## Licence

Krea 2's community licence allows commercial use only while the company and its affiliates together have under
$1 million in yearly revenue. Tell Raj this when an image is for commercial use.
