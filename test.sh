#!/bin/zsh
set -eu
cd -- "${0:A:h}"
scratch="$(/usr/bin/mktemp -d)"
trap '/bin/rm -f -- "$scratch/QuotaTests"; /bin/rmdir -- "$scratch"' EXIT
/usr/bin/clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation \
    -I Sources Sources/Quota.m Tests/QuotaTests.m -o "$scratch/QuotaTests"
"$scratch/QuotaTests"
