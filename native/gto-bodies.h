// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// What the parts of gto-bodies.asi share.
#pragma once
#include "vise.h"
#include <xmmintrin.h>

#define LOAD(x) __atomic_load_n(&(x), __ATOMIC_ACQUIRE)
#define STORE(x, v) __atomic_store_n(&(x), (v), __ATOMIC_RELEASE)

// gto-bodies.c
int bodies_hook(void);                  // puts the one hook in. 0: it could not be, now or at all
int bodies_hook_fits(const uint8_t *game); // the function it goes to is there and nobody but us has changed it

// gto-pieces.c: of a stand-in only an arm, a leg or the head is drawn
void pieces_start(const vise_host_api_v1 *api);
void pieces_record(uint8_t *person);
void pieces_end(void);

// Also gto-pieces.c: the bones of somebody, for gto-arms.c
#define MOST_BONES 4096u
#define WORDS (MOST_BONES / 32u)
#define MOST_KEPT 1024u // bones of one part that have a place of their own, its clothes and the fingers with them
#define PLACE 12u       // numbers of a bone's place: turn (4), where (3 and one unused), size (3 and one unused)

// A skeleton: its bones, their places, and the list of those that are not drawn.
typedef struct {
    uint8_t *at;
    uint32_t bones;
    int32_t slots;       // how many places there are
    float *places;
    const int16_t *slot; // which one is a bone's, -1 for none
    uint32_t *hidden;
} frame;

void pieces_find(void); // looks for the game's functions and puts the hook in
int pieces_ready(void);
uint8_t *pieces_person(const uint64_t *handle);
int pieces_open(uint8_t *person, frame *out);
int pieces_bones(const frame *f, const char *name, uint32_t *out, int32_t *root);
int32_t pieces_slot(const frame *f, const char *name);
int pieces_begins(vise_str_view_t got, const char *text);
int pieces_number(vise_str_view_t got, size_t *at, int32_t *out);
int pieces_handle(vise_str_view_t got, size_t from, uint64_t *handle);
static inline float root_of(float x)
{
    return _mm_cvtss_f32(_mm_sqrt_ss(_mm_set_ss(x)));
}

// Whether a bone's place is one that can be: a turn, a point within the body's reach and a size, no "no number" among them.
static inline int is_place(const float *at)
{
    for (uint32_t k = 0; k < PLACE - 1; ++k)
        if (k != 7 && !(at[k] > -1000.0f && at[k] < 1000.0f))
            return 0;
    return 1;
}

void turn_after(const float *a, const float *b, float *out);
void turned_by(const float *q, const float *v, float *out);

// gto-hair.c: hair and loose clothes of a stand-in stay as they were
#define HAIR_MOST 32u // as many as gto-pieces.c has
const char *hair_hold(uint32_t which, uint8_t *skeleton, uint8_t *image, uint64_t bytes); // 0, or why not
void hair_free(uint32_t which);
uint32_t hair_held(uint32_t which);
const char *hair_problem(uint32_t which);
void hair_end(void);

// gto-arms.c: the hands of somebody go where the scripts say
void arms_start(const vise_host_api_v1 *api);
void arms_record(uint8_t *person);
int arms_busy(void);
void arms_end(void);

// gto-leans.c: backs that lean, a jaw that opens, a head that swells
void leans_start(const vise_host_api_v1 *api);
void leans_record(uint8_t *person, int before);
int leans_busy(void);
void leans_end(void);

// gto-cuts.c: an arm, a leg, the head or a half comes off one of our own characters
int cuts_bones(const frame *f, uint32_t part, uint32_t *out, int32_t *root);
void cuts_start(const vise_host_api_v1 *api);
void cuts_record(uint8_t *person, int before);
int cuts_busy(void);
void cuts_end(void);

// gto-depth.c: bodies give way where they are torn open
void depth_start(const vise_host_api_v1 *api);
void depth_record(uint8_t *record, uint8_t *person);
void depth_no_cloth(const uint64_t *handle, int on);
void depth_end(void);
