/* The `yfm` table (lua_yfm.h): what a script mod reaches of the host, as the
 * C mod API entries of the same names. Every function checks its arguments
 * (luaL_check*) and every host entry for NULL: a script's mistake is a Lua
 * error it can catch, never a crash. */
#include "lua_yfm.h"
#include "lua_runtime.h"
#include "pc/third_party/lua/lauxlib.h"
#include "pc/third_party/lua/lualib.h"
#include "mod_types.h"
#include "pc/platform/paths.h"
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define YFM_VERSION 2 /* 2: yfm.on, yfm.after */

/* The host and the runtime, as upvalues of every function (lua_yfm.h). */
static MemoriesLuaHost *host_of(lua_State *L) { return (MemoriesLuaHost *)lua_touserdata(L, lua_upvalueindex(1)); }
static MemoriesLua *lua_of(lua_State *L) { return (MemoriesLua *)lua_touserdata(L, lua_upvalueindex(2)); }

/* --- logging --------------------------------------------------------- */

/* The key of string.format in the registry: a script may change its own. */
#define FORMAT_KEY "yfm.format"

/* yfm.log(format, ...): one line, as string.format makes it. */
static int log_line(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    luaL_checkstring(L, 1);
    lua_getfield(L, LUA_REGISTRYINDEX, FORMAT_KEY);
    lua_insert(L, 1);
    lua_call(L, lua_gettop(L) - 1, 1);
    if (host->log) host->log(host->context, lua_tostring(L, -1));
    return 0;
}

static int yfm_log_enabled(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    lua_pushboolean(L, host && host->log_enabled && host->log_enabled(host->context));
    return 1;
}

/* --- settings -------------------------------------------------------- */

static int yfm_setting(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    const char *key = luaL_checkstring(L, 1);
    int fallback = (int)luaL_optinteger(L, 2, 0);
    lua_pushinteger(L, host && host->setting ? host->setting(host->context, key, fallback) : fallback);
    return 1;
}

static int yfm_set_setting(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    const char *key = luaL_checkstring(L, 1);
    int value = (int)luaL_checkinteger(L, 2);
    if (host && host->set_setting) host->set_setting(host->context, key, value);
    return 0;
}

/* --- the mod's own files (yfm.save) ----------------------------------- */

/* The text of the open file (a light userdata), as a string. */
static int read_text(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    void *file = lua_touserdata(L, 1);
    luaL_Buffer text;
    size_t got;
    luaL_buffinit(L, &text);
    do {
        char *room = luaL_prepbuffer(&text);
        got = host->read_data(host->context, file, room, LUAL_BUFFERSIZE);
        luaL_addsize(&text, got);
    } while (got);
    luaL_pushresult(&text);
    return 1;
}

/* A file's whole text, or nil (no file, or none that can be read). Read in a
 * protected call: one too big for the script's memory is closed all the same. */
static int save_read(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    const char *name = luaL_checkstring(L, 1);
    void *file;
    int status;
    if (!host->open_data || !host->read_data) return luaL_error(L, "yfm.save is not available");
    lua_pushvalue(L, lua_upvalueindex(1));
    lua_pushvalue(L, lua_upvalueindex(2));
    lua_pushcclosure(L, read_text, 2);
    if (!Paths_Contained(name) || !(file = host->open_data(host->context, name, "rb"))) return 0;
    lua_pushlightuserdata(L, file);
    status = lua_pcall(L, 1, 1, 0);
    if (host->close_data) host->close_data(host->context, file);
    return status == LUA_OK ? 1 : lua_error(L);
}

static int save_write(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    const char *name = luaL_checkstring(L, 1);
    size_t length;
    const char *data = luaL_checklstring(L, 2, &length);
    void *file;
    int ok = 1;
    if (!host || !host->open_data || !host->write_data) return luaL_error(L, "yfm.save is not available");
    if (!Paths_Contained(name) || !(file = host->open_data(host->context, name, "wb"))) {
        lua_pushboolean(L, 0);
        return 1;
    }
    if (length && host->write_data(host->context, file, data, length) != length) ok = 0;
    if (host->close_data && host->close_data(host->context, file)) ok = 0;
    lua_pushboolean(L, ok);
    return 1;
}

/* --- input ----------------------------------------------------------- */

/* Pad 0 or 1 (another port is held to them, as the C host's pad(port) reads
 * only those two): the buttons held, a bit mask. */
static int yfm_pad(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    int port = (int)luaL_optinteger(L, 1, 0);
    if (port != 0 && port != 1) port = 0;
    lua_pushinteger(L, host && host->pad ? host->pad(host->context, port) : 0);
    return 1;
}

/* --- drawing (the overlay callback only) ------------------------------ */

/* Whether drawing does anything now: inside the overlay callback, as a C
 * mod's host->draw_text is only in its overlay callback. Outside it the calls
 * return what the C ones do (nothing, or 0), they do not raise. */
static int drawing(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    return host && MemoriesLua_InOverlay(lua_of(L));
}

static int yfm_size(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    int width = 0, height = 0, scale = 1;
    if (drawing(L) && host->overlay_size) host->overlay_size(host->context, &width, &height, &scale);
    lua_pushinteger(L, width);
    lua_pushinteger(L, height);
    lua_pushinteger(L, scale);
    return 3;
}

static int yfm_text(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    int x = (int)luaL_checkinteger(L, 1), middle = (int)luaL_checkinteger(L, 2);
    const char *text = luaL_checkstring(L, 3);
    unsigned long color = (unsigned long)luaL_optinteger(L, 4, 0xFFFFFF);
    int scale = (int)luaL_optinteger(L, 5, 1);
    if (drawing(L) && host->draw_text) host->draw_text(host->context, x, middle, text, color & 0xFFFFFFu, scale);
    return 0;
}

static int yfm_text_width(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    const char *text = luaL_checkstring(L, 1);
    int scale = (int)luaL_optinteger(L, 2, 1);
    lua_pushinteger(L, drawing(L) && host->text_width ? host->text_width(host->context, text, scale) : 0);
    return 1;
}

static int yfm_fill(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    int x = (int)luaL_checkinteger(L, 1), y = (int)luaL_checkinteger(L, 2);
    int w = (int)luaL_checkinteger(L, 3), h = (int)luaL_checkinteger(L, 4);
    unsigned long color = (unsigned long)luaL_optinteger(L, 5, 0xFFFFFF);
    unsigned alpha = (unsigned)luaL_optinteger(L, 6, 255);
    if (drawing(L) && host->fill) host->fill(host->context, x, y, w, h, color & 0xFFFFFFu, alpha);
    return 0;
}

/* --- random ---------------------------------------------------------- */

/* The mods' random sequence (mod_libc.c), the generator C mods get, which a
 * save state carries: yfm.random() is 0..32767 as rand(); with `up`, 1..up;
 * with `low` and `up`, low..up (low for an empty interval). */
static int yfm_random(lua_State *L)
{
    MemoriesLuaHost *host = host_of(L);
    lua_Integer low = 1, up = 0;
    lua_Unsigned value, span;
    int arguments = lua_gettop(L);
    if (!host->rand) return luaL_error(L, "yfm.random is not available");
    if (arguments == 1) {
        up = luaL_checkinteger(L, 1);
    } else if (arguments) {
        low = luaL_checkinteger(L, 1);
        up = luaL_checkinteger(L, 2);
    }
    value = (lua_Unsigned)host->rand(host->context); /* after the checks: an error draws nothing */
    if (arguments) {
        span = up > low ? (lua_Unsigned)up - (lua_Unsigned)low + 1 : 1;
        value = (lua_Unsigned)low + (span ? value % span : value); /* 0: every integer there is */
    }
    lua_pushinteger(L, (lua_Integer)value);
    return 1;
}

/* Seeding it is the C srand, and it is what a replay cannot follow: it is
 * refused, with the reason, rather than silently done. */
static int yfm_random_seed(lua_State *L)
{
    (void)luaL_checkinteger(L, 1);
    return luaL_error(L, "yfm.random_seed is not allowed: a fixed seed makes this script's draws differ from a replay's");
}

/* --- events ------------------------------------------------------------ */

/* The gameplay events a script may take part in (notes/modding.md), with the names of their numbers a, b and c, the one
 * it may edit first where there is one, and what an answer is. INPUT is no script's: it can come from an interrupt,
 * where nothing may be allocated. */
enum { ANSWER_LIFE, ANSWER_CARD, ANSWER_YES_NO, ANSWER_CANCEL };
static const struct {
    const char *name;
    unsigned event;
    const char *fields[3]; /* a, b, c */
    int edited;            /* which a script may change, -1 none */
    int answer;
    const char *result;    /* what yfm.after finds it under */
} events[] = {
    {"damage", MEMORIES_EVENT_DAMAGE, {"side", "amount", NULL}, 1, ANSWER_LIFE, "life"},
    {"fusion", MEMORIES_EVENT_FUSION, {"first", "second", NULL}, -1, ANSWER_CARD, "made"},
    {"equip", MEMORIES_EVENT_EQUIP, {"equip", "monster", NULL}, -1, ANSWER_YES_NO, "fits"},
    {"reward", MEMORIES_EVENT_REWARD, {"card", NULL, NULL}, 0, ANSWER_CANCEL, NULL},
    {"starchip", MEMORIES_EVENT_STARCHIP, {"prize", NULL, NULL}, 0, ANSWER_CANCEL, "given"},
    {"monster", MEMORIES_EVENT_MONSTER, {"card", NULL, NULL}, -1, ANSWER_CANCEL, NULL},
};
#define EVENTS ((int)(sizeof(events) / sizeof(events[0])))
#define EVENT_KEY "yfm.events" /* the registry's: a table for each, used again at every call */
static const char *const monster_words[] = {"summon", "flip", "draw", "combat", "destroyed", "destroy_opponent"};

static int subscribe(lua_State *L, int phase)
{
    const MemoriesLuaHost *host = host_of(L);
    const char *name = luaL_checkstring(L, 1);
    const lua_Integer priority = luaL_optinteger(L, 3, 0);
    int which;
    luaL_checktype(L, 2, LUA_TFUNCTION);
    luaL_argcheck(L, priority >= -1000000 && priority <= 1000000, 3, "a priority is -1000000 to 1000000");
    for (which = 0; which < EVENTS && strcmp(events[which].name, name); which++) {}
    if (which == EVENTS) return luaL_error(L, "there is no event \"%s\" for scripts", name);
    lua_pushvalue(L, 2);
    if (!host || !host->subscribe ||
        !host->subscribe(host->context, events[which].event, phase, (int)priority, luaL_ref(L, LUA_REGISTRYINDEX)))
        return luaL_error(L, "too many handlers of events");
    return 0;
}
static int yfm_on(lua_State *L) { return subscribe(L, MEMORIES_BEFORE); }
static int yfm_after(lua_State *L) { return subscribe(L, MEMORIES_AFTER); }

static void number_field(lua_State *L, const char *name, int value)
{
    if (!name) return;
    lua_pushinteger(L, value);
    lua_setfield(L, -2, name);
}

/* The event's table, on the stack, with its fields as they are now. */
static void push_event(lua_State *L, int which, const MemoriesModEvent *event)
{
    lua_getfield(L, LUA_REGISTRYINDEX, EVENT_KEY);
    if (lua_rawgeti(L, -1, which + 1) != LUA_TTABLE) {
        lua_pop(L, 1);
        lua_createtable(L, 0, 6);
        lua_pushvalue(L, -1);
        lua_rawseti(L, -3, which + 1);
    }
    lua_remove(L, -2);
    if (events[which].result) { /* the last call's: before, there is none yet */
        lua_pushnil(L);
        lua_setfield(L, -2, events[which].result);
    }
    number_field(L, events[which].fields[0], event->a);
    number_field(L, events[which].fields[1], event->b);
    if (event->type == MEMORIES_EVENT_DAMAGE) {
        lua_pushstring(L, event->c ? "effect" : "battle");
        lua_setfield(L, -2, "kind");
        number_field(L, "life", event->result); /* before: what there is; after: what is left */
    } else if (event->type == MEMORIES_EVENT_MONSTER) {
        const int zone = event->b % 15 - 4; /* 1 to 5 in the monster zones */
        number_field(L, "side", event->b / 15);
        if (zone >= 1 && zone <= 5) lua_pushinteger(L, zone);
        else lua_pushnil(L);
        lua_setfield(L, -2, "zone");
        lua_pushstring(L, event->c >= 0 && event->c < (int)(sizeof(monster_words) / sizeof(*monster_words)) ?
                              monster_words[event->c] : "other");
        lua_setfield(L, -2, "what");
    } else if (event->phase == MEMORIES_AFTER && events[which].answer == ANSWER_YES_NO) {
        lua_pushboolean(L, event->result != 0);
        lua_setfield(L, -2, events[which].result);
    } else if (event->phase == MEMORIES_AFTER) {
        number_field(L, events[which].result, event->result);
    }
}

typedef struct {
    int handler;
    MemoriesModEvent *event;
} EventCall;

static int answered(lua_State *L, int answer, int *result)
{
    const int no = lua_isboolean(L, -1) && !lua_toboolean(L, -1);
    switch (answer) {
    case ANSWER_YES_NO:
        if (!lua_isboolean(L, -1)) return luaL_error(L, "an \"equip\" handler returns true, false or nothing");
        *result = lua_toboolean(L, -1);
        return 1;
    case ANSWER_CANCEL:
        if (!no) return luaL_error(L, "this handler returns false, to leave it out, or nothing");
        return 1;
    case ANSWER_CARD:
        if (no) {
            *result = 0;
            return 1;
        }
        break;
    default:
        break;
    }
    if (!lua_isinteger(L, -1) || lua_tointeger(L, -1) < 0 || lua_tointeger(L, -1) > 65535)
        return luaL_error(L, answer == ANSWER_CARD ? "a \"fusion\" handler returns a card's number, false or nothing" :
                                                     "a \"damage\" handler returns the life points left, or nothing");
    *result = (int)lua_tointeger(L, -1);
    return 1;
}

/* function(call): the event is written last of all, so a handler that fails leaves it as it was. */
static int call_handler(lua_State *L)
{
    const EventCall *call = lua_touserdata(L, 1);
    MemoriesModEvent event = *call->event;
    int which, edited, handled = 0;
    for (which = 0; which < EVENTS && events[which].event != event.type; which++) {}
    if (which == EVENTS) return 0;
    push_event(L, which, &event);
    lua_rawgeti(L, LUA_REGISTRYINDEX, call->handler);
    lua_pushvalue(L, 2);
    lua_call(L, 1, 1);
    if (event.phase != MEMORIES_BEFORE) return 0;
    if (!lua_isnil(L, -1)) handled = answered(L, events[which].answer, &event.result);
    edited = events[which].edited;
    if (edited >= 0) {
        lua_getfield(L, 2, events[which].fields[edited]);
        if (!lua_isinteger(L, -1) || lua_tointeger(L, -1) < 0 || lua_tointeger(L, -1) > 0x7FFFFFFF)
            return luaL_error(L, "\"%s\" is a whole number, 0 or more", events[which].fields[edited]);
        *(edited ? &event.b : &event.a) = (int)lua_tointeger(L, -1);
    }
    if (handled) event.handled = 1;
    *call->event = event;
    return 0;
}

int MemoriesLuaYfm_Event(MemoriesLua *lua, int handler, void *event)
{
    EventCall call = {handler, event};
    int which;
    for (which = 0; which < EVENTS && events[which].event != call.event->type; which++) {}
    return MemoriesLua_Run(lua, call_handler, &call, which < EVENTS ? events[which].name : "event", MEMORIES_LUA_CALLBACK_BUDGET);
}

/* --- the table ------------------------------------------------------- */

static const luaL_Reg yfm_functions[] = {
    {"after", yfm_after},
    {"log_enabled", yfm_log_enabled},
    {"log", log_line},
    {"on", yfm_on},
    {"random", yfm_random},
    {"random_seed", yfm_random_seed},
    {"set_setting", yfm_set_setting},
    {"setting", yfm_setting},
    {NULL, NULL}
};

static const luaL_Reg save_functions[] = {
    {"read", save_read},
    {"write", save_write},
    {NULL, NULL}
};

static const luaL_Reg input_functions[] = {
    {"pad", yfm_pad},
    {NULL, NULL}
};

static const luaL_Reg draw_functions[] = {
    {"fill", yfm_fill},
    {"size", yfm_size},
    {"text_width", yfm_text_width},
    {"text", yfm_text},
    {NULL, NULL}
};

/* A table of `functions`, with the host and the runtime as every function's
 * upvalues, on the stack. The caller has pushed those two upvalues (they are
 * its pseudo-indices 1 and 2 while it builds the table; open_table calls
 * this directly, so they stay its own). */
static void functions_table(lua_State *L, const luaL_Reg *functions)
{
    lua_newtable(L);
    for (; functions->name; functions++) {
        lua_pushvalue(L, 1);
        lua_pushvalue(L, 2);
        lua_pushcclosure(L, functions->func, 2);
        lua_setfield(L, -2, functions->name);
    }
}

/* A subtable of yfm: open_table(L, "save", save_functions) leaves it in yfm.save.
 * The host and the runtime are the stack's first two values (Install). */
static void open_table(lua_State *L, const char *name, const luaL_Reg *functions)
{
    functions_table(L, functions);
    lua_setfield(L, -2, name);
}

void MemoriesLuaYfm_Install(lua_State *L, MemoriesLua *lua, const MemoriesLuaHost *host)
{
    /* The two values every function shares as upvalues: the host (a struct
     * the runtime holds) and the runtime itself. They stay at 1 and 2 below
     * the table being built. */
    lua_pushlightuserdata(L, (void *)(uintptr_t)host);
    lua_pushlightuserdata(L, lua);
    functions_table(L, yfm_functions);
    lua_pushinteger(L, YFM_VERSION);
    lua_setfield(L, -2, "version");
    lua_pushinteger(L, MEMORIES_MOD_API);
    lua_setfield(L, -2, "api");
    lua_pushstring(L, host && host->mod_id ? host->mod_id : "");
    lua_setfield(L, -2, "id");
    open_table(L, "save", save_functions);
    open_table(L, "input", input_functions);
    open_table(L, "draw", draw_functions);
    lua_setglobal(L, "yfm");
    lua_settop(L, 0);
    lua_newtable(L);
    lua_setfield(L, LUA_REGISTRYINDEX, EVENT_KEY);
    lua_getglobal(L, LUA_STRLIBNAME);
    lua_getfield(L, -1, "format");
    lua_setfield(L, LUA_REGISTRYINDEX, FORMAT_KEY);
    lua_pop(L, 1);
}
