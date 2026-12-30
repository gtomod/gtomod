// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Backs that lean, a neck that bows, a jaw that opens and a head that swells, for the scripts of the mod (core/bones.luau).
// VISE can do that too, but only where no other mod got to the game's pose before it.
//
// It is done where the pose is finished, like the arms of gto-arms.c and after them. The lines to turn about are those of the
// body itself: from the left shoulder to the right one, and from the hips to the neck. What hangs on a bone goes along.
//
//   scripts -> plugin   "gto.leans"        "hello" | "set <32 hex digits> <what> <how much> <for how many ms>"
//   plugin  -> scripts  "gto.leans.says"   "ready 1" | "ready 0" | "fault"
//
// what: 0 the back, 1 the neck, both forward, 2 the neck to the right, 3 the jaw, all in hundredths of a degree; 4 the head's size
// in hundredths. Each is forgotten when its time is over.

#include "gto-bodies.h"

#define MOST_PEOPLE 64u
#define KINDS 5u
#define TRIES 20u
#define TRY_EVERY 0.5
#define DEGREES 0.0174532925f

enum { BACK, NECK, NECK_ASIDE, JAW, SIZE };
enum { ON_NECK = 1, ON_HEAD = 2, ON_JAW = 4 };

// Read by the game's threads from `person` on while that is not 0; changed only while it is 0 and nobody is at it. The amounts may
// change at any time.
typedef struct {
    _Alignas(16) uint64_t handle[2];
    uint32_t used;
    double left[KINDS]; // seconds
    uint64_t person;
    int32_t readers;
    uint8_t *skeleton;
    uint32_t bones;
    int32_t slots, hips, neck, left_arm, right_arm, back, head, jaw; // places
    float much[KINDS];
    uint32_t bent;
    float after[3][PLACE]; // the back, the head and the jaw as they were left
    uint32_t count;
    int16_t slot[MOST_KEPT], bone[MOST_KEPT]; // a place, and a bone that has it
    uint8_t on[MOST_KEPT];
    float before[MOST_KEPT][PLACE];
} leaning;

static const vise_host_api_v1 *host;
static vise_handle_t subscription, ticking;
static leaning people[MOST_PEOPLE];
static uint32_t all[WORDS], on_neck[WORDS], on_head[WORDS], on_jaw[WORDS];
static int32_t fault, busy; // busy: how many of them are in use
static int said_fault;
static uint32_t tries;
static double since_try;

static void say(const char *text)
{
    static const char name[] = "gto.leans.says";
    vise_str_view_t to = {name, sizeof(name) - 1}, what = {text, 0};
    while (text[what.len] != 0)
        ++what.len;
    host->emit_event(host->ctx, to, what, VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

// The pose ---------------------------------------------------------------------------------------

static float *place_of(const frame *f, int32_t slot)
{
    return f->places + (uint32_t)slot * PLACE;
}

static float times(const float *a, const float *b)
{
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}

static int one_long(float *a, float least, float most)
{
    const float is = root_of(times(a, a));
    if (!(is > least && is < most))
        return 0;
    for (uint32_t k = 0; k < 3; ++k)
        a[k] /= is;
    return 1;
}

// Sine and cosine of half an angle in hundredths of a degree, good enough up to a right angle.
static void half_of(float hundredths, float *sine, float *cosine)
{
    const float a = hundredths / 100.0f * DEGREES / 2, b = a * a;
    *sine = a * (1 - b / 6 * (1 - b / 20 * (1 - b / 42)));
    *cosine = 1 - b / 2 * (1 - b / 12 * (1 - b / 30));
}

// Turns what hangs on a bone about that bone.
static void turn(const leaning *r, const frame *f, uint8_t on, int32_t bone, const float *line, float hundredths)
{
    float q[4], sine;
    const float *const at = place_of(f, bone) + 4;
    const float about[3] = {at[0], at[1], at[2]};
    half_of(hundredths, &sine, &q[3]);
    for (uint32_t k = 0; k < 3; ++k)
        q[k] = line[k] * sine;
    for (uint32_t i = 0; i < r->count; ++i) {
        if (on != 0 && (r->on[i] & on) == 0)
            continue;
        float *const place = place_of(f, r->slot[i]), off[3];
        for (uint32_t k = 0; k < 3; ++k)
            off[k] = place[4 + k] - about[k];
        turned_by(q, off, off);
        turn_after(q, place, place);
        for (uint32_t k = 0; k < 3; ++k)
            place[4 + k] = about[k] + off[k];
    }
}

static void swell(const leaning *r, const frame *f, float size)
{
    const float *const at = place_of(f, r->head) + 4;
    const float about[3] = {at[0], at[1], at[2]};
    for (uint32_t i = 0; i < r->count; ++i) {
        if ((r->on[i] & ON_HEAD) == 0)
            continue;
        float *const place = place_of(f, r->slot[i]);
        for (uint32_t k = 0; k < 3; ++k) {
            place[4 + k] = about[k] + (place[4 + k] - about[k]) * size;
            place[8 + k] *= size;
        }
    }
}

static int fits(const leaning *r, const frame *f)
{
    if (f->at != r->skeleton || f->bones != r->bones || f->slots != r->slots)
        return 0;
    for (uint32_t i = 0; i < r->count; ++i)
        if (f->slot[r->bone[i]] != r->slot[i])
            return 0;
    return 1;
}

static void put_back(const leaning *r, const frame *f)
{
    for (uint32_t i = 0; i < r->count; ++i)
        for (uint32_t k = 0; k < PLACE; ++k)
            place_of(f, r->slot[i])[k] = r->before[i][k];
}

// Where the game made no new pose, the one that is there is bent already: back to what it was.
static void undo(leaning *r, const frame *f)
{
    if (!r->bent)
        return;
    r->bent = 0;
    const int32_t seen[3] = {r->back, r->head, r->jaw};
    for (uint32_t i = 0; i < 3; ++i)
        for (uint32_t k = 0; k < PLACE && seen[i] >= 0; ++k)
            if (place_of(f, seen[i])[k] != r->after[i][k])
                return;
    put_back(r, f);
}

static void lean(leaning *r, const frame *f)
{
    float much[KINDS], right[3], up[3], ahead[3], back[3], side[3];
    int any = 0;
    for (uint32_t i = 0; i < KINDS; ++i) {
        much[i] = ((volatile float *)r->much)[i];
        any |= much[i] != 0;
    }
    if (!any)
        return;
    for (uint32_t k = 0; k < 3; ++k) {
        right[k] = place_of(f, r->right_arm)[4 + k] - place_of(f, r->left_arm)[4 + k];
        up[k] = place_of(f, r->neck)[4 + k] - place_of(f, r->hips)[4 + k];
    }
    if (!one_long(up, 0.1f, 5))
        return;
    const float by = times(right, up);
    for (uint32_t k = 0; k < 3; ++k)
        right[k] -= up[k] * by;
    if (!one_long(right, 0.05f, 5))
        return;
    ahead[0] = up[1] * right[2] - up[2] * right[1];
    ahead[1] = up[2] * right[0] - up[0] * right[2];
    ahead[2] = up[0] * right[1] - up[1] * right[0];
    for (uint32_t i = 0; i < r->count; ++i) {
        if (!is_place(place_of(f, r->slot[i])))
            return;
        for (uint32_t k = 0; k < PLACE; ++k)
            r->before[i][k] = place_of(f, r->slot[i])[k];
    }
    if (much[BACK] != 0)
        turn(r, f, 0, r->back, right, -much[BACK]);
    // The lines of the chest once it leans.
    float q[4], sine;
    half_of(-much[BACK], &sine, &q[3]);
    for (uint32_t k = 0; k < 3; ++k)
        q[k] = right[k] * sine;
    turned_by(q, ahead, back);
    turned_by(q, right, side);
    if (much[NECK] != 0)
        turn(r, f, ON_NECK, r->neck, side, -much[NECK]);
    if (much[NECK_ASIDE] != 0)
        turn(r, f, ON_NECK, r->neck, back, much[NECK_ASIDE]);
    if (much[JAW] != 0 && r->jaw >= 0) {
        // Its own first axis points to one side, whichever way the head looks.
        static const float first[3] = {1, 0, 0};
        float line[3];
        turned_by(place_of(f, r->jaw), first, line);
        const float along = times(line, side);
        if (along > -0.4f && along < 0.4f)
            turn(r, f, ON_JAW, r->jaw, side, -much[JAW]);
        else
            turn(r, f, ON_JAW, r->jaw, line, along > 0 ? -much[JAW] : much[JAW]);
    }
    if (much[SIZE] != 0)
        swell(r, f, much[SIZE] / 100.0f);
    int fine = 1;
    for (uint32_t i = 0; i < r->count && fine; ++i)
        fine = is_place(place_of(f, r->slot[i]));
    if (!fine) {
        put_back(r, f);
        return;
    }
    for (uint32_t k = 0; k < PLACE; ++k) {
        r->after[0][k] = place_of(f, r->back)[k];
        r->after[1][k] = place_of(f, r->head)[k];
        if (r->jaw >= 0)
            r->after[2][k] = place_of(f, r->jaw)[k];
    }
    r->bent = 1;
}

// before: only what an earlier call left is taken back, so that the arms find the pose as they know it.
void leans_record(uint8_t *person, int before)
{
    if (LOAD(busy) == 0 || LOAD(fault))
        return;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i) {
        leaning *const r = &people[i];
        if (LOAD(r->person) != (uint64_t)person)
            continue;
        const int32_t first = __atomic_add_fetch(&r->readers, 1, __ATOMIC_SEQ_CST) == 1;
        __try {
            frame f;
            if (first && __atomic_load_n(&r->person, __ATOMIC_SEQ_CST) == (uint64_t)person && pieces_open(person, &f) && fits(r, &f)) {
                if (before)
                    undo(r, &f);
                else
                    lean(r, &f);
            }
        } __except (1) {
            STORE(fault, 1);
        }
        __atomic_sub_fetch(&r->readers, 1, __ATOMIC_SEQ_CST);
        return;
    }
}

int leans_busy(void)
{
    return LOAD(busy) != 0;
}

// The scripts' side ------------------------------------------------------------------------------

static void quiet(leaning *r)
{
    __atomic_store_n(&r->person, 0, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&r->readers, __ATOMIC_SEQ_CST) > 0)
        __builtin_ia32_pause();
}

static void let_go(leaning *r)
{
    quiet(r);
    if (r->used)
        __atomic_sub_fetch(&busy, 1, __ATOMIC_SEQ_CST);
    r->used = 0;
}

static int has(const uint32_t *list, uint32_t bone)
{
    return (list[bone / 32u] >> bone % 32u & 1u) != 0;
}

static int learn(leaning *r, const frame *f)
{
    int32_t root;
    r->bent = 0;
    r->count = 0;
    r->hips = pieces_slot(f, "skel_pelvis");
    r->neck = pieces_slot(f, "skel_neck1");
    r->left_arm = pieces_slot(f, "skel_l_upperarm");
    r->right_arm = pieces_slot(f, "skel_r_upperarm");
    r->back = pieces_slot(f, "skel_spine3");
    r->head = pieces_slot(f, "skel_head");
    r->jaw = pieces_slot(f, "fb_jaw");
    if (r->hips < 0 || r->neck < 0 || r->left_arm < 0 || r->right_arm < 0 || r->back < 0 || r->head < 0 || !pieces_bones(f, "skel_spine3", all, &root) ||
        !pieces_bones(f, "skel_neck1", on_neck, &root) || !pieces_bones(f, "skel_head", on_head, &root))
        return 0;
    if (r->jaw >= 0 && !pieces_bones(f, "fb_jaw", on_jaw, &root))
        r->jaw = -1;
    for (uint32_t i = 0; i < f->bones; ++i) {
        const int16_t slot = f->slot[i];
        if (!has(all, i) || slot < 0 || slot >= f->slots)
            continue;
        uint32_t twice = 0; // two bones may share a place, and that must not be turned twice
        while (twice < r->count && r->slot[twice] != slot)
            ++twice;
        if (twice < r->count)
            continue;
        if (r->count >= MOST_KEPT)
            return 0;
        r->on[r->count] = (uint8_t)((has(on_neck, i) ? ON_NECK : 0) | (has(on_head, i) ? ON_HEAD : 0) | (r->jaw >= 0 && has(on_jaw, i) ? ON_JAW : 0));
        r->bone[r->count] = (int16_t)i;
        r->slot[r->count++] = slot;
    }
    return 1;
}

static void set(const uint64_t *handle, uint32_t what, float much, double seconds)
{
    leaning *r = 0;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (people[i].used && people[i].handle[0] == handle[0] && people[i].handle[1] == handle[1])
            r = &people[i];
    for (uint32_t i = 0; i < MOST_PEOPLE && r == 0; ++i)
        if (!people[i].used) {
            r = &people[i];
            r->skeleton = 0;
            r->handle[0] = handle[0];
            r->handle[1] = handle[1];
            for (uint32_t k = 0; k < KINDS; ++k)
                r->much[k] = 0;
        }
    if (r == 0)
        return;
    frame f;
    uint8_t *const person = pieces_person(r->handle);
    if (person == 0 || !pieces_open(person, &f)) {
        let_go(r);
        return;
    }
    if (!r->used || r->person != (uint64_t)person || !fits(r, &f)) {
        quiet(r);
        if (!fits(r, &f)) {
            r->skeleton = f.at;
            r->bones = f.bones;
            r->slots = f.slots;
            if (!learn(r, &f)) {
                r->skeleton = 0;
                let_go(r);
                return;
            }
        }
        if (!r->used)
            __atomic_add_fetch(&busy, 1, __ATOMIC_SEQ_CST);
        r->used = 1;
        __atomic_store_n(&r->person, (uint64_t)person, __ATOMIC_SEQ_CST);
    }
    ((volatile float *)r->much)[what] = much;
    r->left[what] = seconds;
}

static void set_safely(const uint64_t *handle, uint32_t what, float much, double seconds)
{
    __try {
        set(handle, what, much, seconds);
    } __except (1) {
        STORE(fault, 1);
    }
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
                say("\"ready 1\"");
        }
    }
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i) {
        leaning *const r = &people[i];
        int any = 0;
        for (uint32_t k = 0; k < KINDS && r->used; ++k)
            if (r->much[k] != 0) {
                if ((r->left[k] -= seconds) <= 0)
                    ((volatile float *)r->much)[k] = 0;
                else
                    any = 1;
            }
        if (r->used && (!any || LOAD(fault)))
            let_go(r);
    }
    if (LOAD(fault) && !said_fault) {
        said_fault = 1;
        say("\"fault\"");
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
        say(pieces_ready() && !LOAD(fault) ? "\"ready 1\"" : "\"ready 0\"");
    } else if (pieces_begins(got, "\"set ") && pieces_handle(got, 5, handle) && pieces_ready() && !LOAD(fault)) {
        size_t at = 37;
        int32_t what, much, ms;
        if (!pieces_number(got, &at, &what) || !pieces_number(got, &at, &much) || !pieces_number(got, &at, &ms) || at + 1 != got.len || got.data[at] != '"')
            return;
        if (what < 0 || what >= (int32_t)KINDS || ms < 1 || ms > 10000 || (what == SIZE ? much < 20 || much > 500 : much < -9000 || much > 9000))
            return;
        set_safely(handle, (uint32_t)what, (float)much, ms / 1000.0);
    }
}

void leans_start(const vise_host_api_v1 *api)
{
    static const char name[] = "gto.leans";
    const vise_str_view_t words = {name, sizeof(name) - 1};
    host = api;
    api->subscribe_event(api->ctx, words, &on_word, 0, &subscription);
    api->register_tick(api->ctx, &on_tick, 0, &ticking);
}

void leans_end(void)
{
    tries = 0;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        let_go(&people[i]);
}
