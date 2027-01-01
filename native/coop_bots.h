// Bots: up to three players who aren't real, each with a connection of its own over the network of your own PC, so that the way in,
// the packets and the texts are those of real friends. They need no code: they take the game's secret number from this file's memory,
// and nothing they send or hear leaves this PC. What they do is up to the scripts, which speak for them:
//   scripts -> plugin   bot <1-3> come <name> | bot <1-3> go | bot <1-3> state <channel> <text> | bot <1-3> event <slot> <text>
//   plugin -> scripts   bot <1-3> in <slot> | bot <1-3> gone | bot <1-3> event <from> <text>
// What the others say of themselves isn't handed on: the scripts know it already.

#define BOTS 3u
static struct { int on; socket_t s; link l; } bots[BOTS];

static uint32_t bot_of(const void *user) { return (uint32_t)(uintptr_t)user; }
static void bot_says(uint32_t i, const char *what, int64_t number, const char *text, uint32_t length)
{
    char b[LINE], *p = put(put_number(put(b, "\"bot "), i + 1), " ");
    p = put(p, what);
    if (number >= 0)
        p = put_number(put(p, " "), number);
    if (length != 0) {
        p = put(p, " ");
        cl_copy(p, text, length);
        p += length;
    }
    put(p, "\"");
    say(b);
}
static void bot_send(void *user, address to, const uint8_t *b, uint32_t n) { send_maybe(bots[bot_of(user)].s, to, b, n); }
static void bot_who(void *user, uint32_t slot, const char *name) { (void)user, (void)slot, (void)name; }
static void bot_left(void *user, uint32_t slot) { (void)user, (void)slot; }
static void bot_state(void *user, uint32_t slot, uint32_t channel, const char *text, uint32_t length) { (void)user, (void)slot, (void)channel, (void)text, (void)length; }
static void bot_event(void *user, uint32_t slot, const char *text, uint32_t length)
{
    if (length < TEXT)
        bot_says(bot_of(user), "event", slot, text, length);
}
static void bot_in(void *user, uint32_t slot) { bot_says(bot_of(user), "in", slot, 0, 0); }
static void bot_over(void *user, uint32_t reason) { (void)reason; bot_says(bot_of(user), "gone", -1, 0, 0); }

static void bot_stop(uint32_t i)
{
    if (!bots[i].on)
        return;
    link_close(&bots[i].l);
    forget_late(bots[i].s);
    win.close(bots[i].s);
    bots[i].on = 0;
}
static void bots_stop(void)
{
    for (uint32_t i = 0; i < BOTS; ++i)
        bot_stop(i);
}
static void bot_come(uint32_t i, words *w)
{
    char name[NAME];
    bot_stop(i);
    word_of(name, w, 1);
    if (mine.role != HOST || (bots[i].s = open_socket(0, 1)) == NO_SOCKET) {
        bot_says(i, "gone", -1, 0, 0);
        return;
    }
    const outside out = {(void *)(uintptr_t)i, bot_send, bot_who, bot_left, bot_state, bot_event, bot_in, bot_over, 0};
    const address here = {0x7F000001u, mine_port};
    bots[i].on = 1;
    link_join(&bots[i].l, out, here, mine_version, name, mine.secret, (uint32_t)chance(4), clock_ms);
}
static void bot_word(words *w)
{
    int64_t which, a;
    const char *t;
    if (!number(w, &which) || which < 1 || which > (int64_t)BOTS)
        return;
    const uint32_t i = (uint32_t)which - 1, n = next_word(w, &t);
    if (is(t, n, "come")) {
        bot_come(i, w);
    } else if (is(t, n, "go")) {
        bot_stop(i);
    } else if (bots[i].on && (is(t, n, "state") || is(t, n, "event")) && number(w, &a) && a >= 0 && a <= TO_ALL) {
        const int state = is(t, n, "state");
        const char *text;
        const uint32_t length = rest(w, &text);
        if (state)
            link_state(&bots[i].l, (uint32_t)a, text, length);
        else if (!link_event(&bots[i].l, (uint32_t)a, text, length))
            log_number("bots: too much to send at once, bot ", i + 1);
    }
}
static void bots_tick(void)
{
    for (uint32_t i = 0; i < BOTS; ++i)
        if (bots[i].on)
            bots[i].l.now = clock_ms;
    for (uint32_t i = 0; i < BOTS; ++i)
        if (bots[i].on) {
            receive(bots[i].s, &bots[i].l);
            if (bots[i].l.role == OFF)
                bot_stop(i);
            else
                link_tick(&bots[i].l, clock_ms);
        }
}
