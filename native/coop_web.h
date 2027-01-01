// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// One question to a web server, over https, by Windows' own means. It takes a while, so it is only ever asked in a thread.
// Included by gto-coop.c.

typedef struct web { void *session, *server; } web; // kept between questions, so that the connection is too

static void web_wide(uint16_t *to, const char *from, uint32_t most)
{
    uint32_t i = 0;
    for (; i + 1 < most && from[i] != 0; ++i)
        to[i] = (uint8_t)from[i];
    to[i] = 0;
}
// Returns the status, such as 200, or 0 without an answer. With a body it is a POST.
static uint32_t web_ask(web *w, const char *server, const char *page, const char *body, uint8_t *to, uint32_t most, uint32_t *many)
{
    static const uint16_t dll[] = {'w', 'i', 'n', 'h', 't', 't', 'p', '.', 'd', 'l', 'l', 0};
    static const uint16_t agent[] = {'g', 't', 'o', 'm', 'o', 'd', 0}, get[] = {'G', 'E', 'T', 0}, post[] = {'P', 'O', 'S', 'T', 0};
    void *(WIN *begin)(const uint16_t *, uint32_t, const uint16_t *, const uint16_t *, uint32_t);
    void *(WIN *reach)(void *, const uint16_t *, uint16_t, uint32_t);
    void *(WIN *request)(void *, const uint16_t *, const uint16_t *, const uint16_t *, const uint16_t *, const uint16_t **, uint32_t);
    int(WIN *patience)(void *, int, int, int, int);
    int(WIN *send)(void *, const uint16_t *, uint32_t, const void *, uint32_t, uint32_t, uint64_t);
    int(WIN *answer)(void *, void *);
    int(WIN *header)(void *, uint32_t, const uint16_t *, void *, uint32_t *, uint32_t *);
    int(WIN *take)(void *, void *, uint32_t, uint32_t *);
    int(WIN *end)(void *);
    uint16_t wide[100];
    uint32_t status = 0, size = 4;
    void *m = LoadLibraryExW(dll, 0, FROM_SYSTEM32), *r = 0;
    *many = 0;
    if (!m || !(*(void **)&begin = GetProcAddress(m, "WinHttpOpen")) || !(*(void **)&reach = GetProcAddress(m, "WinHttpConnect")) ||
        !(*(void **)&request = GetProcAddress(m, "WinHttpOpenRequest")) || !(*(void **)&patience = GetProcAddress(m, "WinHttpSetTimeouts")) ||
        !(*(void **)&send = GetProcAddress(m, "WinHttpSendRequest")) || !(*(void **)&answer = GetProcAddress(m, "WinHttpReceiveResponse")) ||
        !(*(void **)&header = GetProcAddress(m, "WinHttpQueryHeaders")) || !(*(void **)&take = GetProcAddress(m, "WinHttpReadData")) ||
        !(*(void **)&end = GetProcAddress(m, "WinHttpCloseHandle")))
        return 0;
    if (!w->session && (!(w->session = begin(agent, 0, 0, 0, 0)) || !patience(w->session, 3000, 3000, 3000, 3000)))
        return 0;
    web_wide(wide, server, 100);
    if (!w->server && !(w->server = reach(w->session, wide, 443, 0)))
        return 0;
    web_wide(wide, page, 100);
    const uint32_t n = body ? cl_length(body) : 0;
    if ((r = request(w->server, body ? post : get, wide, 0, 0, 0, 0x00800000u)) && send(r, 0, 0, body, n, n, 0) && answer(r, 0) &&
        header(r, 19u | 0x20000000u, 0, &status, &size, 0)) {
        uint32_t got = 0;
        while (*many < most && take(r, to + *many, most - *many, &got) && got != 0)
            *many += got;
    }
    if (r)
        end(r);
    return status;
}
static void web_close(web *w)
{
    static const uint16_t dll[] = {'w', 'i', 'n', 'h', 't', 't', 'p', '.', 'd', 'l', 'l', 0};
    int(WIN *end)(void *);
    void *m = w->session ? LoadLibraryExW(dll, 0, FROM_SYSTEM32) : 0;
    if (m && (*(void **)&end = GetProcAddress(m, "WinHttpCloseHandle"))) {
        if (w->server)
            end(w->server);
        end(w->session);
    }
    w->session = w->server = 0;
}
