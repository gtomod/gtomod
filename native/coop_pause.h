// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// While the game stands still, in the pause menu, in photo mode or while it loads, VISE calls nobody, and friends would take us
// for gone after GONE_MS. So a small thread of our own goes on for that time: it answers them, passes on between them what they
// say, and keeps it for our scripts, who get it in the same order once the game goes on. Friends are told "pause 1" and "pause 0".
//
// The thread and the game are never in here at the same time. The game counts itself in with `inside`, the thread only tries:
// when the game is busy with us, it comes again later. It never speaks to VISE. Included by gto-coop.c.
//
//   scripts -> plugin   pauses on|off     off: as it was before this, friends drop out after a while

#define STALL_MS 700u       // without a frame for so long it steps in
#define PAUSE_MS 2000u      // and for so long it is a pause that friends are told of
#define PAUSE_MOST 1800000u // or a game that hangs would stay for good
#define PAUSE_LOOKS 15u     // ms
#define HELD 1048576u       // bytes of what was said meanwhile
#define HELD_LAST 16384u    // of these only for who came and who left
#define HELD_AT_ONCE 200u   // texts a frame, or the scripts would take long
#define HELD_OLD 3000u      // an explosion of that long ago is no news

static struct {
    int off, end, minding, minds, inside, told, full;
    void *thread;
    void(WIN *sleep)(uint32_t ms);
    uint32_t first, size, lines;
    uint8_t state[PLAYERS][CHANNELS], any; // the newest one counts, and the link has it
    char text[HELD];
} pauses;

static void pause_enter(void)
{
    __atomic_add_fetch(&pauses.inside, 1, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&pauses.minding, __ATOMIC_SEQ_CST)) // a moment: a few packets
        __builtin_ia32_pause();
}
static void pause_leave(void) { __atomic_sub_fetch(&pauses.inside, 1, __ATOMIC_SEQ_CST); }

static int pause_word(const char *text, const char *start)
{
    while (*start != 0)
        if (*text++ != *start++)
            return 0;
    return 1;
}

// Whether this has to wait: the thread hears it, or older ones are still here.
static int pause_holds(const char *text)
{
    if (!pauses.minds && pauses.first == pauses.size && !pauses.any)
        return 0;
    if (pause_word(text, "\"state ")) { // "state <slot> <channel> ...
        const uint32_t s = (uint32_t)(text[7] - '0');
        uint32_t c = 0;
        for (const char *t = text + 9; *t >= '0' && *t <= '9'; ++t)
            c = c * 10 + (uint32_t)(*t - '0');
        if (s < PLAYERS && c < CHANNELS)
            pauses.state[s][c] = 1, pauses.any = 1;
        return 1;
    }
    const uint32_t n = cl_length(text) + 1;
    if (pauses.first > HELD / 2) {
        cl_copy(pauses.text, pauses.text + pauses.first, pauses.size - pauses.first); // from its start on, so they may overlap
        pauses.size -= pauses.first;
        pauses.first = 0;
    }
    if (pauses.size + n + 4 > (pause_word(text, "\"event ") || pause_word(text, "\"bot ") ? HELD - HELD_LAST : HELD)) {
        if (!pauses.full++)
            log_line("pause: friends said more than we can keep, some of it is left out");
        return 1;
    }
    cl_put((uint8_t *)pauses.text + pauses.size, clock_ms, 4);
    cl_copy(pauses.text + pauses.size + 4, text, n);
    pauses.size += n + 4;
    ++pauses.lines;
    return 1;
}

static void pause_forget(void)
{
    pauses.first = pauses.size = pauses.lines = 0;
    pauses.any = 0;
    pauses.told = pauses.full = 0;
    cl_clear(pauses.state, sizeof(pauses.state));
}

// The game goes on. What has waited goes to the scripts, a part of it each frame, and at the end how everything is now.
static void pause_over(void)
{
    if (pauses.told) {
        pauses.told = 0;
        link_event(&mine, TO_ALL, "pause 0", 7);
        log_number("pause: the game goes on, friends stayed in, texts of theirs that waited: ", pauses.lines);
    }
    for (uint32_t i = 0; i < HELD_AT_ONCE && pauses.first < pauses.size; ++i) {
        const char *t = pauses.text + pauses.first + 4;
        const uint32_t age = (uint32_t)clock_ms - (uint32_t)cl_get((const uint8_t *)t - 4, 4);
        pauses.first += cl_length(t) + 5;
        if (age > HELD_OLD && pause_word(t, "\"event ") && (pause_word(t + 9, "boom ") || pause_word(t + 9, "shout ") || pause_word(t + 9, "pace ")))
            continue;
        say_now(t);
    }
    if (pauses.first < pauses.size)
        return;
    pauses.first = pauses.size = pauses.lines = 0;
    pauses.full = 0;
    if (!pauses.any)
        return;
    pauses.any = 0;
    for (uint32_t s = 0; s < PLAYERS; ++s)
        for (uint32_t c = 0; c < CHANNELS; ++c)
            if (pauses.state[s][c]) {
                pauses.state[s][c] = 0;
                if (mine.lengths[s][c] != 0 && (mine.role == HOST || mine.role == GUEST))
                    on_state(0, s, c, mine.states[s][c], mine.lengths[s][c]);
            }
}

static void pause_mind(uint64_t now, uint64_t since)
{
    if (mine_socket == NO_SOCKET || rep.file || (mine.role != HOST && mine.role != GUEST))
        return;
    clock_ms = now;
    mine.now = mate.l.now = now;
    receive(mine_socket, &mine);
    link_tick(&mine, now);
    if (mine.role != HOST && mine.role != GUEST)
        return;
    if (mate.on) {
        receive(mate.s, &mate.l);
        link_tick(&mate.l, now);
    }
    bots_tick();
    send_late();
    if (!pauses.told && now - since > PAUSE_MS) {
        pauses.told = 1;
        log_line("pause: the game stands still, we stay in touch with friends meanwhile");
        link_event(&mine, TO_ALL, "pause 1", 7);
    }
}
static uint32_t WIN pause_thread(void *none)
{
    (void)none;
    while (!__atomic_load_n(&pauses.end, __ATOMIC_SEQ_CST)) {
        pauses.sleep(PAUSE_LOOKS);
        const uint64_t since = __atomic_load_n(&seen_at, __ATOMIC_SEQ_CST), now = GetTickCount64();
        if (since == 0 || now < since + STALL_MS || now > since + PAUSE_MOST || __atomic_load_n(&pauses.off, __ATOMIC_SEQ_CST))
            continue;
        __atomic_store_n(&pauses.minding, 1, __ATOMIC_SEQ_CST);
        if (__atomic_load_n(&pauses.inside, __ATOMIC_SEQ_CST) == 0 && __atomic_load_n(&seen_at, __ATOMIC_SEQ_CST) == since) {
            pauses.minds = 1;
            pause_mind(now, since);
            pauses.minds = 0;
        }
        __atomic_store_n(&pauses.minding, 0, __ATOMIC_SEQ_CST);
    }
    return 0;
}
static void pause_start(void)
{
    static const uint16_t kernel[] = {'k', 'e', 'r', 'n', 'e', 'l', '3', '2', '.', 'd', 'l', 'l', 0};
    pause_forget();
    if (pauses.thread)
        return;
    void *k = LoadLibraryExW(kernel, 0, FROM_SYSTEM32);
    if (!k || !load_names() || !(*(void **)&pauses.sleep = GetProcAddress(k, "Sleep")) || !(pauses.thread = names.thread(0, 0, pause_thread, &pauses, 0, 0)))
        log_line("pause: no thread of our own, so friends drop out when the game stands still for long");
}
static void pause_end(void)
{
    if (!pauses.thread)
        return;
    __atomic_store_n(&pauses.end, 1, __ATOMIC_SEQ_CST);
    names.wait(pauses.thread, 5000);
    names.close(pauses.thread);
    pauses.thread = 0;
}
