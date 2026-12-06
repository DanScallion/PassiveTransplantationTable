Passive Transplantation Table - 1.1.2

This release builds on 1.1.1 with a clearer, more compact gamepad interface.

CHANGELOG
---------
1.1.2
- Keep the donor list readable with full Pal cards and a two-column trait layout.
- Compact the confirmation review while retaining Pal previews and passive tiles.
- Align current and resulting trait rows and separate them with a divider.
- Scroll the donor list to follow gamepad focus.

1.1.1
- Fix gamepad navigation in donor selection and confirmation menus.
- Wrap donor focus between the first and last entries and restore focus after Back.

1.1.0
- Add English and Polish text.
- Improve refund handling.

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
to swap both Pals' full passive trait lists. The default fee is 50,000 gold.

Edit Scripts\config.lua and restart Palworld to apply settings. Set LANGUAGE
to "auto" to follow the game language or choose "en" or "pl". Set FEE_GOLD
to 0 for a free operation.
