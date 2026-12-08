// Copyright 2026 Orca Harmony Contributors.
// OHOS musl-safe TLS implementation for arm64 c-shared libraries loaded via dlopen.
// Replaces Go's default TLSBSS (initial-exec R_AARCH64_TLS_TPREL64) with
// pthread_getspecific/pthread_setspecific so musl ldso can dlopen liborca_tsnet.so.

#include "go_asm.h"
#include "go_tls.h"
#include "funcdata.h"
#include "textflag.h"

TEXT runtime·load_g(SB),NOSPLIT|NOFRAME,$0
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
	MOVD	runtime·cgo_ohos_get_g(SB), R27
	CBZ	R27, nocgo
	SUB	$160, RSP
	STP	(R1, R2), (0*8)(RSP)
	STP	(R3, R4), (2*8)(RSP)
	STP	(R5, R6), (4*8)(RSP)
	STP	(R7, R8), (6*8)(RSP)
	STP	(R9, R10), (8*8)(RSP)
	STP	(R11, R12), (10*8)(RSP)
	STP	(R13, R14), (12*8)(RSP)
	STP	(R15, R16), (14*8)(RSP)
	STP	(R17, R18_PLATFORM), (16*8)(RSP)
	STP	(R29, R30), (18*8)(RSP)
	BL	(R27)
	MOVD	R0, g
	LDP	(0*8)(RSP), (R1, R2)
	LDP	(2*8)(RSP), (R3, R4)
	LDP	(4*8)(RSP), (R5, R6)
	LDP	(6*8)(RSP), (R7, R8)
	LDP	(8*8)(RSP), (R9, R10)
	LDP	(10*8)(RSP), (R11, R12)
	LDP	(12*8)(RSP), (R13, R14)
	LDP	(14*8)(RSP), (R15, R16)
	LDP	(16*8)(RSP), (R17, R18_PLATFORM)
	LDP	(18*8)(RSP), (R29, R30)
	ADD	$160, RSP
nocgo:
	RET

TEXT runtime·save_g(SB),NOSPLIT|NOFRAME,$0
	MOVB	runtime·iscgo(SB), R0
	CBZ	R0, nocgo
	MOVD	runtime·cgo_ohos_set_g(SB), R27
	CBZ	R27, nocgo
	SUB	$160, RSP
	STP	(R1, R2), (0*8)(RSP)
	STP	(R3, R4), (2*8)(RSP)
	STP	(R5, R6), (4*8)(RSP)
	STP	(R7, R8), (6*8)(RSP)
	STP	(R9, R10), (8*8)(RSP)
	STP	(R11, R12), (10*8)(RSP)
	STP	(R13, R14), (12*8)(RSP)
	STP	(R15, R16), (14*8)(RSP)
	STP	(R17, R18_PLATFORM), (16*8)(RSP)
	STP	(R29, R30), (18*8)(RSP)
	MOVD	g, R0
	BL	(R27)
	LDP	(0*8)(RSP), (R1, R2)
	LDP	(2*8)(RSP), (R3, R4)
	LDP	(4*8)(RSP), (R5, R6)
	LDP	(6*8)(RSP), (R7, R8)
	LDP	(8*8)(RSP), (R9, R10)
	LDP	(10*8)(RSP), (R11, R12)
	LDP	(12*8)(RSP), (R13, R14)
	LDP	(14*8)(RSP), (R15, R16)
	LDP	(16*8)(RSP), (R17, R18_PLATFORM)
	LDP	(18*8)(RSP), (R29, R30)
	ADD	$160, RSP
nocgo:
	RET

// Keep runtime.tls_g as plain NOPTR data (not TLSBSS) to avoid initial-exec TLS relocations.
GLOBL runtime·tls_g+0(SB), NOPTR, $8
