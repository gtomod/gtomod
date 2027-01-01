// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Playing with friends: carries short texts between the scripts of up to four games. What they mean is the scripts' business
// (core/coop.luau); how they travel is in coop_link.h.
//
// This is the only part of the mod that uses the network. It talks to the players of your game and, for a game over the internet,
// to your own router (coop_router.h). It also asks two public services how this PC looks from outside (coop_around.h), GitHub once per
// game whether there is a newer version, and the PCs of saved friends whether they host (coop_more.h). Each of these can be switched
// off, and then it doesn't even load Windows' part for the network until somebody hosts or joins. No Rockstar
// service, nothing about you but the name you picked. The clipboard is only read when you press the button that says so, and written
// when there is a code to send to friends. It changes nothing in the game. The only files it writes are its log, once you play with
// friends (coop_log.h), and recordings, if you want them.
//
// Only when you pick the 7 digits, it asks a small meeting server of ours for them (coop_meet.h).
//
// "practice" starts a pretend friend: a second player inside this file, who joins over the network of your own PC as a real
// one would, walks where you walked a few seconds ago, and can be bitten and helped up. coop_bots.h has up to three more, to try
// things on with a full game.
//
//   scripts -> plugin  "gto.coop"       hello | host <port> <version> <name> | join <version> <code> <name> | practice | alone | mate waits | mate follows |
//                                       open (over the internet) | address (the port is forwarded by hand; with the copied address, or it is asked for) |
//                                       copy | name (the copied text). A <code> of - is the copied one; 7 digits do as well.
//                                       friend <key> (may come in without a code; - forgets all of them) |
//                                       id (a random one) | remember <slot> (makes a key for that one) | keep <key> (a code of it, for this host) |
//                                       log <text> (a line for the log) |
//                                       find (our address, taking the port as open: code) |
//                                       around (the router won't: a code that asks for a reply) | reply (the copied reply code) |
//                                       record on|off | replay [friend] (the newest recording, or how it looked for a friend) | newest (asks GitHub for the newest version) |
//                                       look <1 to 8> <code> (does that saved friend host now?); without them: no more of it |
//                                       meet <server, or -> | digits (get 7 of them for this game; before find) | copy long (the long code all the same) |
//                                       bad <percent lost> <ms late> | state <channel> <text> | event <slot or 255> <text> | stop
//                                       pauses on|off (friends stay in while the game stands still, coop_pause.h) |
//                                       bot ... (coop_bots.h) |
//                                       Port 0: only this PC can join, for the pretend friend. Then Windows has nothing to ask.
//   plugin -> scripts  "gto.coop.says"  ready <protocol> | hosting <code> | in <slot> | joined <slot> <name> | left <slot> |
//                                       state <slot> <channel> <text> | event <slot> <text> | over <why> | failed <what> | full |
//                                       trying house|internet (what the code is for) | code <code> (for the internet) | closed <why> (no way in) | copied | named <text> |
//                                       knows <slot> <key> (came in with it) | key <slot> <key> | kept house|internet <code> | id <id> |
//                                       around (a code that needs a reply is copied) | reply (a reply code is) | knocks | no reply (no such code was copied) |
//                                       digits <7 of them, for friends> | no digits (the server gives none, the long code is copied) |
//                                       newest <version or -> | hosts <1 to 8> <their version> |
//                                       lost (nothing is heard any more; it looks for the host again by itself)

#include "vise.h"
#include "coop_link.h"

int _fltused = 0;

// Windows ------------------------------------------------------------------------------------------
// Asked for by name when it is needed, so that the game never loads it for somebody who plays alone.

#define WIN __stdcall
__declspec(dllimport) void *WIN LoadLibraryExW(const uint16_t *name, void *none, uint32_t flags);
__declspec(dllimport) void *WIN GetProcAddress(void *module, const char *name);
__declspec(dllimport) uint64_t WIN GetTickCount64(void);
#define FROM_SYSTEM32 0x800u

typedef struct win_address { uint16_t family, port; uint32_t ip; uint8_t rest[8]; } win_address;
typedef uint64_t socket_t;
#define NO_SOCKET (~(socket_t)0)
static struct {
    int(WIN *start)(uint16_t version, void *data);
    socket_t(WIN *open)(int family, int kind, int protocol);
    int(WIN *close)(socket_t s);
    int(WIN *bind)(socket_t s, const void *at, int size);
    int(WIN *connect)(socket_t s, const void *at, int size);
    int(WIN *mine)(socket_t s, void *at, int *size);
    int(WIN *ioctl)(socket_t s, int32_t what, uint32_t *value);
    int(WIN *error)(void);
    int(WIN *option)(socket_t s, int level, int what, const void *value, int size);
    int(WIN *send)(socket_t s, const void *b, int n, int flags, const void *to, int size);
    int(WIN *receive)(socket_t s, void *b, int n, int flags, void *from, int *size);
    int32_t(WIN *random)(void *algorithm, uint8_t *b, uint32_t n, uint32_t flags);
} win;
static struct {
    int(WIN *open)(void *window);
    int(WIN *close)(void);
    int(WIN *empty)(void);
    void *(WIN *get)(uint32_t kind);
    void *(WIN *set)(uint32_t kind, void *memory);
    void *(WIN *take)(uint32_t flags, uint64_t bytes);
    void *(WIN *give)(void *memory);
    void *(WIN *lock)(void *memory);
    int(WIN *unlock)(void *memory);
    uint64_t(WIN *size)(void *memory);
} clip;
static int win_ready;

static int load_windows(void)
{
    static const uint16_t sockets[] = {'w', 's', '2', '_', '3', '2', '.', 'd', 'l', 'l', 0};
    static const uint16_t chance[] = {'b', 'c', 'r', 'y', 'p', 't', '.', 'd', 'l', 'l', 0};
    static uint8_t data[512];
    if (win_ready)
        return 1;
    void *s = LoadLibraryExW(sockets, 0, FROM_SYSTEM32), *c = LoadLibraryExW(chance, 0, FROM_SYSTEM32);
    if (!s || !c)
        return 0;
#define TAKE(what, from, name) \
    if (!(*(void **)&win.what = GetProcAddress(from, name))) \
        return 0
    TAKE(start, s, "WSAStartup");
    TAKE(open, s, "socket");
    TAKE(close, s, "closesocket");
    TAKE(bind, s, "bind");
    TAKE(connect, s, "connect");
    TAKE(mine, s, "getsockname");
    TAKE(ioctl, s, "ioctlsocket");
    TAKE(error, s, "WSAGetLastError");
    TAKE(option, s, "setsockopt");
    TAKE(send, s, "sendto");
    TAKE(receive, s, "recvfrom");
    TAKE(random, c, "BCryptGenRandom");
    if (win.start(0x0202, data) != 0)
        return 0;
    return win_ready = 1;
}

static int load_clip(void)
{
    static const uint16_t user[] = {'u', 's', 'e', 'r', '3', '2', '.', 'd', 'l', 'l', 0};
    static const uint16_t kernel[] = {'k', 'e', 'r', 'n', 'e', 'l', '3', '2', '.', 'd', 'l', 'l', 0};
    if (clip.size)
        return 1;
    void *u = LoadLibraryExW(user, 0, FROM_SYSTEM32), *k = LoadLibraryExW(kernel, 0, FROM_SYSTEM32);
    if (!u || !k)
        return 0;
#undef TAKE
#define TAKE(what, from, name) \
    if (!(*(void **)&clip.what = GetProcAddress(from, name))) \
        return 0
    TAKE(open, u, "OpenClipboard");
    TAKE(close, u, "CloseClipboard");
    TAKE(empty, u, "EmptyClipboard");
    TAKE(get, u, "GetClipboardData");
    TAKE(set, u, "SetClipboardData");
    TAKE(take, k, "GlobalAlloc");
    TAKE(give, k, "GlobalFree");
    TAKE(lock, k, "GlobalLock");
    TAKE(unlock, k, "GlobalUnlock");
    TAKE(size, k, "GlobalSize");
    return 1;
}
// The copied text, its start at least. Anything but plain letters becomes a space.
static uint32_t read_clip(char *to, uint32_t most)
{
    uint32_t n = 0;
    if (!load_clip() || !clip.open(0))
        return 0;
    void *m = clip.get(13); // 13: text
    const uint16_t *t = m ? clip.lock(m) : 0;
    if (t) {
        const uint64_t many = clip.size(m) / 2;
        for (; n < many && n < most - 1 && t[n] != 0; ++n)
            to[n] = t[n] > ' ' && t[n] < 127 && t[n] != '"' && t[n] != '\\' ? (char)t[n] : ' ';
        clip.unlock(m);
    }
    clip.close();
    to[n] = 0;
    return n;
}
static int write_clip(const char *text)
{
    const uint32_t n = cl_length(text) + 1;
    if (!load_clip())
        return 0;
    void *m = clip.take(2, n * 2);
    uint16_t *t = m ? clip.lock(m) : 0;
    if (!t)
        return 0;
    for (uint32_t i = 0; i < n; ++i)
        t[i] = (uint8_t)text[i];
    clip.unlock(m);
    if (clip.open(0)) {
        clip.empty();
        void *kept = clip.set(13, m);
        clip.close();
        if (kept)
            return 1;
    }
    clip.give(m);
    return 0;
}

static uint32_t turn32(uint32_t v) { return v << 24 | (v & 0xFF00) << 8 | (v >> 8 & 0xFF00) | v >> 24; }
static uint16_t turn16(uint16_t v) { return (uint16_t)(v << 8 | v >> 8); }
static win_address to_win(address a)
{
    win_address w = {2, turn16(a.port), turn32(a.ip), {0}};
    return w;
}

static uint64_t chance(uint32_t bytes)
{
    uint8_t b[8] = {0};
    if (win.random(0, b, bytes, 2) != 0) // 2: the system's own
        return 0;
    return cl_get(b, bytes);
}

// A socket that never waits. Port 0 is any. With `only_here` nobody outside of this PC reaches it.
static socket_t open_socket(uint16_t port, int only_here)
{
    const socket_t s = win.open(2, 2, 17);
    if (s == NO_SOCKET)
        return s;
    uint32_t yes = 1, no = 0;
    const address at = {only_here ? 0x7F000001u : 0, port};
    const win_address w = to_win(at);
    if (win.bind(s, &w, sizeof(w)) != 0 || win.ioctl(s, (int32_t)0x8004667E, &yes) != 0) {
        win.close(s);
        return NO_SOCKET;
    }
    win.ioctl(s, (int32_t)0x9800000C, &no); // somebody who is gone is no error of ours
    return s;
}

// The address that others in the same house reach this PC at. Nothing is sent for it: the system only says which way it would
// go out, to an address that is kept for examples.
static uint32_t own_address(void)
{
    uint32_t ip = 0x7F000001;
    const socket_t s = win.open(2, 2, 17);
    if (s == NO_SOCKET)
        return ip;
    const address example = {0xC0000201u, 9};
    win_address w = to_win(example);
    int size = sizeof(w);
    if (win.connect(s, &w, sizeof(w)) == 0 && win.mine(s, &w, &size) == 0 && w.ip != 0)
        ip = turn32(w.ip);
    win.close(s);
    return ip;
}

#include "coop_log.h"

// Words ------------------------------------------------------------------------------------------

static const vise_host_api_v1 *host;
static vise_handle_t tick, subscription;

static vise_str_view_t view(const char *text)
{
    vise_str_view_t v = {text, cl_length(text)};
    return v;
}

#define LINE (TEXT + 64)
static char *put(char *at, const char *text)
{
    while (*text != 0)
        *at++ = *text++;
    *at = 0;
    return at;
}
static char *put_number(char *at, int64_t value)
{
    char back[24];
    uint32_t n = 0;
    uint64_t v = value < 0 ? (uint64_t)-value : (uint64_t)value;
    do {
        back[n++] = (char)('0' + v % 10);
        v /= 10;
    } while (v != 0);
    if (value < 0)
        *at++ = '-';
    while (n > 0)
        *at++ = back[--n];
    *at = 0;
    return at;
}

static void rec_take(const char *text); // coop_more.h
static int pause_holds(const char *text); // coop_pause.h
static void say_now(const char *text)
{
    rec_take(text);
    host->emit_event(host->ctx, view("gto.coop.says"), view(text), VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}
static void say(const char *text)
{
    if (!pause_holds(text))
        say_now(text);
}
static void say_text(const char *what, const char *text)
{
    char b[LINE];
    put(put(put(put(b, "\""), what), text), "\"");
    say(b);
}
static void fail(const char *why)
{
    char b[80];
    put(put(b, "failed: "), why);
    log_line(b);
    say_text("failed ", why);
}
static void say_number(const char *what, int64_t n)
{
    char b[24];
    put_number(b, n);
    say_text(what, b);
}

// The next word, or 0 with nothing left.
typedef struct words { const char *at, *end; } words;
static uint32_t next_word(words *w, const char **word)
{
    while (w->at < w->end && *w->at == ' ')
        ++w->at;
    *word = w->at;
    while (w->at < w->end && *w->at != ' ')
        ++w->at;
    return (uint32_t)(w->at - *word);
}
static int is(const char *word, uint32_t length, const char *text)
{
    for (uint32_t i = 0; i < length; ++i)
        if (text[i] == 0 || word[i] != text[i])
            return 0;
    return text[length] == 0;
}
static int number(words *w, int64_t *out)
{
    const char *t;
    const uint32_t n = next_word(w, &t);
    uint32_t i = n > 0 && t[0] == '-';
    int64_t v = 0;
    if (n == i || n > 15)
        return 0;
    for (; i < n; ++i) {
        if (t[i] < '0' || t[i] > '9')
            return 0;
        v = v * 10 + (t[i] - '0');
    }
    *out = t[0] == '-' ? -v : v;
    return 1;
}
static uint32_t rest(words *w, const char **text)
{
    if (w->at < w->end && *w->at == ' ')
        ++w->at;
    *text = w->at;
    return (uint32_t)(w->end - w->at);
}
static void word_of(char *to, words *w, int all) // cut to a name
{
    const char *t;
    const uint32_t n = all ? rest(w, &t) : next_word(w, &t);
    cl_name(to, t, n);
}

// The game of this PC ----------------------------------------------------------------------------

static link mine;
static int mine_asks; // link.asks, from the setting
static socket_t mine_socket = NO_SOCKET;
static uint16_t mine_port;
static char mine_version[NAME];
static uint64_t clock_ms;

// A bad connection, to try things on: so many of 100 packets get lost, the others come this much late.
#define LATE 96u
static uint32_t lost_percent, late_ms, dice = 2463534242u;
static struct { uint64_t at; socket_t from; address to; uint32_t many; uint8_t bytes[PACKET]; } late[LATE];

static uint32_t roll(uint32_t below)
{
    dice ^= dice << 13, dice ^= dice >> 17, dice ^= dice << 5;
    return dice % below;
}
static int is_shared(uint32_t ip); // coop_router.h
static int own_outside(uint32_t ip); // the address of this house, coop_around.h
static int from_outside, from_home; // something came from the internet
static uint32_t not_sent, not_ours, stood_still;
static uint64_t seen_at, tell_at;
static void send_now(socket_t s, address to, const uint8_t *b, uint32_t n)
{
    const win_address w = to_win(to);
    if (win.send(s, b, (int)n, 0, &w, sizeof(w)) < 0 && ++not_sent <= 5)
        log_number("net: Windows did not send a packet, error ", win.error());
}
static void send_maybe(socket_t s, address to, const uint8_t *b, uint32_t n)
{
    if (lost_percent != 0 && roll(100) < lost_percent)
        return;
    if (late_ms != 0)
        for (uint32_t i = 0; i < LATE; ++i)
            if (late[i].many == 0) {
                late[i].at = clock_ms + late_ms / 2 + roll(late_ms);
                late[i].from = s, late[i].to = to, late[i].many = n;
                cl_copy(late[i].bytes, b, n);
                return;
            }
    send_now(s, to, b, n);
}
static void send_late(void)
{
    for (uint32_t i = 0; i < LATE; ++i)
        if (late[i].many != 0 && late[i].at <= clock_ms) {
            send_now(late[i].from, late[i].to, late[i].bytes, late[i].many);
            late[i].many = 0;
        }
}
static void forget_late(socket_t s)
{
    for (uint32_t i = 0; i < LATE; ++i)
        if (late[i].from == s)
            late[i].many = 0;
}

static void on_send(void *user, address to, const uint8_t *b, uint32_t n) { send_maybe(*(socket_t *)user, to, b, n); }

static void on_joined(void *user, uint32_t slot, const char *name)
{
    char b[LINE], key[KEY];
    (void)user;
    if (mine.role == HOST && mine.peers[slot].secret != mine.secret) {
        key_write(key, mine.peers[slot].secret);
        put(put(put_number(b, slot), " "), key);
        say_text("knows ", b);
    }
    put(put(put_number(b, slot), " "), name);
    say_text("joined ", b);
}
static void on_left(void *user, uint32_t slot) { (void)user; say_number("left ", slot); }
static void meet_in(void); // coop_meet.h
static void meet_guest_stop(void);
static void on_in(void *user, uint32_t slot) { (void)user; meet_in(); say_number("in ", slot); }

static void say_what(const char *what, uint32_t slot, int64_t channel, const char *text, uint32_t length)
{
    char b[LINE], *at = put(put_number(put(put(b, "\""), what), slot), " ");
    if (channel >= 0)
        at = put(put_number(at, channel), " ");
    cl_copy(at, text, length); // checked to be plain when it came in
    put(at + length, "\"");
    say(b);
}
static void on_state(void *user, uint32_t slot, uint32_t channel, const char *text, uint32_t length) { (void)user; say_what("state ", slot, channel, text, length); }
static void on_event(void *user, uint32_t slot, const char *text, uint32_t length) { (void)user; say_what("event ", slot, -1, text, length); }

static int around_is_on(void);
static void around_knock(address at);
static void on_note(void *user, uint32_t what, uint32_t slot, uint32_t more, const char *text)
{
    static uint32_t last_what, last_more;
    static const char *const words[] = {"", "", "join: turned away, their version is ", "join: turned away, their co-op is another make, ", "join: turned away, the game is full",
        "join: came in, slot ", "join: asks again, our answer got lost, slot ", "join: is back, the old one goes, slot ", "drop: nothing heard for 15 s, slot ", "drop: they left, slot ",
        "drop: too far behind to catch up, slot ", "join: somebody knocks with a code of another game, times ", "join: knocks at the host, try ", "join: the host let us in, slot ", "join: the host turned us away, ",
        "door: somebody waits for a yes, number ", "door: gone again, number ", "join: the host is asked about us", "door: sent out, slot "};
    char b[200], *p = put(b, words[what]);
    (void)user;
    if ((what == N_VERSION || what == N_FULL) && what == last_what && more == last_more)
        return; // the same one asks a few times
    if (what == N_VERSION && is(text, cl_length(text), "?"))
        return; // a saved friend, who only wants to know whether we host (coop_more.h)
    if (what == N_STRANGER && more > 3 && more % 100 != 0)
        return;
    last_what = what, last_more = more;
    if (what == N_WAITS)
        say_what("waits ", more, -1, text, cl_length(text));
    else if (what == N_WENT)
        say_number("went ", more);
    else if (what == N_HELD)
        say("\"held\"");
    if (what == N_SILENT && mine.role == HOST && around_is_on())
        around_knock(mine.peers[slot].at);
    if (what == N_VERSION)
        put(put(put(p, text), ", ours "), mine.version);
    else if (what == N_OLD || what == N_STRANGER || what == N_HELLO || what == N_WAITS || what == N_WENT)
        put_number(p, more);
    else if (what == N_REFUSED)
        put(put(put(p, more == R_VERSION ? "another version: theirs is " : more == R_FULL ? "it is full, " : more == R_NO ? "they said no, " : "closed, "), text), "");
    else if (what != N_FULL && what != N_HELD)
        p = put_number(p, slot);
    if (what == N_IN)
        put(put(p, more ? ", a saved friend" : ", with the code"), mine.role != HOST || slot >= PLAYERS ? "" : is_shared(mine.peers[slot].at.ip) ? ", from your own network" : own_outside(mine.peers[slot].at.ip) ? ", from your own network, by way of the router" : ", from the internet");
    else if (what == N_WELCOME)
        put(put_number(put(p, " after tries: "), more), "");
    log_line(b);
}

// Every 10 seconds how the connection does, for each one.
#define TELL_MS 10000u
static void tell_net(void)
{
    char b[400], *p;
    for (uint32_t i = 0; i < PLAYERS; ++i) {
        peer *q = &mine.peers[i];
        if (!q->used || (mine.role != HOST && mine.role != GUEST))
            continue;
        const counts c = q->now;
        cl_clear(&q->now, sizeof(q->now));
        p = put(put_number(put(b, "net: slot "), i), ": in ");
        p = put(put_number(put(put_number(p, c.in), " packets "), c.in_bytes / 1024), " kB, out ");
        p = put(put_number(put(put_number(p, c.out), " packets "), c.out_bytes / 1024), " kB, lost ");
        p = put(put_number(p, c.lost), ", answer ");
        p = c.answers ? put(put_number(put(put_number(p, c.took / c.answers), " ms, at most "), c.took_most), " ms") : put(p, "none");
        p = put(put_number(put(p, ", longest silence "), c.silent), " ms, sent again ");
        p = put(put_number(put(put_number(p, c.again), ", waiting "), q->many), "");
        log_line(b);
    }
    if (not_sent + not_ours + stood_still > 0) {
        p = put(put_number(put(b, "net: packets Windows didn't send "), not_sent), ", packets that aren't for us ");
        put(put_number(put(put_number(p, not_ours), ", the game stood still at most "), stood_still), " ms");
        log_line(b);
    }
    not_sent = not_ours = stood_still = 0;
}

static void around_guest_over(void);
static int again; // the host is gone without a word: look for it once more
static void on_over(void *user, uint32_t reason)
{
    (void)user;
    if (reason == R_LOST) {
        log_line("lost: nothing heard for 15 s, looking for the host again for a minute");
        again = 1;
        say("\"lost\"");
        return;
    }
    around_guest_over();
    meet_guest_stop();
    log_line(reason == R_VERSION ? "over: another version" : reason == R_FULL ? "over: full" : reason == R_NO_ANSWER ? "over: nobody answered for 10 s" : reason == R_NO ? "over: the host said no" : reason == R_OUT ? "over: the host sent us out" : "over: closed, or nothing heard for 15 s");
    say_text("over ", reason == R_VERSION ? "version" : reason == R_FULL ? "full" : reason == R_NO_ANSWER ? "no answer" : reason == R_NO ? "no" : reason == R_OUT ? "out" : "closed");
}
static const outside mine_outside = {&mine_socket, on_send, on_joined, on_left, on_state, on_event, on_in, on_over, on_note};

// The pretend friend -----------------------------------------------------------------------------
// Knows only what comes over the network. The texts it reads and writes are those of core/coop.luau:
//   state 0   <ms> <x> <y> <z> <heading> <vx> <vy> <vz> <flags> <health>   centimetres, thousandths of a radian, 1: down
//   event     "bite <harm>" for the one it is sent to, "up" from whoever helps

#define STEPS 256u        // of yours that it remembers, 20 a second
#define BEHIND_MS 4000u
#define NOT_CLOSER 160    // centimetres to you
#define LIES_MS 45000u
#define FRIEND_FULL 100
typedef struct step { uint64_t at; int64_t v[10]; } step;
static int mate_waits; // where it is
static struct {
    int on;
    link l;
    socket_t s;
    step steps[STEPS];
    uint32_t count;
    int64_t shown[10]; // where it is now
    int there, health;
    uint64_t down_until, hurt, said;
} mate;

static void mate_state(void *user, uint32_t slot, uint32_t channel, const char *text, uint32_t length)
{
    (void)user;
    step *s = &mate.steps[mate.count % STEPS];
    words w = {text, text + length};
    if (slot != 0 || channel != 0)
        return;
    for (uint32_t i = 0; i < 10; ++i)
        if (!number(&w, &s->v[i]))
            return;
    s->at = clock_ms;
    ++mate.count;
}
static void mate_event(void *user, uint32_t slot, const char *text, uint32_t length)
{
    const char *t;
    words w = {text, text + length};
    const uint32_t n = next_word(&w, &t);
    int64_t harm;
    (void)user, (void)slot;
    if (is(t, n, "bite") && number(&w, &harm) && mate.health > 0) {
        mate.health -= harm < 0 ? 0 : harm > FRIEND_FULL ? FRIEND_FULL : (int)harm;
        mate.hurt = clock_ms;
        if (mate.health <= 0) {
            mate.health = 0;
            mate.down_until = clock_ms + LIES_MS;
        }
    } else if (is(t, n, "up") && mate.health == 0) {
        mate.health = FRIEND_FULL / 2;
        mate.hurt = clock_ms;
    }
}
static void mate_who(void *user, uint32_t slot, const char *name) { (void)user, (void)slot, (void)name; }
static void mate_slot(void *user, uint32_t slot) { (void)user, (void)slot; }
static void mate_over(void *user, uint32_t reason) { (void)user, (void)reason; }

static void mate_think(void)
{
    if (mate.l.role != GUEST || mate.count == 0 || clock_ms - mate.said < 50)
        return;
    mate.said = clock_ms;
    if (mate.health == 0 && clock_ms >= mate.down_until) // nobody came
        mate.health = FRIEND_FULL;
    if (mate.health > 0 && mate.health < FRIEND_FULL && clock_ms - mate.hurt > 25000) {
        mate.health += 10;
        mate.hurt = clock_ms - 22000;
        if (mate.health > FRIEND_FULL)
            mate.health = FRIEND_FULL;
    }
    const step *newest = &mate.steps[(mate.count - 1) % STEPS], *was = 0;
    for (uint32_t i = 0; i < STEPS && i < mate.count; ++i) {
        const step *s = &mate.steps[(mate.count - 1 - i) % STEPS];
        if (clock_ms - s->at >= BEHIND_MS) {
            was = s;
            break;
        }
    }
    int stands = 1;
    if (was != 0) {
        const int64_t dx = was->v[1] - newest->v[1], dy = was->v[2] - newest->v[2];
        const int64_t far = dx > 2000 || dx < -2000 || dy > 2000 || dy < -2000;
        if (mate.health > 0 && !(mate_waits && mate.there) && (far || dx * dx + dy * dy > NOT_CLOSER * NOT_CLOSER)) {
            for (uint32_t i = 0; i < 9; ++i)
                mate.shown[i] = was->v[i];
            mate.there = 1;
            stands = 0;
        }
    }
    if (!mate.there)
        return;
    if (stands)
        mate.shown[5] = mate.shown[6] = mate.shown[7] = 0;
    mate.shown[0] = (int64_t)(clock_ms & 0x3FFFFFFF);
    mate.shown[8] = (mate.shown[8] & ~(int64_t)1) | (mate.health == 0);
    mate.shown[9] = mate.health;
    char b[TEXT], *at = b;
    for (uint32_t i = 0; i < 10; ++i)
        at = put(put_number(at, mate.shown[i]), i < 9 ? " " : "");
    link_state(&mate.l, 0, b, (uint32_t)(at - b));
}

static void stop_mate(void)
{
    if (!mate.on)
        return;
    link_close(&mate.l);
    forget_late(mate.s);
    win.close(mate.s);
    mate.on = 0;
}
static void start_mate(void)
{
    static const outside mate_outside = {&mate.s, on_send, mate_who, mate_slot, mate_state, mate_event, mate_slot, mate_over, 0};
    stop_mate();
    if (mine.role != HOST) {
        fail("practice");
        return;
    }
    cl_clear(&mate, sizeof(mate));
    mate.s = open_socket(0, 1);
    if (mate.s == NO_SOCKET) {
        fail("practice");
        return;
    }
    const address here = {0x7F000001u, mine_port};
    mate.on = 1;
    mate.health = FRIEND_FULL;
    link_join(&mate.l, mate_outside, here, mine_version, "Pretend friend", mine.secret, (uint32_t)chance(4), clock_ms);
}

static void receive(socket_t s, link *l);
#include "coop_bots.h"
#include "coop_router.h"
#include "coop_around.h"

static void stop(void);
#include "coop_web.h"
#include "coop_more.h"
static char invite[CODE];
#include "coop_meet.h"
#include "coop_pause.h"

// Starting and stopping --------------------------------------------------------------------------

static int is_shown(uint32_t ip, uint16_t port) // friends have that code already
{
    char code[CODE];
    const address at = {ip, port};
    code_write(code, at, mine.secret);
    for (uint32_t i = 0; i < CODE; ++i)
        if (code[i] != invite[i])
            return 0;
    return 1;
}
static void show_code(uint32_t ip, uint16_t port)
{
    const address at = {ip, port};
    code_write(invite, at, mine.secret);
    say_text("code ", invite);
    if (!meet.waits_clip && !meet.digits[0] && write_clip(invite)) // the digits are easier to pass on
        say("\"copied\"");
}
static void copy_code(address at, int kind, const char *word)
{
    code_write_as(invite, at, mine.role == HOST ? mine.secret : around.secret, kind);
    say(word);
    if (!write_clip(invite))
        log_line("the code could not be copied");
}
static void around_done(address at)
{
    if (around.role == A_HOST) {
        if (around.by_hand) {
            const int find = around.by_hand == 2;
            if (meet.role == M_HOST) { // and we go on: the way to us has to stay fresh
                const int changes = around.seen[0].ip != 0 && around.seen[1].ip != 0 && around.seen[0].port != around.seen[1].port;
                const address there = {at.ip, changes ? mine_port : at.port};
                around.by_hand = 0;
                meet_note(there);
            } else
                around_stop();
            if (way.outside != 0)
                log_line(way.outside == at.ip ? "host: the router says the same address as the services" : "host: the router says another address than the services: a second router, or a VPN");
            if (find && way.at == W_OPEN) // the router has said it already
                return;
            log_line("host: a code with the address the services see, and our own port");
            show_code(at.ip, mine_port);
        } else {
            copy_code(at, C_ASKS_REPLY, "\"around\"");
        }
        return;
    }
    if (meet.role == M_GUEST) {
        meet_seen(at);
        return;
    }
    char version[NAME];
    cl_copy(version, mine_version, NAME);
    copy_code(at, C_REPLY, "\"reply\"");
    link_join(&mine, mine_outside, around.host, version, around.name, around.secret, (uint32_t)chance(4), clock_ms);
    mine.patience = WAITS_MS;
}
static void around_guest_over(void)
{
    if (around.role == A_GUEST)
        around_stop();
}
static void stop(void);
static void around_failed(const char *why)
{
    char b[80];
    put(put(b, "around: it doesn't work, "), why);
    log_line(b);
    if (mine.role == HOST) {
        if (meet.role == M_HOST && meet.note[0] == 0) {
            meet_stop();
            meet_failed();
        }
        say_text("closed ", why);
    } else if (meet.role == M_GUEST) { // the host may be reached without it
        around_stop();
    } else {
        stop();
        say_text("failed ", why);
    }
}
static void way_done(uint32_t ip, uint16_t port, const char *problem)
{
    if (mine.role != HOST)
        return;
    const address open = {ip, port};
    if (!problem && around.role == A_OFF)
        meet_note(open);
    if (problem && around.role == A_OFF && meet.role == M_HOST && meet.note[0] == 0) { // nothing else will find the way
        meet_stop();
        meet_failed();
    }
    if (problem)
        say_text("closed ", problem);
    else if (!is_shown(ip, port))
        show_code(ip, port);
}

static void stop(void)
{
    if (mine.role != OFF)
        log_line("stop: the co-op game ends here");
    rec_stop();
    rep_stop();
    meet_stop();
    stop_mate();
    bots_stop();
    way_stop();
    around_stop();
    from_outside = from_home = 0;
    again = 0;
    invite[0] = 0;
    link_close(&mine);
    if (mine_socket != NO_SOCKET) {
        forget_late(mine_socket);
        win.close(mine_socket);
        mine_socket = NO_SOCKET;
    }
}

static void start_host(words *w)
{
    int64_t port;
    char name[NAME], code[CODE];
    log_open();
    stop();
    if (!number(w, &port) || (port != 0 && port < 1024) || port > 65535) {
        fail("port");
        return;
    }
    word_of(mine_version, w, 0);
    word_of(name, w, 1);
    look_stop();
    rec.on = rec.wanted;
    if (!load_windows()) {
        fail("windows");
        return;
    }
    mine_socket = open_socket((uint16_t)port, port == 0);
    if (mine_socket == NO_SOCKET) { // another program has it, or a second game on this PC
        fail("port");
        return;
    }
    pause_start();
    const uint64_t secret = chance(5);
    if (secret == 0) {
        stop();
        fail("windows");
        return;
    }
    win_address bound = {0};
    int size = sizeof(bound);
    if (win.mine(mine_socket, &bound, &size) != 0 || bound.port == 0) {
        stop();
        fail("port");
        return;
    }
    mine_port = turn16(bound.port);
    log_line(port == 0 ? "host: for the pretend friend and bots only" : "host: open, and waits for friends");
    log_number("host: at port ", mine_port);
    if (port != 0) { // the router has to send the port here. With dashes, as an address with dots isn't let into the log
        const uint32_t own = own_address();
        char b[80], *p = put(b, "host: this PC is ");
        for (int i = 24; i >= 0; i -= 8)
            p = put(put_number(p, own >> i & 255), i ? "-" : " in your own network");
        if (at_home(own))
            log_line(b);
        else
            log_line(own ? "host: this PC has an address of the internet itself, or of the provider" : "host: this PC's own address isn't known");
    }
    link_host(&mine, mine_outside, mine_version, name, secret, clock_ms);
    mine.asks = mine_asks;
    if (port == 0) {
        say("\"hosting here\"");
        return;
    }
    const address at = {own_address(), mine_port};
    code_write(code, at, secret);
    put(invite, code);
    say_text("hosting ", code);
}

static void start_join(words *w)
{
    address at;
    uint64_t secret;
    const char *code;
    char name[NAME], copied[512];
    log_open();
    stop();
    word_of(mine_version, w, 0);
    const uint32_t n = next_word(w, &code);
    word_of(name, w, 1);
    look_stop();
    rec.on = rec.wanted;
    log_line(is(code, n, "-") ? "join: with the code that was copied" : "join: with the code of a saved friend");
    int good = 0;
    if (is(code, n, "-")) { // wherever it stands in what was copied
        const uint32_t many = read_clip(copied, sizeof(copied));
        for (uint32_t i = 0; !good && i + CODE - 1 <= many; ++i)
            good = code_read(copied + i, CODE - 1, &at, &secret);
    } else {
        good = code_read(code, n, &at, &secret);
    }
    char digits[8] = "";
    if (!good && (is(code, n, "-") ? seven(copied, cl_length(copied), digits) : seven(code, n, digits)) && !meet_on()) {
        fail("meeting");
        return;
    }
    if (!digits[0] && (!good || good == C_REPLY)) {
        fail(good ? "reply" : "code");
        return;
    }
    if (!load_windows() || (mine_socket = open_socket(0, 0)) == NO_SOCKET) {
        fail("windows");
        return;
    }
    pause_start();
    meet.not_kept = 0;
    if (digits[0]) {
        log_line("join: with 7 digits, asking the meeting server for the way");
        say("\"trying internet\"");
        meet_find(digits, name);
        return;
    }
    if (good == C_ASKS_REPLY) {
        log_line("join: the code is good, and asks for a reply code");
        say("\"trying internet\"");
        around_start(A_GUEST);
        around.host = at;
        around.secret = secret;
        cl_copy(around.name, name, NAME);
        return;
    }
    link_join(&mine, mine_outside, at, mine_version, name, secret, (uint32_t)chance(4), clock_ms);
    log_line(is_shared(at.ip) ? "join: the code is good, for the same house" : "join: the code is good, for the internet");
    log_number("join: the host's port is ", at.port);
    say(is_shared(at.ip) ? "\"trying house\"" : "\"trying internet\"");
}

// Looks at the game's memory for our scripts, and answers before it returns. Windows does the copying, so a place that can't be
// read is only an empty answer. VISE's own way first asks how large the area around it is, which took 17 ms in the game's largest.
#define PEEK 1024u
static void peek(int64_t at, int64_t size)
{
    static const uint16_t kernel[] = {'k', 'e', 'r', 'n', 'e', 'l', '3', '2', '.', 'd', 'l', 'l', 0};
    static int(WIN * copy)(void *process, const void *from, void *to, uint64_t size, uint64_t *done);
    static uint8_t got[PEEK];
    static char text[PEEK * 2 + 3];
    uint64_t done = 0;
    char *p = text;
    if (!copy) {
        void *k = LoadLibraryExW(kernel, 0, FROM_SYSTEM32);
        if (!k || !(*(void **)&copy = GetProcAddress(k, "ReadProcessMemory")))
            return; // no answer: the scripts look their own way
    }
    if (size < 1 || size > PEEK)
        return;
    if (at < 0x10000 || at >= (int64_t)1 << 47 || !copy((void *)(intptr_t)-1, (const void *)(uintptr_t)at, got, (uint64_t)size, &done) || done != (uint64_t)size)
        size = 0;
    *p++ = '"';
    for (int64_t i = 0; i < size; ++i) {
        *p++ = "0123456789abcdef"[got[i] >> 4];
        *p++ = "0123456789abcdef"[got[i] & 15];
    }
    *p++ = '"';
    *p = 0;
    host->emit_event(host->ctx, view("gto.coop.seen"), view(text), VISE_EVENT_EMIT_EXCLUDE_SELF);
}

static void hear_word(vise_str_view_t got)
{
    if (got.len < 2 || got.len > LINE || got.data[0] != '"' || got.data[got.len - 1] != '"')
        return;
    clock_ms = GetTickCount64();
    words w = {got.data + 1, got.data + got.len - 1};
    const char *t, *text;
    const uint32_t n = next_word(&w, &t);
    int64_t a, b;
    if (is(t, n, "log")) {
        const uint32_t length = rest(&w, &text);
        log_some(text, length);
    } else if (is(t, n, "peek")) {
        if (number(&w, &a) && number(&w, &b))
            peek(a, b);
    } else if (is(t, n, "state")) {
        if (number(&w, &a) && a >= 0) {
            const uint32_t length = rest(&w, &text);
            link_state(&mine, (uint32_t)a, text, length);
            rec_mine("state", a, text, length);
        }
    } else if (is(t, n, "event")) {
        if (number(&w, &a) && a >= 0 && a <= TO_ALL) {
            const uint32_t length = rest(&w, &text);
            rec_mine("event", a, text, length);
            if (!rep.file && !link_event(&mine, (uint32_t)a, text, length)) {
                log_line("net: too much to send at once, an event was left out");
                say("\"full\"");
            }
        }
    } else if (is(t, n, "hello")) {
        say_number("ready ", PROTOCOL);
    } else if (is(t, n, "host")) {
        start_host(&w);
    } else if (is(t, n, "join")) {
        start_join(&w);
    } else if (is(t, n, "friend")) {
        const uint32_t m = next_word(&w, &text);
        const uint64_t secret = key_read(text, m);
        if (mine.role == HOST && (secret != 0 || is(text, m, "-")))
            link_known(&mine, secret);
    } else if (is(t, n, "asks")) { // whether the host is asked about those who knock
        if (number(&w, &a) && a >= 0 && a <= 2)
            mine.asks = mine_asks = (int)a;
    } else if (is(t, n, "let") || is(t, n, "deny")) {
        if (number(&w, &a) && a > 0)
            link_answer(&mine, (uint32_t)a, is(t, n, "let"));
    } else if (is(t, n, "out")) {
        if (number(&w, &a) && a > 0)
            link_out(&mine, (uint32_t)a);
    } else if (is(t, n, "id")) {
        const uint64_t some = mine.role != OFF ? chance(5) : 0;
        if (some != 0) {
            char id[KEY];
            key_write(id, some);
            say_text("id ", id);
        }
    } else if (is(t, n, "remember")) {
        const uint64_t secret = chance(5);
        if (mine.role == HOST && secret != 0 && number(&w, &a) && a > 0 && a < PLAYERS && mine.peers[a].used) {
            char key[KEY], line[LINE];
            link_known(&mine, secret);
            key_write(key, secret);
            put(put(put_number(line, a), " "), key);
            say_text("key ", line);
        }
    } else if (is(t, n, "keep")) {
        const uint32_t m = next_word(&w, &text);
        const uint64_t secret = key_read(text, m);
        if (mine.role == GUEST && secret != 0 && around.role == A_OFF && !meet.not_kept) { // else that address is only good for today
            char code[CODE];
            code_write(code, mine.peers[0].at, secret);
            say_text(is_shared(mine.peers[0].at.ip) ? "kept house " : "kept internet ", code);
        }
    } else if (is(t, n, "around")) {
        if (mine.role == HOST && mine_port != 0) {
            meet_stop();
            way_stop();
            around_start(A_HOST);
        }
    } else if (is(t, n, "reply")) {
        char copied[512];
        address at;
        uint64_t secret = 0;
        int good = 0;
        if (mine.role != HOST || around.role != A_HOST || !around.done)
            return;
        const uint32_t many = read_clip(copied, sizeof(copied));
        for (uint32_t i = 0; good != C_REPLY && i + CODE - 1 <= many; ++i)
            good = code_read(copied + i, CODE - 1, &at, &secret);
        if (good == C_REPLY && secret == mine.secret) {
            log_line("around: a reply code, knocking at the friend's router");
            around_knock(at);
            say("\"knocks\"");
        } else {
            log_line(good == C_REPLY ? "around: a reply code, but for another game" : "around: no reply code was copied");
            say("\"no reply\"");
        }
    } else if (is(t, n, "practice")) {
        start_mate();
    } else if (is(t, n, "bot")) {
        bot_word(&w);
    } else if (is(t, n, "alone")) {
        stop_mate();
    } else if (is(t, n, "mate")) {
        const uint32_t m = next_word(&w, &text);
        mate_waits = is(text, m, "waits");
    } else if (is(t, n, "bad")) {
        if (number(&w, &a) && number(&w, &b) && a >= 0 && a <= 90 && b >= 0 && b <= 2000)
            lost_percent = (uint32_t)a, late_ms = (uint32_t)b;
    } else if (is(t, n, "open")) {
        if (mine.role == HOST)
            way_start(mine_port, own_address());
    } else if (is(t, n, "address")) {
        char copied[512];
        uint32_t ip = 0;
        const uint32_t many = read_clip(copied, sizeof(copied));
        const char *p = copied;
        while (p < copied + many && *p == ' ')
            ++p;
        if (mine.role == HOST && read_ip(&p, copied + many, &ip) && !is_shared(ip))
            log_line("host: the port was opened by hand, with the copied address"), show_code(ip, mine_port);
        else if (mine.role == HOST) {
            way_stop();
            around_start(A_HOST);
            around.by_hand = 1;
        }
    } else if (is(t, n, "find")) { // the port counts as open, only our address is missing. The router may be asked at the same time
        if (mine.role == HOST) {
            around_start(A_HOST);
            if (around.role == A_HOST)
                around.by_hand = 2;
        }
    } else if (is(t, n, "copy")) {
        const uint32_t m = next_word(&w, &text);
        const char *what = meet.digits[0] && !is(text, m, "long") ? meet.digits : invite;
        if (what[0] != 0 && write_clip(what))
            say("\"copied\"");
    } else if (is(t, n, "meet")) { // the name of the meeting server, or - for none
        const uint32_t m = next_word(&w, &text);
        const int none = is(text, m, "-") || m == 0 || m >= sizeof(meet.server);
        if (!meet.thread && meet.role == M_OFF) {
            if (!is(meet.server, cl_length(meet.server), "") && (none || !is(text, m, meet.server)))
                web_close(&meet.w);
            for (uint32_t i = 0; i < sizeof(meet.server); ++i)
                meet.server[i] = !none && i < m ? text[i] : 0;
        }
    } else if (is(t, n, "digits")) {
        meet_begin();
    } else if (is(t, n, "name")) {
        char copied[512], name[NAME];
        words c = {copied, copied};
        c.end += read_clip(copied, sizeof(copied));
        while (c.at < c.end && *c.at == ' ')
            ++c.at;
        word_of(name, &c, 1);
        say_text("named ", name);
    } else if (is(t, n, "record")) { // from here on
        const uint32_t m = next_word(&w, &text);
        rec.wanted = is(text, m, "on");
        if (rec.wanted)
            rec_now();
        else
            rec_stop();
    } else if (is(t, n, "replay")) { // "friend": as they saw it
        const uint32_t m = next_word(&w, &text);
        start_replay(is(text, m, "friend"));
    } else if (is(t, n, "pauses")) {
        const uint32_t m = next_word(&w, &text);
        __atomic_store_n(&pauses.off, is(text, m, "off"), __ATOMIC_SEQ_CST);
    } else if (is(t, n, "newest")) {
        fresh_start();
    } else if (is(t, n, "look")) {
        const uint32_t m = number(&w, &a) ? next_word(&w, &text) : 0;
        if (m == 0 || a < 1 || a > (int64_t)LOOKED)
            look_stop();
        else
            look_for((uint32_t)a - 1, text, m);
    } else if (is(t, n, "stop")) {
        stop();
    }
}

static void VISE_CALL on_word(void *user, vise_str_view_t name, vise_str_view_t got)
{
    (void)user;
    (void)name;
    pause_enter();
    hear_word(got);
    pause_leave();
}

static void receive(socket_t s, link *l)
{
    static uint8_t b[PACKET + 1];
    for (int i = 0; i < 200; ++i) { // so that nobody can keep the game busy
        win_address from;
        int size = sizeof(from);
        const int n = win.receive(s, b, sizeof(b), 0, &from, &size);
        if (n <= 0)
            return;
        const address at = {turn32(from.ip), turn16(from.port)};
        if (s == mine_socket && around_hears(b, (uint32_t)n))
            continue;
        if (s == mine_socket && !from_home && at_home(at.ip)) {
            from_home = 1;
            log_line("net: the first packet from your own network is here");
        }
        if (s == mine_socket && !from_outside && !is_shared(at.ip)) {
            from_outside = 1;
            log_line("net: the first packet from the internet is here");
        }
        not_ours += n < (int)HEAD || b[0] != 'G' || b[1] != 'T' || b[2] != 'O';
        link_receive(l, at, b, (uint32_t)n);
    }
}

static void frame(void)
{
    if (pauses.told || pauses.first < pauses.size || pauses.any) {
        clock_ms = GetTickCount64();
        pause_over();
    }
    if (rep.file || look_socket != NO_SOCKET || fresh.thread || meet.thread || meet.gone[0] || meet.role) {
        clock_ms = GetTickCount64();
        rep_tick();
        look_tick();
        fresh_tick(0);
        meet_tick();
    }
    if (mine_socket == NO_SOCKET && way.at == W_IDLE) {
        __atomic_store_n(&seen_at, 0, __ATOMIC_SEQ_CST);
        return;
    }
    clock_ms = GetTickCount64();
    if (seen_at != 0 && clock_ms - seen_at > stood_still && clock_ms - seen_at > 100) {
        stood_still = (uint32_t)(clock_ms - seen_at);
        if (stood_still > 1000)
            log_number("the game stood still, ms: ", stood_still);
    }
    __atomic_store_n(&seen_at, clock_ms, __ATOMIC_SEQ_CST);
    if (rec.many != 0 && clock_ms - rec.wrote > 1000)
        rec_flush();
    way_tick(); // also after the end, to close what it opened
    if (mine_socket == NO_SOCKET)
        return;
    mine.now = mate.l.now = clock_ms;
    receive(mine_socket, &mine);
    link_tick(&mine, clock_ms);
    if (mate.on) {
        receive(mate.s, &mate.l);
        mate_think();
        link_tick(&mate.l, clock_ms);
    }
    bots_tick();
    send_late();
    if (clock_ms - tell_at >= TELL_MS) {
        tell_at = clock_ms;
        tell_net();
    }
    around_tick();
    if (mine.role == OFF && again) {
        char version[NAME], name[NAME];
        const address host_at = mine.peers[0].at;
        const uint64_t secret = mine.secret;
        cl_copy(version, mine.version, NAME);
        cl_copy(name, mine.name, NAME);
        again = 0;
        link_join(&mine, mine_outside, host_at, version, name, secret, (uint32_t)chance(4), clock_ms);
        mine.patience = 60000;
    }
    if (mine.role == OFF && around.role != A_GUEST && meet.role != M_GUEST)
        stop();
}

static void VISE_CALL on_tick(void *user, double dt)
{
    (void)user;
    (void)dt;
    pause_enter();
    frame();
    pause_leave();
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1 *api, vise_plugin_info_v1 *info)
{
    if (!api || !info || api->abi_major != VISE_ABI_MAJOR)
        return VISE_ERR_ABI_MISMATCH;
    if (host)
        return VISE_ERR_ALREADY_REGISTERED;
    info->size = sizeof(*info);
    info->abi_major = VISE_ABI_MAJOR;
    info->abi_minor = api->abi_minor < 6 ? api->abi_minor : 6;
    info->name = view("gto-coop");
    info->version = view("0.1.0");
    info->author = view("The GTO Team");
    if (api->abi_minor < 6)
        return VISE_OK;
    host = api;
    api->subscribe_event(api->ctx, view("gto.coop"), &on_word, 0, &subscription);
    api->register_tick(api->ctx, &on_tick, 0, &tick);
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *api)
{
    (void)api;
    pause_end();
    stop();
    look_stop();
    around_thread_over(1);
    fresh_tick(1);
    meet_over();
    log_close();
}
