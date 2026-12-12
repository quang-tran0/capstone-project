#include "console.h"
#include "board.h"
#include "tokenizer.h"
#include "uart.h"

#define LINE_MAX 1024

static char     line[LINE_MAX + 4];
static int      line_len;
static int      esc_state; /* skipping an escape sequence (arrow keys) */
static int      ready;
static int      top_k   = 3;
static int      details = 1;
static uint32_t tokens[ML_MAX_TOKENS];

static struct embed_cmd    cmd;
static struct embed_result res;

static struct db_texts *db(void) {
    return (struct db_texts *)plat_ptr(DB_TEXT_ADDR);
}

static int db_valid(void) {
    return db()->magic == DB_TEXT_MAGIC && db()->count <= DB_MAX;
}

/* ---------------- printing ---------------- */

static void put_ms(uint64_t ticks) {
    uint64_t us = ticks * 1000000u / timer_freq();
    uart_putdec((int64_t)(us / 1000));
    uart_putc('.');
    uint64_t f = (us % 1000) / 10;
    uart_putc((char)('0' + f / 10));
    uart_putc((char)('0' + f % 10));
    uart_puts(" ms");
}

static void put_text(const char *s, uint32_t len, const char *indent) {
    uart_puts(indent);
    for (uint32_t i = 0; i < len; i++) {
        uart_putc(s[i]);
        if (s[i] == '\n' && i + 1 < len) {
            uart_puts(indent);
        }
    }
    uart_puts("\n");
}

static void put_score(int32_t q15) { /* Q.15 -> +0.1234 */
    int64_t v = (int64_t)q15 * 10000;
    v         = v >= 0 ? (v + 16384) >> 15 : -((-v + 16384) >> 15);
    uart_putc(v < 0 ? '-' : '+');
    v = v < 0 ? -v : v;
    uart_putdec(v / 10000);
    uart_putc('.');
    for (int64_t d = 1000; d; d /= 10) {
        uart_putc((char)('0' + (v / d) % 10));
    }
}

static void prompt(void) {
    uart_puts("minilm> ");
}

static void help(void) {
    uart_puts("Type a question and press Enter. Commands:\n"
              "  :help          this text\n"
              "  :list          list the chunks of the database\n"
              "  :show N        print chunk N\n"
              "  :top K         number of chunks to print (now ");
    uart_putdec(top_k);
    uart_puts(")\n"
              "  :time          detailed timing on/off\n"
              "  :tok TEXT      show the tokens of TEXT\n"
              "  :add TEXT      add TEXT as a new chunk\n"
              "  :index         embed the chunks not embedded yet\n"
              "  :cpu           GEMM on the CPU instead of the PL (comparison) on/off\n");
}

/* ---------------- embedding ---------------- */

static int parse_int(const char *s, int *v) {
    int n = 0, any = 0;
    while (*s == ' ') {
        s++;
    }
    while (*s >= '0' && *s <= '9') {
        n   = n * 10 + (*s++ - '0');
        any = 1;
    }
    *v = n;
    return any;
}

/* Tokenizes and embeds text; stores it in db slot `store` (1-based, 0 = no) and scores it
 * against the first `compare` chunks. Returns 0, or prints the error and returns -1. */
static int embed_text(const char *text, int len, uint32_t store, uint32_t compare,
                      uint64_t *tok_ticks) {
    uint64_t t0 = timer_ticks();
    int      n  = tok_encode(text, len, tokens, ML_MAX_TOKENS);
    if (tok_ticks) {
        *tok_ticks = timer_ticks() - t0;
    }
    if (n < 0) {
        uart_puts("tokenizer error\n");
        return -1;
    }
    cmd.n_tokens   = (uint32_t)n;
    cmd.db_store   = store;
    cmd.db_compare = compare;
    cmd.cpu_gemm   = (uint32_t)plat_cpu_gemm();
    for (int i = 0; i < n; i++) {
        cmd.tokens[i] = tokens[i];
    }
    if (ml_embed(&cmd, &res)) {
        uart_puts("embedding failed, status ");
        uart_putdec(res.status);
        uart_puts("\n");
        return -1;
    }
    return 0;
}

int console_index(int verbose) {
    if (!ready || !db_valid()) {
        return -102;
    }
    struct db_texts *d     = db();
    uint64_t         t0    = timer_ticks();
    uint32_t         first = d->indexed;
    for (uint32_t i = d->indexed; i < d->count; i++) {
        const char *s   = d->data + d->offsets[i];
        int         len = (int)(d->offsets[i + 1] - d->offsets[i]);
        if (embed_text(s, len, i + 1, 0, 0)) {
            return -(int)(res.status ? res.status : 103);
        }
        d->indexed = i + 1;
        if (verbose) {
            uart_puts("  chunk ");
            uart_putdec(i);
            uart_puts(": ");
            uart_putdec(res.n_tokens);
            uart_puts(" tokens, ");
            put_ms(res.ticks[T_TOTAL]);
            uart_puts("\n");
        }
    }
    if (verbose && d->count > first) {
        uart_puts("Indexed ");
        uart_putdec(d->count - first);
        uart_puts(" chunks in ");
        put_ms(timer_ticks() - t0);
        uart_puts("\n");
    }
    return (int)d->count;
}

void console_ready(int r) {
    ready = r;
}

/* ---------------- commands ---------------- */

static void ask(const char *q, int len) {
    struct db_texts *d = db();
    if (!db_valid() || d->indexed == 0) {
        uart_puts("The database is empty: run sw/host/console_setup.py, or :add TEXT\n");
        return;
    }
    uint64_t tok_ticks;
    uint64_t t0 = timer_ticks();
    if (embed_text(q, len, 0, d->indexed, &tok_ticks)) {
        return;
    }
    /* top K by score, stable */
    uint64_t        t1 = timer_ticks();
    static uint32_t order[DB_MAX];
    uint32_t        n = d->indexed;
    for (uint32_t i = 0; i < n; i++) {
        order[i] = i;
    }
    int k = top_k < (int)n ? top_k : (int)n;
    for (int a = 0; a < k; a++) {
        uint32_t best = (uint32_t)a;
        for (uint32_t b = (uint32_t)a + 1; b < n; b++) {
            if (res.scores[order[b]] > res.scores[order[best]]) {
                best = b;
            }
        }
        uint32_t t  = order[a];
        order[a]    = order[best];
        order[best] = t;
    }
    uint64_t t_rank  = timer_ticks() - t1;
    uint64_t t_total = timer_ticks() - t0;

    for (int a = 0; a < k; a++) {
        uint32_t i = order[a];
        uart_puts("\n[");
        uart_putdec(a + 1);
        uart_puts("] chunk ");
        uart_putdec(i);
        uart_puts("  cosine ");
        put_score(res.scores[i]);
        uart_puts("\n");
        put_text(d->data + d->offsets[i], d->offsets[i + 1] - d->offsets[i], "    ");
    }
    uint64_t pl = res.ticks[T_PL];
    uart_puts("\n");
    uart_putdec(res.n_tokens);
    uart_puts(" tokens | total ");
    put_ms(t_total);
    uart_puts(" = tokenize ");
    put_ms(tok_ticks);
    uart_puts(" + embed ");
    put_ms(res.ticks[T_TOTAL] - res.ticks[T_COSINE]);
    uart_puts(" + search ");
    put_ms(res.ticks[T_COSINE] + t_rank);
    uart_puts(" (");
    uart_putdec(n);
    uart_puts(" chunks)\n");
    if (details) {
        static const char *names[T_COUNT] = {
            "",          "embedding lookup", "LayerNorm",      "quantize", "softmax",
            "GELU",      "residual",         "stream packing", "PL GEMM",  "cache maint.",
            "unpacking", "mean pooling",     "cosine"};
        uart_puts("  embed: PS ");
        put_ms(res.ticks[T_TOTAL] - res.ticks[T_COSINE] - pl);
        uart_puts(plat_cpu_gemm() ? ", CPU GEMM " : ", PL ");
        put_ms(pl);
        uart_puts(" (");
        uart_putdec(res.jobs);
        uart_puts(" GEMM jobs)\n ");
        for (int c = 1; c < T_COUNT; c++) {
            uart_puts(" ");
            uart_puts(names[c]);
            uart_puts(" ");
            put_ms(res.ticks[c]);
            uart_puts(c % 4 == 0 ? "\n " : ",");
        }
        uart_puts("\n");
    }
}

static void show_tokens(const char *s, int len) {
    int n = tok_encode(s, len, tokens, ML_MAX_TOKENS);
    for (int i = 0; i < n; i++) {
        int         pl;
        const char *p = tok_piece(tokens[i], &pl);
        uart_putdec(tokens[i]);
        uart_puts(":");
        for (int j = 0; j < pl; j++) {
            uart_putc(p[j]);
        }
        uart_puts(i + 1 < n ? " " : "\n");
    }
    uart_putdec(n);
    uart_puts(" tokens\n");
}

static void add_chunk(const char *s, int len) {
    struct db_texts *d = db();
    if (!db_valid()) {
        d->magic      = DB_TEXT_MAGIC;
        d->count      = 0;
        d->indexed    = 0;
        d->used       = 0;
        d->offsets[0] = 0;
    }
    uint32_t room = DB_TEXT_SIZE - (uint32_t)sizeof(struct db_texts);
    if (d->count >= DB_MAX || d->used + (uint32_t)len > room) {
        uart_puts("database full\n");
        return;
    }
    for (int i = 0; i < len; i++) {
        d->data[d->used + (uint32_t)i] = s[i];
    }
    d->used += (uint32_t)len;
    d->count++;
    d->offsets[d->count] = d->used;
    int r                = console_index(0);
    if (r > 0) {
        uart_puts("added chunk ");
        uart_putdec(d->count - 1);
        uart_puts("\n");
    }
}

static int is_cmd(const char *s, int len, const char *name, const char **arg) {
    int n = 0;
    while (name[n]) {
        if (n >= len || s[n] != name[n]) {
            return 0;
        }
        n++;
    }
    if (n < len && s[n] != ' ') {
        return 0;
    }
    *arg = s + (n < len ? n + 1 : n);
    return 1;
}

static void run_line(char *s, int len) {
    while (len > 0 && (s[len - 1] == ' ' || s[len - 1] == '\t')) {
        len--;
    }
    while (len > 0 && *s == ' ') {
        s++;
        len--;
    }
    if (len == 0) {
        return;
    }
    s[len] = 0;
    const char *arg;
    int         v;
    if (s[0] != ':') {
        if (!ready) {
            uart_puts("Model not loaded: run sw/host/console_setup.py on the host first\n");
        }
        else {
            ask(s, len);
        }
    }
    else if (is_cmd(s, len, ":help", &arg)) {
        help();
    }
    else if (is_cmd(s, len, ":list", &arg)) {
        struct db_texts *d = db();
        uint32_t         n = db_valid() ? d->count : 0;
        for (uint32_t i = 0; i < n; i++) {
            const char *t = d->data + d->offsets[i];
            uint32_t    l = d->offsets[i + 1] - d->offsets[i], j = 0;
            uart_puts(i < d->indexed ? "  " : "* ");
            uart_putdec(i);
            uart_puts("  ");
            for (; j < l && t[j] != '\n' && j < 70; j++) {
                uart_putc(t[j]);
            }
            uart_puts("\n");
        }
        uart_putdec(n);
        uart_puts(" chunks (* = not embedded yet)\n");
    }
    else if (is_cmd(s, len, ":show", &arg) && parse_int(arg, &v)) {
        struct db_texts *d = db();
        if (db_valid() && (uint32_t)v < d->count) {
            put_text(d->data + d->offsets[v], d->offsets[v + 1] - d->offsets[v], "  ");
        }
        else {
            uart_puts("no such chunk\n");
        }
    }
    else if (is_cmd(s, len, ":top", &arg) && parse_int(arg, &v) && v > 0) {
        top_k = v > 20 ? 20 : v;
    }
    else if (is_cmd(s, len, ":cpu", &arg)) {
        plat_set_cpu_gemm(!plat_cpu_gemm());
        uart_puts(plat_cpu_gemm() ? "GEMM on the CPU (A53, NEON)\n" : "GEMM on the PL\n");
    }
    else if (is_cmd(s, len, ":time", &arg)) {
        details = !details;
        uart_puts(details ? "detailed timing on\n" : "detailed timing off\n");
    }
    else if (is_cmd(s, len, ":tok", &arg) && ready) {
        show_tokens(arg, len - (int)(arg - s));
    }
    else if (is_cmd(s, len, ":add", &arg) && ready && arg < s + len) {
        add_chunk(arg, len - (int)(arg - s));
    }
    else if (is_cmd(s, len, ":index", &arg) && ready) {
        int r = console_index(1);
        if (r < 0) {
            uart_puts("index failed\n");
        }
    }
    else {
        uart_puts("unknown command; :help\n");
    }
}

void console_poll(void) {
    int c;
    while ((c = uart_getc()) >= 0) {
        if (esc_state) { /* ESC [ ... final byte */
            esc_state =
                (esc_state == 1 && c == '[') || (esc_state == 2 && (c < 0x40 || c > 0x7E)) ? 2 : 0;
            continue;
        }
        if (c == 0x1B) {
            esc_state = 1;
        }
        else if (c == '\r' || c == '\n') {
            uart_puts("\n");
            run_line(line, line_len);
            line_len = 0;
            prompt();
        }
        else if (c == 0x7F || c == 0x08) { /* backspace: drop one UTF-8 character */
            if (line_len > 0) {
                do {
                    line_len--;
                } while (line_len > 0 && (line[line_len] & 0xC0) == 0x80);
                uart_puts("\b \b");
            }
        }
        else if (c == 0x15) { /* Ctrl-U */
            while (line_len > 0) {
                line_len--;
                if ((line[line_len] & 0xC0) != 0x80) {
                    uart_puts("\b \b");
                }
            }
        }
        else if (c == 0x03) { /* Ctrl-C */
            uart_puts("^C\n");
            line_len = 0;
            prompt();
        }
        else if (c >= 0x20 && line_len < LINE_MAX) {
            line[line_len++] = (char)c;
            uart_putc((char)c);
        }
    }
}
