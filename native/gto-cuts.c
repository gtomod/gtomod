// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Takes an arm, a leg, the head or a half off one of our own characters while it walks. The game's own way of taking a limb
// off is made for the game's people. Ours are one mesh each, cut beforehand at every place where something may come off, with
// both ends closed and no point that hangs on both sides. So it is enough that the bones of what is off have no size.
//
// Skin just below a cut that would move with the bone above it hangs on a small bone instead, which goes with that one and
// belongs to what comes off. Here that is the "helper". The helper and all bones from the next joint on go to the helper's
// place without a size. The bone above stays as the game has it, and so does the stump. This is written into the pose after the game has
// brought the record up to date, like the limbs of gto-pieces.c, each time and for each finer or simpler body the game takes.
//
// It does what it is told: whether somebody is one of ours, and may lose something, the scripts know.
//
//   scripts -> plugin   "gto.cuts"        "hello" | "off <32 hex digits> <part>" | "forget <hex>"
//   plugin  -> scripts  "gto.cuts.says"   "ready 1" | "ready 0" | "off <hex> <part> <places without a size for it>" | "no <hex> <why>" |
//                                         "shares <hex> <part>" (the helper has no place of its own: a ring of skin may stay) | "fault"
//
// The parts are those of gto-limbs.c as far as our models are cut: 1 head, 4 and 5 left forearm and arm, 7 and 8 the right ones,
// 10 and 11 left shin and leg, 13 and 14 the right ones. And 15 the upper half, 16 the lower one. Several may be off one body.
// The same cuts show what flies off: gto-pieces.c draws only such a part of a stand-in.

#include "gto-bodies.h"

#define MOST_PEOPLE 32u
#define CUTS 17u
#define UPPER 15u
#define LOWER 16u
#define MOST_CUT 2048u // places of one body
#define TRIES 20u
#define TRY_EVERY 0.5 // seconds

typedef struct {
    const char *helper, *below;
} cut;

static const cut cuts[CUTS] = {
    [1] = {"bm_neck0", "skel_neck1"},
    [4] = {"rb_l_wrist03", "skel_l_hand"},
    [5] = {"rb_l_shoulder02", "skel_l_forearm"},
    [7] = {"rb_r_wrist03", "skel_r_hand"},
    [8] = {"rb_r_shoulder02", "skel_r_forearm"},
    [10] = {"bm_l_calf", "skel_l_foot"},
    [11] = {"rb_l_thigh02", "skel_l_calf"},
    [13] = {"bm_r_calf", "skel_r_foot"},
    [14] = {"rb_r_thigh02", "skel_r_calf"},
    [UPPER] = {"bm_spine1", "skel_spine1"},
    [LOWER] = {"skel_spine0", 0}, // all that is not the upper half
};

// What takes more with it comes first: a hand goes where the arm goes.
static const uint8_t in_turn[] = {UPPER, LOWER, 1, 5, 8, 11, 14, 4, 7, 10, 13};

// Read by the game's threads from `person` on while that is not 0; changed only while it is 0 and nobody is at it.
typedef struct {
    _Alignas(16) uint64_t handle[2];
    uint32_t used, off, shares; // a bit for each part
    uint64_t person;
    int32_t readers;
    uint8_t *skeleton;
    uint32_t bones;
    int32_t slots;
    int16_t map[MOST_BONES]; // the place of each bone when this was learned
    uint32_t each[CUTS];     // how many places each part takes along
    int16_t goes_to[CUTS];   // a place
    uint32_t count, written;
    int16_t slot[MOST_CUT];
    uint8_t part[MOST_CUT];
    float before[MOST_CUT][PLACE], wrote[CUTS][3];
} person_cut;

static const vise_host_api_v1 *host;
static vise_handle_t subscription, ticking;
static person_cut people[MOST_PEOPLE];
static uint32_t set[WORDS], more[WORDS];
static uint8_t kept_too[MOST_CUT], taken[MOST_CUT];
static int32_t fault;
static int said_fault;
static uint32_t tries;
static double since_try;

static char *put(char *at, const char *text)
{
    while (*text != 0)
        *at++ = *text++;
    return at;
}

static char *put_number(char *at, uint32_t value)
{
    char back[12];
    uint32_t n = 0;
    do {
        back[n++] = (char)('0' + value % 10);
        value /= 10;
    } while (value != 0);
    while (n > 0)
        *at++ = back[--n];
    return at;
}

static void say(const char *text, const char *end)
{
    static const char name[] = "gto.cuts.says";
    const vise_str_view_t to = {name, sizeof(name) - 1}, what = {text, (size_t)(end - text)};
    host->emit_event(host->ctx, to, what, VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

static void say_all(const char *text)
{
    const char *end = text;
    while (*end != 0)
        ++end;
    say(text, end);
}

static char *put_handle(char *at, const uint64_t *handle)
{
    for (uint32_t i = 0; i < 32; ++i)
        *at++ = "0123456789abcdef"[handle[i / 16] >> (i % 16 / 2 * 8 + (i % 2 == 0 ? 4 : 0)) & 15];
    return at;
}

static void refuse(const uint64_t *handle, const char *why)
{
    char text[80];
    say(text, put(put(put_handle(put(text, "\"no "), handle), " "), why));
}

// Bones --------------------------------------------------------------------------------------------

static int bit(const uint32_t *list, uint32_t i)
{
    return (int)(list[i / 32u] >> i % 32u & 1u);
}

// The bones of a part, a bit for each, and the one whose place they go to. False when there is no such part, here or at all.
int cuts_bones(const frame *f, uint32_t part, uint32_t *out, int32_t *root)
{
    int32_t helper = -1, below = -1;
    const uint32_t words = (f->bones + 31u) / 32u;
    if (part >= CUTS || cuts[part].helper == 0)
        return 0;
    if (part == LOWER) {
        if (!pieces_bones(f, cuts[LOWER].helper, more, &helper) || !cuts_bones(f, UPPER, out, &below))
            return 0;
        for (uint32_t i = 0; i < words; ++i)
            out[i] = ~out[i];
        *root = helper;
        return 1;
    }
    if (!pieces_bones(f, cuts[part].below, out, &below))
        return 0;
    if (pieces_bones(f, cuts[part].helper, more, &helper))
        for (uint32_t i = 0; i < words; ++i)
            out[i] |= more[i];
    *root = helper >= 0 && f->slot[helper] >= 0 && f->slot[helper] < f->slots ? helper : below;
    return 1;
}

static int fits(const person_cut *p, const frame *f)
{
    if (f->at != p->skeleton || f->bones != p->bones || f->slots != p->slots)
        return 0;
    for (uint32_t i = 0; i < f->bones; ++i)
        if (f->slot[i] != p->map[i])
            return 0;
    return 1;
}

// Which places go where. False when one of the parts is not there.
static int learn(person_cut *p, const frame *f)
{
    p->skeleton = 0;
    p->count = p->written = 0;
    p->shares = 0;
    for (int32_t i = 0; i < f->slots; ++i)
        taken[i] = 0;
    for (uint32_t n = 0; n < sizeof(in_turn); ++n) {
        const uint32_t part = in_turn[n];
        int32_t root = -1;
        if ((p->off >> part & 1u) == 0)
            continue;
        if (!cuts_bones(f, part, set, &root) || f->slot[root] < 0 || f->slot[root] >= f->slots)
            return 0;
        // Bones may share a place. One that somebody else needs as well stays, or the stump would go too.
        for (int32_t i = 0; i < f->slots; ++i)
            kept_too[i] = 0;
        for (uint32_t i = 0; i < f->bones; ++i)
            if (!bit(set, i) && f->slot[i] >= 0 && f->slot[i] < f->slots)
                kept_too[f->slot[i]] = 1;
        p->goes_to[part] = f->slot[root];
        p->each[part] = 0;
        for (uint32_t i = 0; i < f->bones; ++i) {
            const int16_t slot = f->slot[i];
            if (!bit(set, i) || slot < 0 || slot >= f->slots || kept_too[slot])
                continue;
            kept_too[slot] = 1; // counted
            ++p->each[part];
            if (taken[slot])
                continue; // off already, with more
            taken[slot] = 1;
            p->part[p->count] = (uint8_t)part;
            p->slot[p->count++] = slot;
        }
        if (p->each[part] == 0)
            return 0;
        const int32_t helper = pieces_slot(f, cuts[part].helper);
        if (helper < 0 || !taken[helper])
            p->shares |= 1u << part;
    }
    for (uint32_t i = 0; i < f->bones; ++i)
        p->map[i] = f->slot[i];
    p->bones = f->bones;
    p->slots = f->slots;
    p->skeleton = f->at;
    return 1;
}

// The pose -----------------------------------------------------------------------------------------

// Where the game made no new pose, the one that is there is cut already. What bends arms and backs needs it whole.
static void make_whole(person_cut *p, const frame *f)
{
    for (uint32_t i = 0; i < p->count && p->written; ++i) {
        float *const at = f->places + (uint32_t)p->slot[i] * PLACE;
        const float *const wrote = p->wrote[p->part[i]];
        if (at[8] == 0 && at[9] == 0 && at[10] == 0 && at[4] == wrote[0] && at[5] == wrote[1] && at[6] == wrote[2])
            for (uint32_t k = 4; k < PLACE; ++k)
                at[k] = p->before[i][k];
    }
    p->written = 0;
}

static void take_off(person_cut *p, const frame *f)
{
    for (uint32_t part = 0; part < CUTS; ++part)
        if (p->off >> part & 1u)
            for (uint32_t k = 0; k < 3; ++k)
                p->wrote[part][k] = f->places[(uint32_t)p->goes_to[part] * PLACE + 4 + k];
    for (uint32_t i = 0; i < p->count; ++i) {
        float *const at = f->places + (uint32_t)p->slot[i] * PLACE;
        for (uint32_t k = 0; k < PLACE; ++k)
            p->before[i][k] = at[k];
        for (uint32_t k = 0; k < 3; ++k) {
            at[4 + k] = p->wrote[p->part[i]][k];
            at[8 + k] = 0;
        }
    }
    p->written = 1;
}

// On the game's own threads, one at a time for one body (gto-bodies.c). First before arms and backs are bent, then after it.
void cuts_record(uint8_t *person, int before)
{
    if (LOAD(fault))
        return;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i) {
        person_cut *const p = &people[i];
        if (LOAD(p->person) != (uint64_t)person)
            continue;
        __atomic_add_fetch(&p->readers, 1, __ATOMIC_SEQ_CST);
        __try {
            frame f;
            if (__atomic_load_n(&p->person, __ATOMIC_SEQ_CST) == (uint64_t)person && pieces_open(person, &f) && fits(p, &f)) {
                if (before)
                    make_whole(p, &f);
                else
                    take_off(p, &f);
            }
        } __except (1) {
            STORE(fault, 1);
        }
        __atomic_sub_fetch(&p->readers, 1, __ATOMIC_SEQ_CST);
        return;
    }
}

int cuts_busy(void)
{
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (LOAD(people[i].person) != 0)
            return 1;
    return 0;
}

// The scripts' side --------------------------------------------------------------------------------

static void quiet(person_cut *p)
{
    __atomic_store_n(&p->person, 0, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&p->readers, __ATOMIC_SEQ_CST) > 0)
        __builtin_ia32_pause();
}

static void let_go(person_cut *p)
{
    quiet(p);
    p->used = 0;
    p->off = 0;
    p->skeleton = 0;
}

static person_cut *find(const uint64_t *handle)
{
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (people[i].used && people[i].handle[0] == handle[0] && people[i].handle[1] == handle[1])
            return &people[i];
    return 0;
}

// 1 all is off that should be, 0 they are gone, -1 a part is not there (now: a simpler body may still be coming), -2 a fault.
static int look_after(person_cut *p)
{
    __try {
        frame f;
        uint8_t *const person = pieces_person(p->handle);
        if (person == 0 || !pieces_open(person, &f))
            return 0;
        if ((uint64_t)person == p->person && fits(p, &f))
            return 1;
        quiet(p);
        if (!learn(p, &f))
            return -1;
        __atomic_store_n(&p->person, (uint64_t)person, __ATOMIC_SEQ_CST);
        return 1;
    } __except (1) {
        STORE(fault, 1);
        return -2;
    }
}

static void take(const uint64_t *handle, uint32_t part)
{
    if (!pieces_ready() || LOAD(fault)) {
        refuse(handle, LOAD(fault) ? "fault\"" : "game\"");
        return;
    }
    person_cut *p = find(handle);
    for (uint32_t i = 0; i < MOST_PEOPLE && p == 0; ++i)
        if (!people[i].used)
            p = &people[i];
    if (p == 0) {
        refuse(handle, "room\"");
        return;
    }
    const uint32_t was = p->used ? p->off : 0, both = 1u << UPPER | 1u << LOWER;
    if (part >= CUTS || cuts[part].helper == 0 || ((was | 1u << part) & both) == both) { // nothing would be left
        refuse(handle, "part\"");
        return;
    }
    if ((was >> part & 1u) == 0) {
        quiet(p);
        p->handle[0] = handle[0];
        p->handle[1] = handle[1];
        p->used = 1;
        p->off = was | 1u << part;
        p->skeleton = 0;
    }
    const int done = look_after(p);
    if (done == 1) {
        char text[80];
        say(text, put(put_number(put(put_number(put(put_handle(put(text, "\"off "), handle), " "), part), " "), p->each[part]), "\""));
        if (p->shares >> part & 1u)
            say(text, put(put_number(put(put_handle(put(text, "\"shares "), handle), " "), part), "\""));
        return;
    }
    refuse(handle, done == 0 ? "gone\"" : done == -1 ? "part\"" : "fault\"");
    p->off = was; // what was off before stays off
    if (was == 0 || done == 0)
        let_go(p);
    else if (done == -1)
        look_after(p);
}

static void VISE_CALL on_tick(void *user, double seconds)
{
    (void)user;
    if (tries > 0 && !pieces_ready()) {
        since_try += seconds;
        if (since_try >= TRY_EVERY) {
            since_try = 0;
            --tries;
            pieces_find();
            if (pieces_ready())
                say_all("\"ready 1\"");
        }
    }
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (people[i].used && (LOAD(fault) || !pieces_ready() || look_after(&people[i]) == 0))
            let_go(&people[i]);
    if (LOAD(fault) && !said_fault) {
        said_fault = 1;
        say_all("\"fault\"");
    }
}

static void VISE_CALL on_word(void *user, vise_str_view_t name, vise_str_view_t got)
{
    (void)user;
    (void)name;
    _Alignas(16) uint64_t handle[2];
    if (pieces_begins(got, "\"hello\"")) {
        if (!pieces_ready())
            pieces_find();
        tries = pieces_ready() ? 0 : TRIES;
        since_try = 0;
        say_all(pieces_ready() && !LOAD(fault) ? "\"ready 1\"" : "\"ready 0\"");
    } else if (pieces_begins(got, "\"off ") && pieces_handle(got, 5, handle)) {
        size_t at = 37;
        int32_t part;
        if (pieces_number(got, &at, &part) && at + 1 == got.len && got.data[at] == '"' && part >= 0)
            take(handle, (uint32_t)part);
    } else if (pieces_begins(got, "\"forget ") && pieces_handle(got, 8, handle) && got.len == 41 && got.data[40] == '"') {
        person_cut *const p = find(handle);
        if (p != 0)
            let_go(p);
    }
}

void cuts_start(const vise_host_api_v1 *api)
{
    static const char name[] = "gto.cuts";
    const vise_str_view_t words = {name, sizeof(name) - 1};
    host = api;
    api->subscribe_event(api->ctx, words, &on_word, 0, &subscription);
    api->register_tick(api->ctx, &on_tick, 0, &ticking);
}

void cuts_end(void)
{
    tries = 0;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        let_go(&people[i]);
}
