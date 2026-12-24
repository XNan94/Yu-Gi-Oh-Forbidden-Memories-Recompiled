/* A script mod in the mod system (src/pc/mods/mods.c): the "script" key, its
 * callbacks where a C mod's run, an error that ends the script alone, and its
 * bytes in what identifies the mod, with nothing changed for the others. The
 * mods test's own fixtures and stubs are the base (mods_test.c). */
#define main original_mods_test
#include "mods_test.c"
#undef main
#include "pc/platform/menu.h"

static char drawn_text[128];
static void text_drawn(MenuCanvas *canvas, int x, int middle, const char *text, uint32_t rgb, int scale)
{
    (void)x; (void)middle; (void)rgb; (void)scale;
    if (canvas->width > 0 && canvas->height > 0) snprintf(drawn_text, sizeof(drawn_text), "%s", text);
}
static int text_measured(const char *text, int scale) { return (int)strlen(text) * 6 * scale; }

/* What gameplay-rules does (examples/mods), said in C: the script beside it must give the same. */
static int rules_percent, rules_fusion;
static void rules_damage(MemoriesModEvent *event)
{
    if (event->phase == MEMORIES_BEFORE) event->b = event->b * rules_percent / 100;
}
static void rules_fuse(MemoriesModEvent *event)
{
    if (event->phase != MEMORIES_BEFORE || !rules_fusion) return;
    if ((event->a == 1 && event->b == 2) || (event->a == 2 && event->b == 1)) event->result = 3, event->handled = 1;
}

static MemoriesModEvent sent(unsigned type, int a, int b, int c, int result)
{
    MemoriesModEvent event = {type, MEMORIES_BEFORE, a, b, c, result, 0};
    Mods_Dispatch(&event);
    return event;
}

static void script(const char *text)
{
    const int mod = find("events");
    Mods_SetEnabled(mod, 0);
    write_text("mods/events/main.lua", text);
    Mods_SetEnabled(mod, 1);
}

static void copy_text_file(const char *from, const char *to)
{
    static char text[16384];
    FILE *file = fopen(from, "rb");
    size_t size;
    assert(file);
    size = fread(text, 1, sizeof(text) - 1, file);
    fclose(file);
    text[size] = '\0';
    write_text(to, text);
}

/* yfm.on and yfm.after: what a script's handlers change of the game's events, and what they cannot. */
static void events(void)
{
    static const int percents[] = {0, 50, 100, 130, 300};
    const int mod = find("events"), rules = find("lua-rules");
    MemoriesModEvent event;
    char path[1024];
    int i, a, b, c_tokens[2];

    Mods_SetEnabled(find("scripted"), 0); /* it draws too */

    /* The example, against the C one's rules, over the same events. */
    for (i = 0; i < 5; i++) {
        for (int on = 0; on < 2; on++) {
            Mods_SetEnabled(rules, 0);
            rules_percent = percents[i], rules_fusion = on;
            c_tokens[0] = Mods_Subscribe(mod, MEMORIES_EVENT_DAMAGE, 0, rules_damage);
            c_tokens[1] = Mods_Subscribe(mod, MEMORIES_EVENT_FUSION, 0, rules_fuse);
            int want[3] = {Mods_DamageLife(1, 8000, 1234, 0), sent(MEMORIES_EVENT_FUSION, 2, 1, 0, 0).result,
                           sent(MEMORIES_EVENT_FUSION, 2, 5, 0, 0).handled};
            Mods_Unsubscribe(mod, c_tokens[0]);
            Mods_Unsubscribe(mod, c_tokens[1]);
            snprintf(path, sizeof(path), "mod.lua-rules.damage_percent");
            Settings_SetNamed(path, percents[i]);
            Settings_SetNamed("mod.lua-rules.fusion", on);
            Mods_SetEnabled(rules, 1);
            assert(Mods_Active(rules) && !Mods_Failed(rules));
            assert(Mods_DamageLife(1, 8000, 1234, 0) == want[0]);
            assert(sent(MEMORIES_EVENT_FUSION, 2, 1, 0, 0).result == want[1]);
            assert(sent(MEMORIES_EVENT_FUSION, 2, 5, 0, 0).handled == want[2]);
        }
    }
    Mods_SetEnabled(rules, 0);
    assert(Mods_DamageLife(0, 8000, 1000, 0) == 7000); /* turned off, its handlers are gone */

    /* The fields each event has, an answer, and what comes after. */
    script("seen = ''\n"
           "local function note(...) for _, v in ipairs({...}) do seen = seen .. tostring(v) .. ' ' end end\n"
           "yfm.on('damage', function(e) if e.kind == 'effect' then return e.life end note(e.side, e.amount, e.kind, e.life) end)\n"
           "yfm.after('damage', function(e) note('left', e.life) e.life = 1 return 5 end)\n"
           "yfm.on('equip', function(e) if e.equip == 7 then return true elseif e.monster == 9 then return false end end)\n"
           "yfm.on('fusion', function(e) if e.first == e.second then return false end end)\n"
           "yfm.on('reward', function(e) if e.card == 13 then return false end e.card = e.card + 1 end)\n"
           "yfm.on('monster', function(e) note(e.card, e.side, e.zone, e.what) if e.what == 'flip' then return false end end)\n"
           "function overlay() yfm.draw.text(10, 10, seen:sub(1, -2), 0xFFFFFF, 1) end\n");
    assert(!Mods_Failed(mod));
    assert(Mods_DamageLife(1, 8000, 500, 0) == 7500 && Mods_DamageLife(0, 8000, 500, 1) == 8000);
    event = sent(MEMORIES_EVENT_EQUIP, 7, 1, 0, 0);
    assert(event.handled && event.result == 1);
    event = sent(MEMORIES_EVENT_EQUIP, 8, 9, 0, 0);
    assert(event.handled && event.result == 0 && !sent(MEMORIES_EVENT_EQUIP, 8, 8, 0, 0).handled);
    event = sent(MEMORIES_EVENT_FUSION, 4, 4, 0, 0);
    assert(event.handled && event.result == 0);
    assert(sent(MEMORIES_EVENT_REWARD, 5, 0, 0, 0).a == 6 && sent(MEMORIES_EVENT_REWARD, 13, 0, 0, 0).handled);
    assert(!sent(MEMORIES_EVENT_MONSTER, 20, 21, MEMORIES_MONSTER_SUMMON, 0).handled);
    assert(sent(MEMORIES_EVENT_MONSTER, 20, 5, MEMORIES_MONSTER_FLIP, 0).handled);
    {
        static uint32_t pixels[64 * 64];
        MenuCanvas canvas = {pixels, 64, 64, 64, 1};
        int box[4] = {0};
        Mods_DrawOverlay(&canvas, 1, text_drawn, text_measured, &box[0], &box[1], &box[2], &box[3]);
        if (strcmp(drawn_text, "1 500 battle 8000 left 7500 left 8000 20 1 2 summon 20 0 1 flip")) fprintf(stderr, "seen: \"%s\"\n", drawn_text);
        assert(!strcmp(drawn_text, "1 500 battle 8000 left 7500 left 8000 20 1 2 summon 20 0 1 flip"));
    }

    /* What only an after has is not left over from the one before. */
    script("function f(e) if e.made then n = (n or 0) + 1 elseif n then return 9 end end yfm.on('fusion', f) yfm.after('fusion', f)");
    event = sent(MEMORIES_EVENT_FUSION, 1, 2, 0, 0);
    assert(!event.handled);
    event.phase = MEMORIES_AFTER, event.result = 5;
    Mods_Dispatch(&event);
    event = sent(MEMORIES_EVENT_FUSION, 1, 2, 0, 0);
    assert(event.handled && event.result == 9);

    /* Two handlers by priority, a script's after a C mod's that comes first; the first answer wins. */
    script("yfm.on('starchip', function(e) e.prize = e.prize * 2 end, -5)\n"
           "yfm.on('starchip', function(e) e.prize = e.prize + 3 end, 5)\n");
    assert(sent(MEMORIES_EVENT_STARCHIP, 4, 0, 0, 0).a == 14);

    /* One that fails, in any way, leaves the event as it was, and the script ends: its other handlers too. */
    {
        static const char *const bad[] = {
            "e.amount = 1 error('boom')", "e.amount = 1 while true do end", "e.amount = 'x'", "e.amount = -1", "return 'much'",
            "e.amount = 1 return -1", "e.amount = nil"};
        for (i = 0; i < 7; i++) {
            snprintf(path, sizeof(path), "yfm.on('damage', function(e) %s end)\nyfm.on('reward', function(e) e.card = 1 end)", bad[i]);
            script(path);
            assert(!Mods_Failed(mod));
            assert(Mods_DamageLife(1, 8000, 500, 0) == 7500 && Mods_Failed(mod) && strstr(Mods_Status(mod), "damage: "));
            assert(sent(MEMORIES_EVENT_REWARD, 5, 0, 0, 0).a == 5);
        }
    }
    script("yfm.on('input', print)");
    assert(Mods_Failed(mod) && strstr(Mods_Status(mod), "no event \"input\""));
    /* Started again and again, the places of its handlers are given back. */
    for (i = 0; i < 300; i++) {
        script("for i = 1, 5 do yfm.on('damage', function(e) e.amount = e.amount + 1 end) end");
        assert(!Mods_Failed(mod));
    }
    a = Mods_DamageLife(1, 8000, 500, 0);
    Mods_SetEnabled(mod, 0);
    b = Mods_DamageLife(1, 8000, 500, 0);
    assert(a == 7495 && b == 7500);
}

int main(void)
{
    char settings[1024], line[1024];
    static uint32_t pixels[320 * 240];
    MenuCanvas canvas = {pixels, 320, 320, 240, 1};
    int box[4] = {0};
    int index, other, late;
    unsigned hash;
    assert(scratch_dir(root, sizeof(root), "memories-mods"));
    make_dir("mods");
    snprintf(settings, sizeof(settings), "%s/settings.txt", root);
    assert(!setenv("MEMORIES_SETTINGS", settings, 1));
    assert(!setenv("MEMORIES_USER_DIR", root, 1));
    Settings_Load();
    Mods_SetTexturePack(NULL, NULL);
    Mods_SetAssets(NULL, NULL);
    /* A script mod: no library at all. It counts its frames, draws in the
     * overlay and logs; its reset is a call too. */
    make_dir("mods/scripted");
    write_text("mods/scripted/mod.json",
               "{ \"id\": \"scripted\", \"name\": \"Scripted\", \"enabled\": true, \"script\": \"main.lua\" }");
    write_text("mods/scripted/main.lua",
               "frames = 0\n"
               "function init() started = 'ok' end\n"
               "function frame() frames = frames + 1 end\n"
               "function overlay() yfm.draw.text(10, 10, started .. ' ' .. frames, 0xFFFFFF, 1) end\n"
               "function reset() frames = 0 end\n");
    /* A script with an error: it ends, and the reason is the mod's status. */
    make_dir("mods/script-broken");
    write_text("mods/script-broken/mod.json",
               "{ \"id\": \"script-broken\", \"name\": \"Broken\", \"enabled\": true, \"script\": \"main.lua\" }");
    write_text("mods/script-broken/main.lua", "error('boom')\n");
    /* One whose error comes later, in a frame. */
    make_dir("mods/script-late");
    write_text("mods/script-late/mod.json", "{ \"id\": \"script-late\", \"enabled\": true, \"script\": \"main.lua\" }");
    write_text("mods/script-late/main.lua", "function frame() local t = nil; return t.x end\n");
    /* And a mod without one. */
    make_dir("mods/plain");
    write_text("mods/plain/mod.json", "{ \"id\": \"plain\", \"enabled\": true }");
    make_dir("mods/events");
    write_text("mods/events/mod.json", "{ \"id\": \"events\", \"enabled\": true, \"script\": \"main.lua\" }");
    write_text("mods/events/main.lua", "");
    /* The example as it ships. */
    make_dir("mods/lua-rules");
    copy_text_file("examples/mods/lua-rules/mod.json", "mods/lua-rules/mod.json");
    copy_text_file("examples/mods/lua-rules/main.lua", "mods/lua-rules/main.lua");
    /* A script that leaves its mod: refused like a library that does. */
    make_dir("mods/script-outside");
    write_text("mods/script-outside/mod.json",
               "{ \"id\": \"script-outside\", \"script\": \"../main.lua\" }");
    Mods_Load();
    index = find("scripted");
    other = find("script-broken");
    assert(index >= 0 && Mods_Active(index));
    /* Code, with no object of a target's: its text is in its hash. */
    assert(Mods_HasCode(index) && !Mods_CodeHash(index) && Mods_ScriptHash(index) && !Mods_ScriptHash(find("plain")));
    Mods_ReplaySetLine(line, sizeof(line));
    assert(strstr(line, "/code/") && !strstr(line, Mods_CodeTarget()));
    hash = Mods_ReplayHash(index);
    /* Its overlay is drawn with no C mod's beside it; the others add nothing. */
    assert(Mods_OverlaySignature(1) && Mods_OverlaySignature(1) != Mods_OverlaySignature(2));
    /* The callbacks run where a C mod's do: frame once a frame, overlay in
     * the overlay pass, reset after a load. */
    Mods_DrawFrame();
    Mods_DrawFrame();
    Mods_DrawOverlay(&canvas, 1, text_drawn, text_measured, &box[0], &box[1], &box[2], &box[3]);
    assert(!strcmp(drawn_text, "ok 2") && box[2] > 0); /* the window is its to draw on */
    Mods_Reset();
    Mods_DrawOverlay(&canvas, 1, text_drawn, text_measured, &box[0], &box[1], &box[2], &box[3]);
    assert(!strcmp(drawn_text, "ok 0"));
    /* An error, as it starts or in a frame: said beside the mod, which stays
     * applied (its data would), and the script runs no more. */
    late = find("script-late");
    assert(Mods_Active(other) && Mods_Failed(other) && strstr(Mods_Status(other), "boom"));
    assert(Mods_Active(late) && Mods_Failed(late) && strstr(Mods_Status(late), "frame: "));
    assert(!Mods_Failed(index) && !Mods_Failed(find("plain")));
    /* A script outside the mod is a broken mod. */
    assert(find("script-outside") >= 0 && Mods_Failed(find("script-outside")));
    /* Off, its state is gone; on again, it starts anew, from the text it has now. */
    Mods_SetEnabled(index, 0);
    assert(!Mods_Active(index) && !Mods_OverlaySignature(1));
    write_text("mods/scripted/main.lua", "function overlay() yfm.draw.text(10, 10, 'anew', 0xFFFFFF, 1) end\n");
    Mods_SetEnabled(index, 1);
    assert(Mods_Active(index) && !Mods_Failed(index) && Mods_ReplayHash(index) != hash);
    Mods_DrawOverlay(&canvas, 1, text_drawn, text_measured, &box[0], &box[1], &box[2], &box[3]);
    assert(!strcmp(drawn_text, "anew"));
    events();
    Mods_Shutdown();
    printf("lua mods: ok\n");
    return 0;
}
