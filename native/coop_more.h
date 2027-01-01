// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Three smaller things around playing with friends. Each has a switch in the settings and does nothing without it.
//
// Recording: what friends send during a game goes into gto-coop-recording.txt beside vise.log, one line each: the milliseconds since
// the start, and what the scripts were told. What you do is in it too, as it was sent to them: "me state <channel> <text>" and
// "me event <slot> <text>". "replay" plays the newest one again, as if the friends were here, without any network, and
// "replay friend" the way your friend had it, as a guest of yours.
// Never in it: codes, keys and addresses, and friends are called "Friend 1" and so on.
//
// The newest version: one question to GitHub, where the mod is published, for the name of the newest release. Once per game.
//
// Looking for saved friends: asks the PC of a saved friend whether they host right now, by knocking with a version that nobody has.
// A game that is hosting turns that away, and by that we know. Nobody else is asked, and somebody without the friend's key gets no answer.
// Included by gto-coop.c, whose helpers it uses.

// Files --------------------------------------------------------------------------------------------

#define KEPT 3u             // recordings
#define REC_WAITS 32768u
#define REC_MOST 60000000u  // bytes of one
#define REC_GAP 3000u       // ms: longer waits are cut short when it is played

static int(WIN *read_file)(void *file, void *b, uint32_t n, uint32_t *done, void *late);
static struct { int wanted, on; void *file; uint64_t since, wrote; uint32_t many, size; char b[REC_WAITS]; } rec;
static struct { void *file; uint64_t at, next, last; uint32_t many, used, lines, there, you; int end, has, friend, turned; char b[REC_WAITS], line[LINE]; } rep;

static void rec_name(uint16_t *at, uint32_t which)
{
    static const char name[] = "gto-coop-recording";
    uint32_t n = 0;
    for (; name[n] != 0; ++n)
        at[n] = (uint8_t)name[n];
    if (which > 0)
        at[n++] = '-', at[n++] = (uint16_t)('0' + which);
    at[n++] = '.', at[n++] = 't', at[n++] = 'x', at[n++] = 't', at[n] = 0;
}
static int starts(const char *text, const char *with)
{
    while (*with != 0)
        if (*text++ != *with++)
            return 0;
    return 1;
}

static void rec_flush(void)
{
    uint32_t done = 0;
    if (rec.file && rec.many != 0)
        logs.write(rec.file, rec.b, rec.many, &done, 0);
    rec.size += rec.many;
    rec.many = 0;
    rec.wrote = clock_ms;
}
static void rec_line(const char *text, uint32_t n)
{
    char at[24];
    if (rec.size + rec.many > REC_MOST)
        return;
    if (rec.many + n + 32 > REC_WAITS)
        rec_flush();
    const uint32_t m = (uint32_t)(put(put_number(at, (int64_t)(clock_ms - rec.since)), " ") - at);
    cl_copy(rec.b + rec.many, at, m);
    cl_copy(rec.b + rec.many + m, text, n);
    rec.many += m + n;
    rec.b[rec.many++] = '\n';
}
static int rec_open(void)
{
    uint16_t name[LOG_PATH], other[LOG_PATH];
    const uint32_t n = load_logs() ? log_folder(name) : 0;
    if (n == 0)
        return 0;
    cl_copy(other, name, n * 2);
    for (uint32_t i = KEPT - 1; i > 0; --i) {
        rec_name(name + n, i - 1);
        rec_name(other + n, i);
        logs.move(name, other, 1);
    }
    void *f = logs.create(name, 0x40000000u, 3, 0, 2, 0x80, 0);
    if (f == (void *)~(uint64_t)0)
        return 0;
    rec.file = f;
    rec.since = rec.wrote = clock_ms;
    rec.many = rec.size = 0;
    char b[80];
    rec_line(b, (uint32_t)(put(put(b, "version "), mine_version) - b));
    log_line("record: what friends send, and what you do, is kept in gto-coop-recording.txt");
    return 1;
}
static void rec_stop(void)
{
    if (rec.file) {
        rec_flush();
        logs.close(rec.file);
        log_number("record: closed, bytes: ", rec.size);
    }
    rec.file = 0;
    rec.on = 0;
}
// Everything the scripts are told comes by here, still in its quotes.
static void rec_take(const char *text)
{
    if (!rec.on || text[0] != '"')
        return;
    ++text;
    uint32_t n = cl_length(text) - 1;
    char b[64];
    if (starts(text, "hosting ")) { // without the code
        text = "hosting here", n = 12;
    } else if (starts(text, "joined ") && text[7] >= '0' && text[7] < '0' + (int)PLAYERS) { // without the name
        b[0] = 0;
        n = (uint32_t)(put(put_number(put(put_number(put(b, "joined "), text[7] - '0'), " Friend "), text[7] - '0'), "") - b);
        text = b;
    } else if (starts(text, "event ")) {
        const char *p = text + 6;
        while (*p >= '0' && *p <= '9')
            ++p;
        if (starts(p, " friends ")) // keys
            return;
    } else if (!starts(text, "state ") && !starts(text, "in ") && !starts(text, "left ")) {
        return;
    }
    if (!rec.file && !rec_open()) {
        rec.on = 0;
        log_line("record: the file could not be made");
        return;
    }
    rec_line(text, n);
}

// What we send ourselves, but nobody's key.
static void rec_mine(const char *what, int64_t which, const char *text, uint32_t n)
{
    char b[TEXT + 64];
    if (!rec.on || !rec.file || n > TEXT || (n >= 8 && starts(text, "friends ")))
        return;
    const uint32_t m = (uint32_t)(put(put_number(put(put(put(b, "me "), what), " "), which), " ") - b);
    cl_copy(b + m, text, n);
    rec_line(b, m + n);
}

// Switched on in the middle of a game: who is here, and what everybody said last, comes first.
static void rec_now(void)
{
    char b[LINE];
    if (rec.on || rep.file || (mine.role != HOST && mine.role != GUEST))
        return;
    rec.on = 1;
    if (mine.role == HOST)
        put(b, "\"hosting here\"");
    else
        put(put_number(put(b, "\"in "), mine.slot), "\"");
    rec_take(b);
    for (uint32_t i = 0; i < PLAYERS; ++i) {
        const int you = i == mine.slot;
        if (!you && mine.names[i][0] == 0)
            continue;
        if (!you) {
            put(put_number(put(b, "\"joined "), i), " -\"");
            rec_take(b);
        }
        for (uint32_t k = 0; k < CHANNELS; ++k) {
            const uint32_t n = mine.lengths[i][k];
            if (n == 0 || n > TEXT || !rec.file)
                continue;
            if (you) {
                rec_mine("state", k, mine.states[i][k], n);
                continue;
            }
            char *e = put(put_number(put(put_number(b, i), " "), k), " ");
            char line[LINE];
            put(line, "state ");
            const uint32_t m = (uint32_t)(e - b);
            cl_copy(line + 6, b, m);
            cl_copy(line + 6 + m, mine.states[i][k], n);
            rec_line(line, 6 + m + n);
        }
    }
}

// The one you were comes in as a friend too, in a slot that is free: where you were, what you drove, wore and did.
// 0: not to be shown. 1: the line is ready. 2: the line is ready, and this one has to be looked at once more.
static int rep_you(void)
{
    char b[LINE], *t = rep.line + 1;
    const int joins = starts(t, "joined "), leaves = starts(t, "left ");
    if (starts(t, "hosting "))
        rep.there = 1, rep.you = 0;
    if (starts(t, "in ") && t[3] >= '0' && t[3] < '0' + (int)PLAYERS)
        rep.there = 1u << (t[3] - '0'), rep.you = 0;
    const uint32_t slot = joins ? (uint32_t)(t[7] - '0') : leaves ? (uint32_t)(t[5] - '0') : PLAYERS;
    const int alone = (rep.there & (rep.there - 1)) == 0; // only yourself
    if (rep.you != 0 && (alone || (joins && slot == rep.you))) { // nobody left, or somebody needs the place
        put(put_number(put(rep.line, "\"left "), rep.you), "\"");
        rep.you = 0;
        return 2;
    }
    if (slot < PLAYERS)
        rep.there = joins ? rep.there | 1u << slot : rep.there & ~(1u << slot);
    if (!starts(t, "me "))
        return 1;
    if (alone)
        return 0;
    if (rep.you == 0) {
        uint32_t k = PLAYERS - 1;
        while (k > 0 && (rep.there >> k & 1) != 0)
            --k;
        if (k == 0)
            return 0;
        rep.you = k;
        put(put_number(put(rep.line, "\"joined "), k), " You\"");
        return 2;
    }
    const char *more = t + 3;
    const int event = starts(more, "event ");
    if (!event && !starts(more, "state 0 ") && !starts(more, "state 1 ") && !starts(more, "state 12 "))
        return 0;
    more += 6;
    if (event) {
        while (*more >= '0' && *more <= '9')
            ++more;
        if (*more++ != ' ' || (!starts(more, "wears ") && !starts(more, "boom ")))
            return 0;
    }
    char *e = put(put_number(put(b, event ? "\"event " : "\"state "), rep.you), " ");
    const uint32_t n = cl_length(more);
    if ((uint32_t)(e - b) + n + 1 > LINE)
        return 0;
    cl_copy(e, more, n + 1);
    cl_copy(rep.line, b, (uint32_t)(e - b) + n + 1);
    return 1;
}
// The other way round: a game you hosted, as the friend in slot 1 had it from you. What you said is what they heard.
static int rep_friend(void)
{
    char b[LINE], *t = rep.line + 1;
    if (starts(t, "hosting ")) {
        if (rep.turned == 0) {
            rep.turned = 1;
            put(rep.line, "\"in 1\"");
            return 2;
        }
        put(rep.line, "\"joined 0 Host\"");
        return 1;
    }
    if (rep.turned == 0) // recorded as a friend already
        return rep_you();
    if (starts(t, "joined ") || starts(t, "left "))
        return t[starts(t, "left ") ? 5 : 7] != '1';
    if (starts(t, "state ") || starts(t, "event ")) { // of the other friends. What was meant for the host alone isn't shown
        const char *text = t + 8;
        return t[6] != '1' && t[6] != '0' && (starts(t, "state ") || starts(text, "wears ") || starts(text, "boom "));
    }
    const int event = starts(t, "me event ");
    if (!event && !starts(t, "me state "))
        return 0;
    const char *more = t + 9;
    if (event) {
        if (!starts(more, "255 ") && !starts(more, "1 "))
            return 0;
        while (*more != ' ')
            ++more;
        ++more;
    }
    char *e = put(b, event ? "\"event 0 " : "\"state 0 ");
    const uint32_t n = cl_length(more);
    if ((uint32_t)(e - b) + n + 1 > LINE)
        return 0;
    cl_copy(e, more, n + 1);
    cl_copy(rep.line, b, (uint32_t)(e - b) + n + 1);
    return 1;
}
static void rep_stop(void)
{
    if (rep.file)
        logs.close(rep.file);
    rep.file = 0;
}
// The next line, checked: it may come from somebody else's PC.
static int rep_next(void)
{
    for (;;) {
        uint32_t i = rep.used;
        while (i < rep.many && rep.b[i] != '\n')
            ++i;
        if (i == rep.many) { // no whole line left
            uint32_t got = 0;
            if (rep.end || (rep.used == 0 && rep.many == REC_WAITS))
                return 0;
            rep.many -= rep.used;
            for (uint32_t k = 0; k < rep.many; ++k)
                rep.b[k] = rep.b[rep.used + k];
            rep.used = 0;
            if (!read_file(rep.file, rep.b + rep.many, REC_WAITS - rep.many, &got, 0) || got == 0)
                rep.end = 1;
            rep.many += got;
            continue;
        }
        const char *p = rep.b + rep.used, *end = rep.b + i;
        const uint32_t began = rep.used;
        rep.used = i + 1;
        if (end > p && end[-1] == '\r')
            --end;
        uint64_t at = 0;
        uint32_t digits = 0;
        for (; p < end && *p >= '0' && *p <= '9' && digits < 12; ++p, ++digits)
            at = at * 10 + (uint64_t)(*p - '0');
        if (digits == 0 || p >= end || *p++ != ' ' || end - p > (int64_t)TEXT + 40)
            continue;
        char *t = rep.line;
        *t++ = '"';
        int good = 1;
        for (; p < end; ++p) {
            good &= *p >= ' ' && *p < 127 && *p != '"' && *p != '\\';
            *t++ = *p;
        }
        *t++ = '"', *t = 0;
        t = rep.line + 1;
        if (!good || !(starts(t, "hosting here\"") || starts(t, "in ") || starts(t, "joined ") || starts(t, "left ") || starts(t, "state ") || starts(t, "event ") || starts(t, "me ")))
            continue;
        const int shown = rep.friend ? rep_friend() : rep_you();
        if (shown == 0)
            continue;
        if (shown == 2)
            rep.used = began;
        const uint64_t gap = at > rep.last ? at - rep.last : 0;
        rep.next += gap > REC_GAP ? REC_GAP : gap;
        rep.last = at;
        return 1;
    }
}
static void start_replay(int friend)
{
    static const uint16_t kernel[] = {'k', 'e', 'r', 'n', 'e', 'l', '3', '2', '.', 'd', 'l', 'l', 0};
    uint16_t name[LOG_PATH];
    log_open();
    stop();
    const uint32_t n = load_logs() && (*(void **)&read_file = GetProcAddress(LoadLibraryExW(kernel, 0, FROM_SYSTEM32), "ReadFile")) ? log_folder(name) : 0;
    void *f = (void *)~(uint64_t)0;
    if (n != 0) {
        rec_name(name + n, 0);
        f = logs.create(name, 0x80000000u, 3, 0, 3, 0x80, 0); // only one that is there
    }
    if (f == (void *)~(uint64_t)0) {
        fail("recording");
        return;
    }
    rep.file = f;
    rep.many = rep.used = rep.lines = 0;
    rep.end = 0, rep.there = 1, rep.you = 0;
    rep.friend = friend, rep.turned = 0;
    rep.next = clock_ms, rep.last = 0;
    rep.has = rep_next();
    log_line(friend ? "replay: the newest recording, as a friend had it" : "replay: the newest recording");
    if (!rep.has) {
        rep_stop();
        fail("recording");
    }
}
static void rep_tick(void)
{
    if (!rep.file)
        return;
    for (uint32_t i = 0; i < 300 && rep.has && rep.next <= clock_ms; ++i) {
        say(rep.line);
        ++rep.lines;
        rep.has = rep_next();
    }
    if (!rep.has) {
        log_number("replay: over, lines: ", rep.lines);
        rep_stop();
        say("\"over replay\"");
    }
}

// The newest version -------------------------------------------------------------------------------

static struct { void *thread; volatile int32_t done; char tag[32]; uint8_t b[16384]; } fresh;

static uint32_t WIN fresh_ask(void *user)
{
    web w = {0, 0};
    uint32_t many = 0;
    (void)user;
    if (web_ask(&w, "api.github.com", "/repos/gtomod/gtomod/releases/latest", 0, fresh.b, sizeof(fresh.b), &many) != 200)
        many = 0;
    web_close(&w);
    static const char key[] = "\"tag_name\"";
    for (uint32_t i = 0; i + sizeof(key) + 4 < many; ++i) {
        uint32_t k = 0, n = 0;
        while (k < sizeof(key) - 1 && fresh.b[i + k] == (uint8_t)key[k])
            ++k;
        if (k < sizeof(key) - 1)
            continue;
        for (i += k; i < many && (fresh.b[i] == ':' || fresh.b[i] == ' ' || fresh.b[i] == '"'); ++i) {}
        for (; i < many && n < sizeof(fresh.tag) - 1; ++i) {
            const uint8_t t = fresh.b[i];
            if (!((t >= '0' && t <= '9') || (t >= 'a' && t <= 'z') || (t >= 'A' && t <= 'Z') || t == '.' || t == '-'))
                break;
            fresh.tag[n++] = (char)t;
        }
        fresh.tag[n] = 0;
        break;
    }
    __atomic_store_n(&fresh.done, 1, __ATOMIC_RELEASE);
    return 0;
}
static void fresh_start(void)
{
    if (fresh.thread || fresh.done || !load_names())
        return;
    log_line("newest: asking GitHub for the newest version");
    fresh.thread = names.thread(0, 0, fresh_ask, 0, 0, 0);
}
static void fresh_tick(int now)
{
    if (!fresh.thread || !(now || __atomic_load_n(&fresh.done, __ATOMIC_ACQUIRE)))
        return;
    names.wait(fresh.thread, 15000); // it is through, or gives up by itself: our code may be gone soon
    names.close(fresh.thread);
    fresh.thread = 0;
    if (now)
        return;
    log_line(fresh.tag[0] ? "newest: GitHub has answered" : "newest: no answer from GitHub");
    say_text("newest ", fresh.tag[0] ? fresh.tag : "-");
}

// Looking for saved friends ------------------------------------------------------------------------

#define LOOKED 8u
static socket_t look_socket = NO_SOCKET;
static struct { address at; uint64_t secret; } looked[LOOKED];

static void look_stop(void)
{
    if (look_socket != NO_SOCKET)
        win.close(look_socket);
    look_socket = NO_SOCKET;
    cl_clear(looked, sizeof(looked));
}
static void look_for(uint32_t which, const char *code, uint32_t n)
{
    uint8_t b[HEAD + 4 + 2 * NAME] = {'G', 'T', 'O', PROTOCOL, K_HELLO};
    if (which >= LOOKED || mine_socket != NO_SOCKET || rep.file || code_read(code, n, &looked[which].at, &looked[which].secret) != C_INVITE || !load_windows())
        return;
    if (look_socket == NO_SOCKET && (look_socket = open_socket(0, 0)) == NO_SOCKET)
        return;
    cl_put(b + 8, looked[which].secret, 8);
    b[HEAD + 4] = '?';
    b[HEAD + 4 + NAME] = '?';
    send_now(look_socket, looked[which].at, b, sizeof(b));
}
static void look_tick(void)
{
    uint8_t b[PACKET + 1];
    if (look_socket == NO_SOCKET)
        return;
    for (int i = 0; i < 20; ++i) {
        win_address from;
        int size = sizeof(from);
        const int n = win.receive(look_socket, b, sizeof(b), 0, &from, &size);
        if (n <= 0)
            return;
        const address at = {turn32(from.ip), turn16(from.port)};
        if (n != (int)(HEAD + 4 + NAME) || b[0] != 'G' || b[1] != 'T' || b[2] != 'O' || b[4] != K_REFUSED)
            continue;
        for (uint32_t k = 0; k < LOOKED; ++k)
            if (looked[k].secret != 0 && looked[k].secret == cl_get(b + 8, 8) && cl_same(looked[k].at, at)) {
                char version[NAME], line[80];
                cl_name(version, (const char *)b + HEAD + 4, NAME);
                put(put(put_number(line, k + 1), " "), version);
                say_text("hosts ", line);
            }
    }
}
