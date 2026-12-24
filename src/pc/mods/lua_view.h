#ifndef MEMORIES_PC_LUA_VIEW_H
#define MEMORIES_PC_LUA_VIEW_H

/* What a script reads of the game: yfm.cards and yfm.duel (lua_yfm.c). The game's side is src/pc/cards/lua_view.c; mods.c only
 * hands it on, as it links in tests that have neither cards nor a duel. */

/* `kind` is "monster", "magic", "trap", "ritual" or "equip". */
typedef struct MemoriesLuaCard {
    char name[96];
    int attack, defense, level, type, attribute, stars[2];
    const char *kind;
} MemoriesLuaCard;

/* `id` 0: no card in the place. ATK and DEF as the duel counts them now, with equips, the field and effects. */
typedef struct MemoriesLuaDuelCard {
    int id, attack, defense, face_down, defending, used;
} MemoriesLuaDuelCard;

typedef struct MemoriesLuaDuelSide {
    int life, deck; /* cards left to draw */
    MemoriesLuaDuelCard hand[5], monsters[5], spells[5];
} MemoriesLuaDuelSide;

typedef struct MemoriesLuaDuel {
    int turn, field;
    MemoriesLuaDuelSide sides[2]; /* the player's, the opponent's */
} MemoriesLuaDuel;

typedef struct MemoriesLuaView {
    int (*card_count)(void);
    int (*card)(int id, MemoriesLuaCard *out);  /* 0: there is no such card */
    int (*card_find)(const char *name);         /* -1: none */
    int (*duel)(MemoriesLuaDuel *out);          /* 0: no duel is on */
} MemoriesLuaView;

/* NULL until the cards are there (they are built after the scripts are read); mods.c. */
void MemoriesLuaView_Set(const MemoriesLuaView *view);
/* The game's own; src/pc/cards/lua_view.c. */
void MemoriesLuaView_Install(void);

#endif
