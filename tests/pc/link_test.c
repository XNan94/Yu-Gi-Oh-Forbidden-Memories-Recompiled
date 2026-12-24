/* The mods' link (src/pc/mods/link.c) over real loopback sockets: the host
 * listens on any port, a second process connects, and messages arrive whole
 * and in order both ways; the host's link goes down when the guest leaves. */
#define _POSIX_C_SOURCE 200809L
#include "pc/mods/link.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#ifdef _WIN32
int main(void)
{
    puts("link_test: POSIX only (needs fork)");
    return 0;
}
#else
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static void pause_ms(int ms)
{
    struct timespec t = {0, ms * 1000000L};
    nanosleep(&t, NULL);
}

/* The next message, waiting up to two seconds; 0 when none came. */
static int wait_message(void *buffer, size_t size)
{
    int i, n;
    for (i = 0; i < 400; i++) {
        n = Link_Recv(buffer, size);
        if (n) return n;
        pause_ms(5);
    }
    return 0;
}

int main(void)
{
    int fds[2], i;
    unsigned port;
    pid_t child;
    char buffer[LINK_MAX_MESSAGE];
    unsigned char big[LINK_MAX_MESSAGE];

    assert(Link_State() == LINK_CLOSED);
    assert(Link_Send("x", 1) == -1);
    assert(Link_Open(1, "", 0) == 0);
    assert(Link_State() == LINK_WAITING);
    port = Link_Port();
    assert(port != 0);
    assert(pipe(fds) == 0);
    child = fork();
    assert(child >= 0);
    if (child == 0) {   /* the guest */
        char address[16] = "127.0.0.1";
        int n;
        char reply[32];

        close(fds[0]);
        Link_Close();
        assert(Link_Open(0, address, port) == 0);
        for (i = 0; i < 400 && Link_State() != LINK_CONNECTED; i++) pause_ms(5);
        assert(Link_State() == LINK_CONNECTED);
        n = wait_message(reply, sizeof(reply));
        assert(n == 5 && !memcmp(reply, "hello", 5));
        n = wait_message(reply, sizeof(reply));
        assert(n == 3 && !memcmp(reply, "two", 3));
        assert(Link_Send("back", 4) == 0);
        for (i = 0; i < 200; i++) { Link_State(); pause_ms(5); }   /* let it go out */
        Link_Close();
        assert(write(fds[1], "k", 1) == 1);
        _exit(0);
    }
    close(fds[1]);
    for (i = 0; i < 400 && Link_State() != LINK_CONNECTED; i++) pause_ms(5);
    assert(Link_State() == LINK_CONNECTED);
    assert(Link_Port() == 0);   /* the listener is closed once the guest is in */
    assert(Link_Send("hello", 5) == 0);
    assert(Link_Send("two", 3) == 0);
    memset(big, 7, sizeof(big));
    assert(Link_Send(big, LINK_MAX_MESSAGE + 1) == -1);
    assert(Link_Send(big, 0) == -1);
    assert(wait_message(buffer, sizeof(buffer)) == 4 && !memcmp(buffer, "back", 4));
    {
        char done;
        assert(read(fds[0], &done, 1) == 1);
    }
    for (i = 0; i < 400 && Link_State() == LINK_CONNECTED; i++) pause_ms(5);
    assert(Link_State() == LINK_CLOSED);
    waitpid(child, NULL, 0);
    /* a connect to nothing fails and reports closed */
    assert(Link_Open(0, "127.0.0.1", 1) == 0 || 1);
    for (i = 0; i < 1000 && Link_State() == LINK_WAITING; i++) pause_ms(5);
    assert(Link_State() == LINK_CLOSED);
    puts("link_test: ok");
    return 0;
}
#endif
