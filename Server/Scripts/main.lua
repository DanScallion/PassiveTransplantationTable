-- Dedicated-server entry point. The shared Lua scripts are installed alongside it.
local source = debug.getinfo(1, "S").source
local scripts = assert(source:match("^@(.*)[/\\\\][^/\\\\]+$"))
assert(loadfile(scripts .. "/trait_runtime.lua"))("dedicated-server")
