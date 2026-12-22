/* The static recomp's in-duel helper, adapted to native game records and
 * shared mod-aware rules. No fixed 722-card database or guest-pixel canvas. */
#include "fusion_helper.h"
#include "fusion.h"
#include "cards.h"
#include "fields.h"
#include "pc/tower/tower.h"
#include "rules.h"
#include "tables.h"
#include "pc/platform/settings.h"
#include "pc/platform/platform.h"
#include "pc/mods/events.h"
#include "pc/mods/hooks.h"
#include "pc/mods/mods.h"
#include "pc/rng.h"
#include "pc/text/overlay_text.h"
#include "game/duel_card.h"
#include "game/ai_script.h"
#include "game/duel_scene.h"
#include "game/display_object.h"
#include "game/duel_effect_states.h"
#define D_8009B360_AS_SIDE_ARRAY
#include <stdio.h>
#include <string.h>

extern unsigned char gMain_bActiveModeState, gMain_bModeRunnerStep, gDuel_bSceneSubStep;
/* The card types a terrain bonus can be for: retail's and a mod's (tables.c). */
#define FUSION_HELPER_TYPES 256
static struct { int x, y, w, h; } viewport;
static struct {
    int visible, picked, status;
    int other; /* a mod whose code may make it otherwise, and 1; 0 for none */
    FusionLine target, route, current; /* the hand's best; the way to it; the picks' own */
    int card_x[FUSION_HAND], card_y[FUSION_HAND];
    char name[256], current_name[256];
} view;

void FusionHelper_Viewport(int x, int y, int w, int h)
{ viewport.x = x; viewport.y = y; viewport.w = w; viewport.h = h; }

void FusionHelper_GetViewport(int *x, int *y, int *w, int *h)
{ *x = viewport.x; *y = viewport.y; *w = viewport.w; *h = viewport.h; }

/* A card of the hand shown, while a mod hooks Duel_CalcCardStats; else NULL. */
static DuelCardRecord *lent;

/* What the mod's code makes of a card's ATK and DEF, put into the card's own:
 * the duel asks by a record of its table, so the hand's card lends its own for
 * the question, with this card in it, and has it back as it was. */
static void ask_stats(FusionCard *of)
{
    DuelCardRecord kept;
    unsigned stats;
    if (!lent || !of->id || of->type >= 20) return;
    kept = *lent;
    lent->card_id = (s16)of->id;
    lent->attack = (STAT16)of->attack;
    lent->defense = (STAT16)of->defense;
    lent->stat_modifier = (s16)of->modifier;
    lent->defense_modifier = (s16)of->defense_modifier;
    lent->status.f.terrain_modifier = (s16)of->terrain;
    stats = (unsigned)Duel_CalcCardStats(lent);
    *lent = kept;
    of->attack += (int)(stats & 0xFFFF) - Fusion_Attack(*of);
    of->defense += (int)(stats >> 16) - Fusion_Defense(*of);
}

static FusionCard card(int id)
{
    FusionCard result = {0};
    unsigned stats;
    if (!Cards_Valid(id)) return result;
    stats = (unsigned)gDuel_adwCardStats[id - 1];
    result.id = id;
    result.type = Cards_Type(id);
    result.attack = (int)(stats & CARD_STAT_VALUE_MASK) * CARD_STAT_SCALE;
    result.defense = (int)(stats >> CARD_STAT_DEFENSE_SHIFT & CARD_STAT_VALUE_MASK) * CARD_STAT_SCALE;
    result.terrain = Duel_GetTerrainBoost(result.type);
    ask_stats(&result);
    return result;
}

/* Not the duel's own `gText_GlobalStringOffsets & 0xFFFF0000` bank arithmetic: clang can
 * fold that to 0 for the pinned symbol (it did in the Windows build, leaving
 * a blank name). Cards_NameUtf8 uses the bank's address. */
static void name(int id, char out[256])
{
    out[0] = 0;
    if (Cards_Valid(id) && Cards_NameUtf8(id, out, 256) && out[0]) return;
    if (Cards_Valid(id)) snprintf(out, 256, "Card %d", id);
}

/* What placement gives (duel_scene_card_placement.c): a mod's bonuses for
 * the equip and monster, kept where the 16-bit modifiers hold them. */
static void bonuses(int equipment, int monster, int modifier, int defense_modifier, int *attack, int *defense)
{
    int value, guard, had;
    int room = 2 * Tables_StatCapEither();
    Tables_EquipBoost(equipment, monster, &value, &guard);
    if (room > TABLES_LIMIT_BONUS_MAX) room = TABLES_LIMIT_BONUS_MAX;
    if (modifier + value > room) value = room - modifier;
    if (modifier + value < -room) value = -room - modifier;
    had = modifier + defense_modifier;
    if (had + guard > room) guard = room - had;
    if (had + guard < -room) guard = -room - had;
    if (defense_modifier + guard - value > TABLES_LIMIT_BONUS_MAX) guard = TABLES_LIMIT_BONUS_MAX - defense_modifier + value;
    if (defense_modifier + guard - value < -TABLES_LIMIT_BONUS_MAX) guard = -TABLES_LIMIT_BONUS_MAX - defense_modifier + value;
    *attack = value;
    *defense = guard;
}

/* An applied mod with code over the placement of a card, and 1; 0 for none:
 * the whole of that screen, and no question the helper can ask. It says whose
 * code may make the card otherwise. */
static int other_code(void)
{
    const void *function;
    int i, owner;
    for (i = 0; Hooks_At(i, &owner, &function); i++)
        if (function == (const void *)DuelScene_UpdateCardPlacement && Mods_Active(owner)) return owner + 1;
    return 0;
}

/* A mod's code answers what fuses or equips. */
static int answered(void)
{
    return Mods_HasSubscribers(MEMORIES_EVENT_FUSION) || Mods_HasSubscribers(MEMORIES_EVENT_EQUIP) ||
        Hooks_IsHooked((const void *)Duel_CheckFusion) || Hooks_IsHooked((const void *)Duel_CheckEquip);
}

/* What the duel itself asks when a card is placed (duel_scene.c), and the
 * CPU's search (ai_script.c) and AI Hard Mode's while they only look. */
static int ask_fusion(int a, int b) { return Duel_CheckFusion(a, b); }
static int ask_equip(int equipment, int monster) { return Duel_CheckEquip(equipment, monster); }

static void look(void)
{
    static const FusionRules tables = {card, CardRules_Fusion, CardRules_Equip, NULL, bonuses},
                             code = {card, ask_fusion, ask_equip, NULL, bonuses};
    const FusionRules *rules = answered() ? &code : &tables;
    FusionCard hand[FUSION_HAND] = {{0}};
    int prefix[FUSION_HAND] = {-1, -1, -1, -1, -1};
    int slot, picked = 0, count = 0, side = gDuel_bActiveSide;
    memset(&view, 0, sizeof(view));
    if (!Settings_Get(SET_FUSION_HELPER) || (gMain_bActiveModeState & 31) != 3 || gMain_bModeRunnerStep != 0x81 ||
        (gDuel_wSceneStateFlags & DUEL_SCENE_PHASE_MASK) != 4 ||
        (gDuel_bSceneSubStep & 15) != 1 || side > 1 || gDuel_bSide0ControllerSelector[side] >= 0 || gDuel_bEffectState ||
        gDuel_wCardEffectFlags || gDuel_bQuitDialogState) return;
    for (slot = 0; slot < FUSION_HAND; slot++) {
        const DuelHandSlot *pick = &gDuelHand_aSlots[slot];
        const DisplayObject *object = (const DisplayObject *)pick->object;
        const DuelCardRecord *record;
        int index;
        if (!object) continue;
        /* The object's actual record also works for side 2 and moved hands. */
        index = object->kind_index.card_record_index;
        if (index < 0 || index >= DUEL_CARD_RECORD_COUNT) return;
        record = &gDuel_aCardRecords[index];
        if (!Cards_Valid(record->card_id) || !(record->status.f.flags & DUEL_CARD_FLAG_OCCUPIED)) return;
        hand[slot] = (FusionCard){record->card_id, Cards_Type(record->card_id),
            record->attack, record->defense, record->stat_modifier, record->status.f.terrain_modifier,
            record->defense_modifier};
        view.card_x[slot] = (short)object->xy.h.x;
        view.card_y[slot] = (short)object->xy.h.y;
        count++;
        if (pick->order_marker) {
            int order = pick->selection_order;
            if (order < 1 || order > FUSION_HAND || prefix[order - 1] >= 0) return;
            prefix[order - 1] = slot;
            picked++;
        }
    }
    if (!count) return;
    for (slot = 0; slot < picked; slot++) if (prefix[slot] < 0) return;
    view.visible = 1;
    view.other = other_code();
    view.picked = picked;
    Fusion_SetCaps(Tables_StatCap(0), Tables_StatCap(1)); /* Draw's describe and ask_stats read them too */
    if (Hooks_IsHooked((const void *)Duel_CalcCardStats)) {
        for (slot = 0; !hand[slot].id; slot++) {}
        lent = &gDuel_aCardRecords[((const DisplayObject *)gDuelHand_aSlots[slot].object)->kind_index.card_record_index];
        for (slot = 0; slot < FUSION_HAND; slot++) ask_stats(&hand[slot]);
    }
    {
        /* The search is asked for at every frame shown (Signature, then
         * Draw), and with a mod's thousands of rules it costs milliseconds
         * on a phone: its answer is kept while what it reads is the same.
         * That is the hand and the picks, the caps, the field (a fused
         * card's terrain bonus, for every type a mod may add), the tower
         * floor's rules, the mods' tables, the cards' numbers (the result's
         * may change by a Save of the editor), their hooks and subscriptions
         * (one on the rules may come or go with the hand open) and their
         * options. */
        static struct {
            FusionCard hand[FUSION_HAND];
            int prefix[FUSION_HAND], picked, caps[2], field, tower, boosts[FUSION_HELPER_TYPES];
            unsigned tables, cards, hooks, events;
            int code;
        } key, kept;
        static int have;
        static FusionLine target, current, route;
        static int status;
        int type;
        memset(&key, 0, sizeof(key));
        memcpy(key.hand, hand, sizeof(key.hand));
        memcpy(key.prefix, prefix, sizeof(key.prefix));
        key.picked = picked;
        key.caps[0] = Tables_StatCap(0);
        key.caps[1] = Tables_StatCap(1);
        key.field = Fields_Active();
        key.tower = Tower_DuelRules();
        for (type = 0; type < FUSION_HELPER_TYPES; type++) key.boosts[type] = Duel_GetTerrainBoost(type);
        key.tables = Tables_Generation();
        key.cards = Cards_Refreshes();
        key.hooks = Hooks_Generation();
        key.events = Mods_EventsGeneration();
        key.code = rules == &code;
        if (!have || memcmp(&key, &kept, sizeof(key))) {
            FusionLine none, ahead;
            Fusion_Plan(rules, hand, NULL, 0, 0, &none, &target);
            Fusion_Plan(rules, hand, prefix, picked, 0, &current, &ahead);
            status = Fusion_Toward(rules, hand, prefix, picked, target.card, &route);
            memcpy(&kept, &key, sizeof(kept)); /* every byte, as memcmp reads them */
            have = 1;
        }
        view.target = target;
        view.current = current;
        view.route = route;
        view.status = status;
    }
    lent = NULL;
    name(view.target.card.id, view.name);
    name(view.current.card.id, view.current_name);
}

/* A mod's code may draw a random number for its answer, the game's or the
 * mods' own: looking at the hand takes none, and tells no mod of a fusion. */
static void update(void)
{
    unsigned char kept[16];
    uint32_t game = gRand_dwSeed;
    unsigned size;
    void *seed = Mods_RandSeed(&size);
    if (size > sizeof(kept)) size = sizeof(kept);
    memcpy(kept, seed, size);
    Mods_Asking(1);
    look();
    Mods_Asking(0);
    memcpy(seed, kept, size);
    gRand_dwSeed = game;
}

unsigned FusionHelper_Signature(void)
{
    const unsigned char *bytes = (const unsigned char *)&view;
    unsigned hash = 2166136261u;
    size_t i;
    update();
    for (i = 0; i < sizeof(view); i++) hash = (hash ^ bytes[i]) * 16777619u;
    return view.visible ? hash : 0;
}

static void fill(MenuCanvas *canvas, int x, int y, int w, int h, uint32_t color, unsigned alpha)
{
    int row, col;
    for (row = y; row < y + h; row++)
        for (col = x; col < x + w; col++) OverlayText_Blend(canvas, col, row, color, alpha);
}

/* Game picture coordinates (320x240; 2D stays centred when widened) to window pixels. */
enum { FIELD_BOX_LEFT = 13, FIELD_BOX_TOP = 24, HAND_CARD_WIDTH = 47 };
static int screen_x(int x)
{ return viewport.x + viewport.w / 2 + (x - 160) * viewport.w / (Platform_Widescreen() ? 426 : 320); }
static int screen_y(int y) { return viewport.y + y * viewport.h / 240; }

static void describe(char *out, size_t size, const char *label, const char *card_name, FusionCard card)
{
    if (card.type >= 20) snprintf(out, size, "%s%s   Spell / trap", label, card_name);
    else snprintf(out, size, "%s%s   ATK %d  DEF %d", label, card_name, Fusion_Attack(card), Fusion_Defense(card));
}

/* The best card the hand can make and its stats: white before a real
 * choice is made, green when the picks make it, red when they make
 * anything else or cannot get there. Under it, from two picks on, what
 * going ahead now gives. */
void FusionHelper_Draw(MenuCanvas *canvas, int *x, int *y, int *w, int *h)
{
    char lines[2][512] = {"", ""};
    uint32_t color = 0xf2f6f8u;
    int i, rows = 1, font, badge, pad, row, width, height, margin, gap;
    *x = *y = *w = *h = 0;
    update();
    if (!view.visible || viewport.w <= 0 || viewport.h <= 0) return;
    font = badge = viewport.h / 42 < 8 ? 8 : viewport.h / 42 > 40 ? 40 : viewport.h / 42;
    if (!view.target.count)
        snprintf(lines[0], sizeof(lines[0]), "No fusions in hand");
    else {
        describe(lines[0], sizeof(lines[0]), "", view.name, view.target.card);
        /* Green only when going ahead now gives it. Two or more picks that
         * give anything else (even on the way) are red; so is a first pick
         * that is not one of its materials. */
        if (view.picked >= 2) color = view.status == 2 ? 0x8fd6a0u : 0xe8867cu;
        else if (view.picked && !view.status) color = 0xe8867cu;
        if (view.picked >= 2) describe(lines[rows++], sizeof(lines[1]), "Result: ", view.current_name, view.current.card);
    }
    if (view.other) {
        size_t used = strlen(lines[0]);
        snprintf(lines[0] + used, sizeof(lines[0]) - used, "   (%s may change it)", Mods_Name(view.other - 1));
    }
    if (lines[0][0]) {
        /* A see-through strip above the FIELD box (game lines 0-23),
         * left-aligned with it, clear of the zones and the hand. The font
         * shrinks until every row fits there. */
        margin = viewport.h / 240 > 1 ? viewport.h / 240 : 1;
        gap = screen_y(FIELD_BOX_TOP) - viewport.y - 2 * margin;
        if (font > gap * 4 / (rows * 5 + 2)) font = gap * 4 / (rows * 5 + 2);
        if (font < 8) font = 8;
        pad = font / 2;
        row = font + font / 4;
        width = OverlayText_Width(lines[0], font);
        if (rows > 1 && OverlayText_Width(lines[1], font) > width) width = OverlayText_Width(lines[1], font);
        width += 2 * pad;
        height = rows * row + font / 2;
        *x = screen_x(FIELD_BOX_LEFT);
        *y = viewport.y + margin + (gap - height) / 2;
        if (*y < viewport.y) *y = viewport.y;
        if (width > viewport.x + viewport.w - margin - *x) width = viewport.x + viewport.w - margin - *x;
        if (width <= 0) return;
        *w = width; *h = height;
        fill(canvas, *x, *y, width, height, 0x0b0f18u, 150);
        for (i = 0; i < rows; i++)
            OverlayText_Draw(canvas, *x + pad, *y + font / 4 + row * i + row / 2, *x + width - pad, lines[i], font,
                             i ? 0xc4ccd2u : color);
    }
    if (view.status == 1) {
        /* Pick-order badges in each hand card's top-right corner (the game's
         * own selection tags take the top-left one) while the card can still
         * be made. Picks made are skipped. */
        for (i = view.picked; i < view.route.count; i++) {
            char number[8];
            int slot = view.route.slots[i], size = badge + badge / 2;
            int bx = screen_x(view.card_x[slot] + HAND_CARD_WIDTH - 3) - size;
            int by = screen_y(view.card_y[slot] + 5);
            int right = *x + *w, bottom = *y + *h;
            if (!*w) { *x = bx; *y = by; right = bx; bottom = by; }
            snprintf(number, sizeof(number), "%d", i + 1);
            fill(canvas, bx, by, size, size, 0x0b0f18u, 170);
            OverlayText_Draw(canvas, bx + (size - OverlayText_Width(number, badge)) / 2, by + size / 2,
                             bx + size, number, badge, 0xf2f6f8u);
            if (bx < *x) *x = bx;
            if (by < *y) *y = by;
            if (bx + size > right) right = bx + size;
            if (by + size > bottom) bottom = by + size;
            *w = right - *x; *h = bottom - *y;
        }
    }
    /* Bounds are consumed by the platform's partial upload/clear path. */
    if (*x < 0) { *w += *x; *x = 0; }
    if (*y < 0) { *h += *y; *y = 0; }
    if (*w > canvas->width - *x) *w = canvas->width - *x;
    if (*h > canvas->height - *y) *h = canvas->height - *y;
}
