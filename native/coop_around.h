// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Getting together when the router won't open a port, such as with two routers in a row. Only when somebody presses the button for
// it. Each side asks a public service that is there for this (STUN, at Cloudflare and Google) which address and port its packets
// come from. The host's is in the invite code, the friend's in a reply code that goes back to the host. Then both send at once, and
// each router takes the other's packets for answers. What is played goes straight from one to the other, never through the service:
// that only sees the address and the port of who asked.
//
// The idea, the steps and their times follow LuzLink's connect.h and nat.h (MIT, licenses/LuzLink.txt). It doesn't work with routers
// that use another port for everybody they talk to. That shows when the two services see different ports, and is said.
// Included by gto-coop.c, whose helpers it uses.

#define HELPERS 2u
#define ASK_AGAIN_MS 500u
#define NAMES_MS 9000u
#define ANSWERS_MS 4000u
#define SECOND_MS 1500u  // so long the other one has when the first has answered
#define FRESH_MS 20000u  // routers forget a way that isn't used
#define KNOCK_MS 250u
#define KNOCKS_MS 60000u
#define WAITS_MS 300000u // for the host to paste the reply code

enum { A_OFF, A_HOST, A_GUEST };

typedef struct win_info { int32_t flags, family, kind, protocol; uint64_t size; char *name; win_address *at; struct win_info *next; } win_info;
static struct {
    void *(WIN *thread)(void *safety, uint64_t stack, uint32_t(WIN *run)(void *), void *user, uint32_t flags, uint32_t *id);
    uint32_t(WIN *wait)(void *what, uint32_t ms);
    int(WIN *close)(void *what);
    int(WIN *ask)(const char *name, const char *service, const win_info *hint, win_info **out);
    void(WIN *give)(win_info *info);
} names;

static struct {
    int role, done;          // done: we know how we look from outside
    int by_hand;             // only the address is wanted, the port is open already
    uint64_t since, first, asked, again;
    void *thread;
    volatile int32_t found;  // the thread is through
    volatile uint32_t ip[HELPERS];
    address seen[HELPERS];
    uint8_t id[HELPERS][12];
    struct { address at; uint64_t until, sent; } knock[PLAYERS];
    address host;            // for a guest
    uint64_t secret;
    char name[NAME];
} around;

static const char *const helper_names[HELPERS] = {"stun.cloudflare.com", "stun.l.google.com"};
static const uint16_t helper_ports[HELPERS] = {3478, 19302};

static void around_done(address at);          // gto-coop.c
static void around_failed(const char *why);

// Windows may take seconds for a name, so that has a thread of its own.
static uint32_t WIN around_names(void *user)
{
    (void)user;
    for (uint32_t i = 0; i < HELPERS; ++i) {
        win_info hint = {0}, *got = 0;
        hint.family = 2, hint.kind = 2;
        if (names.ask(helper_names[i], 0, &hint, &got) == 0 && got) {
            if (got->at && got->family == 2)
                around.ip[i] = turn32(got->at->ip);
            names.give(got);
        }
    }
    __atomic_store_n(&around.found, 1, __ATOMIC_RELEASE);
    return 0;
}
static int load_names(void)
{
    static const uint16_t sockets[] = {'w', 's', '2', '_', '3', '2', '.', 'd', 'l', 'l', 0};
    static const uint16_t kernel[] = {'k', 'e', 'r', 'n', 'e', 'l', '3', '2', '.', 'd', 'l', 'l', 0};
    void *s = LoadLibraryExW(sockets, 0, FROM_SYSTEM32), *k = LoadLibraryExW(kernel, 0, FROM_SYSTEM32);
    return s && k && (*(void **)&names.thread = GetProcAddress(k, "CreateThread")) && (*(void **)&names.wait = GetProcAddress(k, "WaitForSingleObject")) &&
           (*(void **)&names.close = GetProcAddress(k, "CloseHandle")) && (*(void **)&names.ask = GetProcAddress(s, "getaddrinfo")) && (*(void **)&names.give = GetProcAddress(s, "freeaddrinfo"));
}

// Lets go of the thread. With `now` it waits for it, since its code may be gone soon.
static int around_thread_over(int now)
{
    if (!around.thread)
        return 1;
    if (names.wait(around.thread, now ? 15000u : 0) != 0)
        return 0;
    names.close(around.thread);
    around.thread = 0;
    return 1;
}

static int around_is_on(void) { return around.role == A_HOST && around.done; }
static int own_outside(uint32_t ip) { return ip != 0 && (ip == around.seen[0].ip || ip == around.seen[1].ip); }
static void around_stop(void) { around.role = A_OFF; }

static void around_start(int role)
{
    if (!around_thread_over(0)) { // still at the names from last time
        around_failed("busy");
        return;
    }
    cl_clear(&around, sizeof(around));
    around.role = role;
    around.since = clock_ms;
    for (uint32_t i = 0; i < HELPERS; ++i)
        for (uint32_t k = 0; k < 12; k += 4)
            cl_put(around.id[i] + k, chance(4), 4);
    log_line("around: asking two services how this PC looks from outside");
    if (!load_names() || !(around.thread = names.thread(0, 0, around_names, 0, 0, 0))) {
        around_stop();
        around_failed("windows");
    }
}

static uint32_t big(const uint8_t *b, uint32_t n)
{
    uint32_t v = 0;
    while (n-- > 0)
        v = v << 8 | *b++;
    return v;
}
static void around_ask(uint32_t i)
{
    static const uint8_t head[8] = {0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42};
    uint8_t b[20];
    const address to = {around.ip[i], helper_ports[i]};
    if (to.ip == 0)
        return;
    cl_copy(b, head, 8);
    cl_copy(b + 8, around.id[i], 12);
    send_now(mine_socket, to, b, sizeof(b));
}

// An answer of one of the two. 1: this packet was for us.
static int around_hears(const uint8_t *b, uint32_t n)
{
    if (n < 20 || (b[0] & 0xC0) != 0 || big(b + 4, 4) != 0x2112A442u)
        return 0;
    if (around.role == A_OFF || big(b, 2) != 0x0101 || big(b + 2, 2) + 20 != n)
        return 1;
    for (uint32_t i = 0; i < HELPERS; ++i) {
        uint32_t k = 0;
        while (k < 12 && b[8 + k] == around.id[i][k])
            ++k;
        if (k < 12)
            continue;
        for (uint32_t at = 20; at + 4 <= n;) {
            const uint32_t kind = big(b + at, 2), size = big(b + at + 2, 2);
            if (size > n - at - 4)
                break;
            if ((kind == 0x20 || kind == 1) && size == 8 && b[at + 5] == 1) {
                const uint32_t mask = kind == 0x20 ? 0x2112A442u : 0;
                const address seen = {big(b + at + 8, 4) ^ mask, (uint16_t)(big(b + at + 6, 2) ^ mask >> 16)};
                if (seen.port != 0 && !is_shared(seen.ip)) {
                    if (around.done && !cl_same(around.seen[i], seen) && around.seen[i].ip != 0)
                        log_line("around: this PC looks different from outside now, a new code may be needed");
                    around.seen[i] = seen;
                }
                break;
            }
            at += 4 + ((size + 3) & ~3u);
        }
    }
    return 1;
}

static void around_knock(address at) // opens our router for somebody there, for a minute
{
    uint32_t which = 0;
    for (uint32_t i = 0; i < PLAYERS; ++i) {
        if (cl_same(around.knock[i].at, at)) {
            which = i;
            break;
        }
        if (around.knock[i].until < around.knock[which].until)
            which = i;
    }
    around.knock[which].at = at;
    around.knock[which].until = clock_ms + KNOCKS_MS;
    around.knock[which].sent = 0;
}

static void around_tick(void)
{
    if (around.role == A_OFF)
        return;
    if (!around.done) {
        const uint64_t took = clock_ms - around.since;
        if (!__atomic_load_n(&around.found, __ATOMIC_ACQUIRE)) {
            if (took > NAMES_MS) {
                around_stop();
                around_failed("nobody");
            }
            return;
        }
        around_thread_over(0);
        if (around.first == 0)
            around.first = clock_ms;
        const int one = around.seen[0].ip != 0, two = around.seen[1].ip != 0;
        const uint64_t waited = clock_ms - around.first;
        if ((one && two) || ((one || two) && waited > SECOND_MS) || waited > ANSWERS_MS) {
            log_number("around: services that answered: ", one + two);
            if (!one && !two) {
                around_stop();
                around_failed("nobody");
            } else if (one && two && !(around.by_hand ? around.seen[0].ip == around.seen[1].ip : cl_same(around.seen[0], around.seen[1]))) {
                around_stop();
                around_failed("changes");
            } else {
                around.done = 1;
                around.again = clock_ms;
                around_done(around.seen[one ? 0 : 1]);
            }
        } else if (around.asked == 0 || clock_ms - around.asked >= ASK_AGAIN_MS) {
            around.asked = clock_ms;
            for (uint32_t i = 0; i < HELPERS; ++i)
                if (around.seen[i].ip == 0)
                    around_ask(i);
        }
        return;
    }
    if (clock_ms - around.again >= FRESH_MS && (around.role == A_HOST || mine.role == JOINING)) {
        around.again = clock_ms;
        around_ask(around.seen[0].ip != 0 ? 0 : 1);
    }
    for (uint32_t i = 0; i < PLAYERS; ++i)
        if (around.knock[i].until > clock_ms && clock_ms - around.knock[i].sent >= KNOCK_MS) {
            uint8_t b[HEAD];
            around.knock[i].sent = clock_ms;
            cl_head(&mine, b, K_KNOCK, mine.secret);
            send_now(mine_socket, around.knock[i].at, b, HEAD);
        }
}
