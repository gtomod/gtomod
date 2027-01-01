// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Codes of 7 digits, by way of our meeting server (its program is worker.js, and it says what it keeps: nothing on a disk). The
// host leaves a note there with the ways to reach this game, as invite codes, and gets the digits. The friend takes the note, leaves a
// reply code with the way back, and the host picks that up. Then both send at once, so that neither router needs an open port, and
// the game itself goes straight from one PC to the other. It is the same as in coop_around.h, without passing codes by hand.
//
// A note holds up to three ways: how the host looks from outside, the outside address with our own port (it may be open), and the
// address in the host's own network (for a friend in the same house). The friend's game tries all of them at once.
// Included by gto-coop.c.

#define MEET_WAIT 3000u    // between two looks for replies
#define MEET_LATER 6000u   // after ten minutes
#define MEET_FULL 20000u   // when nobody fits in any more; the server forgets us after 60 s
#define MEET_PATIENCE 40000u
#define MEET_TRIES 3u

enum { M_OFF, M_HOST, M_GUEST };
enum { J_NONE, J_OPEN, J_WAIT, J_FIND, J_REPLY, J_SHUT };
static struct {
    int role, busy, reopen, not_kept, waits_clip; // busy: which question is on its way. waits_clip: the long code waits until the digits are here
    void *thread;
    volatile int32_t done;
    uint32_t status, many, tries;
    uint64_t next, began;
    uint16_t own;                         // the host's own port, as the note has it
    char server[64], note[80], digits[8], token[40], gone[40]; // gone: a game that ended, to be told to the server
    char page[16], body[140], name[NAME], reply[CODE];
    uint8_t answer[300];
    web w;
} meet;

static int seven(const char *t, uint32_t n, char *to) // the first 7 digits that stand alone, also as 123 4567
{
    for (uint32_t i = 0; i < n; ++i) {
        uint32_t k = i, many = 0;
        if (i > 0 && ((t[i - 1] >= '0' && t[i - 1] <= '9') || t[i - 1] == '.' || t[i - 1] == ':'))
            continue;
        for (; k < n && many < 8; ++k) {
            if (t[k] >= '0' && t[k] <= '9') {
                if (many < 7)
                    to[many] = t[k];
                ++many;
            } else if (many != 3 || (t[k] != ' ' && t[k] != '-') || k + 1 >= n || t[k + 1] < '0' || t[k + 1] > '9')
                break;
        }
        if (many == 7 && to[0] != '0') {
            to[7] = 0;
            return 1;
        }
    }
    return 0;
}

static uint32_t WIN meet_ask(void *user)
{
    (void)user;
    meet.status = web_ask(&meet.w, meet.server, meet.page, meet.body, meet.answer, sizeof(meet.answer) - 1, &meet.many);
    __atomic_store_n(&meet.done, 1, __ATOMIC_RELEASE);
    return 0;
}
static void meet_send(int job, const char *page)
{
    put(meet.page, page);
    meet.busy = job;
    meet.done = 0;
    if (!load_names() || !(meet.thread = names.thread(0, 0, meet_ask, 0, 0, 0))) {
        meet.busy = J_NONE;
        meet.next = clock_ms + 10000;
    }
}
static int meet_on(void) { return meet.server[0] != 0; }

static void meet_stop(void)
{
    if (meet.role == M_HOST && meet.token[0] != 0)
        put(meet.gone, meet.token);
    meet.role = M_OFF;
    meet.note[0] = meet.digits[0] = meet.token[0] = meet.reply[0] = 0;
    meet.waits_clip = meet.reopen = 0;
}
static void meet_guest_stop(void)
{
    if (meet.role == M_GUEST)
        meet_stop();
}

// The host ----------------------------------------------------------------------------------------

static void meet_begin(void)
{
    meet_stop();
    if (mine.role != HOST || mine_port == 0 || !meet_on())
        return;
    meet.role = M_HOST;
    meet.tries = 0;
    meet.next = 0;
    meet.began = clock_ms;
    meet.waits_clip = 1;
}
static void meet_note(address seen) // now the ways to us are known
{
    char *p = meet.note;
    const address open = {seen.ip, mine_port}, house = {own_address(), mine_port};
    if (meet.role != M_HOST || meet.note[0] != 0)
        return;
    code_write_as(p, seen, mine.secret, C_ASKS_REPLY);
    code_write(put(p + CODE - 1, " "), open, mine.secret);
    if (at_home(house.ip))
        code_write(put(p + 2 * CODE - 1, " "), house, mine.secret);
}
static void meet_failed(void)
{
    log_line("meeting: no digits from the meeting server, the long code has to do");
    say("\"no digits\"");
    meet.waits_clip = 0;
    if (invite[0] != 0 && write_clip(invite))
        say("\"copied\"");
}
static void meet_opened(void)
{
    char *t = (char *)meet.answer, was[8];
    put(was, meet.digits);
    if (meet.many != 40 || t[7] != ' ' || !seven(t, 7, meet.digits))
        return;
    t[40] = 0;
    put(meet.token, t + 8);
    meet.waits_clip = 0;
    if (is(was, cl_length(was), meet.digits))
        return; // the same as before the server forgot us
    log_line("meeting: the digits are here");
    say_text("digits ", meet.digits);
    if (write_clip(meet.digits))
        say("\"copied\"");
}
static void meet_replies(void)
{
    const char *t = (const char *)meet.answer;
    for (uint32_t i = 0; i + CODE - 1 <= meet.many; i += CODE) {
        address at;
        uint64_t secret;
        if (code_read(t + i, CODE - 1, &at, &secret) == C_REPLY && secret == mine.secret) {
            log_line("meeting: a friend has our digits, knocking at their router");
            around_knock(at);
            say("\"knocks\"");
        }
    }
}

// The friend --------------------------------------------------------------------------------------

static void meet_find(const char *digits, const char *name)
{
    meet.role = M_GUEST;
    meet.tries = 0;
    meet.next = 0;
    put(meet.digits, digits);
    cl_copy(meet.name, name, NAME);
}
static void meet_guest_over(const char *why)
{
    meet_stop();
    stop();
    fail(why);
}
static void meet_found(void)
{
    address at[3] = {{0, 0}, {0, 0}, {0, 0}};
    uint64_t secret = 0, other;
    char version[NAME];
    for (uint32_t i = 0; i < 3 && (i + 1) * CODE - 1 <= meet.many; ++i)
        if (!code_read((const char *)meet.answer + i * CODE, CODE - 1, &at[i], i == 0 ? &secret : &other) || (i > 0 && other != secret)) {
            meet_guest_over("digits");
            return;
        }
    if (at[0].ip == 0) {
        meet_guest_over("digits");
        return;
    }
    const uint32_t own = own_address();
    if (at[2].ip != 0 && at[2].ip >> 16 != own >> 16) // of another house
        at[2].ip = 0;
    meet.own = at[1].port;
    log_line("meeting: the host is found, trying every way to them");
    cl_copy(version, mine_version, NAME);
    link_join(&mine, mine_outside, at[0], version, meet.name, secret, (uint32_t)chance(4), clock_ms);
    mine.also[0] = at[1], mine.also[1] = at[2];
    mine.patience = MEET_PATIENCE;
    around_start(A_GUEST); // for the way back
    around.secret = secret;
}
static void meet_seen(address at) // how we look from outside
{
    code_write_as(meet.reply, at, around.secret, C_REPLY);
    meet.next = 0;
    meet.tries = 0;
}
static void meet_in(void)
{
    if (meet.role != M_GUEST)
        return;
    // Only an address with the host's own port may be good another day.
    meet.not_kept = mine.peers[0].at.port != meet.own;
    log_line(is_shared(mine.peers[0].at.ip) ? "meeting: in, by the way within the house" : meet.not_kept ? "meeting: in, by a way that is only good for today" : "meeting: in, at the host's own port");
    around_stop();
    meet_stop();
}

// Both ---------------------------------------------------------------------------------------------

static int meet_full(void)
{
    uint32_t in = 0;
    for (uint32_t i = 1; i < PLAYERS; ++i)
        in += mine.peers[i].used != 0;
    return in == PLAYERS - 1;
}
static void meet_heard(int job)
{
    const uint32_t s = meet.status;
    if (job == J_SHUT)
        return;
    if (s != 200)
        log_number(job == J_OPEN ? "meeting: opening, the server said " : job == J_WAIT ? "meeting: waiting, the server said " : job == J_FIND ? "meeting: looking the digits up, the server said " : "meeting: the way back, the server said ", s);
    if (meet.role == M_HOST && job == J_OPEN) {
        if (s == 200)
            meet_opened();
        if (meet.token[0] != 0 && s == 200) {
            meet.reopen = 0;
            meet.tries = 0;
            meet.next = clock_ms + MEET_WAIT;
        } else {
            meet.next = clock_ms + (++meet.tries < MEET_TRIES ? 2000 : 6000 * (meet.tries < 10 ? meet.tries : 10));
            if (meet.tries == MEET_TRIES && meet.digits[0] == 0)
                meet_failed();
        }
    } else if (meet.role == M_HOST && job == J_WAIT) {
        if (s == 200)
            meet_replies();
        if (s == 404) { // the server was started anew. The same digits again
            meet.reopen = 1;
            meet.next = 0;
            meet.tries = 0;
            return;
        }
        meet.next = clock_ms + (meet_full() ? MEET_FULL : clock_ms - meet.began > 600000 ? MEET_LATER : MEET_WAIT);
    } else if (meet.role == M_GUEST && job == J_FIND) {
        if (s == 200)
            meet_found();
        else if (s == 404 || s == 400)
            meet_guest_over("digits");
        else if (s == 429)
            meet_guest_over("guesses");
        else if (++meet.tries >= MEET_TRIES)
            meet_guest_over("meeting");
        else
            meet.next = clock_ms + 1000;
    } else if (meet.role == M_GUEST && job == J_REPLY) {
        if (s == 200 || ++meet.tries >= MEET_TRIES)
            meet.reply[0] = 0;
        meet.next = clock_ms + 1000;
    }
}
static void meet_tick(void)
{
    if (meet.thread) {
        if (!__atomic_load_n(&meet.done, __ATOMIC_ACQUIRE))
            return;
        names.wait(meet.thread, 1000);
        names.close(meet.thread);
        meet.thread = 0;
        const int job = meet.busy;
        meet.busy = J_NONE;
        meet_heard(job);
        return;
    }
    if (meet.gone[0] != 0) {
        put(meet.body, meet.gone);
        meet.gone[0] = 0;
        meet_send(J_SHUT, "/1/shut");
        return;
    }
    if (meet.role == M_HOST && meet.token[0] != 0 && meet.next > clock_ms + MEET_LATER && !meet_full()) // somebody has left
        meet.next = clock_ms;
    if (meet.role == M_OFF || clock_ms < meet.next)
        return;
    if (meet.role == M_HOST && meet.note[0] != 0) {
        if (meet.token[0] != 0 && !meet.reopen) {
            put(meet.body, meet.token);
            meet_send(J_WAIT, "/1/wait");
        } else {
            char *p = put(meet.body, meet.note);
            if (meet.token[0] != 0)
                put(put(put(put(p, " "), meet.digits), " "), meet.token);
            meet_send(J_OPEN, "/1/open");
        }
    } else if (meet.role == M_GUEST && mine.role == OFF) {
        put(meet.body, meet.digits);
        meet_send(J_FIND, "/1/find");
    } else if (meet.role == M_GUEST && meet.reply[0] != 0) {
        put(put(put(meet.body, meet.digits), " "), meet.reply);
        meet_send(J_REPLY, "/1/reply");
    }
}
static void meet_over(void) // our code may be gone soon
{
    if (meet.thread) {
        names.wait(meet.thread, 15000);
        names.close(meet.thread);
        meet.thread = 0;
    }
    web_close(&meet.w);
}
