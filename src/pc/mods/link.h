#ifndef MEMORIES_MOD_LINK_H
#define MEMORIES_MOD_LINK_H

#include <stddef.h>

/* The link between two copies of the game (mod API 36, host->link_*): one TCP
 * connection, for a mod that plays across two devices (a two-player mod with
 * a player on each). One link at a time. It is non-blocking and polled by its
 * own calls, so a mod calls link_state or link_recv every frame and nothing
 * here waits.
 *
 * Messages, not a byte stream: link_send(data, size) arrives as one
 * link_recv of the same size (1 to LINK_MAX_MESSAGE bytes), in order. */
#define LINK_MAX_MESSAGE 4096

enum { LINK_CLOSED = 0, LINK_WAITING = 1, LINK_CONNECTED = 2 };

/* Listen (host) on `port` (0: any free one, see Link_Port), or connect to the
 * host at `address` (a dotted IPv4 address or a name) and `port`. Any link
 * already open is closed first. 0 on success (the link is then LINK_WAITING
 * until the other side is there), -1 when it could not start. */
int Link_Open(int as_host, const char *address, unsigned port);
/* LINK_CLOSED (nothing open, the connect failed, or the other side left),
 * LINK_WAITING (listening, or connecting) or LINK_CONNECTED. */
int Link_State(void);
/* The port a host listens on (the system's choice when opened with 0), else 0. */
unsigned Link_Port(void);
/* One message to the other side. 0 on success, -1 when the link is not
 * connected, the message is empty or too big, or the other side is so far
 * behind that the link was closed. */
int Link_Send(const void *data, size_t size);
/* The next message into `buffer` (cut to `size` when it is longer): its
 * length, or 0 when none is waiting (or the link is down). */
int Link_Recv(void *buffer, size_t size);
void Link_Close(void);

#endif
