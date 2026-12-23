---
name: hardware-design
description: KiCad project, library, schematic, part selection and PCB rules. Use before creating or editing a KiCad symbol, footprint, 3D model, schematic, board, netclass or design rule, choosing parts, or reviewing any of these, and before exporting, checking or fixing manufacturing files such as gerbers, drill files, BOMs, position files and schematic PDFs.
---

# Hardware design

## Working with the user

- The user usually has KiCad open. While the PCB editor is open, read the live board through the KiCad API with `kipy`, and select the items you are discussing so the user sees them.
- Before editing a `.kicad_pcb` or `.kicad_sch` file, check for its `~<name>.lck` file. If it exists, ask the user to close that editor.
- To view the board, export it with `kicad-cli pcb export svg --mode-single --fit-page-to-board` and convert it with `rsvg-convert -w <pixels>`. Use `kicad-cli pcb render` for a 3D view.
- Re-read every design file from disk before acting. The user moves parts, edits symbols and updates the PCB from the schematic between requests.
- Never move a locked footprint or a part the user has placed. Change only what the request names.
- After editing `.kicad_pro`, tell the user to close the project without saving and reopen it. KiCad keeps the old settings in memory.
- Do bulk library and schematic edits with a script over the S-expression file. Apply a rule to every matching item, not a sample.
- When the user says they will do a step, such as routing, set up only what they asked for, such as the netclass, and stop.
- Check the schematic and datasheets before any electrical change. Report review findings before fixing them.
- For a full review, run one sub-agent per subcircuit, then check each result yourself against the datasheet and reference design.
- Base mechanical dimensions on measured real parts. Don't round them.

## Project and libraries

- Every project opens standalone. Put every symbol, footprint and 3D model in the project repo and use no KiCad stock or external library, including power symbols.
- Use one symbol library, one footprint library and one model folder, referenced through `${KIPRJMOD}`:

  ```
  hardware/symbols.kicad_sym
  hardware/footprints.pretty/
  hardware/models/
  ```

- When a repo holds several boards, give each board its own folder, `hardware/<board>/`, with its project files and lib tables. Share one set of libraries in `hardware/` through `${KIPRJMOD}/../`. Prefix every export with the board name, and put each board's gerbers in `production/exported/<board>-gerber/`.

- To add a part, copy it from the KiCad standard library when one fits. Otherwise get the symbol, footprint and model from the vendor, DigiKey or Mouser. Ask the user to log in when a download needs an account.
- Give every footprint a 3D model that matches the real part. The models are used for renders. Reuse a model when it matches exactly.
- Don't add vendor licence files to the repo or mention model licences in commits.

## Symbols

- Name a symbol after the part number, such as `DRV2605LDGS`. Name generic parts by type, such as `R`, `C`, `L`, `D` and `LED`.
- Give every rectangular symbol with several pins 200 mil pins and a body line width of 0, so KiCad uses the default thickness.
- Make new symbols the same scale as the existing ones, such as an LED the same length as the diode. Keep graphics inside the body.
- Make every rail a power symbol named after its voltage, such as `1.8V` or `V_{SYS}`. Hide the ground symbol's value.
- Don't add `PWR_FLAG`. The user excludes those ERC errors by hand.
- Give every symbol exactly these fields, in this order, with each text at (0, 0) so KiCad places it. Remove every other field, keyword and footprint filter.

  | Field | Content |
  | --- | --- |
  | `Reference` | Designator prefix |
  | `Value` | Passives and crystals only, otherwise empty |
  | `Footprint` | Footprint from the project library |
  | `Datasheet` | Datasheet URL |
  | `Description` | Shortest name for the part, such as "16pin USB-C connector", "Bluetooth IC" or "Chip resistor". Never the datasheet's marketing line. |
  | `Ideal part number` | Exact orderable part number |
  | `Order link` | DigiKey or Mouser product page for that part number |

- Set field visibility by part type:

  | Part type | Visible fields |
  | --- | --- |
  | R, C, L | Reference, Value |
  | Crystals | Reference, Value, Ideal part number |
  | Other orderable parts | Reference, Ideal part number |
  | Board-only features, such as solder pads and programming pads | Reference |

- If a rule here conflicts with a symbol's needs, flag it instead of choosing.

## Footprints and models

- Name a footprint after its package for generic parts, such as `C-0402`, `SOT-23-6` or `SMD-QFN32-1EP`. Name it after the part number for a unique part.
- Name the model after the footprint, such as `models/C-0402.step`.
- Match each footprint to the datasheet's recommended land pattern for the exact part in the BOM.
- Give every footprint the same fields in the same order. Put them on `F.Fab`, hidden. Remove keywords and other text.
- Draw courtyards with a 0.1 mm line.
- Keep pads hand-solderable for parts the user will hand solder, such as diodes and wire pads.
- Make board features such as mouse bites, standoffs and joining holes footprints with `(attr board_only)`. Updating the PCB from the schematic keeps them.
- When the board is visible in the finished product, keep only silkscreen needed for maintenance, such as polarity marks on battery and motor pads and pin 1 on a connector. Leave out IC pin 1 marks.

## Schematic

- Draw one sheet, A3 if needed, with each subcircuit as a neat section.
- Place a part's connector, debug header, crystals, antenna and supply filters inline with its IC. Use net labels only where wires would be messy, such as USB D+ and D−.
- Don't draw section boxes or dotted lines. The user adds them.
- Give each net that needs a netclass a label, such as `RF_ANT` or `USB_D+`. Match netclass patterns on labels, never on auto-generated net names.

## Parts

- Use 0402 passives. Go larger only when the value or rating needs it.
- Use one manufacturer for each passive type where possible.
- When choosing or accepting a part, check that DigiKey has enough in stock for the build. If it doesn't, check Mouser. If neither does, tell the user the stock and lead time at each before using the part.
- When offering choices, open the candidate product pages in Chrome for the user. Visible parts should look good.
- Leave parts that will be tuned on the first boards with their value marked TBD and list them under To build in the project's `open-points.md`.
- Download the latest datasheet and vendor reference design for every part except generic R, C and L into `docs/datasheets/`, which is gitignored. In a project split across repositories, use the `docs/datasheets/` of its `-spec` repository. Use Chrome, because vendors and distributors block automated fetches. Check that folder before searching online.

## Board rules

- Default to 2 layers unless the design needs more.
- Set clearances to the fab's capability, not KiCad's defaults. PCBWay does 0.1 mm (4 mil) track and gap at no extra cost.
- Put RF and USB nets in their own netclasses. Set controlled gaps, such as RF to ground, as explicit rules in `<project>.kicad_dru` so the user can change them in one place.
- Calculate impedance with solder mask included, using a field solver or the fab's calculator. Closed-form formulas without the mask read several ohms high.

## Exports

- Never edit or patch a file that a tool exports, such as a gerber, drill file, BOM, position file or schematic PDF. Fix the design file or the recorded export settings, then export again. Hand-written files, such as a PCB spec, are exempt.
- A fix is done only when the user's next export reproduces it. If it depends on an option the repository doesn't record, such as a KiCad checkbox or a `kicad-cli` flag, leave the file alone, name the option and ask where to record it.
