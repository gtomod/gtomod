// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Draws only an arm, a leg or the head of somebody. The scripts of the mod (addons/limbs.luau) make a stand-in in the same
// clothes as the zombie that loses the part, name it here, and lay down what is left to see of it.
//
// A skeleton of the game has a pose, the place, turn and size of each of its bones, and behind it a list of the bones that
// are not drawn, one bit each. While nothing of a stand-in is to be seen all bits are set. Hidden like that skin still goes
// to where the person's own middle is, which pulls the end of an arm out into a long spike. So for a part the bones that do
// not belong to it are put at the joint it came off at, without any size: skin and sleeve close over the cut there. That is
// written after the game has brought the record of the stand-in up to date, when its pose is made and the numbers for the
// graphics card are not (gto-bodies.c). The part itself is held as it was, or what lies there would breathe.
//
// Hair goes by where the game has the head, not by what is written here. So a head that is held is also turned and moved
// along with the game's, and the scripts put the stand-in the other way by as much: then both keep still. "head" says
// by how much in every frame, and "as" that the stand-in stands for that now. This too is from Enhanced Gore 1.2.
//
// Which bones belong to a part, with the clothes on them, it asks the game. The first bytes of every function it calls are
// compared first: with another build of the game, or when another mod has changed one of them, it does nothing.
//
//   scripts -> plugin   "gto.pieces"        "hello" | "only <32 hex digits> <part> <gone from this part on, or 99>" | "none <hex>" | "drop <hex>" | "as <hex> <the seven numbers of head>" | "cold <hex>" (a head: its stand-in moves no more, gto-hair.c)
//   plugin  -> scripts  "gto.pieces.says"   "ready 1" | "ready 0" | "only <hex> <bones>" | "none <hex> <bones>" | "no <hex> <why>" | "anew <hex> <how often the game has set its skeleton up anew>" | "cold <hex> <in how many frames by now>" | "warm <hex> <why not>" | "stale <hex> <in how many of 300 looks the game had made no new pose>" | "head <hex> <x y z w of the turn, in 20000ths> <x y z of the way, in 20000ths of a metre>"
//
// The parts are those of gto-limbs.c. With 20 more it is a part of one of our own characters, cut as gto-cuts.c has it. "none" hides all of somebody, "drop" forgets them without showing them again.
//
// How a skeleton is laid out, and that the rest goes to the joint without a size, was found by HowardTW for Enhanced Gore 1.2, on the research of Kerosene
// (both MIT, see licenses/Enhanced-Gore.txt), which names Modmee, KLVS and Z-ROX for how a bone is looked up. How the game
// finds a person by the handle a script has is from VISE (MIT).

#include "gto-bodies.h"

// Build 1.0.2.1: offsets from the start of the game image.
#define PERSON_AT 0x0526E340u // (handle*) -> person
#define BONE_AT 0x000746E0u   // (skeleton, name's hash, int *) -> whether it has that bone, and its number
#define SHOW_AT 0x019B86A0u   // (skeleton, bone): takes a bone and all that hangs on it out of the list of those not drawn
#define SKELETON_IN 0xA8u     // of a person's table of functions: (person) -> skeleton

static const uint8_t person_start[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x86, 0x8F, 0x1C, 0xFB, 0x48, 0x85, 0xC0, 0x74, 0x1E, 0x48};
static const uint8_t bone_start[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x38, 0x4C, 0x63, 0x69, 0x14, 0x45, 0x31, 0xE4, 0x4D};
static const uint8_t show_start[] = {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x30, 0x48, 0x63, 0x81, 0xD8, 0x01, 0x00, 0x00};

typedef uint8_t *person_fn(const uint64_t *handle);
typedef uint8_t *skeleton_fn(uint8_t *person);
typedef uint8_t bone_fn(uint8_t *skeleton, uint32_t name, int32_t *bone);
typedef void show_fn(uint8_t *skeleton, int32_t bone);

#define PARTS 15u
#define NOTHING 98u // not a part: nothing of them is drawn
#define OURS 20u    // from here on: a part of one of our own characters
#define WHOLE 99u   // not a part: nothing was gone before
#define MOST_SLOTS 2048
#define MOST HAIR_MOST
#define TRIES 20u
#define TRY_EVERY 0.5 // seconds

// The bone each part begins at.
static const char *const begins_at[PARTS] = {
    "skel_head", "skel_neck1", 0,
    "skel_l_hand", "skel_l_forearm", "skel_l_upperarm", "skel_r_hand", "skel_r_forearm", "skel_r_upperarm",
    "skel_l_foot", "skel_l_calf", "skel_l_thigh", "skel_r_foot", "skel_r_calf", "skel_r_thigh"};

// Somebody of whom only a part is drawn. The game's own threads read all from `person` on, and only while that is not 0.
// It is changed while it is 0 and nobody is at it any more (quiet).
#define LOOKS 300u // for the log

typedef struct {
    _Alignas(16) uint64_t handle[2];
    uint32_t used, part, gone; // what is drawn, and from where on it was off before
    uint32_t drawn;
    int32_t known; // what learn() said last
    uint64_t person;
    int32_t readers;
    uint32_t nothing; // all of them is hidden
    uint8_t *skeleton; // whose bones are known, and how many: other clothes bring others
    uint32_t bones;
    int32_t slots;
    uint32_t held;           // whether it is known how the part was when it came off
    int32_t head;            // in the list below, -1 for an arm or a leg
    uint32_t turns;          // how often `now` was written, odd while it is
    float now[7];            // where the game has the head: turn and place
    float wrote[7];          // where it was put here last
    uint32_t written, looks, stale; // whether it was; how often it was looked at, and how often it was still where it was put
    uint32_t said_stale;
    float by[7];             // how it is turned and moved for that
    float home[7];           // where the head, or the joint of a limb, was when it came off: the scripts go by that all the while
    uint32_t homed;
    uint32_t held_by; // how often gto-hair.c had held it when its head was looked at last
    uint32_t cold, said_cold; // hair and clothes are to stay as they are, and what was said of that
    uint32_t anew, said_anew; // how often the game has set the skeleton up anew since then
    int32_t joint, end;      // in the list below: the bone it begins at, and the one it ends at, -1 when all of it is there
    uint32_t count;
    int16_t slot[MOST_KEPT];
    uint8_t off[MOST_KEPT];  // what was gone before
    float place[MOST_KEPT][PLACE];
} piece;

static const vise_host_api_v1 *host;
static uint8_t *game; // the start of the image, 0 while nothing fits
static uint64_t game_bytes;
static vise_handle_t subscription, ticking;
static piece pieces[MOST];
static uint32_t shown[WORDS], less[WORDS];
static int32_t fault; // the game's threads ran into one
static uint32_t tries;
static double since_try;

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

static char *put_number(char *at, uint32_t value)
{
    char back[16];
    uint32_t n = 0;
    do {
        back[n++] = (char)('0' + value % 10);
        value /= 10;
    } while (value != 0);
    while (n > 0)
        *at++ = back[--n];
    *at = 0;
    return at;
}

static void say(const char *text)
{
    host->emit_event(host->ctx, view("gto.pieces.says"), view(text), VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

// "<what> <hex> <rest>", or with a number in place of the rest
static void answer(const char *what, const uint64_t *handle, const char *rest, uint32_t number)
{
    char text[240];
    char *at = put(put(put(text, "\""), what), " ");
    for (uint32_t i = 0; i < 32; ++i)
        *at++ = "0123456789abcdef"[handle[i / 16] >> (i % 16 / 2 * 8 + (i % 2 == 0 ? 4 : 0)) & 15];
    at = put(at, " ");
    at = rest != 0 ? put(at, rest) : put_number(at, number);
    put(at, "\"");
    say(text);
}

int pieces_begins(vise_str_view_t got, const char *text)
{
    const uint32_t n = length(text);
    if (got.len < n)
        return 0;
    for (uint32_t i = 0; i < n; ++i)
        if (got.data[i] != text[i])
            return 0;
    return 1;
}

static int digit(char c)
{
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

// The next whole number after a space, at most six digits long, and it may be below 0. False when there is none.
int pieces_number(vise_str_view_t got, size_t *at, int32_t *out)
{
    size_t i = *at;
    int32_t value = 0, sign = 1;
    if (i >= got.len || got.data[i++] != ' ')
        return 0;
    if (i < got.len && got.data[i] == '-') {
        sign = -1;
        ++i;
    }
    const size_t from = i;
    while (i < got.len && got.data[i] >= '0' && got.data[i] <= '9' && i - from < 6)
        value = value * 10 + (got.data[i++] - '0');
    if (i == from)
        return 0;
    *at = i;
    *out = value * sign;
    return 1;
}

// The handle in a word that has it from here on. False when that is none.
int pieces_handle(vise_str_view_t got, size_t from, uint64_t *handle)
{
    handle[0] = handle[1] = 0;
    if (got.len < from + 32)
        return 0;
    for (uint32_t i = 0; i < 16; ++i) {
        const int high = digit(got.data[from + i * 2]), low = digit(got.data[from + 1 + i * 2]);
        if (high < 0 || low < 0)
            return 0;
        handle[i / 8] |= (uint64_t)(high << 4 | low) << (i % 8 * 8);
    }
    return handle[0] != 0 || handle[1] != 0;
}

// The next whole number after a space, at most two digits long. False when there is none.
static int read_number(vise_str_view_t got, size_t *at, uint32_t *out)
{
    size_t i = *at;
    uint32_t value = 0;
    if (i >= got.len || got.data[i++] != ' ')
        return 0;
    const size_t from = i;
    while (i < got.len && got.data[i] >= '0' && got.data[i] <= '9' && i - from < 2)
        value = value * 10 + (uint32_t)(got.data[i++] - '0');
    if (i == from)
        return 0;
    *at = i;
    *out = value;
    return 1;
}

// The game ---------------------------------------------------------------------------------------

static int starts_with(const uint8_t *at, const uint8_t *start, uint32_t bytes)
{
    for (uint32_t i = 0; i < bytes; ++i)
        if (at[i] != start[i])
            return 0;
    return 1;
}

void pieces_find(void)
{
    vise_target_image_info_v1 image;
    image.size = sizeof(image);
    image.base_address = 0;
    image.image_size = 0;
    game = 0;
    if (host->target_image(host->ctx, &image) != VISE_OK || image.base_address == 0 || image.image_size < PERSON_AT + 64u)
        return;
    uint8_t *const at = (uint8_t *)image.base_address;
    if (LOAD(fault) == 0 && bodies_hook_fits(at) && starts_with(at + PERSON_AT, person_start, sizeof(person_start)) && starts_with(at + BONE_AT, bone_start, sizeof(bone_start)) &&
        starts_with(at + SHOW_AT, show_start, sizeof(show_start)) && bodies_hook()) {
        game = at;
        game_bytes = image.image_size;
    }
}

static int in_game(const uint8_t *at)
{
    return at >= game && (uint64_t)(at - game) < game_bytes;
}

// The game's hash of a name. The names above are in small letters already.
static uint32_t hash_of(const char *name)
{
    uint32_t h = 0;
    while (*name != 0) {
        h += (uint8_t)*name++;
        h += h << 10;
        h ^= h >> 6;
    }
    h += h << 3;
    h ^= h >> 11;
    return h + (h << 15);
}

// A skeleton's places are there twice, with one more before each lot. The second lot is what is drawn. Behind it lie four
// bytes for each bone, half of them its slot, and behind those the list of what is not drawn.
int pieces_open(uint8_t *person, frame *out)
{
    uint8_t *const table = *(uint8_t **)person;
    if (!in_game(table))
        return 0;
    uint8_t *const way = *(uint8_t **)(table + SKELETON_IN);
    if (!in_game(way))
        return 0;
    uint8_t *const at = ((skeleton_fn *)way)(person);
    if (at == 0)
        return 0;
    uint8_t *const pose = *(uint8_t **)at;
    const uint32_t bones = *(uint32_t *)(at + 0x1D4);
    const int32_t slots = *(int32_t *)(at + 0x1D8);
    if (pose == 0 || bones == 0 || bones > MOST_BONES || slots <= 0 || slots > MOST_SLOTS)
        return 0;
    out->at = at;
    out->bones = bones;
    out->slots = slots;
    out->places = (float *)(pose + (uint64_t)(slots + 1) * 48u);
    out->slot = (const int16_t *)(pose + (uint64_t)(2 * slots + 1) * 48u);
    out->hidden = (uint32_t *)((uint8_t *)out->slot + (uint64_t)bones * 4u);
    return 1;
}

uint8_t *pieces_person(const uint64_t *handle)
{
    return ((person_fn *)(game + PERSON_AT))(handle);
}

static void hide_all(const frame *f)
{
    for (uint32_t i = 0; i < (f->bones + 31u) / 32u; ++i)
        ((volatile uint32_t *)f->hidden)[i] = 0xFFFFFFFFu;
}

// The bones that go with the one of this name, a bit for each. The game knows: all are hidden, it shows the part, and what is shown
// then is the part. The list is put back at once.
int pieces_bones(const frame *f, const char *name, uint32_t *out, int32_t *root)
{
    static uint32_t was[WORDS];
    const uint32_t words = (f->bones + 31u) / 32u;
    int32_t bone = -1;
    if ((((bone_fn *)(game + BONE_AT))(f->at, hash_of(name), &bone) & 0xFF) == 0 || bone < 0 ||
        (uint32_t)bone >= f->bones)
        return 0;
    for (uint32_t i = 0; i < words; ++i) {
        was[i] = f->hidden[i];
        f->hidden[i] = 0xFFFFFFFFu;
    }
    ((show_fn *)(game + SHOW_AT))(f->at, bone);
    for (uint32_t i = 0; i < words; ++i) {
        out[i] = ~f->hidden[i];
        f->hidden[i] = was[i];
    }
    *root = bone;
    return 1;
}

static int bones_of(const frame *f, uint32_t part, uint32_t *out, int32_t *root)
{
    if (part >= OURS)
        return cuts_bones(f, part - OURS, out, root);
    return part < PARTS && begins_at[part] != 0 && pieces_bones(f, begins_at[part], out, root);
}

// The number of a bone's place, -1 when there is none.
int32_t pieces_slot(const frame *f, const char *name)
{
    int32_t bone = -1;
    if ((((bone_fn *)(game + BONE_AT))(f->at, hash_of(name), &bone) & 0xFF) == 0 || bone < 0 || (uint32_t)bone >= f->bones)
        return -1;
    const int32_t slot = f->slot[bone];
    return slot < f->slots ? slot : -1;
}

// Turns --------------------------------------------------------------------------------------------

// First b, then a.
void turn_after(const float *a, const float *b, float *out)
{
    const float x = a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1];
    const float y = a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0];
    const float z = a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3];
    const float w = a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2];
    out[0] = x, out[1] = y, out[2] = z, out[3] = w;
}

void turned_by(const float *q, const float *v, float *out)
{
    const float cx = 2 * (q[1] * v[2] - q[2] * v[1]), cy = 2 * (q[2] * v[0] - q[0] * v[2]), cz = 2 * (q[0] * v[1] - q[1] * v[0]);
    const float x = v[0] + q[3] * cx + q[1] * cz - q[2] * cy, y = v[1] + q[3] * cy + q[2] * cx - q[0] * cz, z = v[2] + q[3] * cz + q[0] * cy - q[1] * cx;
    out[0] = x, out[1] = y, out[2] = z;
}

static void put_by(const piece *p, const float *at, float *out)
{
    turned_by(p->by, at, out);
    for (uint32_t k = 0; k < 3; ++k)
        out[k] += p->by[4 + k];
}

// How the part is held is taken again whenever the game sets the skeleton up anew, which it does with other clothes, and every few
// seconds for some. By then the game has moved it, so it is put back to where it came off: or the head would hang in the air.
static void bring_home(piece *p)
{
    float *const at = p->place[p->head >= 0 ? (uint32_t)p->head : (uint32_t)p->joint];
    if (!p->homed) {
        for (uint32_t k = 0; k < 7; ++k)
            p->home[k] = at[k];
        STORE(p->homed, 1);
        return;
    }
    // First back from where it is now, then to home.
    const float back[4] = {-at[0], -at[1], -at[2], at[3]};
    float turn[4], from[3];
    turn_after(p->home, back, turn);
    const float much = turn[0] * turn[0] + turn[1] * turn[1] + turn[2] * turn[2] + turn[3] * turn[3];
    if (!(much > 0.25f && much < 4.0f))
        return;
    const float one = 1.0f / root_of(much);
    for (uint32_t k = 0; k < 4; ++k)
        turn[k] *= one;
    for (uint32_t k = 0; k < 3; ++k)
        from[k] = at[4 + k];
    for (uint32_t i = 0; i < p->count; ++i) {
        float *const to = p->place[i], off[3];
        for (uint32_t k = 0; k < 3; ++k)
            off[k] = to[4 + k] - from[k];
        turned_by(turn, off, to + 4);
        for (uint32_t k = 0; k < 3; ++k)
            to[4 + k] += p->home[4 + k];
        turn_after(turn, to, to);
    }
    __atomic_add_fetch(&p->anew, 1, __ATOMIC_SEQ_CST);
}

// On the game's own threads, after it has brought somebody's record up to date.
static void show_part(piece *p, uint8_t *person)
{
    frame f;
    if (!pieces_open(person, &f))
        return;
    if (LOAD(p->nothing) || f.at != p->skeleton || f.bones != p->bones || f.slots != p->slots) {
        hide_all(&f); // till the scripts' thread has looked
        return;
    }
    for (uint32_t i = 0; i < p->count && !p->held; ++i)
        for (uint32_t k = 0; k < PLACE; ++k)
            p->place[i][k] = f.places[(uint32_t)p->slot[i] * PLACE + k];
    if (!p->held)
        bring_home(p);
    p->held = 1;
    if (p->head >= 0) {
        const float *const has = f.places + (uint32_t)p->slot[p->head] * PLACE;
        // Of some, above all the bald, the game doesn't make a new pose for every picture. Then the head is still where it was put here,
        // which says nothing of where the game has it. Taken for that, the stand-in went to and fro in every other picture.
        int same = LOAD(p->written) != 0;
        for (uint32_t k = 0; k < 7 && same; ++k)
            same = has[k] - p->wrote[k] < 0.001f && p->wrote[k] - has[k] < 0.001f; // 1 mm, a tenth of a degree
        // The game doesn't work out hair for every picture, say while nobody looks. Then the pose is one that nobody held, and hair knows nothing
        // of it: going after that would only throw the head to and fro.
        const uint32_t held = hair_held((uint32_t)(p - pieces));
        const int loose = held != 0 && held == p->held_by;
        p->held_by = held;
        if (p->looks < LOOKS) {
            p->stale += same && f.places[8] == 0.0f ? 1u : 0u; // the first bone is never one of a head, and has no size here
            STORE(p->looks, p->looks + 1u);
        }
        if (!same && !loose) {
            __atomic_add_fetch(&p->turns, 1, __ATOMIC_SEQ_CST);
            for (uint32_t k = 0; k < 7; ++k)
                ((volatile float *)p->now)[k] = has[k];
            __atomic_add_fetch(&p->turns, 1, __ATOMIC_SEQ_CST);
        }
    }
    float joint[3];
    put_by(p, p->place[p->joint] + 4, joint);
    for (int32_t i = 0; i < f.slots; ++i) {
        float *const to = f.places + (uint32_t)i * PLACE;
        for (uint32_t k = 0; k < 3; ++k) {
            to[4 + k] = joint[k];
            to[8 + k] = 0.0f;
        }
    }
    for (uint32_t i = 0; i < p->count; ++i) {
        float *const to = f.places + (uint32_t)p->slot[i] * PLACE;
        const float *const from = p->place[i], *const end = p->end >= 0 ? p->place[p->end] : from;
        for (uint32_t k = 7; k < PLACE; ++k)
            to[k] = from[k];
        turn_after(p->by, from, to);
        put_by(p, (p->off[i] ? end : from) + 4, to + 4);
        for (uint32_t k = 0; k < 3 && p->off[i]; ++k)
            to[8 + k] = 0.0f;
    }
    if (p->head >= 0) {
        const float *const put = f.places + (uint32_t)p->slot[p->head] * PLACE;
        for (uint32_t k = 0; k < 7; ++k)
            p->wrote[k] = put[k];
        STORE(p->written, 1);
    }
    for (uint32_t i = 0; i < (f.bones + 31u) / 32u; ++i)
        ((volatile uint32_t *)f.hidden)[i] = 0;
}

void pieces_record(uint8_t *person)
{
    if (LOAD(fault))
        return;
    for (uint32_t i = 0; i < MOST; ++i) {
        piece *const p = &pieces[i];
        if (LOAD(p->person) != (uint64_t)person)
            continue;
        // One thread at a time: a second one finds the first at it and has nothing to add.
        const int32_t first = __atomic_add_fetch(&p->readers, 1, __ATOMIC_SEQ_CST) == 1;
        __try {
            if (first && __atomic_load_n(&p->person, __ATOMIC_SEQ_CST) == (uint64_t)person)
                show_part(p, person);
        } __except (1) {
            STORE(fault, 1);
        }
        __atomic_sub_fetch(&p->readers, 1, __ATOMIC_SEQ_CST);
        return;
    }
}

// None of the game's threads is at this one when it returns.
static void quiet(piece *p)
{
    STORE(p->nothing, 1);
    __atomic_store_n(&p->person, 0, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&p->readers, __ATOMIC_SEQ_CST) > 0)
        __builtin_ia32_pause();
}

static int bit(const uint32_t *list, uint32_t i)
{
    return (int)(list[i / 32u] >> i % 32u & 1u);
}

// The part's bones and their places. False when there is no such part. All of them is hidden meanwhile.
static int learn(piece *p, const frame *f)
{
    int32_t root = -1, end = -1;
    p->skeleton = f->at;
    p->bones = f->bones;
    p->slots = f->slots;
    p->count = p->drawn = 0;
    p->joint = p->end = -1;
    p->held = 0;
    p->head = -1;
    p->turns = 0;
    p->written = p->looks = p->stale = p->said_stale = 0;
    if (p->part == NOTHING)
        return 1;
    if (!bones_of(f, p->part, shown, &root))
        return 0;
    const int32_t head = p->part <= 1u ? pieces_slot(f, "skel_head") : -1;
    const int before = p->gone != WHOLE && bones_of(f, p->part >= OURS && p->gone < OURS ? p->gone + OURS : p->gone, less, &end);
    for (uint32_t i = 0; i < f->bones; ++i) {
        if (!bit(shown, i))
            continue;
        const int off = before && bit(less, i);
        p->drawn += off ? 0u : 1u;
        const int16_t slot = f->slot[i];
        if (slot < 0 || slot >= f->slots)
            continue; // it goes with another bone
        if (p->count >= MOST_KEPT)
            return 0;
        if ((int32_t)i == root)
            p->joint = (int32_t)p->count;
        if (before && (int32_t)i == end)
            p->end = (int32_t)p->count;
        if (slot == head)
            p->head = (int32_t)p->count;
        p->slot[p->count] = slot;
        p->off[p->count++] = (uint8_t)off;
    }
    return p->drawn > 0 && p->joint >= 0;
}

// Looks after one. 1 it is done, 0 they are gone, -1 they have no such part (now: other clothes may still be coming).
static int look_after(piece *p)
{
    frame f;
    uint8_t *const person = pieces_person(p->handle);
    if (person == 0 || !pieces_open(person, &f))
        return 0;
    if (p->known != 1 || (uint64_t)person != p->person || p->skeleton != f.at || p->bones != f.bones || p->slots != f.slots) {
        quiet(p);
        hide_all(&f);
        p->known = learn(p, &f) ? 1 : -1;
        STORE(p->nothing, p->part == NOTHING || p->known != 1 ? 1u : 0u);
        __atomic_store_n(&p->person, (uint64_t)person, __ATOMIC_SEQ_CST);
    } else if (p->nothing) {
        hide_all(&f);
    }
    return p->known;
}

// The same, but memory that is not there any more ends the plugin's work for this game, not the game.
static int look_safely(piece *p)
{
    __try {
        return look_after(p);
    } __except (1) {
        game = 0;
        return -2;
    }
}

static piece *find(const uint64_t *handle, int make)
{
    piece *empty = 0;
    for (uint32_t i = 0; i < MOST; ++i) {
        if (pieces[i].used && pieces[i].handle[0] == handle[0] && pieces[i].handle[1] == handle[1])
            return &pieces[i];
        if (!pieces[i].used && empty == 0)
            empty = &pieces[i];
    }
    return make ? empty : 0;
}

static void let_go(piece *p)
{
    quiet(p);
    hair_free((uint32_t)(p - pieces));
    p->used = 0;
}

static void forget_all(void)
{
    for (uint32_t i = 0; i < MOST; ++i)
        let_go(&pieces[i]);
}

static void end_it(void)
{
    game = 0;
    forget_all();
    say("\"ready 0\"");
}

// By how much the game has turned and moved a head since it came off. False while that is not known.
static int head_goes(piece *p, float *out)
{
    float now[7], back[4], at[3];
    if (p->head < 0 || !LOAD(p->person) || LOAD(p->nothing))
        return 0;
    const uint32_t turns = LOAD(p->turns);
    for (uint32_t k = 0; k < 7; ++k)
        now[k] = ((volatile float *)p->now)[k];
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    if (turns == 0 || turns % 2 != 0 || LOAD(p->turns) != turns)
        return 0;
    const float *const was = p->place[p->head];
    for (uint32_t k = 0; k < 4; ++k)
        back[k] = k < 3 ? -was[k] : was[k];
    turn_after(now, back, out);
    const float much = out[0] * out[0] + out[1] * out[1] + out[2] * out[2] + out[3] * out[3];
    if (!(much > 0.25f && much < 4.0f))
        return 0;
    const float one = 1.0f / root_of(much);
    for (uint32_t k = 0; k < 4; ++k)
        out[k] *= one;
    turned_by(out, was + 4, at);
    for (uint32_t k = 0; k < 3; ++k)
        out[4 + k] = now[4 + k] - at[k];
    return 1;
}

static void say_head(piece *p)
{
    float by[7];
    char text[160], *at = text;
    if (!head_goes(p, by))
        return;
    const uint32_t anew = LOAD(p->anew);
    if (anew != p->said_anew) {
        p->said_anew = anew;
        if (anew <= 3 || anew % 20 == 0)
            answer("anew", p->handle, 0, anew);
    }
    if (!p->said_stale && LOAD(p->looks) >= LOOKS) {
        p->said_stale = 1;
        answer("stale", p->handle, 0, p->stale);
    }
    for (uint32_t k = 0; k < 7; ++k) {
        const float value = by[k] * 20000.0f;
        if (!(value > -99999.0f && value < 99999.0f))
            return;
        *at++ = ' ';
        if (value < 0)
            *at++ = '-';
        at = put_number(at, (uint32_t)((value < 0 ? -value : value) + 0.5f));
    }
    answer("head", p->handle, text + 1, 0);
}

// The stand-in stands for this now.
static void head_as(vise_str_view_t got, size_t at, const uint64_t *handle)
{
    float by[7];
    for (uint32_t k = 0; k < 7; ++k) {
        int32_t value;
        if (!pieces_number(got, &at, &value))
            return;
        by[k] = (float)value / 20000.0f;
    }
    piece *const p = find(handle, 0);
    const float much = by[0] * by[0] + by[1] * by[1] + by[2] * by[2] + by[3] * by[3];
    if (at + 1 != got.len || got.data[at] != '"' || p == 0 || p->part > 1u || !(much > 0.9f && much < 1.1f))
        return;
    // While the game sets the skeleton up anew there is nobody to read it (0), but it counts all the same: the scripts say it only
    // once, and the head would hang in the air as far off as the stand-in was moved.
    const uint64_t person = p->person;
    __atomic_store_n(&p->person, 0, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&p->readers, __ATOMIC_SEQ_CST) > 0)
        __builtin_ia32_pause();
    for (uint32_t k = 0; k < 7; ++k)
        p->by[k] = by[k];
    __atomic_store_n(&p->person, person, __ATOMIC_SEQ_CST);
}

// From when it is known how the head was when it came off.
static void keep_cold(piece *p)
{
    const uint32_t which = (uint32_t)(p - pieces);
    if (!p->cold || p->part > 1u || p->nothing || !LOAD(p->homed))
        return;
    const char *why = hair_hold(which, p->skeleton, game, game_bytes);
    const uint32_t held = hair_held(which);
    if (why == 0)
        why = hair_problem(which);
    if (why != 0) {
        if (p->said_cold != 0xFFFFFFFFu)
            answer("warm", p->handle, why, 0);
        p->said_cold = 0xFFFFFFFFu;
    } else if ((held > 0 && p->said_cold == 0) || (held >= LOOKS && p->said_cold == 1)) {
        ++p->said_cold;
        answer("cold", p->handle, 0, held);
    }
}

static void VISE_CALL on_tick(void *user, double seconds)
{
    (void)user;
    if (tries > 0 && game == 0) { // the hook could not be put in at that moment
        since_try += seconds;
        if (since_try >= TRY_EVERY) {
            since_try = 0;
            --tries;
            pieces_find();
            if (game != 0)
                say("\"ready 1\"");
        }
    }
    if (game != 0 && LOAD(fault))
        end_it();
    for (uint32_t i = 0; i < MOST && game != 0; ++i) {
        piece *const p = &pieces[i];
        if (!p->used)
            continue;
        const int done = look_safely(p);
        if (done == 0)
            let_go(p);
        else if (done == -2)
            end_it();
        else if (done == 1) {
            keep_cold(p);
            say_head(p);
        }
    }
}

static void draw_only(const char *what, const uint64_t *handle, uint32_t part, uint32_t gone)
{
    if (game == 0) {
        answer("no", handle, "game", 0);
        return;
    }
    piece *const p = find(handle, 1);
    if (p == 0) {
        answer("no", handle, "room", 0);
        return;
    }
    p->handle[0] = handle[0];
    p->handle[1] = handle[1];
    p->part = part;
    p->gone = gone;
    p->known = 0; // looked at anew
    quiet(p);
    hair_free((uint32_t)(p - pieces));
    p->cold = p->held_by = 0;
    p->homed = p->anew = p->said_anew = 0;
    for (uint32_t k = 0; k < 7; ++k)
        p->by[k] = k == 3 ? 1.0f : 0.0f;
    p->used = 1;
    const int done = look_safely(p);
    if (done == 1) {
        depth_no_cloth(handle, part != NOTHING);
        answer(what, handle, 0, p->drawn);
        return;
    }
    if (done != -1) // one without such a part stays hidden
        let_go(p);
    answer("no", handle, done == 0 ? "gone" : done == -1 ? "part" : "fault", 0);
    if (done == -2)
        end_it();
}

static void VISE_CALL on_word(void *user, vise_str_view_t name, vise_str_view_t got)
{
    (void)user;
    (void)name;
    if (pieces_begins(got, "\"hello\"")) {
        pieces_find();
        tries = game != 0 ? 0 : TRIES;
        since_try = 0;
        say(game != 0 ? "\"ready 1\"" : "\"ready 0\"");
        return;
    }
    _Alignas(16) uint64_t handle[2] = {0, 0};
    if (pieces_begins(got, "\"as ")) {
        if (pieces_handle(got, 4, handle))
            head_as(got, 36, handle);
        return;
    }
    if (pieces_begins(got, "\"cold ")) {
        piece *const p = got.len == 39 && got.data[38] == '"' && pieces_handle(got, 6, handle) ? find(handle, 0) : 0;
        if (p != 0) {
            p->cold = 1;
            p->said_cold = 0;
        }
        return;
    }
    const int only = pieces_begins(got, "\"only "), none = pieces_begins(got, "\"none "), drop = pieces_begins(got, "\"drop ");
    uint32_t part = NOTHING, gone = WHOLE;
    size_t at = 38;
    if ((!only && !none && !drop) || got.len < at + 1)
        return;
    if (!pieces_handle(got, 6, handle))
        return;
    if (only && (!read_number(got, &at, &part) || !read_number(got, &at, &gone)))
        return;
    if (at + 1 != got.len || got.data[at] != '"')
        return;
    if (drop) {
        piece *const p = find(handle, 0);
        if (p != 0)
            let_go(p);
        depth_no_cloth(handle, 0);
        return;
    }
    draw_only(only ? "only" : "none", handle, part, gone);
}

int pieces_ready(void)
{
    return game != 0;
}

void pieces_start(const vise_host_api_v1 *api)
{
    host = api;
    // Words and ticks come on the thread the game runs its own scripts on.
    api->subscribe_event(api->ctx, view("gto.pieces"), &on_word, 0, &subscription);
    api->register_tick(api->ctx, &on_tick, 0, &ticking);
}

void pieces_end(void)
{
    game = 0;
    tries = 0;
    forget_all();
}
