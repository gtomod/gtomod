// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// For a runner that prepares the game's programs before the game starts (the native version of Tequila). Nothing can be handed
// on there while the game starts, but the runner takes changed programs from a folder of a mod and prepares them itself:
// mods\compat\<name>\shaders\<sixteen hex digits>.dxbc. This finds our 21 in the player's own copy of the game (shaders.rpf), changes
// them as gto-depth.c does, and says what each has to be called. They are made on the player's PC and hold parts of the game, so
// they are never handed out.
//
// In shaders.rpf a program is a record: a length, the number 0xDDCE7, the same length again, the size of the container,
// and the container, packed (RFC 1951), which takes that length less 12. No game and no Windows here, so that it can be tested anywhere.
#pragma once
#include "depth_container.h"

// The name: the first eight bytes of the container's BLAKE3 -----------------------------------------
static const uint32_t sum_start[8] = {0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19};
enum { SUM_BEGIN = 1, SUM_END = 2, SUM_PARENT = 4, SUM_ROOT = 8 };

static uint32_t turned(uint32_t v, uint32_t by) { return v >> by | v << (32 - by); }

static void mix(uint32_t *s, uint32_t a, uint32_t b, uint32_t c, uint32_t d, uint32_t x, uint32_t y)
{
    s[a] += s[b] + x;
    s[d] = turned(s[d] ^ s[a], 16);
    s[c] += s[d];
    s[b] = turned(s[b] ^ s[c], 12);
    s[a] += s[b] + y;
    s[d] = turned(s[d] ^ s[a], 8);
    s[c] += s[d];
    s[b] = turned(s[b] ^ s[c], 7);
}

static void sum_block(uint32_t *value, const uint32_t *words, uint64_t number, uint32_t bytes, uint32_t flags)
{
    static const uint8_t next[16] = {2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8};
    uint32_t s[16], m[16], moved[16];
    for (uint32_t i = 0; i < 8; ++i)
        ((volatile uint32_t *)s)[i] = value[i];
    for (uint32_t i = 0; i < 4; ++i)
        s[8 + i] = sum_start[i];
    s[12] = (uint32_t)number;
    s[13] = (uint32_t)(number >> 32);
    s[14] = bytes;
    s[15] = flags;
    for (uint32_t i = 0; i < 16; ++i)
        ((volatile uint32_t *)m)[i] = words[i];
    for (uint32_t round = 0; round < 7; ++round) {
        for (uint32_t i = 0; i < 4; ++i)
            mix(s, i, 4 + i, 8 + i, 12 + i, m[2 * i], m[2 * i + 1]);
        for (uint32_t i = 0; i < 4; ++i)
            mix(s, i, 4 + (i + 1) % 4, 8 + (i + 2) % 4, 12 + (i + 3) % 4, m[8 + 2 * i], m[9 + 2 * i]);
        for (uint32_t i = 0; i < 16; ++i)
            moved[i] = m[next[i]];
        for (uint32_t i = 0; i < 16; ++i)
            ((volatile uint32_t *)m)[i] = moved[i];
    }
    for (uint32_t i = 0; i < 8; ++i)
        value[i] = s[i] ^ s[i + 8];
}

static void sum_start_of(uint32_t *value)
{
    for (uint32_t i = 0; i < 8; ++i)
        ((volatile uint32_t *)value)[i] = sum_start[i];
}

static void sum_chunk(const uint8_t *at, uint64_t bytes, uint64_t number, uint32_t root, uint32_t *value)
{
    uint64_t from = 0;
    sum_start_of(value);
    do {
        const uint32_t n = bytes - from > 64 ? 64 : (uint32_t)(bytes - from);
        uint8_t block[64];
        uint32_t words[16];
        clear(block, 64);
        copy(block, at + from, n);
        for (uint32_t i = 0; i < 16; ++i)
            words[i] = get32(block + 4 * i);
        sum_block(value, words, number, n, (from == 0 ? SUM_BEGIN : 0u) | (from + n == bytes ? SUM_END | root : 0u));
        from += n;
    } while (from < bytes);
}

static void sum_pair(const uint32_t *left, const uint32_t *right, uint32_t root, uint32_t *value)
{
    uint32_t words[16];
    for (uint32_t i = 0; i < 8; ++i) {
        ((volatile uint32_t *)words)[i] = left[i];
        ((volatile uint32_t *)words)[8 + i] = right[i];
    }
    sum_start_of(value);
    sum_block(value, words, 0, 64, SUM_PARENT | root);
}

static uint64_t name_of(const uint8_t *c, uint64_t bytes)
{
    uint32_t waiting[40][8], value[8], deep = 0;
    if (bytes <= 1024) {
        sum_chunk(c, bytes, 0, SUM_ROOT, value);
    } else {
        const uint64_t chunks = (bytes + 1023) / 1024;
        for (uint64_t i = 0; i + 1 < chunks; ++i) {
            sum_chunk(c + 1024 * i, 1024, i, 0, value);
            for (uint64_t whole = i + 1; (whole & 1) == 0; whole >>= 1)
                sum_pair(waiting[--deep], value, 0, value);
            for (uint32_t k = 0; k < 8; ++k)
                ((volatile uint32_t *)waiting[deep])[k] = value[k];
            ++deep;
        }
        sum_chunk(c + 1024 * (chunks - 1), bytes - 1024 * (chunks - 1), chunks - 1, 0, value);
        while (deep > 0) {
            --deep;
            sum_pair(waiting[deep], value, deep == 0 ? SUM_ROOT : 0, value);
        }
    }
    uint8_t first[8];
    set32(first, value[0]);
    set32(first + 4, value[1]);
    uint64_t name = 0;
    for (uint32_t i = 0; i < 8; ++i)
        name = name << 8 | first[i];
    return name;
}

// The archive --------------------------------------------------------------------------------------
#define RECORD_MARK 0x000DDCE7u

// Whether a record with the mark at `at` may hold one of ours. Says how many bytes it has behind the mark, and its container.
static int may_be_ours(const uint8_t *at, uint32_t *length, uint32_t *size)
{
    if (get32(at) != RECORD_MARK || get32(at - 4) != get32(at + 4))
        return 0;
    *length = get32(at + 4);
    *size = get32(at + 8);
    if (*length <= 12 || *length > MOST_UNPACKED)
        return 0;
    for (uint32_t i = 0; i < PROGRAMS; ++i)
        if (((const volatile program *)programs)[i].size == *size) // out of the table, which the checks change
            return 1;
    return 0;
}

// Unpacks the container of that record: true when all of it came out, no more and no less.
static int unpack_record(const uint8_t *at, uint32_t length, uint8_t *out, uint32_t size)
{
    unpacking u;
    clear((uint8_t *)&u, sizeof(u));
    u.in = at + 12;
    u.in_size = length - 12;
    u.out = out;
    u.out_size = size;
    return unpack_blocks(&u) && u.out_at == size;
}
