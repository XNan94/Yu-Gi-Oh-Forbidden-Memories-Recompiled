/* The game's side of what a script reads (src/pc/mods/lua_view.h): copies of the cards and of the duel as they are now. */
#include "pc/mods/lua_view.h"
#include "pc/mods/lua_game.h"
#include "cards.h"
#include "fields.h"
#include "game/card_constants.h"
#include "game/duel_card.h"
#include "game/duel_card_layout.h"
#include "game/duel_scene.h"
#include <string.h>

extern unsigned char gMain_bActiveModeState, gMain_bModeRunnerStep;
extern u8 gDuel_abCardLevelAttr[];

static int card_count(void)
{
    int id = 0;
    while (Cards_Valid(id + 1)) id++;
    return id;
}

static int read_card(int id, MemoriesLuaCard *out)
{
    static const char *const kinds[] = {"magic", "trap", "ritual", "equip"};
    unsigned stats;
    if (!Cards_Valid(id)) return 0;
    stats = (unsigned)gDuel_adwCardStats[id - 1];
    out->type = (int)(stats >> CARD_STAT_TYPE_SHIFT & CARD_STAT_TYPE_MASK);
    out->kind = out->type >= CARD_TYPE_MAGIC && out->type <= CARD_TYPE_EQUIP ? kinds[out->type - CARD_TYPE_MAGIC] : "monster";
    out->attack = (int)(stats & CARD_STAT_VALUE_MASK) * CARD_STAT_SCALE;
    out->defense = (int)(stats >> CARD_STAT_DEFENSE_SHIFT & CARD_STAT_VALUE_MASK) * CARD_STAT_SCALE;
    out->stars[0] = (int)(stats >> CARD_STAT_GUARDIAN_STAR_1_SHIFT & CARD_STAT_GUARDIAN_STAR_MASK);
    out->stars[1] = (int)(stats >> CARD_STAT_GUARDIAN_STAR_2_SHIFT & CARD_STAT_GUARDIAN_STAR_MASK);
    out->level = gDuel_abCardLevelAttr[id] & 0xF;
    out->attribute = gDuel_abCardLevelAttr[id] >> 4 & 0xF;
    if (!Cards_NameUtf8(id, out->name, sizeof(out->name))) out->name[0] = '\0';
    return 1;
}

static void read_place(DuelCardRecord *record, MemoriesLuaDuelCard *out)
{
    const unsigned flags = (unsigned short)record->status.f.flags;
    unsigned stats;
    if (record->card_id <= 0 || !(flags & DUEL_CARD_FLAG_OCCUPIED)) return;
    stats = (unsigned)Duel_CalcCardStats(record);
    out->id = record->card_id;
    out->attack = (int)(stats & 0xFFFF);
    out->defense = (int)(stats >> 16);
    out->face_down = (flags & DUEL_CARD_FLAG_FACE_DOWN) != 0;
    out->defending = (flags & DUEL_CARD_FLAG_DEFENSE_POSITION) != 0;
    out->used = (flags & DUEL_CARD_FLAG_USED_THIS_TURN) != 0;
}

/* Out of a duel the records hold the last one's cards: no duel then. */
static int read_duel(MemoriesLuaDuel *out)
{
    int side, place;
    if ((gMain_bActiveModeState & 31) != 3 || gMain_bModeRunnerStep != 0x81) return 0;
    out->turn = gDuel_bActiveSide & 1;
    out->field = Fields_Active() > 0 ? Fields_Active() : gDuel_bTerrain; /* a mod's field lies over a retail one */
    for (side = 0; side < DUEL_SIDE_COUNT; side++) {
        const DuelSideState *state = &gDuel_aSideStates[side];
        DuelCardRecord *records = &gDuel_aCardRecords[side * DUEL_CARD_SIDE_RECORD_COUNT];
        MemoriesLuaDuelSide *to = &out->sides[side];
        to->life = (int)state->life_points.unsigned_value;
        to->deck = state->deck_draw_cursor < DECK_SIZE ? DECK_SIZE - state->deck_draw_cursor : 0;
        for (place = 0; place < HAND_SIZE; place++) {
            if (state->hand[place] >= 0) read_place(&records[place], &to->hand[place]); /* else its record keeps the card it had */
            read_place(&records[HAND_SIZE + place], &to->monsters[place]);
            read_place(&records[2 * HAND_SIZE + place], &to->spells[place]);
        }
    }
    return 1;
}

int Memories_InTick(void); /* libetc.c */
static int script_ready(void) { return !Memories_InTick(); }

void MemoriesLuaView_Install(void)
{
    static const MemoriesLuaView view = {card_count, read_card, Cards_Named, read_duel};
    MemoriesLuaView_Set(&view);
    LuaGame_SetReady(script_ready);
}
