// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Takes an arm, a leg or a head off somebody. The game can do that by itself, with a stump and blood, but no script can ask
// for it. This small plugin asks, for the ones the scripts of the mod (addons/limbs.luau) name, one part at a time.
//
// It changes nothing in the game and stands in front of nothing. It imports nothing, opens no files and has no network
// code. The first bytes of every function it calls are compared first: with another build of the game, or when another
// mod has changed one of them, it does nothing and says so.
//
//   scripts -> plugin   "gto.limbs"        "hello" | "take <32 hex digits> <part> <x> <y> <z>"  (which way it goes, in hundredths)
//   plugin  -> scripts  "gto.limbs.says"   "ready 1" | "ready 0" | "ready 2" (another mod does it), "took <part> <parts that are off>", "no <part> <why>"
//
// The parts: 0 the head, 1 the head with the neck, then a hand, a forearm and a whole arm (3 to 5 left, 6 to 8 right), then
// a foot, a lower leg and a whole leg (9 to 11 left, 12 to 14 right).
//
// How the game takes a part off was found by HowardTW for Enhanced Gore (MIT, see licenses/Enhanced-Gore.txt).
// How it finds a person by the handle a script has is from VISE (MIT).

#include "vise.h"

// Build 1.0.2.1: offsets from the start of the game image.
#define PERSON_AT 0x0526E340u  // (handle*) -> person
#define MAY_AT 0x033A9680u     // (person) -> whether the game lets anything be taken off them
#define REQUEST_AT 0x01BFC6F0u // (request*): fills in an empty one
#define TAKE_AT 0x033A8E00u    // (manager, request*) -> whether it was done
#define MANAGER_AT 0x0AB56D88u // -> manager
#define PEOPLE_AT 0x0ABB6918u  // -> the pool everybody is in

static const uint8_t person_start[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8, 0x86, 0x8F, 0x1C, 0xFB, 0x48, 0x85, 0xC0, 0x74, 0x1E, 0x48};
static const uint8_t may_start[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xCE, 0xE8};
static const uint8_t request_start[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xC4, 0xE2, 0x79, 0x18, 0x05};
static const uint8_t take_start[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0xE8, 0x02};

typedef uint8_t *person_fn(const uint64_t *handle);
typedef uint8_t may_fn(uint8_t *person);
typedef void *request_fn(uint8_t *request);
typedef uint32_t take_fn(uint8_t *manager, uint8_t *request);

#define PARTS 15u
#define NOT_A_PART 2u
#define REQUEST_BYTES 0x100u
#define SLOT_BITS 17u // of a person's number in the game: the place in the pool; what is above says who is in it now
#define MOST_OFF 1024u

int _fltused = 0; // the linker asks for it as soon as there is a float

static const vise_host_api_v1 *host;
static uint8_t *game; // the start of the image, 0 while nothing fits
static int others;     // another mod stands in front of the routine that takes a part off
static vise_handle_t subscription;

static uint8_t *pointer_at(const uint8_t *at)
{
    return *(uint8_t *const *)at;
}

static uint32_t number_at(const uint8_t *at)
{
    return *(const uint32_t *)at;
}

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

static char *put_number(char *at, uint32_t value, uint32_t base)
{
    char back[16];
    uint32_t n = 0;
    do {
        back[n++] = "0123456789ABCDEF"[value % base];
        value /= base;
    } while (value != 0);
    while (n > 0)
        *at++ = back[--n];
    *at = 0;
    return at;
}

static void say(const char *text)
{
    host->emit_event(host->ctx, view("gto.limbs.says"), view(text), VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

static void say_no(uint32_t part, const char *why)
{
    char text[64];
    put(put(put(put_number(put(text, "\"no "), part, 10), " "), why), "\"");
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

// The next whole number after a space, at most four digits long. False when there is none.
static int read_number(vise_str_view_t got, size_t *at, int32_t *out)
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
    while (i < got.len && got.data[i] >= '0' && got.data[i] <= '9' && i - from < 4)
        value = value * 10 + (got.data[i++] - '0');
    if (i == from)
        return 0;
    *at = i;
    *out = value * sign;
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

static void find_game(void)
{
    vise_target_image_info_v1 image;
    image.size = sizeof(image);
    image.base_address = 0;
    image.image_size = 0;
    game = 0;
    others = 0;
    if (host->target_image(host->ctx, &image) != VISE_OK || image.base_address == 0 || image.image_size < PEOPLE_AT + 8u)
        return;
    uint8_t *const at = (uint8_t *)image.base_address;
    if (starts_with(at + PERSON_AT, person_start, sizeof(person_start)) && starts_with(at + MAY_AT, may_start, sizeof(may_start)) &&
        starts_with(at + REQUEST_AT, request_start, sizeof(request_start))) {
        others = !starts_with(at + TAKE_AT, take_start, sizeof(take_start));
        if (!others)
            game = at;
    }
}

// Which parts of somebody are off, a bit for each. The game keeps a list. Heads are not in it.
static uint32_t parts_off(const uint8_t *manager, const uint8_t *person)
{
    const uint8_t *const list = pointer_at(manager + 0x10);
    const uint32_t count = *(const uint16_t *)(manager + 0x18);
    if (list == 0 || count > MOST_OFF)
        return 0;
    for (uint32_t i = 0; i < count; ++i)
        if (pointer_at(list + i * 0x38u) == person)
            return number_at(list + i * 0x38u + 0x28) & 0x7FF8u;
    return 0;
}

// The number the game has for somebody, from their place in the pool. False when they are not in it.
static int number_of(const uint8_t *person, uint32_t *out)
{
    const uint8_t *const pool = pointer_at(game + PEOPLE_AT);
    if (pool == 0)
        return 0;
    const uint8_t *const first = pointer_at(pool), *const slots = pointer_at(pool + 0x28);
    const uint32_t stride = number_at(pool + 8), capacity = number_at(pool + 0xC), mask = number_at(pool + 0x30);
    if (first == 0 || slots == 0 || stride == 0 || person < first)
        return 0;
    const uint64_t off = (uint64_t)(person - first), place = off / stride;
    if (off % stride != 0 || place >= capacity || place >> SLOT_BITS != 0)
        return 0;
    const uint32_t slot = number_at(slots + place * 4u);
    if ((slot & mask) != mask)
        return 0;
    *out = (slot >> SLOT_BITS << SLOT_BITS) | (uint32_t)place;
    return 1;
}

static void take(const uint64_t *handle, uint32_t part, const float *push)
{
    _Alignas(32) uint8_t request[REQUEST_BYTES];
    uint32_t number;
    if (part >= PARTS || part == NOT_A_PART) {
        say_no(part, "part");
        return;
    }
    if (game == 0) {
        say_no(part, "game");
        return;
    }
    // Another mod can come later than this one. Then the limbs are its own, for two at the same routine get in each other's way.
    if (!starts_with(game + TAKE_AT, take_start, sizeof(take_start))) {
        game = 0;
        others = 1;
        say_no(part, "other");
        say("\"ready 2\"");
        return;
    }
    uint8_t *const person = ((person_fn *)(game + PERSON_AT))(handle);
    uint8_t *const manager = pointer_at(game + MANAGER_AT);
    if (person == 0 || manager == 0 || !number_of(person, &number)) {
        say_no(part, "gone");
        return;
    }
    // Of an arm or a leg: this part, or one that it hangs on.
    if (part > NOT_A_PART && (parts_off(manager, person) >> part & (7u >> part % 3)) != 0) {
        say_no(part, "off");
        return;
    }
    if (!((may_fn *)(game + MAY_AT))(person)) {
        say_no(part, "kept");
        return;
    }
    for (uint32_t i = 0; i < REQUEST_BYTES; ++i)
        ((volatile uint8_t *)request)[i] = 0;
    ((request_fn *)(game + REQUEST_AT))(request);
    *(uint32_t *)request = number;
    for (uint32_t i = 0; i < 3; ++i)
        ((float *)(request + 0x10))[i] = push[i];
    *(uint64_t *)(request + 0x60) = 1ull << part;
    if ((((take_fn *)(game + TAKE_AT))(manager, request) & 0xFF) == 0) {
        say_no(part, "refused");
        return;
    }
    char text[64];
    put(put_number(put(put_number(put(text, "\"took "), part, 10), " "), parts_off(manager, person), 16), "\"");
    say(text);
}

// "take ", the 16 bytes of the handle as they lie in memory, the part, and which way it goes
static void take_from(vise_str_view_t got)
{
    _Alignas(16) uint64_t handle[2] = {0, 0};
    int32_t part, way[3];
    float push[3];
    size_t at = 38;
    if (got.len < at)
        return;
    for (uint32_t i = 0; i < 16; ++i) {
        const int high = digit(got.data[6 + i * 2]), low = digit(got.data[7 + i * 2]);
        if (high < 0 || low < 0)
            return;
        handle[i / 8] |= (uint64_t)(high << 4 | low) << (i % 8 * 8);
    }
    if (!read_number(got, &at, &part) || part < 0)
        return;
    for (uint32_t i = 0; i < 3; ++i) {
        if (!read_number(got, &at, &way[i]))
            return;
        push[i] = (float)way[i] / 100.0f;
    }
    if (at + 1 != got.len || got.data[at] != '"' || (handle[0] == 0 && handle[1] == 0))
        return;
    take(handle, (uint32_t)part, push);
}

static void VISE_CALL on_word(void *user, vise_str_view_t name, vise_str_view_t got)
{
    (void)user;
    (void)name;
    if (begins(got, "\"hello\"")) {
        find_game();
        say(game != 0 ? "\"ready 1\"" : others ? "\"ready 2\"" : "\"ready 0\"");
    } else if (begins(got, "\"take ")) {
        take_from(got);
    }
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1 *api, vise_plugin_info_v1 *info)
{
    if (!api || !info || api->abi_major != VISE_ABI_MAJOR)
        return VISE_ERR_ABI_MISMATCH;
    if (host)
        return VISE_ERR_ALREADY_REGISTERED;
    info->size = sizeof(*info);
    info->abi_major = VISE_ABI_MAJOR;
    info->abi_minor = api->abi_minor < 3 ? api->abi_minor : 3;
    info->name = view("gto-limbs");
    info->version = view("0.1.0");
    info->author = view("The GTO Team");
    if (api->abi_minor < 3 || api->size < offsetof(vise_host_api_v1, emit_event) + sizeof(void *))
        return VISE_OK; // this VISE cannot pass words on: the scripts get no answer and go on without
    host = api;
    // Words come on the thread the game runs its own scripts on, which is where parts may be taken off.
    api->subscribe_event(api->ctx, view("gto.limbs"), &on_word, 0, &subscription);
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *api)
{
    (void)api;
    game = 0;
}
