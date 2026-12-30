// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Hair that lies still on a head on the ground. The stand-in it sits on goes on living: it breathes, looks about and gets up, and
// the game works out hair and loose clothes from that movement, not from the pose that gto-pieces.c holds.
//
// In every picture the game first puts together a frame for somebody, the turn and place of each bone, then hair and clothes
// move by it, and then the pose is made of it. So the first frame of a stand-in after its head came off is kept, and from then on written over each
// new one, just before hair and clothes read it. Whatever the stand-in does, for them and for the pose it does nothing any more.
//
// Other mods sit on the start of that job (VI Emotes does), and VISE lets only one hook be there. So it isn't touched: the job
// calls a small function to read the frame, and that one call goes by way of us. What others do at the start has happened by
// then. Their bytes are compared first. If they are not as expected nothing is changed, and hair is as it was without this.
//
// What the job reads, and how it knows whose it is, is from vise-skate by xdyujx and from the notes of VISE (both MIT).
// That a frame written there moves clothes along was seen by them in the game.

#include "gto-bodies.h"

__declspec(dllimport) void *__stdcall VirtualAlloc(void *at, uint64_t bytes, uint32_t how, uint32_t protection);
__declspec(dllimport) int __stdcall VirtualFree(void *at, uint64_t bytes, uint32_t how);
__declspec(dllimport) int __stdcall VirtualProtect(void *at, uint64_t bytes, uint32_t protection, uint32_t *before);
#define TAKE_MEMORY 0x3000u // reserve and commit
#define GIVE_MEMORY 0x8000u
#define READ_WRITE 0x04u
#define RUN_READ_WRITE 0x40u

// Build 1.0.2.1: offsets from the start of the game image.
#define LOADS_AT 0x048B05B2u // in the job for hair and clothes: takes the frame, its layout and whose it is, and calls
#define CALL_AT 0x048B05CCu  // that call
#define READER_AT 0x05002FC0u // (out, frame, layout, whose)
#define KIND_AT 0x0AB7F600u  // one byte: which of somebody's parts is the skeleton

static const uint8_t loads[] = {0x48, 0x8B, 0x71, 0x38, 0x48, 0x8B, 0x51, 0x28, 0x4C, 0x8B, 0x41, 0x30, 0x48, 0x8D, 0x7C, 0x24, 0x50, 0x49, 0x89, 0xCE,
                                0x48, 0x89, 0xF9, 0x49, 0x89, 0xF1, 0xE8, 0xEF, 0x29, 0x75, 0x00, 0x48, 0x83, 0xBF, 0x88, 0x00, 0x00, 0x00, 0x00};

typedef uint64_t reader_fn(void *out, uint8_t *frame, uint8_t *layout, uint8_t *whose);

#define FRAMES 4u          // of different sizes, for one stand-in: the game has one for the body and one for the face, and other clothes bring others
#define MOST_BYTES 0x20000u // more can't be reached by the numbers the game has for it

typedef struct {
    int32_t state; // 0 empty, 1 being written, 2 there
    uint32_t bytes;
} kept;

typedef struct {
    uint64_t skeleton; // whose frames are kept, 0: nobody's. The game's threads read the rest only while it isn't.
    int32_t readers;
    uint32_t held, big; // how often one was written over, and the size of one that is too big
    uint8_t *room;      // FRAMES times MOST_BYTES
    kept frames[FRAMES];
} still;

static still heads[HAIR_MOST];
static int32_t busy; // how many have a skeleton
static int32_t fault;
static uint8_t *game;
static reader_fn *reader;
static uint8_t *door;

static int can_be_at(const uint8_t *at)
{
    return (uint64_t)at >= 0x10000u && (uint64_t)at < 0x7FFFFFFF0000ull && ((uint64_t)at & 7u) == 0;
}

static void copy(uint8_t *to, const uint8_t *from, uint32_t bytes)
{
    uint32_t i = 0;
    for (; i + 16u <= bytes; i += 16u)
        _mm_storeu_ps((float *)(to + i), _mm_loadu_ps((const float *)(from + i)));
    for (; i < bytes; ++i)
        ((volatile uint8_t *)to)[i] = from[i];
}

static uint64_t skeleton_of(const uint8_t *whose)
{
    if (!can_be_at(whose))
        return 0;
    const uint8_t *const parts = *(uint8_t *const *)(whose + 0x98);
    if (!can_be_at(parts))
        return 0;
    const uint32_t which = parts[0xC0u + game[KIND_AT]];
    if (which == 0xFFu)
        return 0;
    const uint8_t *const part = *(uint8_t *const *)(parts + 0x10 + which * 8u);
    return can_be_at(part) ? *(const uint64_t *)(part + 0x60) : 0;
}

static void hold(still *h, uint8_t *frame, const uint8_t *layout)
{
    if (!can_be_at(frame) || !can_be_at(layout))
        return;
    const uint32_t bytes = *(const uint32_t *)(layout + 0x34);
    if (bytes < 64u || bytes > MOST_BYTES) {
        STORE(h->big, bytes);
        return;
    }
    for (uint32_t i = 0; i < FRAMES; ++i) {
        kept *const k = &h->frames[i];
        int32_t none = 0;
        if (__atomic_compare_exchange_n(&k->state, &none, 1, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
            k->bytes = bytes;
            copy(h->room + i * MOST_BYTES, frame, bytes);
            STORE(k->state, 2);
            return;
        }
        if (none == 2 && k->bytes == bytes) {
            copy(frame, h->room + i * MOST_BYTES, bytes);
            __atomic_add_fetch(&h->held, 1, __ATOMIC_RELAXED);
            return;
        }
    }
}

static void look(uint8_t *frame, const uint8_t *layout, const uint8_t *whose)
{
    uint64_t skeleton = 0;
    __try {
        skeleton = skeleton_of(whose);
    } __except (1) {
        STORE(fault, 1);
    }
    for (uint32_t i = 0; i < HAIR_MOST && skeleton != 0; ++i) {
        still *const h = &heads[i];
        if (LOAD(h->skeleton) != skeleton)
            continue;
        __atomic_add_fetch(&h->readers, 1, __ATOMIC_SEQ_CST);
        __try {
            if (__atomic_load_n(&h->skeleton, __ATOMIC_SEQ_CST) == skeleton)
                hold(h, frame, layout);
        } __except (1) {
            STORE(fault, 1);
        }
        __atomic_sub_fetch(&h->readers, 1, __ATOMIC_SEQ_CST);
        return;
    }
}

// On the game's own threads, for everybody with hair or loose clothes.
static uint64_t on_read(void *out, uint8_t *frame, uint8_t *layout, uint8_t *whose)
{
    if (LOAD(busy) > 0 && !LOAD(fault))
        look(frame, layout, whose);
    return reader(out, frame, layout, whose);
}

static int same(const uint8_t *at)
{
    for (uint32_t i = 0; i < sizeof(loads); ++i)
        if (at[i] != loads[i])
            return 0;
    return 1;
}

// The four bytes that say where the call goes. They lie within one line of the processor's memory, so they change all at once.
static int send_call(uint32_t to)
{
    uint8_t *const at = game + CALL_AT + 1;
    uint32_t before = 0;
    if (!VirtualProtect(at, 4, RUN_READ_WRITE, &before))
        return 0;
    __asm__ volatile("movl %1, %0" : "=m"(*(uint32_t *)at) : "r"(to));
    VirtualProtect(at, 4, before, &before);
    return 1;
}

static uint32_t way_to(const uint8_t *to)
{
    return (uint32_t)(to - (game + CALL_AT + 5));
}

// 0 when it is in, or why it isn't.
static const char *put_in(uint8_t *image, uint64_t bytes)
{
    if (reader != 0)
        return 0;
    if (bytes <= KIND_AT || !same(image + LOADS_AT))
        return "start";
    uint8_t *page = 0; // near enough for the call
    const uint64_t middle = (uint64_t)image & ~0xFFFFull;
    for (uint64_t far = 0x10000; far < 0x70000000 && page == 0; far += 0x10000) {
        page = middle > far ? VirtualAlloc((void *)(middle - far), 0x1000, TAKE_MEMORY, RUN_READ_WRITE) : 0;
        if (page == 0 && far >= bytes)
            page = VirtualAlloc((void *)(middle + far), 0x1000, TAKE_MEMORY, RUN_READ_WRITE);
    }
    if (page == 0)
        return "memory";
    static const uint8_t jump[] = {0xFF, 0x25, 0, 0, 0, 0}; // to the address behind it
    for (uint32_t i = 0; i < sizeof(jump); ++i)
        ((volatile uint8_t *)page)[i] = jump[i];
    const uint64_t to = (uint64_t)&on_read;
    for (uint32_t i = 0; i < 8; ++i)
        ((volatile uint8_t *)page)[sizeof(jump) + i] = (uint8_t)(to >> i * 8u);
    game = image;
    door = page;
    __atomic_store_n(&reader, (reader_fn *)(image + READER_AT), __ATOMIC_SEQ_CST);
    if (send_call(way_to(door)))
        return 0;
    reader = 0;
    VirtualFree(page, 0, GIVE_MEMORY);
    return "memory";
}

// The rest is on the thread of the scripts.

static void wait_for(still *h)
{
    if (h->skeleton == 0)
        return;
    __atomic_store_n(&h->skeleton, 0, __ATOMIC_SEQ_CST);
    __atomic_sub_fetch(&busy, 1, __ATOMIC_SEQ_CST);
    while (__atomic_load_n(&h->readers, __ATOMIC_SEQ_CST) > 0)
        __builtin_ia32_pause();
}

const char *hair_hold(uint32_t which, uint8_t *skeleton, uint8_t *image, uint64_t bytes)
{
    still *const h = &heads[which];
    if (h->skeleton == (uint64_t)skeleton)
        return 0;
    const char *const why = LOAD(fault) ? "fault" : put_in(image, bytes);
    if (why != 0)
        return why;
    if (h->room == 0 && (h->room = VirtualAlloc(0, FRAMES * MOST_BYTES, TAKE_MEMORY, READ_WRITE)) == 0)
        return "memory";
    wait_for(h); // the same frames, on a skeleton set up anew
    __atomic_store_n(&h->skeleton, (uint64_t)skeleton, __ATOMIC_SEQ_CST);
    __atomic_add_fetch(&busy, 1, __ATOMIC_SEQ_CST);
    return 0;
}

void hair_free(uint32_t which)
{
    still *const h = &heads[which];
    wait_for(h);
    for (uint32_t i = 0; i < FRAMES; ++i)
        h->frames[i].state = 0;
    h->held = h->big = 0;
}

uint32_t hair_held(uint32_t which)
{
    return LOAD(heads[which].held);
}

const char *hair_problem(uint32_t which)
{
    return LOAD(fault) ? "fault" : LOAD(heads[which].big) != 0 ? "size" : 0;
}

void hair_end(void)
{
    for (uint32_t i = 0; i < HAIR_MOST; ++i)
        hair_free(i);
    // Somebody may have put their own call there since. Then it still comes by here, and nothing is held.
    if (reader != 0 && *(uint32_t *)(game + CALL_AT + 1) == way_to(door))
        send_call(way_to(game + READER_AT));
}
