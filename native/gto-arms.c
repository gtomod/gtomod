// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Puts the hands of somebody where the scripts of the mod (core/holes.luau) want them: up in shock, and then on the hole
// in the chest. The game takes nobody's hands anywhere while he just stands there. VISE can turn bones, but only where no
// other mod got to the game's pose before it.
//
// So the arms are bent where the pose is finished, like the limbs of gto-pieces.c: after the game has brought somebody's
// record up to date, on the game's own threads. The upper arm and the forearm are turned, and all that hangs on them goes
// along, sleeves and fingers too. A place is given in the body's own space, seen from the hips toward the neck and from one
// shoulder to the other, so it goes with a body that sways.
//
//   scripts -> plugin   "gto.arms"        "hello" | "reach <32 hex digits> <how much, 0 to 100> <left hand: right, ahead, up in mm> <right hand>" | "drop <hex>"
//   plugin  -> scripts  "gto.arms.says"   "ready 1" | "ready 0" | "fault" | "other places" (its bones have others now, and they were learned anew)
//
// "reach" holds for a third of a second, so the scripts say it again in every frame.

#include "gto-bodies.h"

#define MOST_PEOPLE 8u
#define HOLDS 0.33 // seconds
#define TRIES 20u
#define TRY_EVERY 0.5

typedef struct {
    int32_t shoulder, elbow, hand; // places
    uint32_t count;
    int16_t slot[MOST_KEPT], bone[MOST_KEPT]; // a place, and a bone that has it
    uint8_t below[MOST_KEPT]; // hangs on the forearm
    float before[MOST_KEPT][PLACE];
    float after[PLACE]; // the upper arm as it was left
    uint32_t bent;
} arm;

// Read by the game's threads from `person` on while that is not 0; changed only while it is 0 and nobody is at it.
typedef struct {
    _Alignas(16) uint64_t handle[2];
    uint32_t used;
    double left; // seconds
    uint64_t person;
    int32_t readers;
    uint8_t *skeleton;
    uint32_t bones;
    int32_t slots, hips, neck;
    float share, to[2][3]; // metres
    arm arms[2];
} reaching;

static const vise_host_api_v1 *host;
static vise_handle_t subscription, ticking;
static reaching people[MOST_PEOPLE];
static uint32_t all[WORDS], under[WORDS];
static int32_t fault;
static int said_fault;
static uint32_t tries;
static double since_try;

static void say(const char *text)
{
    static const char name[] = "gto.arms.says";
    vise_str_view_t to = {name, sizeof(name) - 1}, what = {text, 0};
    while (text[what.len] != 0)
        ++what.len;
    host->emit_event(host->ctx, to, what, VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

// Lines ------------------------------------------------------------------------------------------

static float times(const float *a, const float *b)
{
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}

static void minus(const float *a, const float *b, float *out)
{
    for (uint32_t k = 0; k < 3; ++k)
        out[k] = a[k] - b[k];
}

static void across(const float *a, const float *b, float *out)
{
    out[0] = a[1] * b[2] - a[2] * b[1];
    out[1] = a[2] * b[0] - a[0] * b[2];
    out[2] = a[0] * b[1] - a[1] * b[0];
}

// Makes it one long and says how long it was, 0 when it has no direction.
static float one_long(float *a)
{
    const float much = times(a, a);
    if (!(much > 1e-8f && much < 1e8f))
        return 0;
    const float is = root_of(much);
    for (uint32_t k = 0; k < 3; ++k)
        a[k] /= is;
    return is;
}

// The shortest turn from one direction to another, and only so much of it.
static int turn_to(const float *from, const float *to, float share, float *q)
{
    across(from, to, q);
    q[3] = 1 + times(from, to);
    float much = root_of(times(q, q) + q[3] * q[3]);
    if (!(much > 1e-3f))
        return 0; // the other way round: any line would do, so none does
    for (uint32_t k = 0; k < 4; ++k)
        q[k] = q[k] / much * share + (k == 3 ? 1 - share : 0);
    much = root_of(times(q, q) + q[3] * q[3]);
    for (uint32_t k = 0; k < 4; ++k)
        q[k] /= much;
    return 1;
}

// The pose ---------------------------------------------------------------------------------------

static float *place_of(const frame *f, int32_t slot)
{
    return f->places + (uint32_t)slot * PLACE;
}

// Turns the arm, or only what is below the elbow, about a point.
static void turn_arm(const arm *a, const frame *f, const float *q, const float *point, int below)
{
    const float about[3] = {point[0], point[1], point[2]};
    for (uint32_t i = 0; i < a->count; ++i) {
        if (below && !a->below[i])
            continue;
        float *const at = place_of(f, a->slot[i]), off[3];
        minus(at + 4, about, off);
        turned_by(q, off, off);
        turn_after(q, at, at);
        for (uint32_t k = 0; k < 3; ++k)
            at[4 + k] = about[k] + off[k];
    }
}

static int all_places(const arm *a, const frame *f)
{
    for (uint32_t i = 0; i < a->count; ++i)
        if (!is_place(place_of(f, a->slot[i])))
            return 0;
    return 1;
}

// axes: right, ahead, up
static void bend(arm *a, const frame *f, const float *hips, float axes[3][3], const float *to, float side, float share)
{
    float *const shoulder = place_of(f, a->shoulder) + 4, *const elbow = place_of(f, a->elbow) + 4, *const hand = place_of(f, a->hand) + 4;
    // Where the game made no new pose, the one that is there is bent already.
    const float *const upper = place_of(f, a->shoulder);
    int same = (int)a->bent;
    for (uint32_t k = 0; k < PLACE && same; ++k)
        same = upper[k] == a->after[k];
    for (uint32_t i = 0; i < a->count; ++i)
        for (uint32_t k = 0; k < PLACE; ++k) {
            float *const at = place_of(f, a->slot[i]) + k;
            if (same)
                *at = a->before[i][k];
            else
                a->before[i][k] = *at;
        }
    a->bent = 0;
    if (!all_places(a, f))
        return;
    float along[3], further[3], way[3], out[3], goal[3], q[4];
    minus(elbow, shoulder, along);
    minus(hand, elbow, further);
    const float upper_long = one_long(along), fore_long = one_long(further);
    if (upper_long < 0.05f || upper_long > 1 || fore_long < 0.05f || fore_long > 1)
        return;
    for (uint32_t k = 0; k < 3; ++k) {
        goal[k] = hips[k] + axes[0][k] * to[0] + axes[1][k] * to[1] + axes[2][k] * to[2];
        out[k] = axes[0][k] * 0.75f * side - axes[1][k] * 0.45f - axes[2][k] * 0.6f; // the way an elbow points
    }
    minus(goal, shoulder, way);
    float far = one_long(way);
    const float least = (upper_long > fore_long ? upper_long - fore_long : fore_long - upper_long) + 0.03f, most = (upper_long + fore_long) * 0.98f;
    far = far < least ? least : far > most ? most : far;
    const float by = times(out, way);
    for (uint32_t k = 0; k < 3; ++k)
        out[k] -= way[k] * by;
    if (one_long(way) == 0 || one_long(out) == 0)
        return;
    const float ahead = (upper_long * upper_long - fore_long * fore_long + far * far) / (2 * far);
    const float beside2 = upper_long * upper_long - ahead * ahead, beside = beside2 > 0 ? root_of(beside2) : 0;
    float first[3], second[3];
    for (uint32_t k = 0; k < 3; ++k) {
        first[k] = way[k] * ahead + out[k] * beside;
        second[k] = way[k] * far - first[k];
    }
    one_long(first);
    one_long(second);
    // All of the way for the arm first, and the forearm from there. Less than all is taken of each turn.
    float whole[4], then[3];
    if (!turn_to(along, first, 1, whole) || !turn_to(along, first, share, q))
        return;
    turned_by(whole, further, then);
    float fore[4], back[4], fore_now[4];
    if (!turn_to(then, second, share, fore))
        return;
    // The forearm's turn as seen from the upper arm, for that may be only part of the way.
    for (uint32_t k = 0; k < 4; ++k)
        back[k] = k < 3 ? -whole[k] : whole[k];
    turn_after(back, fore, fore_now);
    turn_after(fore_now, whole, fore_now);
    for (uint32_t k = 0; k < 4; ++k)
        back[k] = k < 3 ? -q[k] : q[k];
    turn_after(q, fore_now, fore);
    turn_after(fore, back, fore);
    turn_arm(a, f, q, shoulder, 0);
    turn_arm(a, f, fore, elbow, 1);
    if (!all_places(a, f)) {
        for (uint32_t i = 0; i < a->count; ++i)
            for (uint32_t k = 0; k < PLACE; ++k)
                place_of(f, a->slot[i])[k] = a->before[i][k];
        return;
    }
    for (uint32_t k = 0; k < PLACE; ++k)
        a->after[k] = upper[k];
    a->bent = 1;
}

// Closer by the game takes a finer model, whose bones have other places. With the old ones an arm would go anywhere.
static int fits(const reaching *r, const frame *f)
{
    if (f->at != r->skeleton || f->bones != r->bones || f->slots != r->slots)
        return 0;
    for (uint32_t n = 0; n < 2; ++n)
        for (uint32_t i = 0; i < r->arms[n].count; ++i)
            if (f->slot[r->arms[n].bone[i]] != r->arms[n].slot[i])
                return 0;
    return 1;
}

static void reach(reaching *r, uint8_t *person)
{
    frame f;
    if (!pieces_open(person, &f) || !fits(r, &f))
        return;
    const float *const hips = place_of(&f, r->hips) + 4, *const neck = place_of(&f, r->neck) + 4;
    const float *const left = place_of(&f, r->arms[0].shoulder) + 4, *const right = place_of(&f, r->arms[1].shoulder) + 4;
    float axes[3][3];
    minus(right, left, axes[0]);
    minus(neck, hips, axes[2]);
    const float is = one_long(axes[2]);
    if (is < 0.2f || is > 1.5f)
        return;
    const float by = times(axes[0], axes[2]);
    for (uint32_t k = 0; k < 3; ++k)
        axes[0][k] -= axes[2][k] * by;
    if (one_long(axes[0]) < 0.1f)
        return;
    across(axes[2], axes[0], axes[1]);
    bend(&r->arms[0], &f, hips, axes, r->to[0], -1, r->share);
    bend(&r->arms[1], &f, hips, axes, r->to[1], 1, r->share);
}

void arms_record(uint8_t *person)
{
    if (LOAD(fault))
        return;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i) {
        reaching *const r = &people[i];
        if (LOAD(r->person) != (uint64_t)person)
            continue;
        const int32_t first = __atomic_add_fetch(&r->readers, 1, __ATOMIC_SEQ_CST) == 1;
        __try {
            if (first && __atomic_load_n(&r->person, __ATOMIC_SEQ_CST) == (uint64_t)person)
                reach(r, person);
        } __except (1) {
            STORE(fault, 1);
        }
        __atomic_sub_fetch(&r->readers, 1, __ATOMIC_SEQ_CST);
        return;
    }
}

int arms_busy(void)
{
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (LOAD(people[i].person) != 0)
            return 1;
    return 0;
}

// The scripts' side ------------------------------------------------------------------------------

static void quiet(reaching *r)
{
    __atomic_store_n(&r->person, 0, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&r->readers, __ATOMIC_SEQ_CST) > 0)
        __builtin_ia32_pause();
}

static void let_go(reaching *r)
{
    quiet(r);
    r->used = 0;
}

static int learn_arm(arm *a, const frame *f, const char *upper, const char *fore, const char *hand)
{
    int32_t root;
    a->bent = 0;
    a->count = 0;
    a->shoulder = pieces_slot(f, upper);
    a->elbow = pieces_slot(f, fore);
    a->hand = pieces_slot(f, hand);
    if (a->shoulder < 0 || a->elbow < 0 || a->hand < 0 || !pieces_bones(f, upper, all, &root) || !pieces_bones(f, fore, under, &root))
        return 0;
    for (uint32_t i = 0; i < f->bones; ++i) {
        const int16_t slot = f->slot[i];
        if ((all[i / 32u] >> i % 32u & 1u) == 0 || slot < 0 || slot >= f->slots)
            continue;
        uint32_t twice = 0; // two bones may share a place, and that must not be turned twice
        while (twice < a->count && a->slot[twice] != slot)
            ++twice;
        if (twice < a->count)
            continue;
        if (a->count >= MOST_KEPT)
            return 0;
        a->below[a->count] = (uint8_t)(under[i / 32u] >> i % 32u & 1u);
        a->bone[a->count] = (int16_t)i;
        a->slot[a->count++] = slot;
    }
    return 1;
}

static int aim(const uint64_t *handle, float share, float to[2][3])
{
    reaching *r = 0;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (people[i].used && people[i].handle[0] == handle[0] && people[i].handle[1] == handle[1])
            r = &people[i];
    for (uint32_t i = 0; i < MOST_PEOPLE && r == 0; ++i)
        if (!people[i].used) {
            r = &people[i];
            r->skeleton = 0;
        }
    if (r == 0)
        return 0;
    quiet(r);
    r->used = 0;
    r->handle[0] = handle[0];
    r->handle[1] = handle[1];
    frame f;
    uint8_t *const person = pieces_person(r->handle);
    if (person == 0 || !pieces_open(person, &f))
        return 0;
    if (!fits(r, &f)) {
        if (r->skeleton == f.at)
            say("\"other places\"");
        r->skeleton = f.at;
        r->bones = f.bones;
        r->slots = f.slots;
        r->hips = pieces_slot(&f, "skel_pelvis");
        r->neck = pieces_slot(&f, "skel_neck1");
        if (r->hips < 0 || r->neck < 0 || !learn_arm(&r->arms[0], &f, "skel_l_upperarm", "skel_l_forearm", "skel_l_hand") ||
            !learn_arm(&r->arms[1], &f, "skel_r_upperarm", "skel_r_forearm", "skel_r_hand")) {
            r->skeleton = 0;
            return 0;
        }
    }
    r->share = share;
    for (uint32_t k = 0; k < 6; ++k)
        r->to[k / 3][k % 3] = to[k / 3][k % 3];
    r->left = HOLDS;
    r->used = 1;
    __atomic_store_n(&r->person, (uint64_t)person, __ATOMIC_SEQ_CST);
    return 1;
}

static void aim_safely(const uint64_t *handle, float share, float to[2][3])
{
    __try {
        aim(handle, share, to);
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
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (people[i].used && ((people[i].left -= seconds) <= 0 || LOAD(fault)))
            let_go(&people[i]);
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
    } else if (pieces_begins(got, "\"drop ") && pieces_handle(got, 6, handle)) {
        for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
            if (people[i].used && people[i].handle[0] == handle[0] && people[i].handle[1] == handle[1])
                let_go(&people[i]);
    } else if (pieces_begins(got, "\"reach ") && pieces_handle(got, 7, handle) && pieces_ready() && !LOAD(fault)) {
        size_t at = 39;
        int32_t share, value;
        float to[2][3];
        if (!pieces_number(got, &at, &share) || share < 0 || share > 100)
            return;
        for (uint32_t k = 0; k < 6; ++k) {
            if (!pieces_number(got, &at, &value) || value < -2000 || value > 2000)
                return;
            to[k / 3][k % 3] = (float)value / 1000.0f;
        }
        if (at + 1 == got.len && got.data[at] == '"')
            aim_safely(handle, (float)share / 100.0f, to);
    }
}

void arms_start(const vise_host_api_v1 *api)
{
    static const char name[] = "gto.arms";
    const vise_str_view_t words = {name, sizeof(name) - 1};
    host = api;
    api->subscribe_event(api->ctx, words, &on_word, 0, &subscription);
    api->register_tick(api->ctx, &on_tick, 0, &ticking);
}

void arms_end(void)
{
    tries = 0;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        let_go(&people[i]);
}
