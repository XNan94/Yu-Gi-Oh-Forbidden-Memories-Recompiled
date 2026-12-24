/* The link between two copies of the game for mods (link.h). */
#define _GNU_SOURCE
#include "link.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
typedef SOCKET Socket;
#define NO_SOCKET INVALID_SOCKET
#define close_socket closesocket
static int last_error(void) { return WSAGetLastError(); }
#else
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>
#include <time.h>
typedef int Socket;
#define NO_SOCKET (-1)
#define close_socket close
static int last_error(void) { return errno; }
#endif

#define CONNECT_TIMEOUT_MS 4000
#define OUT_MAX (256 * 1024)
#define IN_MAX (LINK_MAX_MESSAGE * 8)

static Socket listener = NO_SOCKET, peer = NO_SOCKET;
static int state = LINK_CLOSED, connecting, is_host;
static unsigned listen_port;
static uint64_t connect_started;
static unsigned char in_buffer[IN_MAX];
static size_t in_size;
static unsigned char out_buffer[OUT_MAX];
static size_t out_size;
#ifdef _WIN32
static int winsock_ready;
#endif

static uint64_t milliseconds(void)
{
#ifdef _WIN32
    return GetTickCount64();
#else
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000u + (uint64_t)now.tv_nsec / 1000000u;
#endif
}

static int nonblocking(Socket socket)
{
#ifdef _WIN32
    u_long enabled = 1;
    return ioctlsocket(socket, FIONBIO, &enabled);
#else
    int flags = fcntl(socket, F_GETFL, 0);
    return flags < 0 ? -1 : fcntl(socket, F_SETFL, flags | O_NONBLOCK);
#endif
}

static int retryable(void)
{
    int error = last_error();
#ifdef _WIN32
    return error == WSAEWOULDBLOCK || error == WSAEINTR;
#else
    return error == EAGAIN || error == EWOULDBLOCK || error == EINTR;
#endif
}

static int connect_pending(void)
{
    int error = last_error();
#ifdef _WIN32
    return error == WSAEWOULDBLOCK || error == WSAEINPROGRESS || error == WSAEINTR;
#else
    return error == EINPROGRESS || error == EINTR;
#endif
}

static Socket new_socket(void)
{
    Socket s = socket(AF_INET, SOCK_STREAM, 0);

    if (s == NO_SOCKET) return s;
    if (nonblocking(s) != 0) {
        close_socket(s);
        return NO_SOCKET;
    }
    return s;
}

static void no_delay(Socket s)
{
    int on = 1;

    setsockopt(s, IPPROTO_TCP, TCP_NODELAY, (const char *)&on, sizeof(on));
}

void Link_Close(void)
{
    if (peer != NO_SOCKET) close_socket(peer);
    if (listener != NO_SOCKET) close_socket(listener);
    peer = listener = NO_SOCKET;
    state = LINK_CLOSED;
    connecting = 0;
    is_host = 0;
    listen_port = 0;
    in_size = out_size = 0;
}

static int resolve(const char *address, unsigned port, struct sockaddr_in *out)
{
    struct addrinfo hints, *found = NULL;
    char service[16];
    int ok = 0;

    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    snprintf(service, sizeof(service), "%u", port);
    if (getaddrinfo(address, service, &hints, &found) == 0 && found) {
        if (found->ai_addrlen <= sizeof(*out)) {
            memcpy(out, found->ai_addr, found->ai_addrlen);
            ok = 1;
        }
        freeaddrinfo(found);
    }
    return ok;
}

int Link_Open(int as_host, const char *address, unsigned port)
{
    struct sockaddr_in where;

    Link_Close();
    if (port > 65535) return -1;
#ifdef _WIN32
    if (!winsock_ready) {
        WSADATA data;

        if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return -1;
        winsock_ready = 1;
    }
#endif
    if (as_host) {
        int on = 1;
        socklen_t length = sizeof(where);

        listener = new_socket();
        if (listener == NO_SOCKET) return -1;
#ifndef _WIN32
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, (const char *)&on, sizeof(on));
#endif
        memset(&where, 0, sizeof(where));
        where.sin_family = AF_INET;
        where.sin_addr.s_addr = htonl(INADDR_ANY);
        where.sin_port = htons((unsigned short)port);
        if (bind(listener, (struct sockaddr *)&where, sizeof(where)) != 0 || listen(listener, 1) != 0 ||
            getsockname(listener, (struct sockaddr *)&where, &length) != 0) {
            Link_Close();
            return -1;
        }
        (void)on;
        listen_port = ntohs(where.sin_port);
        is_host = 1;
        state = LINK_WAITING;
        return 0;
    }
    if (!address || !address[0] || !resolve(address, port, &where)) return -1;
    peer = new_socket();
    if (peer == NO_SOCKET) return -1;
    if (connect(peer, (struct sockaddr *)&where, sizeof(where)) != 0 && !connect_pending()) {
        Link_Close();
        return -1;
    }
    connecting = 1;
    connect_started = milliseconds();
    state = LINK_WAITING;
    return 0;
}

static void flush_out(void)
{
    while (out_size > 0 && peer != NO_SOCKET) {
        int n = (int)send(peer, (const char *)out_buffer, (int)out_size, 0);

        if (n > 0) {
            memmove(out_buffer, out_buffer + n, out_size - (size_t)n);
            out_size -= (size_t)n;
        } else if (n < 0 && retryable()) {
            return;
        } else {
            Link_Close();
            return;
        }
    }
}

static void fill_in(void)
{
    while (peer != NO_SOCKET && in_size < IN_MAX) {
        int n = (int)recv(peer, (char *)in_buffer + in_size, (int)(IN_MAX - in_size), 0);

        if (n > 0) {
            in_size += (size_t)n;
        } else if (n < 0 && retryable()) {
            return;
        } else {
            /* closed by the other side (or an error): what had come in is still read, then the link is down */
            close_socket(peer);
            peer = NO_SOCKET;
            if (state == LINK_CONNECTED) state = LINK_CLOSED;
            return;
        }
    }
}

/* Move the link along: accept, finish a connect, push and pull bytes. */
static void poll_link(void)
{
    if (state == LINK_WAITING && is_host && listener != NO_SOCKET) {
        Socket s = accept(listener, NULL, NULL);

        if (s != NO_SOCKET) {
            if (nonblocking(s) != 0) {
                close_socket(s);
            } else {
                peer = s;
                no_delay(peer);
                close_socket(listener);
                listener = NO_SOCKET;
                state = LINK_CONNECTED;
            }
        }
    } else if (state == LINK_WAITING && connecting && peer != NO_SOCKET) {
        fd_set writes, errors;
        struct timeval none = {0, 0};

        FD_ZERO(&writes);
        FD_ZERO(&errors);
        FD_SET(peer, &writes);
        FD_SET(peer, &errors);
        if (select((int)peer + 1, NULL, &writes, &errors, &none) > 0) {
            int error = 0;
            socklen_t length = sizeof(error);

            if (FD_ISSET(peer, &errors) || getsockopt(peer, SOL_SOCKET, SO_ERROR, (char *)&error, &length) != 0 || error) {
                Link_Close();
            } else {
                no_delay(peer);
                connecting = 0;
                state = LINK_CONNECTED;
            }
        } else if (milliseconds() - connect_started > CONNECT_TIMEOUT_MS) {
            Link_Close();
        }
    }
    if (state == LINK_CONNECTED || peer != NO_SOCKET) {
        flush_out();
        fill_in();
    }
}

int Link_State(void)
{
    poll_link();
    return state;
}

unsigned Link_Port(void)
{
    return listener != NO_SOCKET ? listen_port : 0;
}

int Link_Send(const void *data, size_t size)
{
    unsigned char head[2];

    poll_link();
    if (state != LINK_CONNECTED || peer == NO_SOCKET || !data || size == 0 || size > LINK_MAX_MESSAGE) return -1;
    if (out_size + 2 + size > OUT_MAX) {   /* the other side is far behind: the link is not worth keeping */
        Link_Close();
        return -1;
    }
    head[0] = (unsigned char)(size & 255);
    head[1] = (unsigned char)(size >> 8);
    memcpy(out_buffer + out_size, head, 2);
    memcpy(out_buffer + out_size + 2, data, size);
    out_size += 2 + size;
    flush_out();
    return state == LINK_CONNECTED || out_size == 0 ? 0 : -1;
}

int Link_Recv(void *buffer, size_t size)
{
    size_t length;

    poll_link();
    if (in_size < 2) return 0;
    length = (size_t)in_buffer[0] | (size_t)in_buffer[1] << 8;
    if (length == 0 || length > LINK_MAX_MESSAGE) {   /* not this protocol: drop the link */
        Link_Close();
        return 0;
    }
    if (in_size < 2 + length) return 0;
    if (buffer && size) memcpy(buffer, in_buffer + 2, length < size ? length : size);
    in_size -= 2 + length;
    memmove(in_buffer, in_buffer + 2 + length, in_size);
    return (int)length;
}
