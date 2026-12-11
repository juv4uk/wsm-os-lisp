#!/bin/sh
set -e
cd "$(dirname "$0")"
FPC="${FPC:-fpc}"
$FPC -Mobjfpc -Sh -O2 -v0 ulisp_test.pas
./ulisp_test
