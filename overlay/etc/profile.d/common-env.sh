#!/bin/bash

export USER=${USER:-$(id -un)}
export HOME=${HOME:-$(eval echo ~$USER)}

# adb shell may propagate TERM=dumb from the host environment.
# That breaks cursor keys in vi/vim. Keep caller-provided TERM when it
# looks sane, but coerce empty/dumb TERM to a usable interactive default.
case "${TERM:-}" in
    ""|dumb)
        export TERM=xterm
        ;;
    *)
        export TERM
        ;;
esac
