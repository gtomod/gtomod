// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// Asks the router at home to let friends in from the internet, as consoles and other games do (UPnP): find it, read what it
// offers, ask which address the house has, and have one UDP port sent on to this PC. For an hour at a time, renewed while you
// host, and given back when you stop. After a crash it ends by itself within that hour.
//
// Before that it tries the other way routers know (NAT-PMP, RFC 6886): one small question to the router itself. The order, and
// that way, follow LuzLink's portmap.h (MIT, licenses/LuzLink.txt).
//
// It only ever talks to an address of the own house, and only to the one that answered. Included by gto-coop.c, whose helpers
// it uses. Never waits: every step is taken on when the game's next frame comes.

#define ROUTERS 4u
#define PAGE 65536u
#define PATH 256u
#define HOLDS_S 3600
#define RENEWS_MS 1500000u
#define STEP_MS 5000u
#define LOOKS_MS 3500u
#define PORTS 8u // tries, when somebody else in the house has the port

#define SHORT_PORT 5351u
#define SHORT_MS 1500u
enum { W_IDLE, W_LOOK, W_READ, W_ADDRESS, W_MAP, W_OPEN, W_UNMAP, W_SHORT };

static struct {
    int at, want, open;     // open: the router has our port
    uint64_t since, again;
    socket_t s;             // the search
    socket_t t;             // one question to the router
    int sent;
    uint32_t looked, routers, router;
    struct { address at; char path[PATH]; } found[ROUTERS];
    address control;
    char control_path[PATH], service[64];
    uint32_t mine, outside;
    uint16_t inside_port, port, tries;
    int by_short;           // it was opened that way
    uint32_t gateway;
    uint64_t short_sent;
    int for_ever;           // it doesn't know about hours
    const char *problem;
    uint32_t question_size, answer_size;
    char question[2048];
    char answer[PAGE + 1];
} way = {.s = NO_SOCKET, .t = NO_SOCKET};

static void way_done(uint32_t ip, uint16_t port, const char *problem); // gto-coop.c

static int at_home(uint32_t ip) // an address that only a house or an office has
{
    return ip >> 24 == 10 || ip >> 20 == 0xAC1 || ip >> 16 == 0xC0A8 || ip >> 16 == 0xA9FE;
}
static int is_shared(uint32_t ip) // not one of the internet: the provider keeps many houses behind one
{
    return ip == 0 || at_home(ip) || ip >> 22 == 0x191 || ip >> 24 == 127 || ip >> 24 == 0;
}

static char low(char c) { return c >= 'A' && c <= 'Z' ? (char)(c + 32) : c; }
static const char *seek(const char *in, const char *end, const char *what) // big or small letters
{
    const uint32_t n = cl_length(what);
    for (; in + n <= end; ++in) {
        uint32_t i = 0;
        while (i < n && low(in[i]) == low(what[i]))
            ++i;
        if (i == n)
            return in;
    }
    return 0;
}
static int read_ip(const char **at, const char *end, uint32_t *ip)
{
    uint32_t v = 0;
    for (int part = 0; part < 4; ++part) {
        uint32_t n = 0, digits = 0;
        while (*at < end && **at >= '0' && **at <= '9' && digits < 3)
            n = n * 10 + (uint32_t)(*(*at)++ - '0'), ++digits;
        if (digits == 0 || n > 255)
            return 0;
        v = v << 8 | n;
        if (part < 3 && (*at >= end || *(*at)++ != '.'))
            return 0;
    }
    *ip = v;
    return 1;
}
static char *put_ip(char *at, uint32_t ip)
{
    for (int i = 3; i >= 0; --i)
        at = put(put_number(at, ip >> i * 8 & 255), i ? "." : "");
    return at;
}
// A path, with nothing in it that could end the line it goes into.
static int read_path(const char *at, const char *end, char *path)
{
    uint32_t n = 0;
    if (at >= end || *at != '/')
        path[n++] = '/';
    for (; at < end && *at > ' ' && *at < 127 && *at != '<' && *at != '"'; ++at) {
        if (n >= PATH - 1)
            return 0;
        if (*at == '&' && end - at > 4 && at[1] == 'a' && at[2] == 'm' && at[3] == 'p' && at[4] == ';')
            path[n++] = '&', at += 4;
        else
            path[n++] = *at;
    }
    path[n] = 0;
    return 1;
}
static int read_url(const char *at, const char *end, address *a, char *path)
{
    if (seek(at, end, "http://") != at)
        return 0;
    at += 7;
    uint32_t port = 0;
    if (!read_ip(&at, end, &a->ip))
        return 0;
    if (at < end && *at == ':')
        for (++at; at < end && *at >= '0' && *at <= '9' && port < 65536; ++at)
            port = port * 10 + (uint32_t)(*at - '0');
    else
        port = 80;
    if (port == 0 || port > 65535)
        return 0;
    a->port = (uint16_t)port;
    return read_path(at, end, path);
}
// What stands between <name> and </name>. Without a namespace before it, which routers leave off here.
static const char *inside(const char *at, const char *end, const char *name, const char **stop)
{
    char tag[48];
    put(put(put(tag, "<"), name), ">");
    const char *a = seek(at, end, tag);
    if (a == 0)
        return 0;
    a += cl_length(tag);
    const char *b = a;
    while (b < end && *b != '<')
        ++b;
    if (b == end)
        return 0;
    while (a < b && (*a == ' ' || *a == '\r' || *a == '\n' || *a == '\t'))
        ++a;
    *stop = b;
    return a;
}

static void way_go(int at)
{
    static const char *const steps[] = {"done", "looking for it", "reading what it offers", "asking for the address of the house", "asking it to open the port", "the port is open", "closing the port", "asking it the short way"};
    char b[128];
    put(put(b, "router: "), steps[at]);
    if (at != W_IDLE)
        log_line(b);
    way.at = at;
    way.since = clock_ms;
}
static void way_hang_up(void)
{
    if (way.t != NO_SOCKET)
        win.close(way.t);
    way.t = NO_SOCKET;
}
static void way_fail(const char *problem)
{
    char b[160];
    put(put(put_number(put(b, "router: gave up, "), way.routers), " answered, "), problem ? problem : "not wanted any more");
    log_line(b);
    way_hang_up();
    way.open = 0;
    way_go(W_IDLE);
    if (way.want)
        way_done(0, 0, problem);
    way.want = 0;
}

static int way_ask(address to) // way.question is written
{
    uint32_t yes = 1;
    const win_address w = to_win(to);
    way_hang_up();
    way.sent = 0;
    way.answer_size = 0;
    way.question_size = cl_length(way.question);
    way.t = win.open(2, 1, 6);
    if (way.t == NO_SOCKET || win.ioctl(way.t, (int32_t)0x8004667E, &yes) != 0)
        return 0;
    win.connect(way.t, &w, sizeof(w)); // goes on by itself
    return 1;
}
static char *way_host(char *at, address to) { return put(put_number(put(put_ip(put(at, " HTTP/1.1\r\nHost: "), to.ip), ":"), to.port), "\r\nConnection: close\r\n"); }

static void way_action(const char *action, const char *arguments)
{
    static char body[1024];
    char *b = put(put(put(put(body, "<?xml version=\"1.0\"?>\r\n<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:"), action), " xmlns:u=\""), way.service);
    b = put(put(put(put(put(b, "\">"), arguments), "</u:"), action), "></s:Body></s:Envelope>\r\n");
    char *q = way_host(put(put(way.question, "POST "), way.control_path), way.control);
    q = put(put_number(put(q, "Content-Type: text/xml; charset=\"utf-8\"\r\nContent-Length: "), b - body), "\r\nSOAPAction: \"");
    put(put(put(put(put(q, way.service), "#"), action), "\"\r\n\r\n"), body);
    if (!way_ask(way.control))
        way_fail("refused");
}
static void way_map(void)
{
    char a[640], *p = put_number(put(a, "<NewRemoteHost></NewRemoteHost><NewExternalPort>"), way.port);
    p = put_number(put(p, "</NewExternalPort><NewProtocol>UDP</NewProtocol><NewInternalPort>"), way.inside_port);
    p = put_ip(put(p, "</NewInternalPort><NewInternalClient>"), way.mine);
    p = put_number(put(p, "</NewInternalClient><NewEnabled>1</NewEnabled><NewPortMappingDescription>Co-op</NewPortMappingDescription><NewLeaseDuration>"), way.for_ever ? 0 : HOLDS_S);
    put(p, "</NewLeaseDuration>");
    way_go(W_MAP);
    way_action("AddPortMapping", a);
}
static void way_unmap(void)
{
    char a[256];
    put(put_number(put(a, "<NewRemoteHost></NewRemoteHost><NewExternalPort>"), way.port), "</NewExternalPort><NewProtocol>UDP</NewProtocol>");
    way_go(W_UNMAP);
    way_action("DeletePortMapping", a);
}

// 1: the whole answer is there. -1: it won't come. Puts together what comes in pieces.
static int way_answer(int *status, char **body, char **end)
{
    if (!way.sent) {
        const int n = win.send(way.t, way.question, (int)way.question_size, 0, 0, 0);
        if (n == (int)way.question_size) {
            win_address me;
            int size = sizeof(me);
            way.sent = 1;
            if (win.mine(way.t, &me, &size) == 0 && me.ip != 0) // the way to the router, also with a VPN on
                way.mine = turn32(me.ip);
        }
        if (n > 0 && !way.sent)
            return -1;
        return clock_ms - way.since > STEP_MS ? -1 : 0;
    }
    int closed = 0;
    while (way.answer_size < PAGE) {
        const int n = win.receive(way.t, way.answer + way.answer_size, (int)(PAGE - way.answer_size), 0, 0, 0);
        if (n == 0)
            closed = 1;
        if (n <= 0)
            break;
        way.answer_size += (uint32_t)n;
    }
    char *stop = way.answer + way.answer_size;
    *stop = 0;
    const char *head = seek(way.answer, stop, "\r\n\r\n");
    const int late = clock_ms - way.since > STEP_MS || way.answer_size >= PAGE;
    if (head == 0)
        return closed || late ? -1 : 0;
    const char *size = seek(way.answer, head, "\r\ncontent-length:");
    uint32_t want = 0;
    if (size != 0) {
        for (size += 17; *size == ' '; ++size) {}
        for (; *size >= '0' && *size <= '9' && want <= PAGE; ++size)
            want = want * 10 + (uint32_t)(*size - '0');
    }
    const uint32_t have = (uint32_t)(stop - (head + 4));
    if (!(closed || late || (size != 0 && have >= want)))
        return 0;
    if (way.answer_size < 12 || seek(way.answer, way.answer + 5, "HTTP/") != way.answer)
        return -1;
    *status = (way.answer[9] - '0') * 100 + (way.answer[10] - '0') * 10 + (way.answer[11] - '0');
    char *from = way.answer + (head + 4 - way.answer), *to = from;
    *body = from;
    if (seek(way.answer, head, "transfer-encoding: chunked") != 0) {
        while (from < stop) {
            uint32_t n = 0, digits = 0;
            for (; from < stop && digits < 6; ++from, ++digits) {
                const char c = low(*from);
                if (c >= '0' && c <= '9')
                    n = n * 16 + (uint32_t)(c - '0');
                else if (c >= 'a' && c <= 'f')
                    n = n * 16 + (uint32_t)(c - 'a' + 10);
                else
                    break;
            }
            while (from < stop && *from != '\n')
                ++from;
            ++from;
            if (n == 0 || from >= stop || n > (uint32_t)(stop - from))
                break;
            for (; n > 0; --n)
                *to++ = *from++;
            from += 2;
        }
        stop = to;
        *stop = 0;
    }
    *end = stop;
    log_number("router: answers ", *status);
    way_hang_up();
    return 1;
}

static void way_read_next(void) // the next one of those that answered
{
    if (way.router >= way.routers) {
        way_fail(way.routers == 0 ? "none" : "refused");
        return;
    }
    char *q = way_host(put(put(way.question, "GET "), way.found[way.router].path), way.found[way.router].at);
    put(q, "\r\n");
    way_go(W_READ);
    if (!way_ask(way.found[way.router].at))
        way_fail("refused");
}

static int way_service(const char *body, const char *end)
{
    static const char *const kinds[] = {"urn:schemas-upnp-org:service:WANIPConnection:2", "urn:schemas-upnp-org:service:WANIPConnection:1", "urn:schemas-upnp-org:service:WANPPPConnection:1"};
    for (uint32_t i = 0; i < 3; ++i) {
        const char *at = seek(body, end, kinds[i]), *stop, *close = at ? seek(at, end, "</service>") : 0;
        const char *url = close ? inside(at, close, "controlURL", &stop) : 0;
        if (url == 0)
            continue;
        address base = way.found[way.router].at, other;
        char path[PATH];
        const char *base_stop, *b = inside(body, end, "URLBase", &base_stop);
        if (b != 0 && read_url(b, base_stop, &other, path) && other.ip == base.ip)
            base.port = other.port;
        if (seek(url, stop, "http://") == url) {
            if (!read_url(url, stop, &other, way.control_path) || other.ip != base.ip)
                continue; // it may not send us elsewhere
            base.port = other.port;
        } else if (!read_path(url, stop, way.control_path)) {
            continue;
        }
        way.control = base;
        put(way.service, kinds[i]);
        return 1;
    }
    return 0;
}

static void way_look(void)
{
    static const char *const kinds[] = {"urn:schemas-upnp-org:device:InternetGatewayDevice:1", "urn:schemas-upnp-org:device:InternetGatewayDevice:2", "urn:schemas-upnp-org:service:WANIPConnection:1"};
    const address all = {0xEFFFFFFAu, 1900}, router = {way.gateway, 1900};
    char b[1600];
    if (way.looked < 3 && clock_ms - way.since >= way.looked * 900u) {
        ++way.looked;
        for (uint32_t i = 0; i < 3; ++i) {
            char *q = put(put(b, "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: "), kinds[i]);
            q = put(q, "\r\n\r\n");
            send_now(way.s, all, (const uint8_t *)b, (uint32_t)(q - b));
            if (way.gateway != 0) // some only hear what is sent to them
                send_now(way.s, router, (const uint8_t *)b, (uint32_t)(q - b));
        }
    }
    for (int i = 0; i < 20; ++i) {
        win_address from;
        int size = sizeof(from);
        const int n = win.receive(way.s, b, sizeof(b) - 1, 0, &from, &size);
        if (n <= 0)
            break;
        const char *end = b + n, *at = seek(b, end, "\r\nlocation:");
        address a;
        char path[PATH];
        if (at == 0 || seek(b, end, "HTTP/1.") != b)
            continue;
        for (at += 11; at < end && *at == ' '; ++at) {}
        if (!read_url(at, end, &a, path) || a.ip != turn32(from.ip) || !(at_home(a.ip) || a.ip == 0x7F000001u))
            continue;
        int known = way.routers >= ROUTERS;
        for (uint32_t k = 0; k < way.routers; ++k) {
            uint32_t j = 0;
            while (path[j] != 0 && path[j] == way.found[k].path[j])
                ++j;
            known |= way.found[k].at.ip == a.ip && way.found[k].at.port == a.port && path[j] == way.found[k].path[j];
        }
        if (!known) {
            way.found[way.routers].at = a;
            put(way.found[way.routers++].path, path);
        }
    }
    if (clock_ms - way.since > (way.routers > 0 ? 1200u : LOOKS_MS)) {
        win.close(way.s);
        way.s = NO_SOCKET;
        way.router = 0;
        way_read_next();
    }
}

// The address of the router itself, as Windows would go out by it. 0: can't tell.
static uint32_t way_gateway(void)
{
    static const uint16_t helper[] = {'i', 'p', 'h', 'l', 'p', 'a', 'p', 'i', '.', 'd', 'l', 'l', 0};
    uint32_t row[16] = {0};
    void *h = LoadLibraryExW(helper, 0, FROM_SYSTEM32);
    uint32_t(WIN *best)(uint32_t to, uint32_t from, uint32_t *row) = 0;
    if (!h || !(*(void **)&best = GetProcAddress(h, "GetBestRoute")) || best(turn32(0xC0000201u), 0, row) != 0)
        return 0;
    const uint32_t ip = turn32(row[3]);
    return at_home(ip) || ip == 0x7F000001u ? ip : 0;
}
static void short_map(uint32_t seconds) // 0: give it back
{
    const address to = {way.gateway, SHORT_PORT};
    uint8_t b[12] = {0, 1, 0, 0, (uint8_t)(way.inside_port >> 8), (uint8_t)way.inside_port, 0, 0, 0, 0, (uint8_t)(seconds >> 8), (uint8_t)seconds};
    if (seconds != 0)
        b[6] = (uint8_t)(way.port >> 8), b[7] = (uint8_t)way.port;
    send_now(way.s, to, b, sizeof(b));
}
static void short_over(void)
{
    if (way.s != NO_SOCKET)
        win.close(way.s);
    way.s = NO_SOCKET;
}
static void way_look_start(void)
{
    way.s = open_socket(0, 0);
    way_go(W_LOOK);
    if (way.s == NO_SOCKET) {
        way_fail("none");
        return;
    }
    // Such a question to everybody leaves by one network only, which may be that of a VPN: by the one that leads to the router.
    const uint32_t mine_ip = turn32(way.mine);
    if (win.option(way.s, 0, 9, &mine_ip, 4) != 0)
        log_line("router: could not pick the network to ask in");
}
static void way_short(void)
{
    static const uint8_t ask[2] = {0, 0};
    uint8_t b[64];
    if (!way.want && !way.open) {
        short_over();
        way_go(W_IDLE);
        return;
    }
    if (way.short_sent == 0 || clock_ms - way.short_sent >= 400) {
        const address to = {way.gateway, SHORT_PORT};
        way.short_sent = clock_ms;
        if (way.outside == 0)
            send_now(way.s, to, ask, sizeof(ask));
        else
            short_map(HOLDS_S);
    }
    for (int i = 0; i < 8; ++i) {
        win_address from;
        int size = sizeof(from);
        const int n = win.receive(way.s, b, sizeof(b), 0, &from, &size);
        if (n <= 0)
            break;
        if (turn32(from.ip) != way.gateway || turn16(from.port) != SHORT_PORT || n < 12 || b[0] != 0 || b[2] != 0 || b[3] != 0)
            continue;
        if (b[1] == 128 && way.outside == 0) {
            way.outside = (uint32_t)b[8] << 24 | (uint32_t)b[9] << 16 | (uint32_t)b[10] << 8 | b[11];
            if (is_shared(way.outside)) {
                short_over();
                way_fail("shared");
                return;
            }
            way.short_sent = clock_ms;
            short_map(HOLDS_S);
        } else if (b[1] == 129 && n >= 16 && way.outside != 0 && (b[8] << 8 | b[9]) == way.inside_port && (b[10] | b[11]) != 0) {
            const int first = !way.open;
            way.port = (uint16_t)(b[10] << 8 | b[11]);
            way.open = way.by_short = 1;
            short_over();
            way_go(W_OPEN);
            if (first && way.want)
                way_done(way.outside, way.port, 0);
            return;
        }
    }
    if (clock_ms - way.since > SHORT_MS) {
        short_over();
        if (way.open) { // it wasn't renewed; once more in a minute
            way_go(W_OPEN);
            way.since = clock_ms - RENEWS_MS + 60000;
        } else {
            way.outside = 0;
            way_look_start();
        }
    }
}
static int short_start(void)
{
    way.s = open_socket(0, 0);
    if (way.s == NO_SOCKET)
        return 0;
    way.short_sent = 0;
    way_go(W_SHORT);
    return 1;
}

static void way_stop(void)
{
    way.want = 0;
    if (way.at == W_SHORT && !way.open) {
        short_over();
        way_go(W_IDLE);
    }
    if (way.at == W_LOOK) {
        win.close(way.s);
        way.s = NO_SOCKET;
        way_go(W_IDLE);
    }
}
static void way_start(uint16_t port, uint32_t ip) // ip: ours in the house
{
    way_stop();
    way_hang_up();
    way.want = 1;
    way.open = 0;
    way.inside_port = way.port = port;
    way.mine = ip;
    way.tries = 0;
    way.for_ever = 0;
    way.routers = way.router = way.looked = 0;
    way.by_short = 0;
    way.outside = 0;
    way.gateway = way_gateway();
    log_line(way.gateway ? "router: Windows knows where it is" : "router: Windows doesn't say where it is");
    if (way.gateway == 0 || !short_start())
        way_look_start();
}

static void way_tick(void)
{
    int status = 0, got;
    char *body = 0, *end = 0;
    if (way.at == W_IDLE)
        return;
    if (way.at == W_LOOK) {
        way_look();
        return;
    }
    if (way.at == W_SHORT) {
        way_short();
        return;
    }
    if (way.at == W_OPEN && way.by_short) {
        if (!way.want) {
            way.s = open_socket(0, 0);
            if (way.s != NO_SOCKET) {
                short_map(0);
                short_map(0);
                short_over();
            }
            way.open = 0;
            way_go(W_IDLE);
        } else if (clock_ms - way.since > RENEWS_MS && !short_start()) {
            way.since = clock_ms - RENEWS_MS + 60000;
        }
        return;
    }
    if (way.at == W_OPEN) {
        if (!way.want)
            way_unmap();
        else if (!way.for_ever && clock_ms - way.since > RENEWS_MS)
            way_map();
        return;
    }
    got = way_answer(&status, &body, &end);
    if (got == 0)
        return;
    if (way.at == W_UNMAP) {
        way_hang_up();
        way.open = 0;
        way_go(W_IDLE);
        return;
    }
    if (way.at == W_READ) {
        if (!way.want) {
            way_fail(0);
        } else if (got > 0 && status == 200 && way_service(body, end)) {
            way_go(W_ADDRESS);
            way_action("GetExternalIPAddress", "");
        } else {
            way_hang_up();
            ++way.router;
            way_read_next();
        }
        return;
    }
    if (way.at == W_ADDRESS) {
        const char *stop, *ip = got > 0 && status == 200 ? inside(body, end, "NewExternalIPAddress", &stop) : 0;
        if (!way.want) {
            way_fail(0);
        } else if (ip == 0 || !read_ip(&ip, stop, &way.outside) || is_shared(way.outside)) {
            if (ip != 0) {
                way_fail("shared");
            } else {
                way_hang_up();
                ++way.router;
                way_read_next();
            }
        } else {
            way_map();
        }
        return;
    }
    // W_MAP
    if (got > 0 && status == 200) {
        const int first = !way.open;
        way.open = 1;
        way_go(W_OPEN);
        if (first && way.want)
            way_done(way.outside, way.port, 0);
        return;
    }
    const char *stop, *code = got > 0 ? inside(body, end, "errorCode", &stop) : 0;
    const uint32_t why = code && stop - code >= 3 ? (uint32_t)((code[0] - '0') * 100 + (code[1] - '0') * 10 + code[2] - '0') : 0;
    if (way.open) { // it wasn't renewed; once more in a minute
        way_hang_up();
        way_go(W_OPEN);
        way.since = clock_ms - RENEWS_MS + 60000;
    } else if (!way.want) {
        way_fail(0);
    } else if ((why == 725 || why == 402) && !way.for_ever) {
        way.for_ever = 1;
        way_map();
    } else if (why == 718 && ++way.tries < PORTS) {
        ++way.port;
        way_map();
    } else {
        way_fail("refused");
    }
}
