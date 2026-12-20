#ifndef MEMORIES_PC_CARDS_PICTURE_IMPORT_H
#define MEMORIES_PC_CARDS_PICTURE_IMPORT_H
/* A picture a modder chose, copied into the mod (picture_import.c) so that a card's "art" can name it:
 * <mod directory>/images/card-<NNN>-<n>.png, the first free n. The source is read once, start to end. */
#include <stddef.h>

/* The most a picture may be: 32 MiB. */
#define PICTURE_IMPORT_BYTES (32u * 1024u * 1024u)
/* And the most pixels a side. */
#define PICTURE_IMPORT_SIDE 4096

/* Bytes given, 0 at the end, -1 on an error. */
typedef long (*PictureImportRead)(void *context, void *out, size_t size);

/* Copies what `read` gives into `mod_directory` for `card`: 1 when the picture is in the mod and `relative` names it
 * ("images/card-...png"), 0 with `why` when not, and nothing left behind. */
int PictureImport_Copy(const char *mod_directory, int card, PictureImportRead read, void *context, char *relative,
                       size_t relative_size, char *why, size_t why_size);

/* The same, from the file `from`. */
int PictureImport_CopyFile(const char *mod_directory, int card, const char *from, char *relative, size_t relative_size,
                           char *why, size_t why_size);

/* Takes back a picture this run copied into `mod_directory`, named by `relative` as the copy gave it: 1 when it
 * was made here and is now removed, else 0, nothing touched (never a file this run did not make). The images
 * folder, then the mod's, go too when this run made them and nothing is left in them. */
int PictureImport_Drop(const char *mod_directory, const char *relative);

#endif
