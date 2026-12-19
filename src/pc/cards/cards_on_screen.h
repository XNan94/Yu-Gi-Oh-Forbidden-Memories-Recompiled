#ifndef MEMORIES_PC_CARDS_ON_SCREEN_H
#define MEMORIES_PC_CARDS_ON_SCREEN_H
/* The card the player is looking at now, for the in-game editor (Game > Editor...): it opens on
 * that card instead of card 1 (notes/in-game-editor.md). */
/* The disc card id (1 to CARD_COUNT, and a mod's card by its base: Cards_BaseId) of the card on
 * screen, or 0 for none: the card viewer's card, the Library's card, Build Deck's or the duel's
 * card under its cursor. */
int Cards_OnScreen(void);
/* The same of the big card at x, y of the game's picture (0 to 319 across the 4:3 picture, 0 to 239 down, as
 * host->pointer gives them): the card viewer's or the Library's, once it is in its place and until it closes, or a
 * card of the player's hand or of the field in a duel; 0 for none there, or one the player may not know. */
int Cards_OnScreenAt(int x, int y);
/* The card that was clicked, which Cards_OnScreen answers until it is set to 0 again: a click on a card of the hand is
 * seldom on the one under the game's cursor. Set around the editor's opening only (sdl.c card_click). */
void Cards_SetClicked(int card);
#endif
