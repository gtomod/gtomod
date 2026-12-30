// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Five things in one plugin, because all need the same function of the game and VISE lets only one hook sit on it: the
// limbs that lie on the ground (gto-pieces.c), the wounds that go into the body (gto-depth.c), and the arms that somebody
// with a hole in the chest throws up (gto-arms.c), backs that lean and heads that swell (gto-leans.c), and our own
// characters that lose an arm, a leg, the head or a half (gto-cuts.c). Each has its own words with the scripts.
//
// The hook goes in when the first of them is wanted. With the settings off nothing of the game is changed.

#include "gto-bodies.h"

#define RECORD_AT 0x050B59F0u // (record, person, ...): brings somebody's record up to date, on the game's own threads

static const uint8_t record_start[] = {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0x08, 0x01, 0x00, 0x00};

typedef uint64_t record_fn(uint8_t *record, uint8_t *person, uint64_t c, uint64_t d);

int _fltused = 0; // the linker asks for it as soon as there is a float

static const vise_host_api_v1 *host;
static vise_handle_t record_hook;
static record_fn *record_original;

#define LOCKS 256u
static int32_t locks[LOCKS];

static uint64_t on_record(uint8_t *record, uint8_t *person, uint64_t c, uint64_t d)
{
    const uint64_t result = record_original(record, person, c, d);
    if (person != 0) {
        pieces_record(person);
        if (arms_busy() || leans_busy() || cuts_busy()) { // one thread at a time at one body, for each of these undoes what it did before
            int32_t *const lock = &locks[(uintptr_t)person / 64 % LOCKS];
            while (__atomic_exchange_n(lock, 1, __ATOMIC_ACQUIRE) != 0)
                __builtin_ia32_pause();
            cuts_record(person, 1);
            leans_record(person, 1);
            arms_record(person);
            leans_record(person, 0);
            cuts_record(person, 0);
            STORE(*lock, 0);
        }
        depth_record(record, person);
    }
    return result;
}

int bodies_hook_fits(const uint8_t *game)
{
    for (uint32_t i = 0; i < sizeof(record_start) && record_hook.id == 0; ++i)
        if (game[RECORD_AT + i] != record_start[i])
            return 0;
    return 1;
}

int bodies_hook(void)
{
    if (record_hook.id != 0)
        return 1;
    vise_hook_desc_v1 hook;
    for (uint32_t i = 0; i < sizeof(hook); ++i)
        ((volatile uint8_t *)&hook)[i] = 0;
    hook.size = sizeof(hook);
    hook.target_rva = RECORD_AT;
    hook.detour = (void *)&on_record;
    hook.original = (void **)&record_original;
    hook.expected = record_start;
    hook.expected_len = sizeof(record_start);
    if (host->register_hook(host->ctx, &hook, &record_hook) != VISE_OK)
        record_hook.id = 0;
    return record_hook.id != 0;
}

static vise_str_view_t view(const char *text)
{
    vise_str_view_t v = {text, 0};
    while (text[v.len] != 0)
        ++v.len;
    return v;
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
    info->name = view("gto-bodies");
    info->version = view("0.2.0");
    info->author = view("The GTO Team");
    if (api->abi_minor < 6 || api->size < offsetof(vise_host_api_v1, unregister_hook) + sizeof(void *))
        return VISE_OK; // no hooks in this VISE: the scripts get no answer and go on without
    host = api;
    depth_start(api); // first: it may have to be there before the game makes its programs
    pieces_start(api);
    arms_start(api);
    leans_start(api);
    cuts_start(api);
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *api)
{
    (void)api;
    cuts_end();
    leans_end();
    arms_end();
    pieces_end();
    hair_end();
    depth_end();
}
