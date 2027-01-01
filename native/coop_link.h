// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// How up to four players' games talk to each other. One hosts, the others are guests and talk to the host only, who passes
// things on. No server in between. Nothing here knows Windows, VISE or the game, so it is checked by itself.
//
// Two kinds of messages, both short text:
//   state   the newest one counts, a lost one doesn't matter (where somebody is). Each player has CHANNELS of them
//   event   arrives once and in order, sent again until the other side has it (a bite, a round that starts)
//
// Whatever comes in may be from anybody. A packet counts only with the secret number of the game in it and, once somebody
// is in, only from that address. Text with anything but plain letters and signs is thrown away.
#pragma once
#include <stddef.h>
#include <stdint.h>

#define PLAYERS 4u
#define CHANNELS 16u
#define TEXT 900u      // of one message
#define PACKET 1200u   // fits every connection without being cut up
#define WAITING 96u    // events on their way to one player
#define NAME 24u
#define ALSO 3u        // more addresses to look for the host at
#define KNOWN 16u      // friends who may come in without a code
#define PROTOCOL 1u
#define HEAD 16u       // "GTO", protocol, kind, slot, 2 free, secret number (8)
#define ITEM 10u       // kind, from, to or channel, free, length (2), number (4)

#define AGAIN_MS 150u  // until an event is sent again
#define FLUSH_MS 33u
#define TOLD 5u        // how often each state goes out in all, the last one after 4.5 s
#define TOLD_MS 300u
#define ALIVE_MS 500u  // something is sent at least this often
#define GONE_MS 15000u // the game stands still while it loads
#define HELLO_MS 400u
#define JOIN_MS 10000u
#define ASK_MS 1000u    // how long an answer takes is measured this often

enum { K_HELLO = 1, K_WELCOME, K_REFUSED, K_BYE, K_DATA, K_ASK, K_ANSWER, K_KNOCK, K_LOST, K_WAIT }; // a knock only opens the way (coop_around.h)
enum { I_STATE = 1, I_EVENT, I_JOINED, I_LEFT };
enum { R_VERSION = 1, R_FULL, R_NO_ANSWER, R_CLOSED, R_LOST, R_NO, R_OUT }; // lost: nothing heard, but nobody said goodbye
enum { TO_ALL = 255 };
enum { OFF, HOST, JOINING, GUEST };
enum { D_FREE, D_WAITS, D_YES, D_NO }; // somebody at the door
// What is worth a line in the log. The numbers are the slot and one more.
enum { N_ASKS = 1, N_VERSION, N_OLD, N_FULL, N_IN, N_AGAIN, N_BACK, N_SILENT, N_BYE, N_BEHIND, N_STRANGER, N_HELLO, N_WELCOME, N_REFUSED, N_WAITS, N_WENT, N_HELD, N_OUT };

typedef struct address { uint32_t ip; uint16_t port; } address; // both as numbers, 127.0.0.1 is 0x7F000001

typedef struct waiting { uint32_t id; uint64_t sent; uint16_t length; uint8_t kind, from, to; char text[TEXT]; } waiting;

typedef struct counts {
    uint32_t in, out, in_bytes, out_bytes, lost, again, silent; // silent: the longest time without a packet, ms
    uint32_t took, took_most, answers;                          // an answer, ms: all of them together, and the longest
} counts;

typedef struct peer {
    int used;
    address at;
    uint64_t heard, sent;
    uint32_t nonce;                    // tells a second try to join from a new one
    uint64_t secret;                   // what it came in with: that of the invite code, or its own
    uint32_t next_out, next_in;        // events: the number of the next one
    uint32_t first, many;              // of the ring
    uint32_t packet_out;
    int must_answer;
    waiting ring[WAITING];
    waiting early[WAITING];            // came before one that is still missing, by number
    uint32_t seen[PLAYERS][CHANNELS];  // the packet that the newest state came in
    uint8_t dirty[PLAYERS][CHANNELS];
    uint8_t told[PLAYERS][CHANNELS];   // how often the newest state has been sent. Nobody confirms it, so it goes out a few times
    uint64_t next[PLAYERS][CHANNELS];  // when that is due
    counts now;                        // since the last look, for the log
    uint32_t newest;                   // packet
    uint64_t asked;
} peer;

// With link.asks somebody who knocks waits until the host has said yes or no.
#define DOORS 4u
#define MET 8u
#define DOOR_MS 5000u   // without a knock they have given up
#define NO_MS 60000u    // so long a no counts for the next try as well
typedef struct door { int is; uint32_t id, nonce; address at; uint64_t secret, heard, since; char name[NAME]; } door;
typedef struct met { uint32_t ip; int out; char name[NAME]; } met; // who was in this game: may come back, or was sent out and is asked about

typedef struct link link;
typedef struct outside {
    void *user;
    void (*send)(void *user, address to, const uint8_t *bytes, uint32_t many);
    void (*joined)(void *user, uint32_t slot, const char *name);
    void (*left)(void *user, uint32_t slot);
    void (*state)(void *user, uint32_t slot, uint32_t channel, const char *text, uint32_t length);
    void (*event)(void *user, uint32_t slot, const char *text, uint32_t length);
    void (*in)(void *user, uint32_t slot);       // the guest has a place
    void (*over)(void *user, uint32_t reason);   // the guest is out
    void (*note)(void *user, uint32_t what, uint32_t slot, uint32_t more, const char *text); // for the log. May be 0
} outside;

struct link {
    int role;
    uint32_t slot, nonce, hellos, strangers;
    uint64_t secret, now, began, hello_at, flushed;
    char version[NAME], name[NAME];
    char names[PLAYERS][NAME];         // "" is nobody
    outside out;
    peer peers[PLAYERS];               // the host: by slot. A guest: only peers[0]
    char states[PLAYERS][CHANNELS][TEXT];
    uint16_t lengths[PLAYERS][CHANNELS];
    uint64_t known[KNOWN];             // the host: secrets of friends who may come in without a code. 0 is none
    address also[ALSO];                // joining: the host may be reached here too. 0 is none
    int asks;                          // the host: 1 about new ones, 2 also about friends with a secret of their own
    int held;                          // joining: the host has been asked
    uint32_t last_door, next_met;
    door doors[DOORS];
    met mets[MET];
    uint32_t patience; // ms to look for the host, 0: JOIN_MS. Set it after link_join
};

static void cl_copy(void *to, const void *from, uint32_t many)
{
    volatile uint8_t *t = to; // volatile: so that the compiler doesn't make a call to memcpy of it
    const uint8_t *f = from;
    for (uint32_t i = 0; i < many; ++i)
        t[i] = f[i];
}
static void cl_clear(void *to, uint32_t many)
{
    volatile uint8_t *t = to;
    for (uint32_t i = 0; i < many; ++i)
        t[i] = 0;
}
static void cl_put(uint8_t *at, uint64_t value, uint32_t bytes)
{
    for (uint32_t i = 0; i < bytes; ++i)
        at[i] = (uint8_t)(value >> (8 * i));
}
static uint64_t cl_get(const uint8_t *at, uint32_t bytes)
{
    uint64_t v = 0;
    for (uint32_t i = 0; i < bytes; ++i)
        v |= (uint64_t)at[i] << (8 * i);
    return v;
}
// Plain text that can stand between quotes as it is.
static int cl_plain(const char *text, uint32_t length)
{
    for (uint32_t i = 0; i < length; ++i)
        if (text[i] < 32 || text[i] > 126 || text[i] == '"' || text[i] == '\\')
            return 0;
    return 1;
}
static void cl_name(char *to, const char *from, uint32_t length)
{
    uint32_t n = 0;
    for (; n < length && n < NAME - 1 && from[n] != 0; ++n)
        to[n] = cl_plain(from + n, 1) ? from[n] : '?';
    if (n == 0)
        to[n++] = '?';
    to[n] = 0;
}
static int cl_same_text(const char *a, const char *b)
{
    while (*a != 0 && *a == *b)
        ++a, ++b;
    return *a == *b;
}
static int cl_same_bytes(const char *a, const char *b, uint32_t n)
{
    while (n > 0 && a[n - 1] == b[n - 1])
        --n;
    return n == 0;
}
static uint32_t cl_length(const char *text)
{
    uint32_t n = 0;
    while (text[n] != 0)
        ++n;
    return n;
}
static int cl_same(address a, address b) { return a.ip == b.ip && a.port == b.port; }

static void cl_head(const link *l, uint8_t *p, uint32_t kind, uint64_t secret)
{
    p[0] = 'G', p[1] = 'T', p[2] = 'O', p[3] = PROTOCOL;
    p[4] = (uint8_t)kind, p[5] = (uint8_t)l->slot, p[6] = p[7] = 0;
    cl_put(p + 8, secret, 8);
}

static void cl_begin(link *l, outside out, const char *version, const char *name, uint64_t secret, uint32_t nonce, uint64_t now)
{
    cl_clear(l, sizeof(*l));
    l->out = out;
    l->secret = secret;
    l->nonce = nonce;
    l->now = l->began = now;
    cl_name(l->version, version, NAME);
    cl_name(l->name, name, NAME);
}

static void link_host(link *l, outside out, const char *version, const char *name, uint64_t secret, uint64_t now)
{
    cl_begin(l, out, version, name, secret, 0, now);
    l->role = HOST;
    cl_copy(l->names[0], l->name, NAME);
}

static void link_join(link *l, outside out, address host, const char *version, const char *name, uint64_t secret, uint32_t nonce, uint64_t now)
{
    cl_begin(l, out, version, name, secret, nonce, now);
    l->role = JOINING;
    l->peers[0].at = host;
    l->peers[0].secret = secret;
}

// A friend may come in with this from now on. With 0 none may any more; those who are in stay.
static void link_known(link *l, uint64_t secret)
{
    for (uint32_t i = 0; i < KNOWN; ++i)
        if (secret == 0)
            l->known[i] = 0;
        else if (l->known[i] == 0 || l->known[i] == secret) {
            l->known[i] = secret;
            return;
        }
}
static int cl_may(const link *l, uint64_t secret)
{
    if (secret == l->secret)
        return 1;
    for (uint32_t i = 0; i < KNOWN; ++i)
        if (secret != 0 && l->known[i] == secret)
            return 1;
    return 0;
}

static void cl_note(link *l, uint32_t what, uint32_t slot, uint32_t more, const char *text)
{
    if (l->out.note)
        l->out.note(l->out.user, what, slot, more, text);
}

static void cl_open(link *l, peer *p, address at, uint32_t nonce, uint64_t secret)
{
    cl_clear(p, sizeof(*p));
    p->used = 1;
    p->at = at;
    p->nonce = nonce;
    p->secret = secret;
    p->heard = p->sent = l->now;
    p->next_out = p->next_in = 1;
    p->must_answer = 1;
    for (uint32_t s = 0; s < PLAYERS; ++s)
        for (uint32_t c = 0; c < CHANNELS; ++c)
            p->told[s][c] = TOLD; // nothing yet
}

// Puts an event on its way to one player. 0 when too many wait already.
static int cl_push(peer *p, uint32_t kind, uint32_t from, uint32_t to, const char *text, uint32_t length)
{
    if (p->many >= WAITING || length > TEXT)
        return 0;
    waiting *w = &p->ring[(p->first + p->many++) % WAITING];
    w->id = p->next_out++;
    w->sent = 0;
    w->kind = (uint8_t)kind, w->from = (uint8_t)from, w->to = (uint8_t)to;
    w->length = (uint16_t)length;
    cl_copy(w->text, text, length);
    return 1;
}

static void cl_bye(link *l, const peer *to, uint32_t kind) // K_LOST: they may come back
{
    uint8_t p[HEAD];
    cl_head(l, p, kind, to->secret);
    for (int i = 0; i < 3; ++i)
        l->out.send(l->out.user, to->at, p, HEAD);
}

static void cl_drop(link *l, uint32_t slot)
{
    if (!l->peers[slot].used)
        return;
    l->peers[slot].used = 0;
    l->names[slot][0] = 0;
    for (uint32_t c = 0; c < CHANNELS; ++c)
        l->lengths[slot][c] = 0;
    for (uint32_t i = 1; i < PLAYERS; ++i)
        if (l->peers[i].used) {
            for (uint32_t c = 0; c < CHANNELS; ++c)
                l->peers[i].dirty[slot][c] = 0;
            if (!cl_push(&l->peers[i], I_LEFT, slot, 0, "", 0))
                l->peers[i].heard = 0; // so far behind that there is no way back: out at the next look
        }
    l->out.left(l->out.user, slot);
}

static void cl_over(link *l, uint32_t reason)
{
    l->role = OFF;
    l->out.over(l->out.user, reason);
}

static void link_close(link *l)
{
    if (l->role == HOST) {
        for (uint32_t i = 1; i < PLAYERS; ++i)
            if (l->peers[i].used)
                cl_bye(l, &l->peers[i], K_BYE);
    } else if (l->role != OFF) {
        cl_bye(l, &l->peers[0], K_BYE);
    }
    l->role = OFF;
}

static void cl_fresh(peer *p, uint32_t slot, uint32_t channel) // there is a newer state
{
    p->dirty[slot][channel] = 1;
    p->told[slot][channel] = 0;
}

// The newest of this kind, for everybody.
static int link_state(link *l, uint32_t channel, const char *text, uint32_t length)
{
    if ((l->role != HOST && l->role != GUEST) || channel >= CHANNELS || length == 0 || length > TEXT || !cl_plain(text, length))
        return 0;
    cl_copy(l->states[l->slot][channel], text, length);
    l->lengths[l->slot][channel] = (uint16_t)length;
    for (uint32_t i = 0; i < PLAYERS; ++i)
        if (l->peers[i].used)
            cl_fresh(&l->peers[i], l->slot, channel);
    return 1;
}

// Whether there is room for the event with everybody that it goes to.
static int link_event(link *l, uint32_t to, const char *text, uint32_t length)
{
    if ((l->role != HOST && l->role != GUEST) || length == 0 || length > TEXT || !cl_plain(text, length))
        return 0;
    if (l->role == GUEST)
        return cl_push(&l->peers[0], I_EVENT, l->slot, to, text, length);
    int all = 1;
    for (uint32_t i = 1; i < PLAYERS; ++i)
        if (l->peers[i].used && (to == TO_ALL || to == i))
            all &= cl_push(&l->peers[i], I_EVENT, 0, to, text, length);
    return all;
}

static uint32_t cl_item(uint8_t *at, uint32_t kind, uint32_t from, uint32_t to, uint32_t id, const char *text, uint32_t length)
{
    at[0] = (uint8_t)kind, at[1] = (uint8_t)from, at[2] = (uint8_t)to, at[3] = 0;
    cl_put(at + 4, length, 2);
    cl_put(at + 6, id, 4);
    cl_copy(at + ITEM, text, length);
    return ITEM + length;
}

static void cl_send(link *l, peer *p, uint8_t *b, uint32_t n)
{
    cl_head(l, b, K_DATA, p->secret);
    cl_put(b + HEAD, ++p->packet_out, 4);
    cl_put(b + HEAD + 4, p->next_in, 4); // everything before this one is here
    l->out.send(l->out.user, p->at, b, n);
    ++p->now.out, p->now.out_bytes += n;
    p->sent = l->now;
    p->must_answer = 0;
}

static void cl_flush(link *l, peer *p)
{
    uint8_t b[PACKET];
    uint32_t n = HEAD + 8, packets = 0;
    for (uint32_t i = 0; i < p->many; ++i) {
        waiting *w = &p->ring[(p->first + i) % WAITING];
        if (w->sent != 0 && l->now - w->sent < AGAIN_MS)
            continue;
        if (n + ITEM + w->length > PACKET) {
            if (++packets >= 6) // the rest has its turn in a moment
                break;
            cl_send(l, p, b, n);
            n = HEAD + 8;
        }
        p->now.again += w->sent != 0;
        w->sent = l->now;
        n += cl_item(b + n, w->kind, w->from, w->to, w->id, w->text, w->length);
    }
    for (uint32_t s = 0; s < PLAYERS; ++s)
        for (uint32_t c = 0; c < CHANNELS; ++c) {
            const uint32_t length = l->lengths[s][c];
            if (length == 0 || (!p->dirty[s][c] && (p->told[s][c] >= TOLD || l->now < p->next[s][c])))
                continue;
            p->dirty[s][c] = 0;
            p->next[s][c] = l->now + (TOLD_MS << p->told[s][c]);
            ++p->told[s][c];
            if (n + ITEM + length > PACKET) {
                cl_send(l, p, b, n);
                n = HEAD + 8;
            }
            n += cl_item(b + n, I_STATE, s, c, 0, l->states[s][c], length);
        }
    if (l->now - p->asked >= ASK_MS) {
        uint8_t q[HEAD + 4];
        p->asked = l->now;
        cl_head(l, q, K_ASK, p->secret);
        cl_put(q + HEAD, l->now, 4);
        l->out.send(l->out.user, p->at, q, sizeof(q));
    }
    if (n > HEAD + 8 || p->must_answer || l->now - p->sent >= ALIVE_MS)
        cl_send(l, p, b, n);
}

static void cl_doors(link *l);
static void link_tick(link *l, uint64_t now)
{
    l->now = now;
    if (l->role == JOINING) {
        if (now - l->began > (l->patience ? l->patience : JOIN_MS)) {
            cl_over(l, R_NO_ANSWER);
        } else if (l->hello_at == 0 || now - l->hello_at >= HELLO_MS) {
            uint8_t b[HEAD + 4 + 2 * NAME];
            l->hello_at = now;
            cl_note(l, N_HELLO, 0, ++l->hellos, "");
            cl_head(l, b, K_HELLO, l->secret);
            cl_put(b + HEAD, l->nonce, 4);
            cl_copy(b + HEAD + 4, l->version, NAME);
            cl_copy(b + HEAD + 4 + NAME, l->name, NAME);
            l->out.send(l->out.user, l->peers[0].at, b, sizeof(b));
            for (uint32_t i = 0; i < ALSO; ++i) // whichever answers first
                if (l->also[i].ip != 0 && !cl_same(l->also[i], l->peers[0].at))
                    l->out.send(l->out.user, l->also[i], b, sizeof(b));
        }
        return;
    }
    if (l->role == OFF || now - l->flushed < FLUSH_MS)
        return;
    l->flushed = now;
    if (l->role == GUEST) {
        if (now - l->peers[0].heard > GONE_MS) {
            cl_note(l, N_SILENT, 0, 0, "");
            cl_over(l, R_LOST);
        } else
            cl_flush(l, &l->peers[0]);
        return;
    }
    cl_doors(l);
    for (uint32_t i = 1; i < PLAYERS; ++i)
        if (l->peers[i].used && now - l->peers[i].heard > GONE_MS) {
            cl_note(l, l->peers[i].heard == 0 ? N_BEHIND : N_SILENT, i, 0, "");
            cl_bye(l, &l->peers[i], K_LOST);
            cl_drop(l, i);
        }
    for (uint32_t i = 1; i < PLAYERS; ++i)
        if (l->peers[i].used)
            cl_flush(l, &l->peers[i]);
}

static void cl_say(link *l, address to, uint64_t secret, uint32_t kind, uint32_t what)
{
    uint8_t b[HEAD + 4 + NAME];
    cl_head(l, b, kind, secret);
    cl_put(b + HEAD, what, 4);
    cl_copy(b + HEAD + 4, kind == K_WELCOME ? l->name : l->version, NAME);
    l->out.send(l->out.user, to, b, sizeof(b));
}

static met *cl_met(link *l, uint32_t ip, const char *name)
{
    for (uint32_t i = 0; i < MET; ++i)
        if (l->mets[i].name[0] != 0 && l->mets[i].ip == ip && cl_same_text(l->mets[i].name, name))
            return &l->mets[i];
    return 0;
}
static void cl_meets(link *l, uint32_t ip, const char *name, int out)
{
    met *m = cl_met(l, ip, name);
    if (!m)
        m = &l->mets[l->next_met++ % MET];
    m->ip = ip, m->out = out;
    cl_copy(m->name, name, NAME);
}
// Whether this one may come in now. Else they have been told to wait, or that it is a no.
static int cl_door(link *l, address from, uint64_t secret, uint32_t nonce, const char *name)
{
    const met *m = cl_met(l, from.ip, name);
    int out = m && m->out;
    for (uint32_t i = 0; i < MET; ++i) // with another name too
        out |= l->mets[i].name[0] != 0 && l->mets[i].out && l->mets[i].ip == from.ip;
    const int ours = from.ip == 0x7F000001 && ((name[0] == 'B' && name[1] == 'o' && name[2] == 't') || (name[0] == 'P' && name[1] == 'r' && name[2] == 'e')); // a bot or the pretend friend, on this PC
    if (ours || (!out && (m || l->asks == 0 || (l->asks == 1 && secret != l->secret))))
        return 1;
    door *d = 0, *empty = 0;
    for (uint32_t i = 0; i < DOORS && !d; ++i) {
        door *one = &l->doors[i];
        if (one->is == D_FREE)
            empty = empty ? empty : one;
        else if (one->is == D_NO ? one->at.ip == from.ip && cl_same_text(one->name, name) : one->nonce == nonce && one->secret == secret)
            d = one;
    }
    if (d && d->is == D_YES) {
        d->is = D_FREE;
        return 1;
    } else if (d && d->is == D_NO) {
        cl_say(l, from, secret, K_REFUSED, R_NO);
        return 0;
    } else if (!d && !empty) {
        cl_say(l, from, secret, K_REFUSED, R_FULL);
        return 0;
    } else if (!d) {
        d = empty;
        cl_clear(d, sizeof(*d));
        d->is = D_WAITS, d->id = ++l->last_door, d->nonce = nonce, d->secret = secret, d->since = l->now;
        cl_copy(d->name, name, NAME);
        cl_note(l, N_WAITS, 0, d->id, d->name);
    }
    d->at = from, d->heard = l->now;
    uint8_t b[HEAD];
    cl_head(l, b, K_WAIT, secret);
    l->out.send(l->out.user, from, b, HEAD);
    return 0;
}
static void link_answer(link *l, uint32_t id, int yes)
{
    for (uint32_t i = 0; i < DOORS; ++i) {
        door *d = &l->doors[i];
        if (l->role == HOST && d->is == D_WAITS && d->id == id) {
            d->is = yes ? D_YES : D_NO, d->since = d->heard = l->now;
            if (yes)
                cl_meets(l, d->at.ip, d->name, 0);
            else
                cl_say(l, d->at, d->secret, K_REFUSED, R_NO);
        }
    }
}
static void cl_doors(link *l)
{
    for (uint32_t i = 0; i < DOORS; ++i) {
        door *d = &l->doors[i];
        if (d->is == D_NO ? l->now - d->since > NO_MS : d->is != D_FREE && l->now - d->heard > DOOR_MS) {
            if (d->is == D_WAITS)
                cl_note(l, N_WENT, 0, d->id, "");
            d->is = D_FREE;
        }
    }
}
// The host sends somebody out. They can come back only when the host says yes.
static void link_out(link *l, uint32_t slot)
{
    if (l->role != HOST || slot == 0 || slot >= PLAYERS || !l->peers[slot].used)
        return;
    const peer *p = &l->peers[slot];
    cl_meets(l, p->at.ip, l->names[slot], 1);
    for (int i = 0; i < 3; ++i)
        cl_say(l, p->at, p->secret, K_REFUSED, R_OUT);
    cl_note(l, N_OUT, slot, 0, "");
    cl_drop(l, slot);
}

static void cl_hello(link *l, address from, const uint8_t *b, uint32_t n)
{
    if (n != HEAD + 4 + 2 * NAME)
        return;
    const uint64_t secret = cl_get(b + 8, 8);
    const uint32_t nonce = (uint32_t)cl_get(b + HEAD, 4);
    char version[NAME], name[NAME];
    cl_name(version, (const char *)b + HEAD + 4, NAME);
    cl_name(name, (const char *)b + HEAD + 4 + NAME, NAME);
    if (!cl_same_text(version, l->version)) {
        cl_note(l, N_VERSION, 0, nonce, version);
        cl_say(l, from, secret, K_REFUSED, R_VERSION);
        return;
    }
    for (uint32_t i = 1; i < PLAYERS; ++i)
        if (l->peers[i].used && l->peers[i].nonce == nonce && l->peers[i].secret == secret && !cl_same(l->peers[i].at, from)) {
            if (l->peers[i].newest == 0) // the same one by another way; the first that brings something back stays
                cl_say(l, from, secret, K_WELCOME, i | nonce << 8);
            return;
        }
    for (uint32_t i = 1; i < PLAYERS; ++i)
        if (l->peers[i].used && cl_same(l->peers[i].at, from)) {
            if (l->peers[i].nonce == nonce) { // our answer got lost
                cl_note(l, N_AGAIN, i, 0, "");
                cl_say(l, from, secret, K_WELCOME, i | nonce << 8);
                return;
            }
            cl_note(l, N_BACK, i, 0, "");
            cl_drop(l, i); // the same one, back after a crash
        } else if (l->peers[i].used && secret != l->secret && l->peers[i].secret == secret) {
            cl_note(l, N_BACK, i, 0, "");
            cl_drop(l, i); // also that one: only one friend has this secret
        }
    uint32_t slot = 0;
    for (uint32_t i = PLAYERS - 1; i >= 1; --i)
        if (!l->peers[i].used)
            slot = i;
    if (slot == 0) {
        cl_note(l, N_FULL, 0, nonce, "");
        cl_say(l, from, secret, K_REFUSED, R_FULL);
        return;
    }
    if (!cl_door(l, from, secret, nonce, name))
        return;
    cl_meets(l, from.ip, name, 0);
    peer *p = &l->peers[slot];
    cl_open(l, p, from, nonce, secret);
    cl_copy(l->names[slot], name, NAME);
    // The new one hears who is there and where they are, and the others hear of the new one. That is how somebody can come
    // in while a game is on.
    for (uint32_t i = 1; i < PLAYERS; ++i)
        if (i != slot && l->peers[i].used) {
            cl_push(p, I_JOINED, i, 0, l->names[i], cl_length(l->names[i]));
            if (!cl_push(&l->peers[i], I_JOINED, slot, 0, name, cl_length(name)))
                l->peers[i].heard = 0;
        }
    for (uint32_t s = 0; s < PLAYERS; ++s)
        for (uint32_t c = 0; c < CHANNELS; ++c)
            if (l->lengths[s][c] != 0)
                cl_fresh(p, s, c);
    cl_say(l, from, secret, K_WELCOME, slot | nonce << 8);
    cl_note(l, N_IN, slot, secret != l->secret, "");
    l->out.joined(l->out.user, slot, l->names[slot]);
}

static void cl_event(link *l, uint32_t slot, uint32_t kind, uint32_t from, uint32_t to, const char *text, uint32_t length)
{
    if (kind == I_EVENT) {
        if (l->role == HOST) {
            for (uint32_t i = 1; i < PLAYERS; ++i)
                if (i != slot && l->peers[i].used && (to == TO_ALL || to == i) && !cl_push(&l->peers[i], I_EVENT, slot, to, text, length))
                    l->peers[i].heard = 0;
            if (to != TO_ALL && to != 0)
                return;
            from = slot; // whatever they say
        }
        l->out.event(l->out.user, from, text, length);
    } else if (l->role == GUEST && from != 0 && from != l->slot) {
        if (kind == I_JOINED) {
            cl_name(l->names[from], text, length);
            l->out.joined(l->out.user, from, l->names[from]);
        } else if (kind == I_LEFT && l->names[from][0] != 0) {
            l->names[from][0] = 0;
            for (uint32_t c = 0; c < CHANNELS; ++c)
                l->lengths[from][c] = 0;
            l->out.left(l->out.user, from);
        }
    }
}

static void cl_data(link *l, uint32_t slot, const uint8_t *b, uint32_t n)
{
    peer *p = &l->peers[slot];
    if (n < HEAD + 8)
        return;
    if (l->now - p->heard > p->now.silent)
        p->now.silent = (uint32_t)(l->now - p->heard);
    p->heard = l->now;
    const uint32_t packet = (uint32_t)cl_get(b + HEAD, 4), has = (uint32_t)cl_get(b + HEAD + 4, 4);
    const int32_t further = (int32_t)(packet - p->newest);
    ++p->now.in, p->now.in_bytes += n;
    if (further > 0) {
        p->now.lost += (uint32_t)further - 1;
        p->newest = packet;
    } else if (further < 0 && p->now.lost > 0) {
        --p->now.lost; // only late
    }
    while (p->many > 0 && (int32_t)(has - p->ring[p->first].id) > 0) {
        p->first = (p->first + 1) % WAITING;
        --p->many;
    }
    for (uint32_t at = HEAD + 8; at + ITEM <= n;) {
        const uint32_t kind = b[at], to = b[at + 2], length = (uint32_t)cl_get(b + at + 4, 2), id = (uint32_t)cl_get(b + at + 6, 4);
        uint32_t from = b[at + 1];
        const char *text = (const char *)b + at + ITEM;
        at += ITEM + length;
        if (length > TEXT || at > n || from >= PLAYERS || !cl_plain(text, length))
            return; // not from us
        if (kind == I_STATE) {
            if (l->role == HOST)
                from = slot;
            if (to >= CHANNELS || from == l->slot || length == 0 || l->names[from][0] == 0 || (int32_t)(packet - p->seen[from][to]) <= 0)
                continue;
            p->seen[from][to] = packet;
            if (l->lengths[from][to] == length && cl_same_bytes(l->states[from][to], text, length))
                continue; // the same once more
            cl_copy(l->states[from][to], text, length);
            l->lengths[from][to] = (uint16_t)length;
            if (l->role == HOST) {
                for (uint32_t i = 1; i < PLAYERS; ++i)
                    if (i != slot && l->peers[i].used)
                        cl_fresh(&l->peers[i], from, to);
            }
            l->out.state(l->out.user, from, to, text, length);
        } else {
            p->must_answer = 1;
            if (id - p->next_in >= WAITING) // had it already
                continue;
            waiting *w = &p->early[id % WAITING];
            w->id = id;
            w->kind = (uint8_t)kind, w->from = (uint8_t)from, w->to = (uint8_t)to;
            w->length = (uint16_t)length;
            cl_copy(w->text, text, length);
            for (w = &p->early[p->next_in % WAITING]; w->id == p->next_in; w = &p->early[p->next_in % WAITING]) {
                ++p->next_in;
                cl_event(l, slot, w->kind, w->from, w->to, w->text, w->length);
                if (l->role == OFF || !p->used)
                    return;
            }
        }
        if (l->role == OFF || !p->used)
            return; // closed by whoever heard of it
    }
}

// How long an answer takes. 1 when it was about that.
static int cl_asked(link *l, peer *p, uint32_t kind, const uint8_t *b, uint32_t n)
{
    if ((kind != K_ASK && kind != K_ANSWER) || n != HEAD + 4)
        return 0;
    const uint32_t then = (uint32_t)cl_get(b + HEAD, 4), took = (uint32_t)l->now - then;
    if (kind == K_ASK) {
        uint8_t a[HEAD + 4];
        cl_head(l, a, K_ANSWER, p->secret);
        cl_put(a + HEAD, then, 4);
        l->out.send(l->out.user, p->at, a, sizeof(a));
    } else if (took < 60000) {
        ++p->now.answers, p->now.took += took;
        if (took > p->now.took_most)
            p->now.took_most = took;
    }
    return 1;
}

static void link_receive(link *l, address from, const uint8_t *b, uint32_t n)
{
    if (l->role == OFF || n < HEAD || n > PACKET || b[0] != 'G' || b[1] != 'T' || b[2] != 'O')
        return;
    const uint32_t kind = b[4];
    const uint64_t secret = cl_get(b + 8, 8);
    if (l->role == HOST) {
        if (b[3] != PROTOCOL) {
            if (kind == K_HELLO && cl_may(l, secret)) {
                cl_note(l, N_OLD, 0, b[3], "");
                cl_say(l, from, secret, K_REFUSED, R_VERSION);
            }
            return;
        }
        if (kind == K_HELLO) {
            if (cl_may(l, secret))
                cl_hello(l, from, b, n);
            else
                cl_note(l, N_STRANGER, 0, ++l->strangers, "");
            return;
        }
        if (kind == K_DATA && b[5] > 0 && b[5] < PLAYERS && l->peers[b[5]].used && l->peers[b[5]].secret == secret && l->peers[b[5]].newest == 0)
            l->peers[b[5]].at = from; // by which of the ways they came
        for (uint32_t i = 1; i < PLAYERS; ++i)
            if (l->peers[i].used && l->peers[i].secret == secret && cl_same(l->peers[i].at, from)) {
                if (cl_asked(l, &l->peers[i], kind, b, n))
                    return;
                if (kind == K_BYE) {
                    cl_note(l, N_BYE, i, 0, "");
                    cl_drop(l, i);
                } else if (kind == K_DATA)
                    cl_data(l, i, b, n);
                return;
            }
        return;
    }
    if (secret != l->secret || (l->role != JOINING && !cl_same(from, l->peers[0].at)))
        return;
    if (l->role == JOINING && kind == K_KNOCK && !cl_same(from, l->peers[0].at)) { // that is where the host's packets really come from
        l->also[ALSO - 1] = from;
        l->hello_at = 0;
        return;
    }
    if (l->role == GUEST && cl_asked(l, &l->peers[0], kind, b, n))
        return;
    if (kind == K_BYE) {
        cl_note(l, N_BYE, 0, 0, "");
        cl_over(l, R_CLOSED);
    } else if (kind == K_LOST && l->role == GUEST) {
        cl_note(l, N_SILENT, 0, 0, "");
        cl_over(l, R_LOST);
    } else if (kind == K_WAIT && l->role == JOINING) { // the host has been asked, so there is no hurry any more
        l->began = l->now;
        if (!l->held)
            cl_note(l, N_HELD, 0, 0, "");
        l->held = 1;
    } else if (kind == K_REFUSED && l->role == GUEST && n == HEAD + 4 + NAME && cl_get(b + HEAD, 4) == R_OUT) {
        cl_over(l, R_OUT);
    } else if (l->role == JOINING && n == HEAD + 4 + NAME && (kind == K_REFUSED || kind == K_WELCOME)) {
        const uint32_t what = (uint32_t)cl_get(b + HEAD, 4);
        if (kind == K_REFUSED) {
            char version[NAME];
            cl_name(version, (const char *)b + HEAD + 4, NAME);
            cl_note(l, N_REFUSED, 0, what, version);
            cl_over(l, what == R_VERSION || what == R_FULL || what == R_NO || what == R_OUT ? what : R_CLOSED);
        } else if ((what & 255) >= 1 && (what & 255) < PLAYERS && what >> 8 == (l->nonce & 0xFFFFFF)) {
            l->slot = what & 255;
            l->role = GUEST; // from is where the host is
            cl_open(l, &l->peers[0], from, l->nonce, l->secret);
            cl_copy(l->names[l->slot], l->name, NAME);
            cl_name(l->names[0], (const char *)b + HEAD + 4, NAME);
            cl_note(l, N_WELCOME, l->slot, l->hellos, "");
            l->out.in(l->out.user, l->slot);
            if (l->role == GUEST)
                l->out.joined(l->out.user, 0, l->names[0]);
        }
    } else if (l->role == GUEST && kind == K_DATA) {
        cl_data(l, 0, b, n);
    }
}

// The invite code: address (4), port (2), secret (5) and a check (1), in letters and numbers that can't be mixed up. 20 of
// them, in groups of four.
#define CODE 25u // with the end
static const char code_signs[] = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

// Three kinds, told apart by the check: an invitation, one that needs a reply code, and the reply (coop_around.h).
enum { C_INVITE = 1, C_ASKS_REPLY, C_REPLY };
static uint8_t cl_check(const uint8_t *b)
{
    uint32_t sum = 0x5A;
    for (uint32_t i = 0; i < 11; ++i)
        sum = (sum * 33 + b[i]) & 0xFFFFFF;
    return (uint8_t)(sum ^ sum >> 8 ^ sum >> 16);
}
static const uint8_t code_kinds[] = {0, 0, 0x35, 0x6A};
static void code_write_as(char *to, address at, uint64_t secret, int kind)
{
    uint8_t b[13];
    cl_put(b, at.ip, 4);
    cl_put(b + 4, at.port, 2);
    cl_put(b + 6, secret, 5);
    b[11] = cl_check(b) ^ code_kinds[kind];
    b[12] = 0;
    for (uint32_t i = 0, n = 0; i < 20; ++i) {
        const uint32_t bit = i * 5, two = (uint32_t)b[bit / 8] | (uint32_t)b[bit / 8 + 1 < 13 ? bit / 8 + 1 : 12] << 8;
        if (i > 0 && i % 4 == 0)
            to[n++] = '-';
        to[n++] = code_signs[two >> bit % 8 & 31];
        to[n] = 0;
    }
}
static void code_write(char *to, address at, uint64_t secret) { code_write_as(to, at, secret, C_INVITE); }
// A friend's secret on its own, 8 of those signs.
#define KEY 9u // with the end
static void key_write(char *to, uint64_t secret)
{
    for (uint32_t i = 0; i < KEY - 1; ++i)
        to[i] = code_signs[secret >> i * 5 & 31];
    to[KEY - 1] = 0;
}
static uint64_t key_read(const char *from, uint32_t length)
{
    uint64_t secret = 0;
    if (length != KEY - 1)
        return 0;
    for (uint32_t i = 0; i < length; ++i) {
        uint32_t v = 0;
        while (v < 32 && code_signs[v] != from[i])
            ++v;
        if (v == 32)
            return 0;
        secret |= (uint64_t)v << i * 5;
    }
    return secret;
}
// 0: it is none. Else its kind.
static int code_read(const char *from, uint32_t length, address *at, uint64_t *secret)
{
    uint8_t b[14];
    uint32_t n = 0;
    cl_clear(b, sizeof(b));
    for (uint32_t i = 0; i < length; ++i) {
        char c = from[i];
        if (c == '-' || c == ' ')
            continue;
        if (c >= 'a' && c <= 'z')
            c = (char)(c - 32);
        c = c == 'O' ? '0' : c == 'I' || c == 'L' ? '1' : c;
        uint32_t v = 0;
        while (v < 32 && code_signs[v] != c)
            ++v;
        if (v == 32 || n >= 20)
            return 0;
        const uint32_t bit = n++ * 5;
        b[bit / 8] |= (uint8_t)(v << bit % 8);
        b[bit / 8 + 1] |= (uint8_t)(v << bit % 8 >> 8);
    }
    int kind = C_REPLY;
    while (kind > 0 && b[11] != (cl_check(b) ^ code_kinds[kind]))
        --kind;
    if (n != 20 || b[12] != 0 || kind == 0)
        return 0;
    at->ip = (uint32_t)cl_get(b, 4);
    at->port = (uint16_t)cl_get(b + 4, 2);
    *secret = cl_get(b + 6, 5);
    return at->port != 0 ? kind : 0;
}
