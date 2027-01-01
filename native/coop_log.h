// Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
//
// The log of playing with friends: gto-coop-log.txt beside vise.log, one for each time you play with somebody, and the last
// LOGS of them are kept (gto-coop-log-1.txt is the one before). Each line goes to Windows at once, so it is there also when
// the game crashes in the next moment. Nothing is written until somebody hosts or joins; what came before waits in memory.
//
// Never in it: invite codes, keys and internet addresses. Whoever writes a line leaves them out, and log_line looks once more.
// Included by gto-coop.c.

#define LOGS 6u
#define LOG_LINE 1100u
#define LOG_MOST 8000000u // bytes of one
#define LOG_WAITS 6000u
#define LOG_PATH 600u

typedef struct win_time { uint16_t year, month, weekday, day, hour, minute, second, ms; } win_time;
static struct {
    void *(WIN *create)(const uint16_t *name, uint32_t access, uint32_t share, void *security, uint32_t how, uint32_t flags, void *like);
    int(WIN *write)(void *file, const void *b, uint32_t n, uint32_t *done, void *late);
    int(WIN *close)(void *file);
    int(WIN *move)(const uint16_t *from, const uint16_t *to, uint32_t flags);
    void(WIN *time)(win_time *now);
    uint32_t(WIN *path)(void *module, uint16_t *to, uint32_t most);
} logs;
static struct {
    void *file;
    int gave_up;
    uint32_t size, waits;
    char waiting[LOG_WAITS];
} logged;
static char *put(char *at, const char *text);
static char *put_number(char *at, int64_t value);

static int load_logs(void)
{
    static const uint16_t kernel[] = {'k', 'e', 'r', 'n', 'e', 'l', '3', '2', '.', 'd', 'l', 'l', 0};
    if (logs.path)
        return 1;
    void *k = LoadLibraryExW(kernel, 0, FROM_SYSTEM32);
    if (!k)
        return 0;
#undef TAKE
#define TAKE(what, name) \
    if (!(*(void **)&logs.what = GetProcAddress(k, name))) \
        return 0
    TAKE(create, "CreateFileW");
    TAKE(write, "WriteFile");
    TAKE(close, "CloseHandle");
    TAKE(move, "MoveFileExW");
    TAKE(time, "GetLocalTime");
    TAKE(path, "GetModuleFileNameW");
    return 1;
}

// The folder with the game's program, where vise.log is too. Returns the length, with the last backslash.
static uint32_t log_folder(uint16_t *to)
{
    uint32_t n = logs.path(0, to, LOG_PATH - 40);
    if (n >= LOG_PATH - 40)
        return 0;
    while (n > 0 && to[n - 1] != '\\')
        --n;
    return n;
}
static void log_name(uint16_t *at, uint32_t which)
{
    static const char name[] = "gto-coop-log";
    uint32_t n = 0;
    for (; name[n] != 0; ++n)
        at[n] = (uint8_t)name[n];
    if (which > 0)
        at[n++] = '-', at[n++] = (uint16_t)('0' + which);
    at[n++] = '.', at[n++] = 't', at[n++] = 'x', at[n++] = 't', at[n] = 0;
}

static int log_sign(char c) { return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z'); }

// Takes out whatever looks like an internet address or an invite code, in case one gets here after all.
static uint32_t log_clean(char *t, uint32_t n)
{
    uint32_t to = 0;
    for (uint32_t i = 0; i < n;) {
        uint32_t j = i, dots = 0, digits = 0, dashes = 0, run = 0;
        const int starts = i == 0 || !(log_sign(t[i - 1]) || t[i - 1] == '.' || t[i - 1] == '-');
        if (starts) {
            for (; j < n && ((t[j] >= '0' && t[j] <= '9' && ++digits) || (t[j] == '.' && ++dots)); ++j) {}
            if (dots == 3 && digits >= 4 && digits <= 12) {
                to = (uint32_t)(put(t + to, "(hid)") - t); // never longer than what it stands for
                i = j;
                continue;
            }
            for (j = i; j < n && dashes < 5; ++j) {
                if (log_sign(t[j]) && run < 4)
                    ++run;
                else if (t[j] == '-' && run == 4)
                    ++dashes, run = 0;
                else
                    break;
            }
            if (dashes == 4 && run == 4) {
                to = (uint32_t)(put(t + to, "(hidden)") - t);
                i = j;
                continue;
            }
        }
        t[to++] = t[i++];
    }
    return to;
}

static void log_write(const char *b, uint32_t n)
{
    uint32_t done = 0;
    if (logged.file && logged.size < LOG_MOST) {
        logs.write(logged.file, b, n, &done, 0);
        logged.size += n;
    } else if (!logged.file && logged.waits + n < LOG_WAITS) {
        cl_copy(logged.waiting + logged.waits, b, n);
        logged.waits += n;
    }
}

static char *two(char *at, uint32_t v) { return put_number(v < 10 ? put(at, "0") : at, v); }

static void log_some(const char *text, uint32_t length)
{
    char b[LOG_LINE + 40], *p = b;
    if (logged.gave_up || !load_logs()) {
        logged.gave_up = 1;
        return;
    }
    win_time t;
    logs.time(&t);
    p = put(two(put(two(put(two(p, t.hour), ":"), t.minute), ":"), t.second), t.ms < 10 ? ".00" : t.ms < 100 ? ".0" : ".");
    p = put(put_number(p, t.ms), " ");
    if (length > LOG_LINE)
        length = LOG_LINE;
    cl_copy(p, text, length);
    p = put(p + log_clean(p, length), "\r\n");
    log_write(b, (uint32_t)(p - b));
}
static void log_line(const char *text) { log_some(text, cl_length(text)); }
static void log_number(const char *text, int64_t n)
{
    char b[300];
    put_number(put(b, text), n);
    log_line(b);
}

// Somebody plays with friends: from now on there is a file.
static void log_open(void)
{
    uint16_t name[LOG_PATH], other[LOG_PATH];
    if (logged.file || logged.gave_up)
        return;
    logged.gave_up = 1;
    if (!load_logs())
        return;
    const uint32_t n = log_folder(name);
    if (n == 0)
        return;
    cl_copy(other, name, n * 2);
    for (uint32_t i = LOGS - 1; i > 0; --i) {
        log_name(name + n, i - 1);
        log_name(other + n, i);
        logs.move(name, other, 1); // 1: over the one that is there
    }
    void *f = logs.create(name, 0x40000000u, 3, 0, 2, 0x80, 0); // others may read it meanwhile; always a new one
    if (f == (void *)~(uint64_t)0)
        return;
    logged.file = f;
    logged.gave_up = 0;
    win_time t;
    char b[64];
    logs.time(&t);
    char *p = put(two(put(two(put(put_number(put(b, "GTO co-op, "), t.year), "-"), t.month), "-"), t.day), "\r\n");
    log_write(b, (uint32_t)(p - b));
    log_write(logged.waiting, logged.waits);
    logged.waits = 0;
}
static void log_close(void)
{
    if (logged.file) {
        log_line("the game or the mod is closed as it should be");
        logs.close(logged.file);
        logged.file = 0;
    }
}
