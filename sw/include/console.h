/* Question-answer console on the UART (/dev/ttyUSB1, 115200 8N1).
 *
 * Type a question: the board tokenizes it (tokenizer.c), embeds it (minilm.c: PS + PL),
 * scores it against every chunk of the database with the integer cosine and prints the best
 * chunks with the time of each step. Lines starting with ':' are commands (:help).
 *
 * The chunk texts are written by the host (sw/host/console_setup.py) at DB_TEXT_ADDR; their
 * embeddings are computed on the board (CMD_INDEX or :index) and kept at DB_ADDR.
 */
#ifndef CONSOLE_H
#define CONSOLE_H

#include <stdint.h>

#include "minilm.h"

#define DB_TEXT_ADDR  0x2E000000u
#define DB_TEXT_MAGIC 0x31544244u /* "DBT1" */
#define DB_TEXT_SIZE  0x00F00000u /* header + texts */

struct db_texts {
    uint32_t magic;
    uint32_t count;               /* chunks */
    uint32_t indexed;             /* chunks with an embedding at DB_ADDR */
    uint32_t used;                /* bytes of data[] in use */
    uint32_t offsets[DB_MAX + 1]; /* text i = data[offsets[i] .. offsets[i + 1]) */
    char     data[];
};

/* Called when the model and the tokenizer are ready (CMD_SYNC). */
void console_ready(int ready);
/* Embeds every chunk not yet indexed; returns the number indexed, or -status on failure. */
int console_index(int verbose);
/* Non-blocking: reads the UART and runs a command when a line is complete. */
void console_poll(void);

#endif
