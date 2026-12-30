// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// A zombie is no crime. Every change to the criminal profile of Jason and Lucia goes through two functions of the game.
// This small plugin stands in front of both, through VISE, and skips a change when the one it is about is a zombie of
// ours. So nothing is counted and the game shows nothing for it. Everything else goes to the game as it came.
//
// It does nothing by itself: the scripts of the mod (addons/profile.luau) tell it who the zombies are. It imports
// nothing, opens no files and has no network code. With another build of the game or without hooks in VISE it stays idle.
//
//   scripts -> plugin   "gto.profile"        "hello" | "on" | "off" | "all on" | "all off" | "add <32 hex digits>"
//   plugin  -> scripts  "gto.profile.says"   "ready <n>" (functions it stands in front of), "skipped <event> <times>",
//                                            "counted <event> <times>" (somebody who is no zombie)

#include "vise.h"

int _fltused = 0; // the linker asks for it as soon as there is a float

// Build 1.0.2.1: offsets from the start of the game image, and the first bytes there. VISE checks the bytes first.
#define SCORE_AT 0x0451CE00u  // (character, event, victim*)
#define AMOUNT_AT 0x0451CE40u // (character, event, amount): the copy for the partner, and the story
static const uint8_t score_start[] = {0x56, 0x57, 0x48, 0x83, 0xEC, 0x28, 0x4C, 0x89, 0xC6, 0x89, 0xD7, 0x89, 0x54, 0x24, 0x24};
static const uint8_t amount_start[] = {0x56, 0x48, 0x83, 0xEC, 0x30, 0xC5, 0xF8, 0x29, 0x74, 0x24, 0x20, 0xC5, 0xF8, 0x28, 0xF2, 0x89, 0xD6};

typedef void score_fn(uint64_t character, uint64_t event, const uint64_t *victim, uint64_t extra);
typedef void amount_fn(uint64_t character, uint64_t event, float amount);

static const vise_host_api_v1 *host;
static score_fn *score_original;
static amount_fn *amount_original;
static vise_handle_t score_hook, amount_hook, tick, subscription;
static int hooks;

#define LOAD(x) __atomic_load_n(&(x), __ATOMIC_ACQUIRE)
#define STORE(x, v) __atomic_store_n(&(x), (v), __ATOMIC_RELEASE)
#define ADD(x, v) __atomic_fetch_add(&(x), (v), __ATOMIC_ACQ_REL)

// The zombies, the oldest one makes room. The game calls from its own thread, so everything both sides use is atomic; a
// zombie read while it is being written matches nobody.
#define ZOMBIES 1024u
static uint64_t zombies[ZOMBIES][2];
static uint32_t zombie_count;
static int32_t on, everybody;
static uint64_t now_ms;

static int is_zombie(uint64_t a, uint64_t b)
{
    const uint32_t count = LOAD(zombie_count);
    const uint32_t used = count < ZOMBIES ? count : ZOMBIES;
    for (uint32_t i = 0; i < used; ++i)
        if (LOAD(zombies[i][0]) == a && LOAD(zombies[i][1]) == b)
            return 1;
    return 0;
}

static void add_zombie(uint64_t a, uint64_t b)
{
    if ((a == 0 && b == 0) || is_zombie(a, b))
        return;
    const uint32_t at = zombie_count % ZOMBIES;
    STORE(zombies[at][0], 0);
    STORE(zombies[at][1], b);
    STORE(zombies[at][0], a);
    // Past the first round the count only has to stay above ZOMBIES.
    STORE(zombie_count, zombie_count + 1 == 0 ? ZOMBIES : zombie_count + 1);
}

// What happened, for the log of the mod.
#define NOTES 32u
typedef struct note {
    uint32_t event, skipped, counted;
} note;
static note notes[NOTES];

static void take_note(uint32_t event, int skipped)
{
    for (uint32_t i = 0; i < NOTES; ++i) {
        uint32_t empty = 0;
        if (LOAD(notes[i].event) == event ||
            __atomic_compare_exchange_n(&notes[i].event, &empty, event, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE) || empty == event) {
            if (skipped)
                ADD(notes[i].skipped, 1);
            else
                ADD(notes[i].counted, 1);
            return;
        }
    }
}

// When the two are together, the other one gets a copy of the same change a moment later, without the victim.
#define COPIES 16u
#define COPY_WITHIN 1000u
static uint64_t copies[COPIES]; // event << 32 | the low half of the character
static uint64_t copy_until[COPIES];
static uint32_t next_copy;

static void expect_copy(uint32_t character, uint32_t event)
{
    const uint32_t at = ADD(next_copy, 1) % COPIES;
    STORE(copy_until[at], LOAD(now_ms) + COPY_WITHIN);
    STORE(copies[at], (uint64_t)event << 32 | character);
}

static int is_copy(uint32_t character, uint32_t event)
{
    for (uint32_t i = 0; i < COPIES; ++i) {
        uint64_t one = LOAD(copies[i]);
        if (one != 0 && (uint32_t)(one >> 32) == event && (uint32_t)one != character && LOAD(now_ms) <= LOAD(copy_until[i]) &&
            __atomic_compare_exchange_n(&copies[i], &one, 0, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
            return 1;
    }
    return 0;
}

static void on_score(uint64_t character, uint64_t event, const uint64_t *victim, uint64_t extra)
{
    if (LOAD(on)) {
        const int known = victim != 0 && is_zombie(victim[0], victim[1]);
        const int skip = known || LOAD(everybody);
        take_note((uint32_t)event, skip);
        if (skip) {
            expect_copy((uint32_t)character, (uint32_t)event);
            return;
        }
    }
    score_original(character, event, victim, extra);
}

static void on_amount(uint64_t character, uint64_t event, float amount)
{
    if (LOAD(on) && is_copy((uint32_t)character, (uint32_t)event))
        return;
    amount_original(character, event, amount);
}

// Words ------------------------------------------------------------------------------------------

static uint32_t length(const char *text)
{
    uint32_t n = 0;
    while (text[n] != 0)
        ++n;
    return n;
}

static vise_str_view_t view(const char *text)
{
    vise_str_view_t v;
    v.data = text;
    v.len = length(text);
    return v;
}

static char *put(char *at, const char *text)
{
    while (*text != 0)
        *at++ = *text++;
    *at = 0;
    return at;
}

static char *put_number(char *at, uint32_t value, uint32_t base, uint32_t digits)
{
    char back[16];
    uint32_t n = 0;
    do {
        back[n++] = "0123456789ABCDEF"[value % base];
        value /= base;
    } while (value != 0 || n < digits);
    while (n > 0)
        *at++ = back[--n];
    *at = 0;
    return at;
}

static void say(const char *text)
{
    host->emit_event(host->ctx, view("gto.profile.says"), view(text), VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

static void say_ready(void)
{
    char text[32];
    put(put_number(put(text, "\"ready "), (uint32_t)hooks, 10, 1), "\"");
    say(text);
}

static void say_note(const char *what, uint32_t event, uint32_t times)
{
    char text[64];
    char *at = put(put(text, "\""), what);
    at = put(put_number(at, event, 16, 8), " ");
    put(put_number(at, times, 10, 1), "\"");
    say(text);
}

static int is(vise_str_view_t got, const char *text)
{
    if (got.len != length(text))
        return 0;
    for (size_t i = 0; i < got.len; ++i)
        if (got.data[i] != text[i])
            return 0;
    return 1;
}

static int digit(char c)
{
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

// "add " and the 16 bytes of the zombie's handle, as they lie in memory
static void add_from(vise_str_view_t got)
{
    uint64_t half[2] = {0, 0};
    for (uint32_t i = 0; i < 16; ++i) {
        const int high = digit(got.data[5 + i * 2]), low = digit(got.data[6 + i * 2]);
        if (high < 0 || low < 0)
            return;
        half[i / 8] |= (uint64_t)(high << 4 | low) << (i % 8 * 8);
    }
    add_zombie(half[0], half[1]);
}

static void VISE_CALL on_word(void *user, vise_str_view_t name, vise_str_view_t got)
{
    (void)user;
    (void)name;
    if (is(got, "\"hello\""))
        say_ready();
    else if (is(got, "\"on\""))
        STORE(on, 1);
    else if (is(got, "\"off\""))
        STORE(on, 0);
    else if (is(got, "\"all on\""))
        STORE(everybody, 1);
    else if (is(got, "\"all off\""))
        STORE(everybody, 0);
    else if (got.len == 38 && got.data[1] == 'a' && got.data[4] == ' ')
        add_from(got);
}

static void VISE_CALL on_tick(void *user, double dt)
{
    (void)user;
    if (dt > 0 && dt < 10)
        STORE(now_ms, now_ms + (uint64_t)(dt * 1000.0 + 0.5));
    for (uint32_t i = 0; i < NOTES; ++i) {
        const uint32_t event = LOAD(notes[i].event);
        if (event == 0)
            break;
        const uint32_t skipped = __atomic_exchange_n(&notes[i].skipped, 0, __ATOMIC_ACQ_REL);
        const uint32_t counted = __atomic_exchange_n(&notes[i].counted, 0, __ATOMIC_ACQ_REL);
        if (skipped)
            say_note("skipped ", event, skipped);
        if (counted)
            say_note("counted ", event, counted);
    }
}

static int stand_before(uint64_t at, void *mine, void **original, const uint8_t *start, uint32_t bytes, vise_handle_t *hook)
{
    vise_hook_desc_v1 desc;
    desc.size = sizeof(desc);
    desc.flags = 0;
    desc.target_rva = at;
    desc.detour = mine;
    desc.original = original;
    desc.expected = start;
    desc.expected_len = bytes;
    desc.reserved = 0;
    return host->register_hook(host->ctx, &desc, hook) == VISE_OK;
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
    info->name = view("gto-profile");
    info->version = view("1.0.0");
    info->author = view("The GTO Team");
    if (api->abi_minor < 6 || api->size < offsetof(vise_host_api_v1, unregister_hook) + sizeof(void *))
        return VISE_OK; // no hooks in this VISE: the scripts get no answer and go on without
    host = api;
    // The way to the original is there before a hook goes live, so both may run from here on.
    if (stand_before(SCORE_AT, (void *)&on_score, (void **)&score_original, score_start, sizeof(score_start), &score_hook)) {
        hooks = 1;
        if (stand_before(AMOUNT_AT, (void *)&on_amount, (void **)&amount_original, amount_start, sizeof(amount_start), &amount_hook))
            hooks = 2;
    }
    api->subscribe_event(api->ctx, view("gto.profile"), &on_word, 0, &subscription);
    api->register_tick(api->ctx, &on_tick, 0, &tick);
    return VISE_OK;
}

// VISE has taken the hooks out by now. A call that is still inside finds everything as it was.
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *api)
{
    (void)api;
    STORE(on, 0);
}
