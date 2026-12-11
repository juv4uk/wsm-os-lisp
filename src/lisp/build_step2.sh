#!/bin/sh
set -e
cd "$(dirname "$0")"
FPC="${FPC:-fpc}"
$FPC -Mobjfpc -Sh -O2 -v0 ulisp_ffi_test.pas
./ulisp_ffi_test
