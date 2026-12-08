// Copyright 2015 The Go Authors. All rights reserved.
// Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

#include "textflag.h"

TEXT _rt0_arm64_linux(SB),NOSPLIT,$0
	JMP	_rt0_arm64(SB)

// When building with -buildmode=c-shared, OHOS musl dlopen invokes DT_INIT_ARRAY
// without (argc, argv, envp) in (R0, R1). Pass argc=0 and a static NULL-terminated
// empty argv+envp+auxv array so runtime.sysargs safely falls back to /proc/self/auxv.
TEXT _rt0_arm64_linux_lib(SB),NOSPLIT,$0
	MOVD	$0, R0
	MOVD	$ohos_empty_argv<>(SB), R1
	JMP	_rt0_arm64_lib(SB)

DATA ohos_empty_argv<>+0x00(SB)/8, $0
DATA ohos_empty_argv<>+0x08(SB)/8, $0
DATA ohos_empty_argv<>+0x10(SB)/8, $0
DATA ohos_empty_argv<>+0x18(SB)/8, $0
GLOBL ohos_empty_argv<>(SB), NOPTR, $32
