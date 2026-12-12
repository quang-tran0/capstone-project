/* GEMM job on the CPU (sw/src/gemm_cpu.c): same streams as the PL, same result. */
#ifndef GEMM_CPU_H
#define GEMM_CPU_H

#include "gemm_job.h"

enum job_err gemm_cpu(struct job_desc *job);

#endif
