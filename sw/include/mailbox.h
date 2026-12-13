/* Mailbox between the host (xsdb over JTAG, sw/host/) and the runner, at MAILBOX_ADDR.
 *
 * The runner writes magic and the self-test result once at start, then waits for
 * seq != ack. The host writes the job descriptors (struct job_desc) and their data into
 * DDR, then njobs and jobs_addr, and increments seq last. The runner runs the jobs in
 * order, stops at the first failing one, fills done/failed/cycles and sets ack = seq.
 * CMD_SYNC answers in done (0 = model usable); CMD_EMBED in failed (result status);
 * CMD_INDEX in done (texts embedded) and failed (status of the first failure).
 *
 * Offsets are fixed: sw/host/tpu_jtag.py uses the same layout.
 */
#ifndef MAILBOX_H
#define MAILBOX_H

#include <stdint.h>

#define MAILBOX_MAGIC 0x31555054u /* "TPU1" */

enum mailbox_cmd {
    CMD_JOBS  = 0, /* run njobs job descriptors at jobs_addr */
    CMD_SYNC  = 1, /* the host wrote the model: flush the caches, check the description */
    CMD_EMBED = 2, /* embed the sentence at CMD_ADDR (sw/include/minilm.h) */
    CMD_INDEX = 3, /* tokenize and embed every text of the db (sw/include/console.h) */
};

struct mailbox {
    uint32_t magic;      /* 0x00  runner: MAILBOX_MAGIC when ready */
    uint32_t version;    /* 0x04  runner: tpu VERSION register */
    uint32_t selftest;   /* 0x08  runner: 0 = pass, else number of failed self-test jobs */
    uint32_t heartbeat;  /* 0x0C  runner: increments while waiting */
    uint32_t seq;        /* 0x10  host: increment to submit */
    uint32_t ack;        /* 0x14  runner: = seq when the batch is done */
    uint32_t njobs;      /* 0x18  host */
    uint32_t jobs_addr;  /* 0x1C  host: address of njobs struct job_desc */
    uint32_t done;       /* 0x20  runner: jobs completed */
    uint32_t failed;     /* 0x24  runner: index + 1 of the first failing job, 0 = none */
    uint32_t cycles_lo;  /* 0x28  runner: sum of CYCLES of the batch */
    uint32_t cycles_hi;  /* 0x2C */
    uint32_t ticks_lo;   /* 0x30  runner: generic timer ticks of the batch */
    uint32_t ticks_hi;   /* 0x34 */
    uint32_t timer_freq; /* 0x38  runner: generic timer frequency (Hz) */
    uint32_t cmd;        /* 0x3C  host: enum mailbox_cmd of this submission */
    uint32_t op_selftest; /* 0x40  runner: operator self-test, 0 = pass, else failed jobs;
                            0xFFFFFFFF = not run (bitstream without the operator engine) */
};

#endif
