// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Puts a page of ours on the real screen of the phone. The phone paints its wallpaper itself, with the light and the
// dirt of the glass on it, so our page goes there. But the icons of the home screen and the card for reminders lie on
// top. This small plugin empties the list of icons and hides the card while our page is up. Afterwards it fills the list
// again with the very same icons, which never left their place, and shows the card. It puts the player's own wallpaper
// back too.
//
// Once its icons are back, the phone would highlight the first of them. So it stands in front of one function of the game,
// the one that highlights something in a menu, and changes one single call to it: the phone's first one after our page, to
// the icon that was highlighted before. All other calls go straight on.
//
// It opens no files and has no network code. All it asks of Windows is to catch an error of its own: should something in
// the game not be where it was, it says so and stays idle, and the game goes on. The first bytes of every function it
// calls are compared first: with another build of the game it does nothing either.
//
//   scripts -> plugin   "gto.phone"        "hello" | "look" | "show <16 hex digits: the page> <what to clear>" | "back" | "pick"
//   plugin  -> scripts  "gto.phone.says"   "ready 1" | "ready 0", "home <icons> <reminders> <flags> <wallpaper>",
//                                          "shown <icons> <card>", "back <what came back>",
//                                          "pick kept <icon> <icons> ..." | "pick missed <icon> <why> ..." | "pick none", "no <why>"
//
// What to clear, added up: 1 the icons, 2 the card for reminders, 4 the name under the icons, 8 the phone's own keys.
// "pick", a second after "back", asks whether the phone highlights the icon again that it did before our page came. Until
// then the plugin waits for the phone to highlight its first one. Why it did not: see MISSED below.
//
// Where the home screen keeps its lists, how they are told about a change, and where the phone looks for the icon to
// highlight is from VISE (MIT).

#include "vise.h"

// Build 1.0.2.1: offsets from the start of the game image.
#define FIELD_AT 0x01517F10u    // (field*): it has changed
#define CLEARED_AT 0x05A74BB0u  // (list field*): it is empty now
#define APPENDED_AT 0x044D1310u // (list field*): one more at the end
#define RESOLVE_AT 0x01540FD0u  // (handle) -> object
#define LOCK_AT 0x00004B40u     // (lock)
#define UNLOCK_AT 0x04D9DAB0u   // (lock)
#define THE_LOCK 0x0AAD44E0u
#define TABLE_AT 0x09E24948u // the screens that are there, by name
#define RESET_AT 0x057CEFA7u // a menu got new things: here it asks for the first of them, and highlights it
#define RESET_BACK 0x057CEFD8u // where that goes on after the highlighting
#define LIGHT_AT 0x0230B6E0u // (menu, way, thing, its number, -1): highlights it
#define PANEL_CLASS 0x0631B7F0u // what the phone's icons are in
#define FOUND 0x38u // from RESET's stack: what it found

static const uint8_t field_start[] = {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x30, 0x48, 0x89, 0xCE, 0xE8};
static const uint8_t cleared_start[] = {0x56, 0x48, 0x83, 0xEC, 0x30, 0x48, 0x8D, 0x54, 0x24, 0x20, 0x48, 0xC7, 0x02, 0, 0, 0, 0, 0xE8};
static const uint8_t appended_start[] = {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x60, 0x48, 0x8D, 0x54, 0x24, 0x20, 0x48, 0xC7, 0x02, 0, 0, 0, 0, 0xE8};
static const uint8_t resolve_start[] = {0x56, 0x48, 0x83, 0xEC, 0x30, 0x85, 0xC9, 0x0F, 0x84, 0x8D, 0, 0, 0, 0x89, 0xCE};
static const uint8_t lock_start[] = {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28, 0x8B, 0x69, 0x1C};
static const uint8_t unlock_start[] = {0x48, 0x8B, 0x01, 0xFF, 0x49, 0x10, 0x75, 0x2A, 0x49, 0xB8, 0, 0, 0, 0, 0xFF, 0xFF};

static const uint8_t reset_code[] = {0x88, 0x5C, 0x24, 0x28, 0xC7, 0x44, 0x24, 0x20, 0, 0, 0, 0, 0x4D, 0x89, 0xE0, 0xE8, 0x45, 0, 0xB6, 0xFC,
                                     0x41, 0x8B, 0x44, 0x24, 0x0C, 0x45, 0x8B, 0x4C, 0x24, 0x08, 0x4D, 0x8B, 0x04, 0x24, 0x4C, 0x89, 0xF9, 0x4C, 0x89, 0xF2,
                                     0x89, 0x44, 0x24, 0x20, 0xE8, 0x08, 0xC7, 0xB3, 0xFC};

typedef struct found_thing { // what RESET found, on its stack. It reads the place from here again afterwards
    uint8_t *thing;
    int32_t number, no_number, place, no_place;
} found_thing;

typedef uint64_t light_fn(void *menu, void *way, uint8_t *thing, int32_t number, int32_t no_number);
typedef void told_fn(uint8_t *field);
typedef uint8_t *resolve_fn(uint32_t handle);
typedef void lock_fn(uint8_t *lock);

#define HOME_NAME 0x5AF9E133u
#define HOME_CLASS 0x910D6A0Fu
#define ICON_CLASS 0x3300F2B0u
// In the home screen, behind its first 8 bytes.
#define ICONS 0x28u
#define REMINDERS 0x30u
#define KEYS 0x40u
#define WALLPAPER 0x50u
#define CARD 0x80u // whether the card for reminders shows. Found by trying, in the real game
#define PILL 0x90u
#define SELECT 0x98u
#define PICKED 0x9Cu // a number that looks like the picked icon and is not: it said 4 while 14 was picked. Only for the log
#define MOST_ICONS 128u

int _fltused = 0;

static const vise_host_api_v1 *host;
static uint8_t *game; // the start of the image, 0 while nothing fits
static vise_handle_t subscription;
static int broken; // something went wrong once: nothing more until the next start

// What was there before our page came.
typedef struct list_kept {
    uint32_t count, changes; // changes: what the list says after we emptied it. Another number, and it is no longer ours
} list_kept;
static struct {
    uint32_t handle; // of the home screen, 0 while our page is not up
    uint64_t wallpaper, ours;
    list_kept icons;
    uint32_t picked, field, calls;
    int seen; // whether we know the picked one
    uint8_t what, pill, card, keys;
} kept;
static struct {
    uint32_t handle, picked, count, field, calls; // the same, for "pick". 0 when there is nothing to pick
} after;

// Highlighting: the menus may do that on another thread than ours, so these are only changed as a whole.
enum { MISSED_NOTHING_CAME = 1, MISSED_NOT_AS_KNOWN, MISSED_OTHER_MENU, MISSED_OTHER_COUNT, MISSED_NOT_FIRST, MISSED_ERROR, MISSED_NO_HOOK, MISSED_NOT_SEEN };
static light_fn *light_original;
static vise_handle_t light_hook;
static uint8_t *light_game; // the start of the image, once we stand in front
static uint32_t light_wants; // icons << 16 | the one to highlight. 0 when we wait for nothing
static uint32_t light_missed;
static uint32_t light_last; // icons << 16 | the one the phone highlighted last, by the arrows, the mouse or itself. 0: none seen
static uint32_t light_calls; // how often it did, for the log
#define LOAD(from) __atomic_load_n(&(from), __ATOMIC_ACQUIRE)
#define STORE(to, value) __atomic_store_n(&(to), value, __ATOMIC_RELEASE)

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

static char *put_number(char *at, uint64_t value, uint32_t base)
{
    char back[24];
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
    host->emit_event(host->ctx, view("gto.phone.says"), view(text), VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}

static void say_two(const char *what, uint32_t a, uint32_t b)
{
    char text[64];
    put(put_number(put(put_number(put(text, what), a, 10), " "), b, 10), "\"");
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
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

// Memory -----------------------------------------------------------------------------------------

static int fits(const uint8_t *at)
{
    return (uint64_t)at >= 0x10000u && (uint64_t)at < 0x0000800000000000u;
}

static uint8_t *pointer_at(const uint8_t *at)
{
    return fits(at) ? *(uint8_t *const *)at : 0;
}

static uint32_t number_at(const uint8_t *at)
{
    return fits(at) ? *(const uint32_t *)at : 0;
}

static uint32_t class_of(const uint8_t *object)
{
    const uint8_t *const kind = pointer_at(object);
    return kind != 0 ? number_at(kind + 0x18) : 0;
}

static int starts_with(const uint8_t *at, const uint8_t *start, uint32_t bytes)
{
    for (uint32_t i = 0; i < bytes; ++i)
        if (at[i] != start[i])
            return 0;
    return 1;
}

#define FITS(at, start) starts_with(image_at + (at), start, sizeof(start))

// Some runners (LMB, Tequila) put a faster lock of their own in place of the game's: a jump stands at its start then. That is
// fine to call, as the game does it too. Which build it is, the other functions tell, which have to be as known.
static int is_jump(const uint8_t *at)
{
    static const uint8_t far_jump[] = {0xFF, 0x25, 0, 0, 0, 0};
    return at[0] == 0xE9 || starts_with(at, far_jump, sizeof(far_jump));
}

static void stand_before(uint8_t *image_at);

static void find_game(void)
{
    vise_target_image_info_v1 image;
    image.size = sizeof(image);
    image.base_address = 0;
    image.image_size = 0;
    game = 0;
    if (broken)
        return;
    if (host->target_image(host->ctx, &image) != VISE_OK || image.base_address == 0 || image.image_size < THE_LOCK + 0x40u)
        return;
    uint8_t *const image_at = (uint8_t *)image.base_address;
    if (FITS(FIELD_AT, field_start) && FITS(CLEARED_AT, cleared_start) && FITS(APPENDED_AT, appended_start) &&
        FITS(RESOLVE_AT, resolve_start) && (FITS(LOCK_AT, lock_start) || is_jump(image_at + LOCK_AT)) &&
        (FITS(UNLOCK_AT, unlock_start) || is_jump(image_at + UNLOCK_AT)))
        game = image_at;
    if (game != 0)
        stand_before(image_at);
}

// Highlighting ------------------------------------------------------------------------------------

// The phone wants to highlight its first icon: this makes it the wanted one. Anything that is not exactly as known: no.
static __attribute__((noinline)) uint32_t other_icon(found_thing *found, const uint8_t *thing, int32_t number, uint32_t wants)
{
    if (found->thing != thing || found->number != number)
        return MISSED_NOT_AS_KNOWN;
    const uint8_t *const panel = pointer_at(thing + 0x70);
    if (panel == 0 || pointer_at(panel) != light_game + PANEL_CLASS)
        return MISSED_OTHER_MENU;
    const uint32_t count = wants >> 16, to = wants & 0xFFFFu;
    if (number_at(panel + 0x16C) != count || to >= count)
        return MISSED_OTHER_COUNT;
    const uint8_t *const icons = pointer_at(panel + 0x170);
    if (icons == 0 || number != 0 || found->place != 0 || found->no_place != -1 || pointer_at(icons) != thing)
        return MISSED_NOT_FIRST;
    uint8_t *const icon = pointer_at(icons + to * 8u);
    if (icon == 0 || pointer_at(icon + 0x70) != panel)
        return MISSED_NOT_FIRST;
    if (!__atomic_compare_exchange_n(&light_wants, &wants, 0, 0, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
        return MISSED_NOTHING_CAME;
    found->thing = icon;
    found->number = (int32_t)to;
    found->place = (int32_t)to;
    return 0;
}

// Which of the phone's icons this is, as icons << 16 | number. 0 when it is something else, as in every other menu.
static __attribute__((noinline)) uint32_t which_icon(const uint8_t *thing)
{
    const uint8_t *const panel = pointer_at(thing + 0x70);
    if (panel == 0 || pointer_at(panel) != light_game + PANEL_CLASS)
        return 0;
    const uint32_t count = number_at(panel + 0x16C);
    const uint8_t *const icons = pointer_at(panel + 0x170);
    if (icons == 0 || count > MOST_ICONS)
        return 0;
    for (uint32_t i = 0; i < count; ++i)
        if (pointer_at(icons + i * 8u) == thing)
            return count << 16 | i;
    return 0;
}

void *_AddressOfReturnAddress(void);

static uint64_t on_light(void *menu, void *way, uint8_t *thing, int32_t number, int32_t no_number)
{
    const uint32_t wants = LOAD(light_wants);
    if (wants != 0) {
        uint8_t *const back_at = _AddressOfReturnAddress();
        if (*(uint8_t *const *)back_at == light_game + RESET_BACK) {
            found_thing *const found = (found_thing *)(back_at + 8 + FOUND);
            uint32_t missed;
            __try {
                missed = other_icon(found, thing, number, wants);
            } __except (1) {
                missed = MISSED_ERROR;
                STORE(light_wants, 0);
            }
            if (missed == 0) {
                thing = found->thing;
                number = found->number;
            }
            STORE(light_missed, missed);
        }
    }
    __try {
        const uint32_t which = which_icon(thing);
        if (which != 0) {
            STORE(light_last, which);
            __atomic_add_fetch(&light_calls, 1, __ATOMIC_RELAXED);
        }
    } __except (1) {
    }
    return light_original(menu, way, thing, number, no_number);
}

// Once, and only in the build it was made for. Without it all else still works.
static void stand_before(uint8_t *image_at)
{
    if (light_game != 0 || host->abi_minor < 6 || host->size < offsetof(vise_host_api_v1, unregister_hook) + sizeof(void *) ||
        !FITS(RESET_AT, reset_code))
        return;
    vise_hook_desc_v1 desc;
    desc.size = sizeof(desc);
    desc.flags = 0;
    desc.target_rva = LIGHT_AT;
    desc.detour = (void *)&on_light;
    desc.original = (void **)&light_original;
    desc.expected = 0; // RESET's own call leads there
    desc.expected_len = 0;
    desc.reserved = 0;
    light_game = image_at; // before the first call may come
    if (host->register_hook(host->ctx, &desc, &light_hook) != VISE_OK)
        light_game = 0;
}

// The home screen -----------------------------------------------------------------------------------

// It is looked up every time, because the game moves its objects around. The same table and order as the game's.
static uint8_t *find_home(uint32_t *handle)
{
    const uint8_t *const table = game + TABLE_AT, *const groups = pointer_at(table + 8);
    const uint32_t count = number_at(table);
    if (groups == 0 || count == 0 || count > 4096u || (count & (count - 1)) != 0)
        return 0;
    uint32_t hash = HOME_NAME;
    hash = (hash ^ hash >> 16) * 0x85EBCA6Bu;
    hash = (hash ^ hash >> 13) * 0xC2B2AE35u;
    hash ^= hash >> 16;
    for (uint32_t probe = 0; probe < count; ++probe) {
        const uint8_t *const group = groups + (uint64_t)(((hash >> 7) + probe) & (count - 1)) * 0x190u;
        int empty = 0;
        for (uint32_t i = 0; i < 16; ++i) {
            const uint8_t *const entry = group + 0x10 + i * 0x18u;
            empty |= group[i] == 0x80;
            if (group[i] != (hash & 0x7F) || number_at(entry) != HOME_NAME)
                continue;
            const uint8_t *const binding = pointer_at(entry + 8);
            if (binding == 0 || number_at(binding + 0x4C8) != HOME_CLASS)
                return 0;
            *handle = number_at(binding + 0x4C0);
            if ((*handle & 0x8000000Fu) != 0x80000002u)
                return 0;
            uint8_t *const object = ((resolve_fn *)(game + RESOLVE_AT))(*handle);
            return object != 0 && class_of(object) == HOME_CLASS ? object + 8 : 0;
        }
        if (empty)
            return 0;
    }
    return 0;
}

// How many a list holds, and how many it has room for with something in it. False when it is no such list.
static int read_list(const uint8_t *field, uint8_t **list, uint32_t *count, uint32_t *there)
{
    *list = pointer_at(field);
    const uint8_t *const store = *list != 0 ? pointer_at(*list + 8) : 0;
    if (store == 0 || ((uint64_t)*list & 7) != 0 || ((uint64_t)store & 7) != 0)
        return 0;
    *count = number_at(*list + 0x10);
    const uint32_t used = number_at(store + 8), room = number_at(store + 0xC);
    if (used > room || room > MOST_ICONS || *count > used || number_at(store + 0x10) != 8)
        return 0;
    for (*there = 0; *there < used && pointer_at(store + 0x28 + *there * 8u) != 0;)
        ++*there;
    return *there >= *count;
}

static void tell(uint32_t how, uint8_t *field)
{
    ((told_fn *)(game + how))(field);
}

static void empty_list(uint8_t *field, list_kept *was)
{
    uint8_t *list;
    uint32_t count, there;
    if (!read_list(field, &list, &count, &there) || count == 0)
        return;
    was->count = count;
    was->changes = number_at(list + 0x14) + 1;
    *(uint32_t *)(list + 0x10) = 0;
    *(uint32_t *)(list + 0x14) = was->changes;
    tell(CLEARED_AT, field);
}

static uint32_t fill_list(uint8_t *field, const list_kept *was)
{
    uint8_t *list;
    uint32_t count, there;
    if (was->count == 0 || !read_list(field, &list, &count, &there) || count != 0 || there < was->count || number_at(list + 0x14) != was->changes)
        return 0; // the phone has filled it itself since
    for (uint32_t i = 1; i <= was->count; ++i) {
        list = pointer_at(field); // a list may move while the phone hears of it
        *(uint32_t *)(list + 0x10) = i;
        *(uint32_t *)(list + 0x14) = was->changes + i;
        tell(APPENDED_AT, field);
    }
    return was->count;
}

static void set_flag(uint8_t *field, uint8_t to)
{
    if (*field != to) {
        *field = to;
        tell(FIELD_AT, field);
    }
}

static void set_wallpaper(uint8_t *home, uint64_t key)
{
    if (*(uint64_t *)(home + WALLPAPER) != key) {
        *(uint64_t *)(home + WALLPAPER) = key;
        tell(FIELD_AT, home + WALLPAPER);
    }
}

static int is_icons(const uint8_t *field)
{
    uint8_t *list;
    uint32_t count, there;
    return read_list(field, &list, &count, &there) && (there == 0 || class_of(pointer_at(pointer_at(list + 8) + 0x28)) == ICON_CLASS);
}

static void forget(void)
{
    kept.handle = 0;
    kept.icons.count = 0;
}

static void look(uint8_t *home)
{
    char text[128], *at = put(text, "\"home ");
    uint8_t *list;
    for (uint32_t field = ICONS; field <= REMINDERS; field += 8) {
        uint32_t count = 0, there = 0;
        const int good = read_list(home + field, &list, &count, &there);
        at = put(put_number(at, good ? count : 999, 10), " ");
    }
    at = put(put_number(at, home[KEYS] | home[PILL] << 1 | home[SELECT] << 2 | home[CARD] << 3, 10), " ");
    put(put_number(at, *(uint64_t *)(home + WALLPAPER), 16), "\"");
    say(text);
}

static void show(uint8_t *home, uint32_t handle, uint64_t page, uint8_t what)
{
    if (kept.handle != handle) {
        if (!is_icons(home + ICONS) || home[CARD] > 1 || home[PILL] > 1 || home[KEYS] > 1) {
            say("\"no icons\"");
            return;
        }
        forget();
        kept.handle = handle;
        kept.wallpaper = *(uint64_t *)(home + WALLPAPER);
        kept.pill = home[PILL];
        kept.card = home[CARD];
        kept.keys = home[KEYS];
        const uint32_t last = LOAD(light_last), icons = number_at(pointer_at(home + ICONS) + 0x10);
        kept.seen = last != 0 && last >> 16 == icons;
        kept.picked = kept.seen ? last & 0xFFFFu : 0;
        kept.field = number_at(home + PICKED);
        kept.calls = LOAD(light_calls);
        after.handle = 0;
    }
    STORE(light_wants, 0);
    kept.what = what;
    kept.ours = page;
    if (what & 8)
        set_flag(home + KEYS, 0); // first: a key pressed now must not open what is under our page
    set_wallpaper(home, page);
    if (what & 1)
        empty_list(home + ICONS, &kept.icons);
    if (what & 2)
        set_flag(home + CARD, 0);
    if (what & 4)
        set_flag(home + PILL, 0);
    say_two("\"shown ", kept.icons.count, kept.card);
}

static void back(uint8_t *home, uint32_t handle)
{
    uint32_t icons = 0, card = 0;
    if (home != 0 && kept.handle == handle) {
        if (*(uint64_t *)(home + WALLPAPER) == kept.ours)
            set_wallpaper(home, kept.wallpaper);
        icons = fill_list(home + ICONS, &kept.icons);
        if (icons > kept.picked) {
            after.handle = handle;
            after.picked = kept.picked;
            after.count = icons;
            after.field = kept.field;
            after.calls = kept.calls;
            STORE(light_missed, light_game == 0 ? MISSED_NO_HOOK : kept.seen ? MISSED_NOTHING_CAME : MISSED_NOT_SEEN);
            if (light_game != 0 && kept.picked != 0)
                STORE(light_wants, icons << 16 | kept.picked); // the phone looks at its new icons in the next frame
        }
        if (kept.what & 2) {
            set_flag(home + CARD, kept.card);
            card = kept.card;
        }
        if (kept.what & 4)
            set_flag(home + PILL, kept.pill);
        if (kept.what & 8)
            set_flag(home + KEYS, kept.keys);
    }
    forget();
    say_two("\"back ", icons, card);
}

// How that went. From here on the phone highlights what it likes.
static void pick(uint32_t handle)
{
    const uint32_t wanted = __atomic_exchange_n(&light_wants, 0, __ATOMIC_ACQ_REL), missed = LOAD(light_missed);
    if (after.handle == 0 || after.handle != handle || kept.handle != 0)
        say("\"pick none\"");
    else {
        const int good = (after.picked == 0 && missed == MISSED_NOTHING_CAME) || (wanted == 0 && missed == 0);
        char text[96], *at = put_number(put(text, good ? "\"pick kept " : "\"pick missed "), after.picked, 10);
        at = put_number(put(at, " "), good ? after.count : missed, 10);
        at = put_number(put(at, " field "), after.field, 10);
        put(put_number(put(at, " seen "), after.calls, 10), "\"");
        say(text);
    }
    after.handle = 0;
}

static int read_page(vise_str_view_t got, uint64_t *page, uint8_t *what)
{
    if (got.len != 25 && got.len != 26) // "show 0123456789abcdef 15" with its quotes
        return 0;
    *page = 0;
    for (uint32_t i = 6; i < 22; ++i) {
        const int d = digit(got.data[i]);
        if (d < 0)
            return 0;
        *page = *page << 4 | (uint32_t)d;
    }
    uint32_t value = 0;
    for (size_t i = 23; i + 1 < got.len; ++i) {
        if (got.data[i] < '0' || got.data[i] > '9')
            return 0;
        value = value * 10 + (uint32_t)(got.data[i] - '0');
    }
    if (*page == 0 || got.data[22] != ' ' || got.data[got.len - 1] != '"' || value > 15)
        return 0;
    *what = (uint8_t)value;
    return 1;
}

static __attribute__((noinline)) void with_the_lock(int wants, uint64_t page, uint8_t what, volatile int32_t *step)
{
    uint32_t handle = 0;
    uint8_t *const lock = game + THE_LOCK;
    ((lock_fn *)(game + LOCK_AT))(lock);
    *step = 1;
    uint8_t *const home = find_home(&handle);
    if (wants == 2)
        back(home, handle);
    else if (home == 0)
        say("\"no phone\"");
    else if (wants == 1)
        look(home);
    else if (wants == 4)
        pick(handle);
    else
        show(home, handle, page, what);
    *step = 2;
    ((lock_fn *)(game + UNLOCK_AT))(lock);
}

// Something was not where it should be. The lock goes back, or the whole game waits for it, and nothing is tried again.
static __attribute__((noinline)) void caught(int32_t step)
{
    uint8_t *const was = game;
    game = 0;
    broken = 1;
    after.handle = 0;
    STORE(light_wants, 0);
    forget();
    if (step == 1)
        ((lock_fn *)(was + UNLOCK_AT))(was + THE_LOCK);
    say("\"no error\"");
}

static void VISE_CALL on_word(void *user, vise_str_view_t name, vise_str_view_t got)
{
    uint64_t page = 0;
    uint8_t what = 0;
    (void)user;
    (void)name;
    if (begins(got, "\"hello\"")) {
        find_game();
        say(game != 0 ? "\"ready 1\"" : "\"ready 0\"");
        return;
    }
    const int wants = begins(got, "\"look\"") ? 1 : begins(got, "\"back\"") ? 2 : begins(got, "\"pick\"") ? 4 : begins(got, "\"show ") && read_page(got, &page, &what) ? 3 : 0;
    if (wants == 0)
        return;
    if (game == 0) {
        say("\"no game\"");
        return;
    }
    // Everything that reads or writes the game is in functions of its own, because only what happens in a call is caught.
    volatile int32_t step = 0;
    __try {
        with_the_lock(wants, page, what, &step);
    } __except (1) {
        caught(step);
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
    info->abi_minor = api->abi_minor < 6 ? api->abi_minor : 6;
    info->name = view("gto-phone");
    info->version = view("0.3.0");
    info->author = view("The GTO Team");
    if (api->abi_minor < 3 || api->size < offsetof(vise_host_api_v1, emit_event) + sizeof(void *))
        return VISE_OK; // this VISE cannot pass words on: the scripts get no answer and go on without
    host = api;
    // Words come on the thread the game runs its own scripts on, which is where the phone may be changed.
    api->subscribe_event(api->ctx, view("gto.phone"), &on_word, 0, &subscription);
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *api)
{
    (void)api;
    // The scripts ask for everything back before they go. Here it may be another thread, and the phone fills its lists
    // itself the next time it comes out. VISE has taken the hook out by now, and a call that is still inside goes on.
    game = 0;
    STORE(light_wants, 0);
}
