// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Puts our instructions into one of the game's programs, for gto-depth.c. A program comes in a container (DXBC). One of its
// parts, DXIL, has an index, XDAT, whose entry of kind 13 is a packed copy of the console's own program and of what is
// known about it. The copy is unpacked, our words go behind the game's and jumps to them into it, and it is put back
// without packing it.
//
// After goreskin.cpp of Enhanced Gore 1.2 by HowardTW (MIT, see licenses/Enhanced-Gore.txt in the package). Whatever does
// not look exactly as expected is refused. No game and no Windows here, so that it can be tested anywhere.
#pragma once
#include "depth_programs.h"

#define MOST_UNPACKED (4u << 20)

static uint32_t get32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t get64(const uint8_t *p) { return get32(p) | (uint64_t)get32(p + 4) << 32; }
static void set32(uint8_t *p, uint32_t v)
{
    for (uint32_t i = 0; i < 4; ++i)
        p[i] = (uint8_t)(v >> i * 8);
}
static void set64(uint8_t *p, uint64_t v)
{
    set32(p, (uint32_t)v);
    set32(p + 4, (uint32_t)(v >> 32));
}
static void copy(uint8_t *to, const uint8_t *from, uint64_t bytes)
{
    for (uint64_t i = 0; i < bytes; ++i)
        ((volatile uint8_t *)to)[i] = from[i]; // or the compiler makes a call to memcpy of it, which is not there
}
static void clear(uint8_t *to, uint64_t bytes)
{
    for (uint64_t i = 0; i < bytes; ++i)
        ((volatile uint8_t *)to)[i] = 0;
}
static int same(const uint8_t *a, const uint8_t *b, uint32_t bytes)
{
    for (uint32_t i = 0; i < bytes; ++i)
        if (a[i] != b[i])
            return 0;
    return 1;
}

// Unpacking (RFC 1950 and 1951) ------------------------------------------------------------------

typedef struct {
    const uint8_t *in;
    uint64_t in_size, in_at;
    uint8_t *out;
    uint64_t out_size, out_at;
    uint32_t bits, count;
    int bad;
} unpacking;
typedef struct {
    uint16_t of_length[16], symbol[288];
} code_table;

static uint32_t take_bits(unpacking *u, uint32_t n)
{
    while (u->count < n) {
        if (u->in_at >= u->in_size) {
            u->bad = 1;
            return 0;
        }
        u->bits |= (uint32_t)u->in[u->in_at++] << u->count;
        u->count += 8;
    }
    const uint32_t v = u->bits & ((1u << n) - 1u);
    u->bits >>= n;
    u->count -= n;
    return v;
}

static void make_table(code_table *t, const uint8_t *lengths, uint32_t n)
{
    uint16_t from[16];
    clear((uint8_t *)t, sizeof(*t));
    for (uint32_t i = 0; i < n; ++i)
        ++t->of_length[lengths[i]];
    t->of_length[0] = 0;
    from[1] = 0;
    for (uint32_t i = 1; i < 15; ++i)
        from[i + 1] = (uint16_t)(from[i] + t->of_length[i]);
    for (uint32_t i = 0; i < n; ++i)
        if (lengths[i] != 0)
            t->symbol[from[lengths[i]]++] = (uint16_t)i;
}

static uint32_t take_symbol(unpacking *u, const code_table *t)
{
    int32_t code = 0, first = 0, at = 0;
    for (uint32_t length = 1; length < 16 && !u->bad; ++length) {
        code |= (int32_t)take_bits(u, 1);
        const int32_t count = t->of_length[length];
        if (code - first < count)
            return t->symbol[at + code - first];
        at += count;
        first = (first + count) << 1;
        code <<= 1;
    }
    u->bad = 1;
    return 0;
}

static void unpack_codes(unpacking *u, const code_table *words, const code_table *ways)
{
    static const uint16_t length_from[29] = {3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
    static const uint8_t length_bits[29] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
    static const uint16_t way_from[30] = {1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577};
    static const uint8_t way_bits[30] = {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};
    while (!u->bad) {
        uint32_t symbol = take_symbol(u, words);
        if (u->bad || symbol == 256)
            return;
        if (symbol < 256) {
            if (u->out_at >= u->out_size)
                u->bad = 1;
            else
                u->out[u->out_at++] = (uint8_t)symbol;
            continue;
        }
        symbol -= 257;
        if (symbol >= 29) {
            u->bad = 1;
            return;
        }
        const uint32_t length = length_from[symbol] + take_bits(u, length_bits[symbol]);
        const uint32_t way = take_symbol(u, ways);
        if (u->bad || way >= 30) {
            u->bad = 1;
            return;
        }
        const uint32_t back = way_from[way] + take_bits(u, way_bits[way]);
        if (u->bad || back > u->out_at || length > u->out_size - u->out_at) {
            u->bad = 1;
            return;
        }
        for (uint32_t i = 0; i < length; ++i, ++u->out_at)
            ((volatile uint8_t *)u->out)[u->out_at] = u->out[u->out_at - back];
    }
}

static void unpack_with_tables(unpacking *u, int fixed)
{
    static const uint8_t order[19] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
    uint8_t lengths[320];
    code_table words, ways;
    uint32_t word_count = 288, way_count = 30;
    clear(lengths, sizeof(lengths));
    if (fixed) {
        for (uint32_t i = 0; i < 288; ++i)
            ((volatile uint8_t *)lengths)[i] = i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8;
        make_table(&words, lengths, 288);
        for (uint32_t i = 0; i < 30; ++i)
            ((volatile uint8_t *)lengths)[i] = 5;
        make_table(&ways, lengths, 30);
    } else {
        word_count = take_bits(u, 5) + 257;
        way_count = take_bits(u, 5) + 1;
        const uint32_t n = take_bits(u, 4) + 4;
        if (u->bad || word_count > 286 || way_count > 30) {
            u->bad = 1;
            return;
        }
        for (uint32_t i = 0; i < n; ++i)
            lengths[order[i]] = (uint8_t)take_bits(u, 3);
        make_table(&words, lengths, 19);
        clear(lengths, sizeof(lengths));
        for (uint32_t i = 0; i < word_count + way_count && !u->bad;) {
            const uint32_t symbol = take_symbol(u, &words);
            uint32_t times = 1, value = symbol;
            if (symbol == 16) {
                if (i == 0) {
                    u->bad = 1;
                    return;
                }
                value = lengths[i - 1];
                times = 3 + take_bits(u, 2);
            } else if (symbol > 16) {
                value = 0;
                times = symbol == 17 ? 3 + take_bits(u, 3) : 11 + take_bits(u, 7);
            }
            if (times > word_count + way_count - i) {
                u->bad = 1;
                return;
            }
            while (times-- > 0)
                ((volatile uint8_t *)lengths)[i++] = (uint8_t)value;
        }
        if (u->bad)
            return;
        make_table(&words, lengths, word_count);
        make_table(&ways, lengths + word_count, way_count);
    }
    unpack_codes(u, &words, &ways);
}

static uint32_t sum_of(const uint8_t *at, uint64_t bytes)
{
    uint32_t a = 1, b = 0;
    for (uint64_t i = 0; i < bytes; ++i) {
        a = (a + at[i]) % 65521u;
        b = (b + a) % 65521u;
    }
    return b << 16 | a;
}

// All blocks of a stream, one after the other.
static int unpack_blocks(unpacking *u)
{
    uint32_t last = 0;
    while (!last && !u->bad) {
        last = take_bits(u, 1);
        const uint32_t kind = take_bits(u, 2);
        if (u->bad || kind == 3)
            return 0;
        if (kind != 0) {
            unpack_with_tables(u, kind == 1);
            continue;
        }
        u->bits = u->count = 0;
        if (u->in_size - u->in_at < 4)
            return 0;
        const uint8_t *const in = u->in + u->in_at;
        const uint32_t n = in[0] | (uint32_t)in[1] << 8, not_n = in[2] | (uint32_t)in[3] << 8;
        u->in_at += 4;
        if ((n ^ not_n) != 0xFFFFu || n > u->in_size - u->in_at || n > u->out_size - u->out_at)
            return 0;
        copy(u->out + u->out_at, u->in + u->in_at, n);
        u->in_at += n;
        u->out_at += n;
    }
    return !u->bad;
}

// True when all of it came out, no more and no less.
static int unpack(const uint8_t *in, uint64_t in_size, uint8_t *out, uint64_t out_size)
{
    unpacking u;
    if (in_size < 6 || (in[0] & 15) != 8 || (in[0] * 256u + in[1]) % 31u != 0 || (in[1] & 32) != 0)
        return 0;
    clear((uint8_t *)&u, sizeof(u));
    u.in = in;
    u.in_size = in_size;
    u.in_at = 2;
    u.out = out;
    u.out_size = out_size;
    if (!unpack_blocks(&u) || u.out_at != out_size || in_size - u.in_at < 4)
        return 0;
    const uint8_t *const s = in + u.in_at;
    return ((uint32_t)s[0] << 24 | (uint32_t)s[1] << 16 | (uint32_t)s[2] << 8 | s[3]) == sum_of(out, out_size);
}

// The same kind of stream, but nothing in it is packed. Returns how long it is.
static uint64_t wrap(const uint8_t *in, uint64_t in_size, uint8_t *out)
{
    uint64_t at = 2;
    out[0] = 0x78;
    out[1] = 0x01;
    for (uint64_t from = 0; from < in_size;) {
        const uint32_t n = in_size - from > 65535u ? 65535u : (uint32_t)(in_size - from);
        out[at] = from + n == in_size;
        out[at + 1] = (uint8_t)n;
        out[at + 2] = (uint8_t)(n >> 8);
        out[at + 3] = (uint8_t)~n;
        out[at + 4] = (uint8_t)(~n >> 8);
        copy(out + at + 5, in + from, n);
        at += 5 + n;
        from += n;
    }
    const uint32_t sum = sum_of(in, in_size);
    for (uint32_t i = 0; i < 4; ++i)
        out[at++] = (uint8_t)(sum >> (24 - i * 8));
    return at;
}

// Containers -------------------------------------------------------------------------------------

static const program *program_of(const uint8_t *c, uint64_t size)
{
    if (c == 0 || size < 64)
        return 0;
    for (uint32_t i = 0; i < PROGRAMS; ++i)
        if (programs[i].size == size && same(c, (const uint8_t *)"DXBC", 4) && same(c + 4, programs[i].digest, 16))
            return &programs[i];
    return 0;
}

typedef struct {
    const uint8_t *data; // the part
    uint32_t data_size, entry, from; // its index entry, and where the packed copy begins
    uint64_t packed, unpacked;
} inner;

// Finds the packed copy. False when it isn't what was expected.
static int look_inside(const uint8_t *c, uint32_t size, uint32_t part, inner *in)
{
    const uint32_t at = get32(c + 32 + 4 * part);
    const uint8_t *const d = c + at + 8;
    const uint32_t n = get32(c + at + 4);
    if (size < 32 || n < 0x24 || !same(d + 0x18, (const uint8_t *)"XDAT", 4))
        return 0;
    const uint32_t entries = get32(d + 0x1C);
    in->entry = 0;
    for (uint32_t e = 0; e < entries && e < 64 && in->entry == 0; ++e)
        if (0x24u + 12u * e + 12u <= n && get32(d + 0x24 + 12 * e) == 13)
            in->entry = 0x24 + 12 * e;
    if (in->entry == 0)
        return 0;
    const uint64_t from = get32(d + in->entry + 4), length = get32(d + in->entry + 8);
    if (from + length > n || length < 24 || !same(d + from, (const uint8_t *)"XBCH", 4) || get32(d + from + 4) != 3)
        return 0;
    in->data = d;
    in->data_size = n;
    in->from = (uint32_t)from;
    in->packed = get64(d + from + 8);
    in->unpacked = get64(d + from + 16);
    return in->packed <= length - 24 && in->unpacked >= 0x100 && in->unpacked <= MOST_UNPACKED;
}

// The part with the packed copy, checked together with all the others. False: the container is refused.
static int find_inside(const uint8_t *c, uint64_t size, inner *in, uint32_t *which)
{
    if (get32(c + 24) != size)
        return 0;
    const uint32_t parts = get32(c + 28);
    if (parts == 0 || parts > 64 || 32u + 4u * parts > size)
        return 0;
    *which = parts;
    uint64_t all = 32 + 4 * parts;
    for (uint32_t i = 0; i < parts; ++i) {
        const uint64_t at = get32(c + 32 + 4 * i);
        if (at + 8 > size || get32(c + at + 4) > size - at - 8)
            return 0;
        all += 8ull + get32(c + at + 4);
        if (all > size)
            return 0; // they overlap, and written one after another they would need more room
        if (!same(c + at, (const uint8_t *)"DXIL", 4))
            continue;
        if (*which != parts || !look_inside(c, (uint32_t)size, i, in))
            return 0; // two of them, or not the expected
        *which = i;
    }
    return *which != parts;
}

// How much room the new container needs at most, and how much its making. 0: it is refused.
static uint64_t room_for(const uint8_t *c, uint64_t size, uint64_t *work)
{
    const program *const p = program_of(c, size);
    inner in;
    uint32_t which;
    if (p == 0 || !find_inside(c, size, &in, &which))
        return 0;
    *work = in.unpacked + 256 + p->code + 4ull * p->more_count;
    return size + 1024 + *work + 5 * (*work / 65535 + 1);
}

// Writes the new container to `out`, which has room_for bytes, with `raw` of its work bytes to work in, zeros in both.
// Returns its size, 0 when it is refused.
static uint64_t remake(const uint8_t *c, uint64_t size, uint8_t *raw, uint8_t *out)
{
    const program *const p = program_of(c, size);
    inner in;
    uint32_t which;
    if (p == 0 || !find_inside(c, size, &in, &which))
        return 0;
    // "FSSM", a version, the size of what follows; in there at 0x60 the place of the program's record.
    if (!unpack(in.data + in.from + 24, in.packed, raw, in.unpacked) || !same(raw, (const uint8_t *)"FSSM", 4) || get64(raw + 8) != in.unpacked - 16)
        return 0;
    const uint64_t inside = in.unpacked - 16, record = get64(raw + 16 + 0x60);
    if (inside < 0x54 || record > inside - 0x54)
        return 0;
    uint8_t *const r = raw + 16 + record; // where the program is, how long it is, and at 0x50 its registers
    const uint64_t code = get64(r), bytes = get64(r + 8);
    if (bytes != p->code || bytes > inside || code > inside - bytes)
        return 0;
    const uint64_t where = (inside + 255) & ~255ull;
    uint8_t *const now = raw + 16 + where;
    copy(now, raw + 16 + code, bytes);
    for (uint32_t i = 0; i < p->place_count; ++i)
        for (int32_t w = 0; w < p->places[i].words; ++w) {
            const uint64_t at = p->places[i].at + 4ull * (uint32_t)w;
            if (at + 4 > bytes || get32(now + at) != p->places[i].was[w])
                return 0;
            set32(now + at, p->places[i].now[w]);
        }
    for (uint32_t i = 0; i < p->more_count; ++i)
        set32(now + bytes + 4ull * i, p->more[i]);
    const uint32_t registers = get32(r + 0x50);
    set32(r + 0x50, (registers & ~0x3FFu) | ((registers & 0x3FFu) > p->registers ? (registers & 0x3FFu) : p->registers));
    set64(r, where);
    set64(r + 8, bytes + 4ull * p->more_count);
    const uint64_t raw_size = 16 + where + bytes + 4ull * p->more_count;
    set64(raw + 8, raw_size - 16);

    const uint32_t parts = get32(c + 28);
    uint64_t at = 32 + 4 * parts;
    copy(out, c, at);
    for (uint32_t i = 0; i < parts; ++i) {
        const uint8_t *const part = c + get32(c + 32 + 4 * i);
        const uint32_t n = get32(part + 4);
        uint8_t *const d = out + at + 8;
        uint64_t length = n;
        copy(out + at, part, 8 + (uint64_t)n);
        if (i == which) {
            const uint64_t blob = (length + 3) & ~3ull;
            const uint64_t z = wrap(raw, raw_size, d + blob + 24);
            copy(d + blob, (const uint8_t *)"XBCH", 4);
            set32(d + blob + 4, 3);
            set64(d + blob + 8, z);
            set64(d + blob + 16, raw_size);
            set32(d + in.entry + 4, (uint32_t)blob);
            set32(d + in.entry + 8, (uint32_t)(24 + z));
            length = (blob + 24 + z + 3) & ~3ull;
        }
        set32(out + 32 + 4 * i, (uint32_t)at);
        set32(out + at + 4, (uint32_t)length);
        at += 8 + length;
    }
    set32(out + 24, (uint32_t)at);
    // Its digest: another program, for a layer that keeps what it translated by that.
    uint64_t sum = 0xCBF29CE484222325ull;
    for (uint64_t i = 20; i < at; ++i)
        sum = (sum ^ out[i]) * 0x100000001B3ull;
    set64(out + 4, get64(c + 4) ^ sum);
    return at;
}
