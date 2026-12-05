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
