// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// The native version of Tequila has the game's programs ready before the game starts, so gto-depth.c never sees one. But it takes
// changed programs from a folder of a mod, mods\compat\<name>\shaders, and prepares them itself at its next start. This makes our
// 21 for it, out of the player's own copy of the game, in mods\compat\gto-bodies, and tells whether the runner took them.
//
// Part of gto-depth.c. What it writes: that folder, nothing else. What it reads: shaders.rpf of the game. To go back, delete the folder.

#pragma once
#include "depth_native.h"

enum {
    NATIVE_NOT,     // another runner: the programs come by while the game starts
    NATIVE_READY,   // it runs ours
    NATIVE_MISSING, // ours have to be made for it first
    NATIVE_RESTART, // they are there, and it takes them at the next start
    NATIVE_REFUSED, // they were there when it started, and it did not take them
    NATIVE_OTHER,   // Enhanced Gore, or somebody's own programs, have the place
};

__declspec(dllimport) void *__stdcall VirtualAlloc(void *at, uint64_t bytes, uint32_t how, uint32_t protection);
__declspec(dllimport) int __stdcall VirtualFree(void *at, uint64_t bytes, uint32_t how);
__declspec(dllimport) uint32_t __stdcall GetEnvironmentVariableW(const uint16_t *name, uint16_t *out, uint32_t room);
__declspec(dllimport) uint32_t __stdcall GetModuleFileNameW(void *module, uint16_t *out, uint32_t room);
__declspec(dllimport) uint32_t __stdcall GetFileAttributesW(const uint16_t *path);
__declspec(dllimport) int __stdcall CreateDirectoryW(const uint16_t *path, void *security);
__declspec(dllimport) int __stdcall DeleteFileW(const uint16_t *path);
__declspec(dllimport) void *__stdcall CreateFileW(const uint16_t *path, uint32_t access, uint32_t share, void *security, uint32_t how, uint32_t flags, void *like);
__declspec(dllimport) int __stdcall ReadFile(void *file, void *out, uint32_t bytes, uint32_t *had, void *later);
__declspec(dllimport) int __stdcall WriteFile(void *file, const void *from, uint32_t bytes, uint32_t *had, void *later);
__declspec(dllimport) int __stdcall CloseHandle(void *file);
__declspec(dllimport) void *__stdcall CreateThread(void *security, uint64_t stack, uint32_t(__stdcall *run)(void *), void *user, uint32_t flags, uint32_t *id);
__declspec(dllimport) uint32_t __stdcall WaitForSingleObject(void *thing, uint32_t ms);

#define NOT_THERE 0xFFFFFFFFu
#define NO_FILE ((void *)~0ull)
#define LONG_PATH 1024u
#define READ_PIECE (8u << 20)
#define ALL ((1u << PROGRAMS) - 1u)
#define OURS "gto-bodies"

typedef struct {
    uint64_t result[2];
    uint32_t at, at_high;
    void *event;
} place_in_file;

static uint32_t add(uint16_t *path, uint32_t at, const char *text)
{
    while (*text != 0 && at + 1 < LONG_PATH)
        path[at++] = (uint8_t)*text++;
    path[at] = 0;
    return at;
}

static uint32_t add_path(uint16_t *path, const uint16_t *from)
{
    uint32_t at = 0;
    while (from[at] != 0 && at + 1 < LONG_PATH) {
        ((volatile uint16_t *)path)[at] = from[at];
        ++at;
    }
    path[at] = 0;
    return at;
}


// How long what the environment says under that name is. 0: nothing, or too much.
static uint32_t environment(const char *name, uint16_t *out, uint32_t room)
{
    uint16_t wide[40];
    uint32_t i = 0;
    for (; name[i] != 0 && i < 39; ++i)
        wide[i] = (uint8_t)name[i];
    wide[i] = 0;
    const uint32_t n = GetEnvironmentVariableW(wide, out, room);
    return n < room ? n : 0;
}

static int there(const uint16_t *path) { return GetFileAttributesW(path) != NOT_THERE; }

static int write_file(const uint16_t *path, const uint8_t *from, uint32_t bytes)
{
    uint32_t had = 0;
    void *const file = CreateFileW(path, 0x40000000u, 0, 0, 2, 0x80u, 0);
    if (file == NO_FILE)
        return 0;
    const int fine = WriteFile(file, from, bytes, &had, 0) && had == bytes;
    CloseHandle(file);
    return fine;
}

static uint32_t read_at(void *file, uint64_t from, uint8_t *out, uint32_t bytes)
{
    place_in_file where;
    uint32_t had = 0;
    clear((uint8_t *)&where, sizeof(where));
    where.at = (uint32_t)from;
    where.at_high = (uint32_t)(from >> 32);
    return ReadFile(file, out, bytes, &had, &where) ? had : 0;
}

// What our words are, in one number: files made by another version of this plugin are made anew.
static uint64_t stamp(void)
{
    uint64_t all = 14695981039346656037ull;
#define WITH(v) all = (all ^ (v)) * 1099511628211ull
    for (uint32_t i = 0; i < PROGRAMS; ++i) {
        WITH(programs[i].size);
        WITH(programs[i].registers);
        for (uint32_t k = 0; k < programs[i].place_count; ++k) {
            WITH(programs[i].places[k].at);
            WITH(programs[i].places[k].now[0]);
            WITH(programs[i].places[k].now[1]);
        }
        for (uint32_t k = 0; k < programs[i].more_count; ++k)
            WITH(programs[i].more[k]);
    }
#undef WITH
    return all;
}

static void put_hex(char *out, uint64_t value)
{
    for (uint32_t i = 0; i < 16; ++i)
        out[i] = "0123456789abcdef"[value >> (60 - 4 * i) & 15];
    out[16] = 0;
}

// Changes one of the game's programs and writes it under the name that the runner knows the game's own by.
static int write_changed(const uint8_t *c, uint64_t size, uint16_t *path, uint32_t shaders)
{
    uint64_t work = 0;
    const uint64_t room = room_for(c, size, &work);
    if (room == 0)
        return 0;
    uint8_t *const raw = VirtualAlloc(0, work, 0x3000u, 4), *const out = VirtualAlloc(0, room, 0x3000u, 4);
    int fine = 0;
    if (raw != 0 && out != 0) {
        const uint64_t bytes = remake(c, size, raw, out);
        if (bytes != 0) {
            char name[24];
            put_hex(name, name_of(c, size));
            add(path, add(path, shaders, name), ".dxbc");
            fine = write_file(path, out, (uint32_t)bytes);
        }
    }
    if (raw != 0)
        VirtualFree(raw, 0, 0x8000u);
    if (out != 0)
        VirtualFree(out, 0, 0x8000u);
    return fine;
}

// Makes all of them from `archive` in `folder`. While it does, the runner leaves the folder alone (disabled.txt). True when all are there.
static int native_make(const uint16_t *archive, const uint16_t *folder, const int32_t *stop, uint32_t *have)
{
    uint16_t path[LONG_PATH + 40];
    const uint32_t base = add_path(path, folder);
    uint32_t made = 0;
    if (base + 60 > LONG_PATH)
        return 0;
    CreateDirectoryW(path, 0);
    add(path, base, "\\disabled.txt");
    if (!write_file(path, (const uint8_t *)"made anew\r\n", 11))
        return 0;
    add(path, base, "\\made.txt");
    DeleteFileW(path);
    const uint32_t shaders = add(path, base, "\\shaders\\");
    path[shaders - 1] = 0;
    CreateDirectoryW(path, 0);
    path[shaders - 1] = '\\';

    void *const file = CreateFileW(archive, 0x80000000u, 3, 0, 3, 0x08000000u, 0); // read from the front to the end
    if (file == NO_FILE)
        return 0;
    uint8_t *const piece = VirtualAlloc(0, READ_PIECE, 0x3000u, 4), *const packed = VirtualAlloc(0, MOST_UNPACKED + 64, 0x3000u, 4),
                   *const whole = VirtualAlloc(0, MOST_UNPACKED, 0x3000u, 4);
    int fine = piece != 0 && packed != 0 && whole != 0;
    for (uint64_t from = 0; fine && made != ALL;) {
        const uint32_t n = read_at(file, from, piece, READ_PIECE);
        if (n < 20 || __atomic_load_n(stop, __ATOMIC_ACQUIRE))
            break;
        for (uint32_t i = 4; i + 12 <= n && made != ALL; ++i) {
            uint32_t length, size;
            if (piece[i] != (RECORD_MARK & 255) || !may_be_ours(piece + i, &length, &size))
                continue;
            if (read_at(file, from + i, packed, length) != length || !unpack_record(packed, length, whole, size))
                continue;
            const program *const p = program_of(whole, size);
            if (p == 0 || (made >> (p - programs) & 1) != 0)
                continue;
            if (!write_changed(whole, size, path, shaders)) {
                fine = 0;
                break;
            }
            made |= 1u << (p - programs);
            __atomic_fetch_add(have, 1, __ATOMIC_ACQ_REL);
        }
        if (n < READ_PIECE)
            break;
        from += READ_PIECE - 16; // a record's front may lie across
    }
    if (piece != 0)
        VirtualFree(piece, 0, 0x8000u);
    if (packed != 0)
        VirtualFree(packed, 0, 0x8000u);
    if (whole != 0)
        VirtualFree(whole, 0, 0x8000u);
    CloseHandle(file);
    if (!fine || made != ALL)
        return 0;
    static const char about[] = "# Wounds with depth of Grand Theft Oxygen, made on this PC from your own copy of the game.\r\n# Delete this folder to go back. Please don't pass it on.\r\npriority=0\r\n";
    add(path, base, "\\profile.ini");
    char text[24];
    put_hex(text, stamp());
    if (!write_file(path, (const uint8_t *)about, sizeof(about) - 1))
        return 0;
    add(path, base, "\\made.txt");
    if (!write_file(path, (const uint8_t *)text, 16))
        return 0;
    add(path, base, "\\disabled.txt");
    return DeleteFileW(path);
}

// The runner -----------------------------------------------------------------------------------------

static uint16_t ours[LONG_PATH], from_here[LONG_PATH];
static int32_t stopping, native_now = NATIVE_NOT, failed;
static uint32_t made_now;
static void *maker;

static int word_at(const uint16_t *at, const char *word)
{
    for (; *word != 0; ++word, ++at)
        if ((*at | (*at >= 'A' && *at <= 'Z' ? 32 : 0)) != (uint8_t)*word)
            return 0;
    return 1;
}

static int made_by_us(void)
{
    uint16_t path[LONG_PATH + 40];
    char want[24], got[24];
    const uint32_t base = add_path(path, ours);
    add(path, base, "\\disabled.txt");
    if (there(path))
        return 0;
    add(path, base, "\\made.txt");
    void *const file = CreateFileW(path, 0x80000000u, 3, 0, 3, 0x80u, 0);
    if (file == NO_FILE)
        return 0;
    uint32_t had = 0;
    const int read = ReadFile(file, got, 16, &had, 0) && had == 16;
    CloseHandle(file);
    put_hex(want, stamp());
    return read && same((const uint8_t *)got, (const uint8_t *)want, 16);
}

static int native_look(void)
{
    static uint16_t text[8192];
    uint32_t n = GetModuleFileNameW(0, text, LONG_PATH);
    if (n == 0 || n >= LONG_PATH - 80)
        return NATIVE_NOT;
    while (n > 0 && text[n - 1] != '\\')
        --n;
    if (n < 8 || !word_at(text + n - 8, "\\native\\")) // ...\native\<the game's program>
        return NATIVE_NOT;
    const uint32_t root = n - 7;
    text[root] = 0;
    uint32_t at = add_path(ours, text);
    at = add(ours, at, "mods");
    if (!there(ours)) {
        at = add(ours, root, "native\\mods"); // as the runner looks for it
        if (!there(ours))
            at = add(ours, root, "mods");
    }
    add(ours, at, "\\compat\\" OURS);
    at = environment("LARP_GAME_DIR", from_here, LONG_PATH - 40);
    if (at == 0)
        return NATIVE_NOT; // not the native version as we know it
    add(from_here, at, from_here[at - 1] == '\\' ? "shaders.rpf" : "\\shaders.rpf");
    if (environment("KEROSENE_GORE_PROGRAMS", text, 64) != 0 || environment("LARP_PC_RENDER_SWAP", text, LONG_PATH) != 0)
        return native_now = NATIVE_OTHER;
    // "<name>=<64 digits>;...": what the runner prepared for this start
    int took = 0;
    n = environment("TEQUILA_MOD_OVERLAYS", text, 8192);
    for (uint32_t i = 0; i < n && !took; ++i)
        took = (i == 0 || text[i - 1] == ';') && word_at(text + i, OURS "=");
    const int have = made_by_us();
    native_now = !have ? NATIVE_MISSING : took ? NATIVE_READY : NATIVE_REFUSED;
    return native_now;
}

static void make_folders(void)
{
    uint16_t path[LONG_PATH];
    const uint32_t n = add_path(path, ours);
    uint32_t back = n, slashes = 0; // ...\mods, then \compat
    while (back > 0 && slashes < 2)
        if (path[--back] == '\\')
            ++slashes;
    path[back] = 0;
    CreateDirectoryW(path, 0);
    path[back] = '\\';
    while (path[++back] != '\\')
        ;
    path[back] = 0;
    CreateDirectoryW(path, 0);
}

static uint32_t __stdcall make_them(void *user)
{
    (void)user;
    make_folders();
    if (native_make(from_here, ours, &stopping, &made_now))
        __atomic_store_n(&native_now, NATIVE_RESTART, __ATOMIC_RELEASE);
    else
        __atomic_store_n(&failed, 1, __ATOMIC_RELEASE);
    return 0;
}

static void native_begin(void)
{
    if (maker != 0 || native_now != NATIVE_MISSING)
        return;
    maker = CreateThread(0, 1u << 20, &make_them, 0, 0, 0);
    if (maker == 0)
        failed = 1;
}

static void native_end(void)
{
    __atomic_store_n(&stopping, 1, __ATOMIC_RELEASE);
    if (maker != 0) {
        WaitForSingleObject(maker, 0xFFFFFFFFu);
        CloseHandle(maker);
        maker = 0;
    }
}

static const char *native_says(uint32_t *have)
{
    *have = __atomic_load_n(&made_now, __ATOMIC_ACQUIRE);
    return __atomic_load_n(&native_now, __ATOMIC_ACQUIRE) == NATIVE_RESTART ? "once" : __atomic_load_n(&failed, __ATOMIC_ACQUIRE) ? "files" : "making";
}
