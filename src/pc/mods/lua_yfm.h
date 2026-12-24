#ifndef MEMORIES_PC_MODS_LUA_YFM_H
#define MEMORIES_PC_MODS_LUA_YFM_H
/* The `yfm` table a script mod sees (lua_yfm.c): the host functions of a C
 * mod, as Lua.
 *
 *   yfm.version                    the Lua API's version (1)
 *   yfm.api                        the game's C mod API (MEMORIES_MOD_API)
 *   yfm.id                         the mod's id
 *   yfm.log(fmt, ...)              a line in the log, as host->log
 *   yfm.log_enabled()              whether that line would show
 *   yfm.setting(key[, default])    host->setting
 *   yfm.set_setting(key, value)    host->set_setting
 *   yfm.save.read(name)            the mod's own file, as text, or nil
 *   yfm.save.write(name, text)     and writing it: true, or false
 *   yfm.input.pad([port])          host->pad: the buttons held, 0 or 1
 *   yfm.draw.size()                the overlay's width, height and scale
 *   yfm.draw.text(x, middle, text[, color[, scale]])
 *   yfm.draw.text_width(text[, scale])
 *   yfm.draw.fill(x, y, w, h[, color[, alpha]])
 *   yfm.random([low[, high]])      the mods' random sequence (mod_libc.c)
 *   yfm.random_seed(n)             and its seed, as srand
 *
 * The drawing functions do nothing outside the overlay callback, as the C
 * ones do. Files are the mod's own data folder only, by a contained name.
 * yfm.log takes printf's conversions %d %i %u %x %X %o %s %q %f %g %e %% with
 * their flags and widths, at most 512 bytes: no %n or %p, which a C mod's
 * log could be handed by mistake but a script must never make. */
#include "pc/third_party/lua/lua.h"
#include "lua_runtime.h"

/* Install the table as the global `yfm`, with `host` behind its functions
 * and the runtime `lua` (which the drawing functions check for the
 * overlay). */
/* A handler of yfm.on or yfm.after called with `event`: what it changed or answered is in `event` after. 0 when it failed:
 * the script has ended, and the event is as it was. */
int MemoriesLuaYfm_Event(MemoriesLua *lua, int handler, void *event);
void MemoriesLuaYfm_Install(lua_State *L, MemoriesLua *lua, const MemoriesLuaHost *host);

#endif
