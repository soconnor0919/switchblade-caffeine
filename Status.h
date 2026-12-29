// Only status is exposed on loopback. Mutations stay on the private Unix socket.
#include <netinet/in.h>
#ifdef CAFFEINE_TEST
#define STATUS_PORT 48672
#else
#define STATUS_PORT 48671
#endif

static int statusListener(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    struct sockaddr_in addr = { .sin_family = AF_INET, .sin_port = htons(STATUS_PORT),
                                .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
    if (bind(fd, (void *)&addr, sizeof addr) || listen(fd, 4)) {
        close(fd);
        return -1;
    }
    return fd;
}

static void sendStatus(int fd, uint64_t deadline) {
    if (fd < 0) return;
    uint64_t now = millis();
    NSString *body = deadline == 1 ? @"unlimited" : deadline <= now ? @"off" :
                      [@"timed " stringByAppendingString:searchStatus(deadline, now)];
    NSString *response = [NSString stringWithFormat:
        @"HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\n"
         "Connection: close\r\nContent-Length: %zu\r\n\r\n%@", strlen(body.UTF8String), body];
    send(fd, response.UTF8String, strlen(response.UTF8String), MSG_DONTWAIT);
    close(fd);
}

// One outstanding long poll keeps a visible result fresh. Limit both request
// size and read time so malformed requests cannot stall the session owner.
static void readStatus(int server, uint64_t deadline, int *watch, uint64_t *wake) {
    int fd = accept(server, NULL, NULL);
    if (fd < 0) return;
    uint64_t limit = millis() + 80;
    char buf[4096] = {0};
    size_t n = 0;
    while (n < sizeof buf - 1 && !strstr(buf, "\r\n\r\n")) {
        uint64_t now = millis();
        struct pollfd p = {fd, POLLIN, 0};
        if (now >= limit || poll(&p, 1, (int)(limit - now)) <= 0) break;
        ssize_t got = recv(fd, buf + n, sizeof buf - 1 - n, MSG_DONTWAIT);
        if (got <= 0) break;
        n += got;
    }
    NSString *headers = [[NSString alloc] initWithBytes:buf length:n encoding:NSASCIIStringEncoding];
    NSArray *lines = [headers.lowercaseString componentsSeparatedByString:@"\r\n"];
    NSString *host = [NSString stringWithFormat:@"host: 127.0.0.1:%d", STATUS_PORT];
    BOOL wait = [lines.firstObject isEqual:@"get /watch http/1.1"];
    if (!strstr(buf, "\r\n\r\n") || ![lines containsObject:host] ||
        ![lines containsObject:@"x-caffeine: status"] ||
        (!wait && ![lines.firstObject isEqual:@"get /status http/1.1"])) {
        close(fd);
        return;
    }
    if (!wait || !deadline) { sendStatus(fd, deadline); return; }
    if (*watch >= 0) close(*watch);
    *watch = fd;
    uint64_t now = millis();
    *wake = now + 20000;
    if (deadline > now) {
        uint64_t next = now + (deadline - now - 1) % 60000 + 1;
        if (next < *wake) *wake = next;
    }
}
