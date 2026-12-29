#import <Foundation/Foundation.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <poll.h>
#include <unistd.h>
extern uint64_t caffeine_duration(const char *, size_t);

static NSString *durationLabel(int seconds) {
    NSDateComponentsFormatter *format = [NSDateComponentsFormatter new];
    format.allowedUnits = NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    format.unitsStyle = NSDateComponentsFormatterUnitsStyleFull;
    format.zeroFormattingBehavior = NSDateComponentsFormatterZeroFormattingBehaviorDropAll;
    return [format stringFromTimeInterval:seconds];
}

enum { Status, Start, Stop, Timer, Extend, Toggle };
typedef struct { uint32_t action, seconds; } Request;
extern uint64_t caffeine_transition(uint64_t, uint64_t, uint64_t, uint64_t);

static uint64_t millis(void) {
    return 10000 + clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1000000;
}

// Acquire the replacement before dropping an existing session. macOS also
// expires timed assertions independently of the command handling loop.
static BOOL setPower(uint64_t deadline, uint64_t now) {
#ifdef CAFFEINE_TEST
    return deadline != now + 137000; // simulated IOKit refusal
#else
    static IOPMAssertionID current;
    IOPMAssertionID next = kIOPMNullAssertionID;
    // Preventing display idle also prevents system idle sleep.
    if (deadline && IOPMAssertionCreateWithDescription(
            kIOPMAssertionTypePreventUserIdleDisplaySleep, CFSTR("Switchblade Caffeine"),
            NULL, NULL, NULL, deadline == 1 ? 0 : (deadline - now) / 1000.0,
            kIOPMAssertionTimeoutActionRelease, &next) != kIOReturnSuccess) return NO;
    if (current) IOPMAssertionRelease(current);
    current = next;
    return YES;
#endif
}

static NSString *endTime(NSTimeInterval remaining) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:remaining];
    return [NSDateFormatter localizedStringFromDate:end
        dateStyle:[NSCalendar.currentCalendar isDateInToday:end] ? NSDateFormatterNoStyle : NSDateFormatterShortStyle
        timeStyle:NSDateFormatterShortStyle];
}

static NSString *searchStatus(uint64_t deadline, uint64_t now) {
    if (deadline == 1) return @"On · Until stopped";
    if (deadline <= now) return @"Off";
    uint64_t remaining = deadline - now;
    if (remaining <= 60000) return @"Less than a minute left";
    int minutes = (int)((remaining + 59999) / 60000);
    NSMutableArray *parts = [NSMutableArray array];
    if (minutes >= 1440) [parts addObject:[NSString stringWithFormat:@"%dd", minutes / 1440]];
    if (minutes / 60 % 24) [parts addObject:[NSString stringWithFormat:@"%dh", minutes / 60 % 24]];
    if (minutes % 60) [parts addObject:[NSString stringWithFormat:@"%dm", minutes % 60]];
    return [NSString stringWithFormat:@"%@ left · Until %@", [parts componentsJoinedByString:@" "],
            endTime(remaining / 1000.0)];
}

#import "Status.h"

static NSString *update(Request req, uint64_t *deadline) {
    uint64_t now = millis();
    uint64_t next = caffeine_transition(req.action, *deadline, now, req.seconds);
    if (next == 2) return @"Use a duration between 1 second and 365 days";
    if (next == 3) return @"Start a timed Caffeine session first";
    if (next != *deadline && !setPower(next, now)) return @"Unable to keep your Mac awake";
    *deadline = next;
    if (!next) return @"Caffeine off";
    if (next == 1) return @"Caffeine on · Until stopped";
    NSTimeInterval remaining = (next - now) / 1000.0;
    return [NSString stringWithFormat:@"Caffeine on · %@ left · Until %@", durationLabel(ceil(remaining)), endTime(remaining)];
}

static void limitIO(int fd) {
    struct timeval t = {2, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t);
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &t, sizeof t);
}

static volatile sig_atomic_t stopping;
static void requestStop(int signalNumber) { stopping = 1; }

// Only the session owner holds an assertion. Its listening socket is passed
// as stdin so the first request can be queued before the owner even launches.
static void serve(void) {
    struct sockaddr_un addr = {0};
    socklen_t size = sizeof addr;
    if (getsockname(STDIN_FILENO, (void *)&addr, &size) || addr.sun_family != AF_UNIX) return;
    signal(SIGTERM, requestStop);
    signal(SIGINT, requestStop);
    uint64_t deadline = 0, wake = 0;
    int server = statusListener(), watch = -1;
    while (!stopping) @autoreleasepool {
        uint64_t now = millis();
        if (deadline > 1 && deadline <= now) break;
        if (watch >= 0 && now >= wake) {
            sendStatus(watch, deadline);
            watch = -1;
        }
        int timeout = !deadline ? 2500 : deadline == 1 ? -1 : (int)MIN(deadline - now, INT_MAX);
        if (watch >= 0 && (timeout < 0 || wake - now < timeout)) timeout = (int)(wake - now);
        struct pollfd p[] = {{STDIN_FILENO, POLLIN, 0}, {server, POLLIN, 0}, {watch, POLLIN, 0}};
        int n = poll(p, 3, timeout);
        if (n < 0 && errno == EINTR) continue;
        if (n == 0 && deadline) continue;
        if (n <= 0 || (p[0].revents & (POLLERR | POLLHUP))) break;
        if (p[2].revents) { close(watch); watch = -1; }
        if (p[1].revents & POLLIN) readStatus(server, deadline, &watch, &wake);
        if (!(p[0].revents & POLLIN)) continue;
        int client = accept(STDIN_FILENO, NULL, NULL);
        if (client < 0) continue;
        limitIO(client);
        Request req;
        if (recv(client, &req, sizeof req, MSG_WAITALL) == sizeof req) {
            uint64_t previous = deadline;
            NSString *reply = server < 0 && !deadline ? @"Caffeine status port unavailable" : update(req, &deadline);
            if (deadline != previous && watch >= 0) {
                sendStatus(watch, deadline);
                watch = -1;
            }
            if (!deadline) {
                if (server >= 0) close(server);
                unlink(addr.sun_path);
            }
            send(client, reply.UTF8String, strlen(reply.UTF8String), 0);
        }
        close(client);
        if (!deadline) return;
    }
    setPower(0, millis());
    sendStatus(watch, 0);
    if (server >= 0) close(server);
    unlink(addr.sun_path);
}

static BOOL launchOwner(struct sockaddr_un *addr) {
    struct stat st;
    if (!lstat(addr->sun_path, &st)) {
        if (!S_ISSOCK(st.st_mode) || st.st_uid != getuid() || unlink(addr->sun_path)) return NO;
    } else if (errno != ENOENT) return NO;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    if (bind(fd, (void *)addr, sizeof *addr) || listen(fd, 4)) {
        close(fd);
        return NO;
    }
    NSTask *task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.arguments = @[@"--owner"];
    task.environment = @{};
    task.standardInput = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    task.standardOutput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
    BOOL started = [task launchAndReturnError:nil];
    [task.standardInput closeFile];
    return started;
}

static NSString *request(Request req, struct sockaddr_un *addr) {
    for (int i = 0; i < 2; i++) {
        int fd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (fd < 0) break;
        if (connect(fd, (void *)addr, sizeof *addr)) {
            int error = errno;
            close(fd);
            if (error != ENOENT && error != ECONNREFUSED) break;
            if (req.action != Start && req.action != Timer && req.action != Toggle) {
                uint64_t off = 0;
                return update(req, &off);
            }
            if (!i && launchOwner(addr)) continue;
            break;
        }
        limitIO(fd);
        char buf[512] = {0};
        ssize_t len = 0;
        if (send(fd, &req, sizeof req, 0) == sizeof req)
            len = recv(fd, buf, sizeof buf - 1, 0);
        close(fd);
        if (len > 0) return [NSString stringWithUTF8String:buf];
        // An expiring session can close its listener during connect.
        if (access(addr->sun_path, F_OK) == 0) break;
    }
    return @"Caffeine session unavailable";
}

static NSString *command(NSArray<NSString *> *args) {
    NSArray *actions = @[@"status", @"start", @"stop", @"timer", @"extend", @"toggle"];
    NSUInteger op = args.count > 1 ? [actions indexOfObject:args[1]] : Status;
    if (op == Toggle && args.count > 2 && args[2].length) op = Timer;
    if (op == NSNotFound || (op < Timer && args.count > 2)) return @"Use start, timer, extend, status or stop";
    Request req = { (uint32_t)op, 0 };
    if (op == Timer || op == Extend) {
        NSString *input = [[args subarrayWithRange:NSMakeRange(2, args.count-2)] componentsJoinedByString:@" "];
        NSData *bytes = [input dataUsingEncoding:NSUTF8StringEncoding];
        req.seconds = (uint32_t)caffeine_duration(bytes.bytes, bytes.length);
        if (!req.seconds || req.seconds > 31536000) return @"Try 30m, 1h 20m or half an hour";
    }

    // Serialize startup and shutdown in a private per-user directory. A
    // crashed owner leaves a stale socket, never a PID to signal or reuse.
#ifdef CAFFEINE_TEST
    NSString *dir = NSProcessInfo.processInfo.environment[@"CAFFEINE_TEST_DIR"];
    if (!dir.length) return @"Missing test directory";
#else
    char tmp[PATH_MAX];
    if (!confstr(_CS_DARWIN_USER_TEMP_DIR, tmp, sizeof tmp)) return @"Missing user temporary directory";
    NSString *dir = [@(tmp) stringByAppendingPathComponent:@"switchblade-caffeine"];
#endif
    struct stat st;
    if ((mkdir(dir.fileSystemRepresentation, 0700) && errno != EEXIST) ||
        lstat(dir.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode) ||
        st.st_uid != getuid() || (st.st_mode & 077)) return @"Caffeine directory unavailable";
    struct sockaddr_un addr = { .sun_family = AF_UNIX };
    NSString *path = [dir stringByAppendingPathComponent:@"session.sock"];
    if (strlcpy(addr.sun_path, path.fileSystemRepresentation, sizeof addr.sun_path) >= sizeof addr.sun_path)
        return @"Caffeine socket path too long";
    int lock = open([dir stringByAppendingPathComponent:@"request.lock"].fileSystemRepresentation,
                    O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (lock < 0) return @"Cannot open Caffeine lock";
    NSString *message = flock(lock, LOCK_EX) ? @"Caffeine busy" : request(req, &addr);
    close(lock);
    return message;
}

void caffeine_run(void) {
    @autoreleasepool {
        signal(SIGPIPE, SIG_IGN);
        umask(0077);
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if (args.count == 2 && [args[1] isEqual:@"--owner"]) serve();
        else puts(command(args).UTF8String);
    }
}
