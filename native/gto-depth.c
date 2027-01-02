// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Lets a body give way where a zombie was torn open, so that a wound goes into it. The scripts of the mod (core/hollows.luau)
// say who has wounds, and where. Two things are done for that:
//
// The programs. 21 of the game's programs for the graphics card shape people. The game hands them to the device while it
// starts. This plugin looks at each one that comes by, and hands on a copy of those 21 with our instructions behind the
// game's (depth_container.h). Once all have come by, it lets go of the device. For somebody without wounds the copies do
// what the game's own do. The native version of Tequila has its programs ready before that: see gto-native.h.
//
// The wounds. Everybody who is drawn has a record that the programs get. Seven words of it are used by none of the game's
// programs; there go the wounds, after the game has brought the record up to date.
//
// Both were found by HowardTW for Enhanced Gore 1.2, on the research of Kerosene (both MIT, see licenses/Enhanced-Gore.txt),
// with a method of VI-Ultrawide by outcome. It has no network code. Every place in the game is compared first: in another
// build of the game, or when another mod is there already, it does nothing.
//
// Off until the player switches it on, and then from the next start of the game on. The plugin has to know that before the
// scripts run, so it keeps one letter in %LOCALAPPDATA%\GrandTheftOxygen\depth.txt, the only file this part opens: 0 off, 1 on, 2 on
// and the game is starting. While it is off the plugin touches nothing of the game. When the game starts and finds a 2, the
// start before never got as far as the city, and the plugin stays out.
//
//   scripts -> plugin   "gto.depth"        "on" | "off" | "hello" | "ask <32 hex digits>" | "wounds <hex> <words, 8 hex digits each, 1 to 6>" | "whole <hex>" | "tidy all" | "tidy ours" | "tidy none" | "count" | "through <hex> <header> <words>" (as "wounds", and for a hole right through the bits below, 8 hex digits)
//   plugin  -> scripts  "gto.depth.says"   "ready 1" | "ready 0 <why>" | "body <hex> <neck, mm> <1 when its left is above 0, or 0>" | "no <hex> <why>" | "tidied <written> <cleared> <others that were not empty> <what the last held> <its kind> <lowest record> <highest>", the last four in hex

#include "depth_container.h"
#include "gto-bodies.h"
#include "gto-native.h"


__declspec(dllimport) void *__stdcall VirtualAlloc(void *at, uint64_t bytes, uint32_t how, uint32_t protection);
__declspec(dllimport) int __stdcall VirtualFree(void *at, uint64_t bytes, uint32_t how);
__declspec(dllimport) int __stdcall VirtualProtect(void *at, uint64_t bytes, uint32_t protection, uint32_t *before);
__declspec(dllimport) uint32_t __stdcall GetEnvironmentVariableW(const uint16_t *name, uint16_t *out, uint32_t room);
__declspec(dllimport) int __stdcall SetEnvironmentVariableW(const uint16_t *name, const uint16_t *text);
__declspec(dllimport) int __stdcall CreateDirectoryW(const uint16_t *path, void *security);
__declspec(dllimport) void *__stdcall CreateFileW(const uint16_t *path, uint32_t access, uint32_t share, void *security, uint32_t how, uint32_t flags, void *like);
__declspec(dllimport) int __stdcall ReadFile(void *file, void *out, uint32_t bytes, uint32_t *had, void *later);
__declspec(dllimport) int __stdcall WriteFile(void *file, const void *from, uint32_t bytes, uint32_t *had, void *later);
__declspec(dllimport) int __stdcall CloseHandle(void *file);
__declspec(dllimport) void *__stdcall GetModuleHandleW(const uint16_t *name);
__declspec(dllimport) void *__stdcall GetProcAddress(void *module, const char *name);
#define TAKE_MEMORY 0x3000u // reserve and commit
#define GIVE_MEMORY 0x8000u
#define READ_WRITE 0x04u
#define RUN_READ_WRITE 0x40u


// Build 1.0.2.1: offsets from the start of the game image.
#define PERSON_AT 0x0526E340u // (handle*) -> person
#define BONE_AT 0x000746E0u   // (skeleton, name's hash, int *) -> whether it has that bone, and its number
#define UPLOAD_AT 0x050B6BD0u // (record): marks it to be copied to the card
#define SKELETON_IN 0xA8u     // of a person's table of functions
#define IMPORTS_AT 0x06791AB4u
#define DEVICE_AT 0x075DF048u // where the game keeps its device
#define DEVICE_CALL_AT 0x02478573u // lea r9, [that]

static const uint8_t person_start[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x86, 0x8F, 0x1C, 0xFB, 0x48, 0x85, 0xC0, 0x74, 0x1E, 0x48};
static const uint8_t bone_start[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x38, 0x4C, 0x63, 0x69, 0x14, 0x45, 0x31, 0xE4, 0x4D};
static const uint8_t upload_start[] = {0x0F, 0xB6, 0x41, 0x18, 0xA8, 0x02, 0x74, 0x01, 0xC3, 0x48, 0x8B, 0x51, 0x08, 0x48, 0x85, 0xD2};

#define HEADER (0x20u + 0x10Cu) // of a record: whether there are wounds
#define WOUNDS (0x20u + 0x34u)  // and the wounds
#define MOST_WOUNDS 6u
#define WOUNDED 1u
#define THROUGH 29u // of five bits of a wound: it goes right through
#define NO_CLOTH (1u << 31) // loose clothes follow the bones, not the wind
// Bits 6 to 18: a hole right through takes nothing away in the first 13 programs, 19: in all of them (make_marks.py). 20: clothes
// hang as the game has them, 21: what lies under them goes wider than they do (make_kept.py).
#define MAY_SAY (NO_CLOTH | 0x3FFFC0u)
#define MOST_PEOPLE 64u

typedef uint8_t *person_fn(const uint64_t *handle);
typedef uint8_t *skeleton_fn(uint8_t *person);
typedef uint8_t bone_fn(uint8_t *skeleton, uint32_t name, int32_t *bone);
typedef void upload_fn(uint8_t *record);
typedef int32_t create_fn(void *adapter, void *settings, const void *iid, void ***out);
typedef int32_t compute_fn(void *self, const uint64_t *what, const void *iid, void **out);
typedef int32_t compute_x_fn(void *self, const uint64_t *what, uint32_t n, void *more, const void *iid, void **out);

// Somebody with wounds. The game reads this on threads of its own, so all of it is atomic.
typedef struct {
    _Alignas(16) uint64_t handle[2];
    uint64_t person; // 0: free
    uint32_t header; // of the record: WOUNDED, NO_CLOTH and those the scripts may say
    uint32_t words[MOST_WOUNDS];
} wounded;

static const vise_host_api_v1 *host;
static uint8_t *game; // the start of the image, 0 while nothing fits
static uint64_t game_bytes;
static vise_handle_t subscription, ticking;
static wounded people[MOST_PEOPLE];
static uint32_t done; // a bit for each program that was handed on with our words
static int32_t fault;
static const char *why_not = "start"; // why the programs are not watched, 0 when they are
static const char native_makes[] = "making"; // that runner needs ours made first: gto-native.h knows how far it is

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

static char *put_long(char *at, uint64_t value)
{
    int shift = 60;
    while (shift > 0 && value >> shift == 0)
        shift -= 4;
    for (; shift >= 0; shift -= 4)
        *at++ = "0123456789abcdef"[value >> shift & 15u];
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
    host->emit_event(host->ctx, view("gto.depth.says"), view(text), VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

static char *put_handle(char *at, const uint64_t *handle)
{
    for (uint32_t i = 0; i < 32; ++i)
        *at++ = "0123456789abcdef"[handle[i / 16] >> (i % 16 / 2 * 8 + (i % 2 == 0 ? 4 : 0)) & 15];
    *at = 0;
    return at;
}

static void refuse(const uint64_t *handle, const char *why)
{
    char text[96];
    put(put(put(put_handle(put(text, "\"no "), handle), " "), why), "\"");
    say(text);
}

static int begins(vise_str_view_t got, const char *text)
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

// The note ---------------------------------------------------------------------------------------

#define SWITCHED_OFF '0'
#define SWITCHED_ON '1'
#define STARTING '2'
#define ONCE_MORE '3' // the start before did not get as far as the city: one more try, somebody may only have closed the game
#define PATH_MOST 400u
#define FINE_AFTER 3.0 // seconds in the city: then the start went well
static char noted;
static double in_city;
static int32_t seen_city;

static uint32_t add_text(uint16_t *path, uint32_t at, const char *text)
{
    while (*text != 0)
        path[at++] = (uint8_t)*text++;
    path[at] = 0;
    return at;
}

// Opens the note, or 0.
static void *open_note(int write)
{
    uint16_t name[16], path[PATH_MOST + 40];
    add_text(name, 0, "LOCALAPPDATA");
    uint32_t at = GetEnvironmentVariableW(name, path, PATH_MOST);
    if (at == 0 || at >= PATH_MOST)
        return 0;
    at = add_text(path, at, "\\GrandTheftOxygen");
    if (write)
        CreateDirectoryW(path, 0); // there already, mostly
    add_text(path, at, "\\depth.txt");
    // For writing: made anew, and written through, because the game may end the next moment. For reading: only if it is there.
    void *const file = write ? CreateFileW(path, 0x40000000u, 1, 0, 2, 0x80000080u, 0) : CreateFileW(path, 0x80000000u, 3, 0, 3, 0x80u, 0);
    return file == (void *)~0ull ? 0 : file;
}

static char read_note(void)
{
    char letter = SWITCHED_OFF;
    uint32_t had = 0;
    void *const file = open_note(0);
    if (file == 0)
        return SWITCHED_OFF;
    if (!ReadFile(file, &letter, 1, &had, 0) || had != 1)
        letter = SWITCHED_OFF;
    CloseHandle(file);
    return letter;
}

static int starting(void)
{
    return noted == STARTING || noted == ONCE_MORE;
}

static int write_note(char letter)
{
    uint32_t had = 0;
    if (noted == letter)
        return 1;
    void *const file = open_note(1);
    if (file == 0)
        return 0;
    const int fine = WriteFile(file, &letter, 1, &had, 0) && had == 1;
    CloseHandle(file);
    if (fine)
        noted = letter;
    return fine;
}

// Our loader for the characters holds the start of the game on some runners until this has put itself in front of the
// device. When it doesn't, or does so where the loader can't see it, this tells the loader not to wait.
static void tell_loader(const char *how)
{
    uint16_t name[16], text[2];
    add_text(name, 0, "GTO_DEPTH");
    add_text(text, 0, how);
    SetEnvironmentVariableW(name, text);
}

// The device -------------------------------------------------------------------------------------

// What the game's pointers are set to: a jump to our function that is never freed. Another mod may keep its address, so
// when this plugin goes, the jump leads to what was there before.
typedef struct {
    uint8_t jump[8]; // jmp [rip+2]
    void *to, *was;
} door;
enum { COMPUTE, COMPUTE_X, STREAM, CREATE, DOORS };
static const uint32_t slots[3] = {11, 62, 86}; // of the device's methods: the three that make such a program
static door *doors;
static void **import, **methods;
static int32_t taken;

static __attribute__((noinline)) void store_word(uint64_t *at, uint64_t value)
{
    __atomic_store_n(at, value, __ATOMIC_SEQ_CST);
}

static int store_if_open(uint64_t *at, uint64_t value)
{
    __try {
        store_word(at, value);
        return 1;
    } __except (1) {
        return 0;
    }
}

// The game makes its programs on many threads at once, and any of them may be the one that takes our doors out again. One that
// closes the page while another is about to write would end the game, so they take turns. Somebody else, such as a loader that
// is starting too, may do the same: then it is opened again.
static int32_t writing;

static int write_word(void *at, uint64_t value, uint32_t open)
{
    int written_now = 0;
    while (__atomic_exchange_n(&writing, 1, __ATOMIC_ACQUIRE))
        __asm__ volatile("pause");
    for (uint32_t i = 0; i < 64 && !written_now; ++i) {
        uint32_t before = 0;
        if (!VirtualProtect(at, sizeof(value), open, &before))
            break;
        written_now = store_if_open(at, value);
        VirtualProtect(at, sizeof(value), before, &before);
    }
    __atomic_store_n(&writing, 0, __ATOMIC_RELEASE);
    return written_now;
}

static int write_pointer(void **at, void *value)
{
    return write_word(at, (uint64_t)value, READ_WRITE);
}

static void *open_door(uint32_t i, void *ours, void *was)
{
    static const uint8_t jump[8] = {0xFF, 0x25, 0x02, 0x00, 0x00, 0x00, 0x90, 0x90};
    copy(doors[i].jump, jump, sizeof(jump));
    doors[i].was = was;
    doors[i].to = ours;
    return &doors[i];
}

static void let_go(void)
{
    if (methods != 0)
        for (uint32_t i = 0; i < 3; ++i)
            if (LOAD(methods[slots[i]]) == (void *)&doors[i])
                write_pointer(&methods[slots[i]], doors[i].was);
}

static uint64_t remake_all(const uint8_t *c, uint64_t size, uint8_t **made)
{
    uint64_t work = 0, bytes = 0;
    const uint64_t room = room_for(c, size, &work);
    *made = 0;
    if (room == 0)
        return 0;
    uint8_t *const raw = VirtualAlloc(0, work, TAKE_MEMORY, READ_WRITE);
    uint8_t *const out = VirtualAlloc(0, room, TAKE_MEMORY, READ_WRITE);
    if (raw != 0 && out != 0)
        bytes = remake(c, size, raw, out);
    if (raw != 0)
        VirtualFree(raw, 0, GIVE_MEMORY);
    if (out != 0 && bytes == 0)
        VirtualFree(out, 0, GIVE_MEMORY);
    *made = bytes != 0 ? out : 0;
    return bytes;
}

// The container to hand on in place of this one, which is never freed: a layer may translate it later. 0: hand on the game's.
static uint8_t *instead(const void *c, uint64_t size, uint64_t *new_size)
{
    __try {
        const program *const p = program_of(c, size);
        uint8_t *made = 0;
        if (p == 0)
            return 0;
        const uint64_t bytes = remake_all(c, size, &made);
        if (bytes == 0)
            return 0;
        *new_size = bytes;
        __atomic_fetch_or(&done, 1u << (uint32_t)(p - programs), __ATOMIC_ACQ_REL);
        return made;
    } __except (1) {
        return 0;
    }
}

static void maybe_let_go(void)
{
    if (LOAD(done) == (1u << PROGRAMS) - 1u)
        let_go();
}

// What makes a program, as words of eight bytes: a signature, the container, its size, and four more.
static const uint64_t *swap(const uint64_t *what, uint64_t *mine)
{
    if (what == 0)
        return what;
    uint64_t bytes = 0;
    uint8_t *const c = instead((const void *)what[1], what[2], &bytes);
    if (c == 0)
        return what;
    for (uint32_t i = 0; i < 7; ++i)
        mine[i] = what[i];
    mine[1] = (uint64_t)c;
    mine[2] = bytes;
    return mine;
}

static int32_t compute(void *self, const uint64_t *what, const void *iid, void **out)
{
    uint64_t mine[7];
    const int32_t result = ((compute_fn *)doors[COMPUTE].was)(self, swap(what, mine), iid, out);
    maybe_let_go();
    return result;
}

static int32_t compute_x(void *self, const uint64_t *what, uint32_t n, void *more, const void *iid, void **out)
{
    uint64_t mine[7];
    const int32_t result = ((compute_x_fn *)doors[COMPUTE_X].was)(self, swap(what, mine), n, more, iid, out);
    maybe_let_go();
    return result;
}

// A stream: its size and where it is; in it one thing after another, a type and its data. Such a program is type 6.
static int32_t stream(void *self, const uint64_t *what, const void *iid, void **out)
{
    uint64_t all[512], mine[2];
    const uint64_t *hand = what;
    if (what != 0 && what[1] != 0 && what[0] >= 24 && what[0] < 4096) {
        const uint64_t n = what[0] / 8;
        const uint64_t *const from = (const uint64_t *)what[1];
        for (uint64_t i = 0; i < n;) {
            const uint32_t type = (uint32_t)from[i];
            if (type == 6 && i + 2 < n) {
                uint64_t bytes = 0;
                uint8_t *const c = instead((const void *)from[i + 1], from[i + 2], &bytes);
                if (c != 0) {
                    copy((uint8_t *)all, (const uint8_t *)from, what[0]);
                    all[i + 1] = (uint64_t)c;
                    all[i + 2] = bytes;
                    mine[0] = what[0];
                    mine[1] = (uint64_t)all;
                    hand = mine;
                }
                break;
            }
            const uint32_t step = type == 0 ? 2 : type == 9 || type == 13 || type == 14 || type == 16 || type == 18 || type == 20 ? 1 : type == 12 || type == 19 ? 3 : 0;
            if (step == 0)
                break;
            i += step;
        }
    }
    const int32_t result = ((compute_fn *)doors[STREAM].was)(self, hand, iid, out);
    maybe_let_go();
    return result;
}

static void take_methods(void **table)
{
    static void *const ours[3] = {(void *)&compute, (void *)&compute_x, (void *)&stream};
    if (__atomic_exchange_n(&taken, 1, __ATOMIC_ACQ_REL))
        return;
    for (uint32_t i = 0; i < 3; ++i)
        open_door(i, ours[i], table[slots[i]]);
    methods = table;
    for (uint32_t i = 0; i < 3; ++i)
        write_pointer(&table[slots[i]], &doors[i]);
}

static int starts_with(const uint8_t *at, const uint8_t *start, uint32_t bytes)
{
    __try {
        return same(at, start, bytes);
    } __except (1) {
        return 0;
    }
}

// Some runners compare the game's imports with their own functions while they start, and stop when one is changed: those with
// larp_hal.dll. There the import stays, and the function that makes the device begins with a jump to our door for as long as
// there is no device. All eight bytes go in at once, for another thread may be about to run them.
static uint64_t *start, was_there, ours_there;

static int write_start(uint64_t value)
{
    return write_word(start, value, RUN_READ_WRITE);
}

static int32_t create(void *adapter, void *settings, const void *iid, void ***out)
{
    const uint64_t there = start != 0 ? LOAD(*start) : 0;
    if (there != was_there && !write_start(was_there))
        return (int32_t)0x80004005; // it would only come back here
    const int32_t result = ((create_fn *)doors[CREATE].was)(adapter, settings, iid, out);
    const int made = result >= 0 && out != 0 && *out != 0;
    if (made)
        take_methods((void **)**out); // an object begins with its table of methods
    if (there != was_there && (!made || there != ours_there))
        write_start(there); // no device yet, or somebody else is there too
    return result;
}

// Memory that a jump of five bytes at `at` can reach.
static void *near_page(const void *at)
{
    const uint64_t middle = (uint64_t)at & ~0xFFFFull;
    for (uint64_t far = 0x10000; far < 0x7FF00000; far += 0x10000) {
        void *page = middle > far ? VirtualAlloc((void *)(middle - far), 0x1000, TAKE_MEMORY, RUN_READ_WRITE) : 0;
        if (page == 0)
            page = VirtualAlloc((void *)(middle + far), 0x1000, TAKE_MEMORY, RUN_READ_WRITE);
        if (page != 0)
            return page;
    }
    return 0;
}

static const char *watch_start(void *at)
{
    if (((uint64_t)at & 7) != 0 || !starts_with(at, at, 8))
        return "start"; // not in one piece
    doors = near_page(at);
    if (doors == 0)
        return "memory";
    start = at;
    was_there = LOAD(*start);
    const int64_t way = (int64_t)(uint64_t)open_door(CREATE, (void *)&create, at) - (int64_t)(uint64_t)at - 5;
    ours_there = (was_there & 0xFFFFFF0000000000ull) | (uint64_t)(uint32_t)way << 8 | 0xE9u;
    if (write_start(ours_there))
        return 0;
    start = 0;
    was_there = 0;
    return "memory";
}

static int is_word(const uint8_t *at, const char *word, int whole)
{
    for (; *word != 0; ++word, ++at)
        if ((*at | (whole ? 0 : 32)) != (uint8_t)*word)
            return 0;
    return !whole || *at == 0;
}

// The game's import of the function that makes the device, in the list of imports at `list`.
static void **find_import(uint32_t list)
{
    __try {
        for (const uint8_t *d = game + list; get32(d + 12) != 0; d += 20) {
            if (!is_word(game + get32(d + 12), "d3d12", 0) || get32(d) == 0)
                continue;
            const uint8_t *name = game + get32(d);
            for (void **at = (void **)(game + get32(d + 16)); get64(name) != 0; name += 8, ++at)
                if (get64(name) >> 63 == 0 && is_word(game + (uint32_t)get64(name) + 2, "D3D12XboxCreateDevice", 1))
                    return at;
        }
    } __except (1) {
    }
    return 0;
}

// Where the image's own header says the list is. A layer may have put another one there.
static uint32_t listed(void)
{
    __try {
        const uint8_t *const nt = game + get32(game + 60);
        if (game[0] == 'M' && game[1] == 'Z' && same(nt, (const uint8_t *)"PE\0\0", 4))
            return get32(nt + 24 + 112 + 8);
    } __except (1) {
    }
    return 0;
}

// The methods of the device when the game has one already, or 0.
static void **methods_now(void)
{
    __try {
        const uint8_t *const at = game + DEVICE_CALL_AT;
        if (at[0] != 0x4C || at[1] != 0x8D || at[2] != 0x0D || DEVICE_CALL_AT + 7 + get32(at + 3) != DEVICE_AT)
            return 0;
        void **const device = *(void ***)(game + DEVICE_AT);
        return device != 0 ? (void **)*device : 0;
    } __except (1) {
        return 0;
    }
}

static int somebody_else(const void *at)
{
    static const uint8_t jump[8] = {0xFF, 0x25, 0x02, 0x00, 0x00, 0x00, 0xCC, 0xCC};
    return starts_with(at, jump, sizeof(jump));
}

static const char *watch(void)
{
    if (!starts_with(game + PERSON_AT, person_start, sizeof(person_start)) || !starts_with(game + BONE_AT, bone_start, sizeof(bone_start)) ||
        !starts_with(game + UPLOAD_AT, upload_start, sizeof(upload_start)))
        return "build";
    if (!bodies_hook_fits(game))
        return "record"; // another build, or another mod is there
    switch (native_look()) {
    case NATIVE_READY: // the runner has them in place already, so there is nothing to stand in front of
        STORE(done, (1u << PROGRAMS) - 1u);
        tell_loader("0");
        return 0;
    case NATIVE_MISSING:
        native_begin();
        return native_makes;
    case NATIVE_REFUSED:
        return "native";
    case NATIVE_OTHER:
        return "other";
    default:
        break;
    }
    const uint32_t list = listed();
    void **at = list != 0 ? find_import(list) : 0;
    if (at == 0)
        at = find_import(IMPORTS_AT);
    if (at == 0 || *at == 0)
        return "import";
    void **const table = methods_now();
    if (somebody_else(*at) || (table != 0 && somebody_else(table[slots[0]])))
        return "other"; // Enhanced Gore does the same: then it has the wounds to itself
    uint16_t name[16];
    add_text(name, 0, "larp_hal.dll");
    void *const runner = GetModuleHandleW(name);
    if (runner != 0 && table == 0) {
        void *const function = GetProcAddress(runner, "D3D12XboxCreateDevice");
        if (function != 0 && somebody_else(function))
            return "other";
        return watch_start(function != 0 ? function : *at);
    }
    if (runner != 0) { // the device is there, so nothing has to wait for it
        doors = VirtualAlloc(0, 0x1000, TAKE_MEMORY, RUN_READ_WRITE);
        if (doors == 0)
            return "memory";
        take_methods(table);
        tell_loader("1");
        return 0;
    }
    doors = VirtualAlloc(0, 0x1000, TAKE_MEMORY, RUN_READ_WRITE);
    if (doors == 0 || !write_pointer(at, open_door(CREATE, (void *)&create, *at)))
        return "memory";
    import = at;
    if (table != 0)
        take_methods(table);
    return 0;
}

// The records -------------------------------------------------------------------------------------

// Which records hold something of ours. That word should be 0 in all others. When it isn't, the game may use it after all, so by
// default only ours are cleared, and the others are counted for the log. The scripts can switch that, to find out what it does.
enum { TIDY_ALL, TIDY_OURS, TOUCH_NONE };
static int32_t tidy = TIDY_OURS;
#define MOST_RECORDS 256u
static uint64_t written[MOST_RECORDS];
static uint32_t next_written, wrote, cleared, others, other_value;
static uint64_t other_kind, lowest, highest; // whose the last of those was, and where the records lie: of all that came by

static int32_t written_at(uint64_t record)
{
    for (uint32_t i = 0; i < MOST_RECORDS; ++i)
        if (LOAD(written[i]) == record)
            return (int32_t)i;
    return -1;
}

static void remember(uint64_t record)
{
    if (written_at(record) >= 0)
        return;
    const int32_t empty = written_at(0);
    STORE(written[empty >= 0 ? (uint32_t)empty : __atomic_fetch_add(&next_written, 1, __ATOMIC_ACQ_REL) % MOST_RECORDS], record);
}

// On the game's own threads, after it has brought somebody's record up to date.
void depth_record(uint8_t *record, uint8_t *person)
{
    const int32_t how = LOAD(tidy);
    if (why_not != 0 || LOAD(fault) || how == TOUCH_NONE)
        return;
    __try {
        if (LOAD(lowest) == 0 || (uint64_t)record < LOAD(lowest)) // for the log only, so two threads at once don't matter
            STORE(lowest, (uint64_t)record);
        if ((uint64_t)record > LOAD(highest))
            STORE(highest, (uint64_t)record);
        volatile uint32_t *const header = (volatile uint32_t *)(record + HEADER);
        for (uint32_t i = 0; i < MOST_PEOPLE; ++i) {
            if (LOAD(people[i].person) != (uint64_t)person)
                continue;
            remember((uint64_t)record);
            __atomic_fetch_add(&wrote, 1, __ATOMIC_ACQ_REL);
            for (uint32_t k = 0; k < MOST_WOUNDS; ++k)
                ((volatile uint32_t *)(record + WOUNDS))[k] = LOAD(people[i].words[k]);
            *header = LOAD(people[i].header);
            ((upload_fn *)(game + UPLOAD_AT))(record);
            return;
        }
        const uint32_t value = *header;
        if (value != 0) { // whole again, or the record of somebody else now
            const int32_t at = written_at((uint64_t)record);
            if (at >= 0) {
                STORE(written[at], 0);
                __atomic_fetch_add(&cleared, 1, __ATOMIC_ACQ_REL);
            } else {
                __atomic_fetch_add(&others, 1, __ATOMIC_ACQ_REL);
                STORE(other_value, value);
                STORE(other_kind, *(const uint64_t *)person - (uint64_t)game);
                if (how != TIDY_ALL)
                    return;
            }
            *header = 0;
            ((upload_fn *)(game + UPLOAD_AT))(record);
        }
    } __except (1) {
        STORE(fault, 1);
    }
}

static const char *state(void)
{
    uint32_t made;
    if (why_not == native_makes)
        return native_says(&made);
    if (why_not != 0)
        return why_not;
    if (LOAD(fault))
        return "fault";
    const uint32_t have = LOAD(done);
    // Without one of those for shadows by ray tracing only the shadow stays whole. All others have to be there.
    for (uint32_t i = 0; i < PROGRAMS; ++i)
        if (!(have >> i & 1u) && !is_word((const uint8_t *)programs[i].name, "bvh_", 0))
            return have == 0 ? "programs" : "part";
    if (!bodies_hook())
        return "hook";
    return 0;
}

// People ------------------------------------------------------------------------------------------

static uint8_t *person_of(const uint64_t *handle)
{
    __try {
        return ((person_fn *)(game + PERSON_AT))(handle);
    } __except (1) {
        STORE(fault, 1);
        return 0;
    }
}

static int in_game(const uint8_t *at)
{
    return at >= game && (uint64_t)(at - game) < game_bytes;
}

// The game's hash of a name in small letters.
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

// Where a bone is in the pose that bodies are modeled in: a number of the three, 0 across, 1 to the back, 2 up. That
// pose is behind the skeleton's own data as the way into each bone, four rows of four.
static int stands_at(uint8_t *skeleton, const float *ways, uint32_t bones, const char *name, uint32_t which, float *out)
{
    int32_t bone = -1;
    if ((((bone_fn *)(game + BONE_AT))(skeleton, hash_of(name), &bone) & 0xFF) == 0 || bone < 0 || (uint32_t)bone >= bones)
        return 0;
    const float *const m = ways + (uint32_t)bone * 16u;
    *out = -(m[12] * m[which * 4] + m[13] * m[which * 4 + 1] + m[14] * m[which * 4 + 2]);
    return *out > -3.0f && *out < 3.0f;
}

static int measure(uint8_t *person, uint32_t *neck, uint32_t *left)
{
    __try {
        uint8_t *const table = *(uint8_t **)person;
        if (!in_game(table))
            return 0;
        uint8_t *const way = *(uint8_t **)(table + SKELETON_IN);
        if (!in_game(way))
            return 0;
        uint8_t *const skeleton = ((skeleton_fn *)way)(person);
        if (skeleton == 0)
            return 0;
        uint8_t *const data = *(uint8_t **)(skeleton + 0x18);
        const float *const ways = data != 0 ? *(const float **)(data + 0x30) : 0;
        const uint32_t bones = *(uint32_t *)(skeleton + 0x1D0);
        float high = 0, across = 0;
        if (ways == 0 || bones == 0 || bones > 4096 || !stands_at(skeleton, ways, bones, "skel_neck1", 2, &high) ||
            !stands_at(skeleton, ways, bones, "skel_l_upperarm", 0, &across) || high < 0.1f)
            return 0;
        *neck = (uint32_t)(high * 1000.0f + 0.5f);
        *left = across > 0;
        return 1;
    } __except (1) {
        STORE(fault, 1);
        return 0;
    }
}

static wounded *find(const uint64_t *handle, int make)
{
    wounded *empty = 0;
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i) {
        if (people[i].person != 0 && people[i].handle[0] == handle[0] && people[i].handle[1] == handle[1])
            return &people[i];
        if (people[i].person == 0 && empty == 0)
            empty = &people[i];
    }
    return make ? empty : 0;
}

static void forget_all(void)
{
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        STORE(people[i].person, 0);
}

// Somebody else may stand where one was who is gone.
static void VISE_CALL on_tick(void *user, double seconds)
{
    (void)user;
    if (seen_city && starting()) {
        in_city += seconds;
        if (in_city >= FINE_AFTER && !write_note(SWITCHED_ON))
            in_city = 0; // tried again
    }
    for (uint32_t i = 0; i < MOST_PEOPLE; ++i)
        if (people[i].person != 0 && (LOAD(fault) || (uint64_t)person_of(people[i].handle) != people[i].person))
            STORE(people[i].person, 0);
}

static int hex_word(vise_str_view_t got, size_t at, uint32_t *out)
{
    uint32_t value = 0;
    for (uint32_t i = 0; i < 8; ++i) {
        const int d = digit(got.data[at + i]);
        if (d < 0)
            return 0;
        value = value << 4 | (uint32_t)d;
    }
    *out = value;
    return 1;
}

static void VISE_CALL on_word(void *user, vise_str_view_t name, vise_str_view_t got)
{
    char text[160];
    (void)user;
    (void)name;
    if (begins(got, "\"off\"")) {
        write_note(SWITCHED_OFF);
        forget_all();
        return;
    }
    if (begins(got, "\"on\"")) {
        if (noted == SWITCHED_OFF)
            write_note(SWITCHED_ON); // from the next start on
        return;
    }
    if (begins(got, "\"tidy all\"") || begins(got, "\"tidy ours\"") || begins(got, "\"tidy none\"")) {
        STORE(tidy, got.data[6] == 'a' ? TIDY_ALL : got.data[6] == 'o' ? TIDY_OURS : TOUCH_NONE);
        return;
    }
    if (begins(got, "\"count\"")) {
        char *at = put_number(put(text, "\"tidied "), LOAD(wrote));
        at = put_number(put(at, " "), LOAD(cleared));
        at = put_number(put(at, " "), LOAD(others));
        at = put_long(put(at, " "), LOAD(other_value));
        at = put_long(put(at, " "), LOAD(other_kind));
        at = put_long(put(at, " "), LOAD(lowest));
        put(put_long(put(at, " "), LOAD(highest)), "\"");
        say(text);
        return;
    }
    const char *const why = state();
    if (begins(got, "\"hello\"")) {
        seen_city = why_not == 0 || !is_word((const uint8_t *)why_not, "last", 1); // after two failed starts the player decides
        if (why == 0)
            say("\"ready 1\"");
        else {
            char *const at = put(put(put(text, "\"ready 0 "), why), " ");
            uint32_t have = 0;
            for (uint32_t left = LOAD(done); left != 0; left &= left - 1u)
                ++have;
            if (why_not == native_makes)
                native_says(&have);
            put(put_number(at, have), "\"");
            say(text);
        }
        return;
    }
    const int ask = begins(got, "\"ask "), wounds = begins(got, "\"wounds "), whole = begins(got, "\"whole "), through = begins(got, "\"through ");
    const uint32_t from = ask ? 5 : wounds ? 8 : whole ? 7 : 9;
    _Alignas(16) uint64_t handle[2] = {0, 0};
    if ((!ask && !wounds && !whole && !through) || got.len < from + 33u)
        return;
    for (uint32_t i = 0; i < 16; ++i) {
        const int high = digit(got.data[from + i * 2]), low = digit(got.data[from + 1 + i * 2]);
        if (high < 0 || low < 0)
            return;
        handle[i / 8] |= (uint64_t)(high << 4 | low) << (i % 8 * 8);
    }
    size_t at = from + 32;
    uint32_t words[MOST_WOUNDS] = {0, 0, 0, 0, 0, 0}, n = 0;
    uint32_t kind = NO_CLOTH;
    if (through) {
        if (at + 9 >= got.len || got.data[at] != ' ' || !hex_word(got, at + 1, &kind) || (kind & ~MAY_SAY) != 0)
            return;
        at += 9;
    }
    while ((wounds || through) && n < MOST_WOUNDS && at + 9 < got.len && got.data[at] == ' ') {
        if (!hex_word(got, at + 1, &words[n]))
            return;
        ++n;
        at += 9;
    }
    if (at + 1 != got.len || got.data[at] != '"' || ((wounds || through) && n == 0) || (handle[0] == 0 && handle[1] == 0))
        return;
    if (whole) {
        wounded *const w = find(handle, 0);
        if (w != 0)
            STORE(w->person, 0);
        return;
    }
    if (why != 0) {
        refuse(handle, why);
        return;
    }
    uint8_t *const person = person_of(handle);
    if (person == 0) {
        refuse(handle, "gone");
        return;
    }
    if (ask) {
        uint32_t neck = 0, left = 0;
        if (!measure(person, &neck, &left)) {
            refuse(handle, "body");
            return;
        }
        put(put_number(put(put_number(put(put_handle(put(text, "\"body "), handle), " "), neck), " "), left), "\"");
        say(text);
        return;
    }
    wounded *const w = find(handle, 1);
    if (w == 0) {
        refuse(handle, "room");
        return;
    }
    w->handle[0] = handle[0];
    w->handle[1] = handle[1];
    for (uint32_t i = 0; i < MOST_WOUNDS; ++i)
        STORE(w->words[i], words[i]);
    // Where a hole goes right through, points of the clothes are taken away. The game's own cloth cannot do with that: it
    // threw one of them metres off, and a strip of shirt after it. So on this one the clothes follow the bones.
    uint32_t header = WOUNDED;
    for (uint32_t i = 0; i < n; ++i)
        if ((words[i] >> 25 & 31u) >= THROUGH)
            header |= kind;
    STORE(w->header, header);
    STORE(w->person, (uint64_t)person);
}

// For the stand-ins of gto-pieces.c. Loose clothes hang by the game's own cloth, which knows nothing of a part: our
// programs can leave that out. Without them the scripts take such clothes off.
void depth_no_cloth(const uint64_t *handle, int on)
{
    if (game == 0 || state() != 0)
        return;
    wounded *const w = find(handle, on);
    uint8_t *const person = w != 0 && on ? person_of(handle) : 0;
    if (w == 0)
        return;
    if (person != 0) {
        w->handle[0] = handle[0];
        w->handle[1] = handle[1];
        for (uint32_t i = 0; i < MOST_WOUNDS; ++i)
            STORE(w->words[i], 0);
        STORE(w->header, NO_CLOTH);
    }
    STORE(w->person, (uint64_t)person);
}

void depth_start(const vise_host_api_v1 *api)
{
    host = api;
    noted = read_note();
    vise_target_image_info_v1 image;
    clear((uint8_t *)&image, sizeof(image));
    image.size = sizeof(image);
    if (host->target_image(host->ctx, &image) == VISE_OK && image.base_address != 0 && image.image_size > DEVICE_AT + 8u) {
        game = (uint8_t *)image.base_address;
        game_bytes = image.image_size;
        if (noted == ONCE_MORE)
            why_not = "last"; // two starts in a row did not get as far as the city
        else if (noted != SWITCHED_ON && noted != STARTING)
            why_not = "off";
        else if (!write_note(noted == STARTING ? ONCE_MORE : STARTING))
            why_not = "note"; // nobody would know if this start fails
        else
            why_not = watch();
    } else {
        why_not = "game";
    }
    if (why_not != 0)
        tell_loader("0");
    else if (start != 0)
        tell_loader("1");
    char text[96];
    put(put(text, why_not == 0 ? "gto-depth: waiting for the programs that shape people" : "gto-depth: does nothing in this game: "), why_not == 0 ? "" : why_not);
    host->log(host->ctx, VISE_LOG_INFO, view(text));
    api->subscribe_event(api->ctx, view("gto.depth"), &on_word, 0, &subscription);
    api->register_tick(api->ctx, &on_tick, 0, &ticking);
}

void depth_end(void)
{
    if (starting() && why_not == 0)
        write_note(SWITCHED_ON); // the game was closed in good order, only before the city
    native_end();
    forget_all();
    why_not = "end";
    if (doors == 0)
        return;
    if (import != 0 && LOAD(*import) == (void *)&doors[CREATE])
        write_pointer(import, doors[CREATE].was);
    if (start != 0 && LOAD(*start) == ours_there)
        write_start(was_there);
    let_go();
    for (uint32_t i = 0; i < DOORS; ++i)
        if (doors[i].was != 0)
            STORE(doors[i].to, doors[i].was);
}
