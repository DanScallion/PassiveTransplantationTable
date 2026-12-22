Passive Transplantation Table - 1.4.0

Works in single-player and on Windows dedicated servers. Dedicated-server
support is in beta.
CHANGELOG
---------
1.4.0
- Add dedicated-server multiplayer support with server-authoritative transplant requests.
- Apply server-controlled fees, construction costs, and side effects.

1.3.0
- Add Better Mod Manager and Dek Mod Config Menu integration.
- Add cross-species settings and free-cost debug mode.
- Add donor paging for large Pal collections.

1.1.2
- Keep donor rows readable with full Pal cards and a two-column trait layout.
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

UE4SS Experimental for Palworld and a compatible PalSchema build are required.
Better Mod Manager and Dek Mod Config Menu are optional.


INSTALL
-------

STEAM WORKSHOP

Subscribe to Passive Transplantation and its required items in Steam Workshop.
Steam downloads them automatically. In Palworld, open Options > Mod Management
to enable the mod and its dependencies, then restart when prompted.

NEXUS ZIP WITH UE4SS FROM STEAM WORKSHOP

  1. Subscribe to UE4SS Experimental for Palworld in Steam Workshop. Enable
     it in Options > Mod Management and restart when prompted. Make sure PalSchema is
     installed and enabled in the same UE4SS setup.
  2. Open the ZIP and look inside Mods\NativeMods\UE4SS\Mods.
  3. Copy the whole TraitTransplantation folder into:
       <Palworld>\Mods\NativeMods\UE4SS\Mods\

NEXUS ZIP WITH MANUALLY INSTALLED UE4SS

Open the ZIP and look inside Mods\NativeMods\UE4SS\Mods.
Copy the whole TraitTransplantation folder into your active UE4SS Mods folder,
usually:
  <Palworld>\Pal\Binaries\Win64\ue4ss\Mods\

For either Nexus setup, also copy PalSchema\mods\TraitTransplantation from
inside the ZIP's Mods\NativeMods\UE4SS\Mods folder into PalSchema\mods in the
same UE4SS Mods folder. That adds the table recipe and technology unlock.

You should end up with something like this:

  ...\Mods\TraitTransplantation\enabled.txt
  ...\Mods\TraitTransplantation\Scripts\main.lua
  ...\Mods\TraitTransplantation\Scripts\config.lua
  ...\Mods\PalSchema\mods\TraitTransplantation\buildings\trait_transplantation_table.json
  ...\Mods\PalSchema\mods\TraitTransplantation\raw\technology_unlock.json

Leave enabled.txt empty. That file switches the mod on. If you switch this mod
from Workshop to Nexus, unsubscribe from its Workshop copy first. Keep your
Workshop UE4SS subscription if you use it to run Nexus mods.


DEDICATED SERVER (WINDOWS)
--------------------------

Install the client mod and its dependencies on each player's PC using one of
the methods above. The dedicated server also needs UE4SS Experimental for
Palworld and PalSchema. Use the same Passive Transplantation version on both.

Install the files from DedicatedServer\Mods in the archive into your server's
active UE4SS Mods folder. For a manual UE4SS install, that is usually:
  <PalServer>\Pal\Binaries\Win64\ue4ss\Mods\

In the server's mods.txt, enable PalSchema before TraitTransplantation:
  PalSchema : 1
  TraitTransplantation : 1

Edit the server copy of TraitTransplantation\Scripts\config.lua, then start
or restart the dedicated server. Open the table as usual in game.

If building from the project files, copy Lua\TraitTransplantation to the
server's UE4SS Mods folder. Rename its Scripts\main.lua to
Scripts\trait_runtime.lua and copy Server\Scripts\main.lua into the same
folder as the new main.lua. Copy PalSchema\TraitTransplantation into
PalSchema\mods in the server's UE4SS Mods folder.

The server sets the gold fee, construction materials, cross-species rule,
and Debug Free Costs. Players see the server's costs in their build and
transplant menus. The optional mod menus control single-player settings.

The server handles the swap, charges the fee, and saves both Pals' passives.
Multiplayer requests use Palworld's chat connection. Chat visibility with
multiple connected players is still unverified.


HOW TO USE
----------

Unlock the table through the Operating Table technology. At the table, select
the Pal you want to keep. The donor list opens automatically. Use Change
Recipient to pick another Pal, or Previous and Next to browse large lists.
The operation swaps both Pals' full passive lists.


SETTINGS
--------

In Better Mod Manager, open Supported > Passive Transplantation Table. Changes
in that menu apply during the current session.

Dek Mod Config Menu is also optional. Its settings page is created in the
game's Pal\Content\Paks\LogicMods folder when Dek is installed. If Better
Mod Manager is active, use it to change settings. Otherwise, click Save in
Dek to apply changes within about a second. Without either menu, edit
TraitTransplantation\Scripts\config.lua and restart Palworld.

- ALLOW_CROSS_SPECIES defaults to false. Turn it on to allow different species.
- DEBUG_FREE_COSTS defaults to false. Turn it on to waive gold and materials.
- FEE_GOLD defaults to 50000. Set it to 0 for free surgery.
- The table defaults to 30 Refined Ingots, 20 High Quality Cloth, and 10
  Corrosive Solvent. Set a BUILD_*_COUNT to 0 to remove that ingredient.

Better Mod Manager's saved settings take precedence for the options it exposes.
