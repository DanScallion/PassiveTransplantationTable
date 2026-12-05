Ever had a Pal that's been with you since the very beginning? Your absolute favourite, but unfortunately cursed with terrible passives?
Got another Pal of the same species with the perfect passives? Fret not!

Introducing the Passive Transplantation Table™! Simply strap both Pals in, surgically extract the desirable passives from the donor, and transplant them into your beloved companion!

Medical Disclaimer: Side effects may include mild confusion, personality changes, existential dread, and occasional identity crises. Rest assured, medical studies confirm that your favourite Pal will remain MOSTLY the same Pal.

— Dr. Dan Quackenstein, “Proud Owner of a Medical-Looking Certificate”


Passive Transplantation Table - 1.1.0


REQUIREMENTS
------------
UE4SS Experimental for Palworld and a compatible PalSchema build.

STEAM WORKSHOP
--------------
The Workshop package contains separate Lua and PalSchema install rules.
Enable the mod and its dependencies in Palworld's Mod Management menu.

NEXUS
-----
With UE4SS from Steam Workshop, open the ZIP and copy its Mods folder
into the Palworld game directory. Enable UE4SS and PalSchema in Palworld.

With manually installed UE4SS, open Mods\NativeMods\UE4SS\Mods inside the
ZIP. Copy TraitTransplantation into your active UE4SS Mods folder, usually
<Palworld>\Pal\Binaries\Win64\ue4ss\Mods. Then copy the ZIP's
PalSchema\mods\TraitTransplantation folder into PalSchema\mods in the same
UE4SS installation.

HOW TO USE
----------
Unlock the table through the Operating Table technology. Select the Pal you
want to keep and choose a donor of the same species. Confirm the operation
to swap both Pals' full passive lists. The default fee is 50,000 gold.

Edit Scripts\config.lua and restart Palworld to apply settings. Set LANGUAGE
to "auto" to follow the game language or choose "en" or "pl". Set FEE_GOLD
to 0 for a free operation.

# Translating Passive Transplantation

The mod shows its own texts in English or Polish, picked from the game's language. Other languages are welcome, but only from people who speak them, so please do not send machine translations.

## How to add a language

1. Copy `Lua/TraitTransplantation/Scripts/lang/en.lua` to a new file named after the game's language code, for example `de.lua`, `fr.lua`, `es.lua`, `pt-br.lua` or `zh-hans.lua`.
2. Translate only the texts in quotes on the right-hand side. Keep the names on the left (`operate`, `fee_line`, ...) exactly as they are.
3. Keep every `%d` (a number) and `%s` (a word or sentence) in your text, in the same order.
4. Send the file to the author. Any line you leave out shows in English, so a partial translation still works.

## Checking a translation

With Lua installed, run from the project folder:

```
lua tools/check_translation.lua Lua/TraitTransplantation/Scripts de
```

It lists missing lines and wrong placeholders.

## What does not need translating

The renamed Surgery Table texts are recognised in all 16 game languages from the game's own text files (`vanilla_texts.lua`), and passive skill and Pal names are drawn by the game itself.

To force a language regardless of the game setting, set `LANGUAGE = "pl"` (or another code) in `config.lua`; `"auto"` follows the game.
